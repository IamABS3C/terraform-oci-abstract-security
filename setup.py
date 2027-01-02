#!/usr/bin/env python3
"""Guided setup: looks at the tenancy, asks what to connect, and runs the quick start.

    python3 setup.py                     look, ask, plan, and apply after you say yes
    python3 setup.py --plan-only         stop after the plan
    python3 setup.py --answers-only      write terraform.tfvars and stop
    python3 setup.py --stack             make or change an OCI Resource Manager stack and plan it there
    python3 setup.py --handover          print the handover sheet of the last run

Run it again at any time to change or add something: your earlier answers become the suggestions, and what this stack made
is recognised as its own. Things with the same names that something else made are shown, and you choose: take them over,
use them as they are, or pick other names. A plan that would delete anything needs a second, separate confirmation.

Made for OCI Cloud Shell, where you are signed in and nothing needs installing. Elsewhere it needs python3, openssl,
Terraform and the OCI CLI, with --profile (and --auth security_token for a browser sign-in).

Looking is read-only. Every question has a suggested answer: press Enter to take it. Run here, nothing is created before
you have seen the plan and typed yes. In Resource Manager the stack and its plan are made, and you apply in the Console. The Abstract API key is typed without being shown, is never written to a file, and goes only
to Abstract.
"""
import argparse
import getpass
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import time
import zipfile
from concurrent.futures import ThreadPoolExecutor

HERE = pathlib.Path(__file__).resolve().parent
for sibling in ("../oci-connect-abstract-tenancy", "../connect", "modules/connect"):
    sys.path.append(str(HERE / sibling))
import abstract_connect as connect  # noqa: E402  the same client the stack uses

Stop = connect.Stop
# Resource Search type: (what it is, the log kinds it can write, in the "recommended" set)
KINDS = {
    "Vcn": ("networks (VCNs)", ["network_flows"]),
    "Bucket": ("buckets", ["bucket_writes", "bucket_reads"]),
    "Vault": ("vaults", ["vault"]),
    "WebAppFirewall": ("web application firewalls", ["waf"]),
    "NetworkFirewall": ("network firewalls", ["network_firewall"]),
    "LoadBalancer": ("load balancers", ["load_balancer"]),
    "ApiDeployment": ("API Gateway deployments", ["api_gateway"]),
    "ClustersCluster": ("Kubernetes clusters (OKE)", ["kubernetes_api"]),
    "IPSecConnection": ("site-to-site VPNs", ["vpn"]),
    "FunctionsApplication": ("Functions applications", ["functions"]),
    "DnsResolver": ("DNS resolvers", ["dns_queries"]),
}
OTHERS = {"Bastion": "bastions", "VssHostScanTarget": "host scan targets", "DataSafeTargetDatabase": "Data Safe databases"}
LARGE = {"bucket_reads": "large on busy buckets", "functions": "often noisy", "dns_queries": "large on busy networks"}
NAMES = {"vault": "Vault operations", "waf": "WAF decisions", "network_firewall": "Network Firewall traffic and threats", "load_balancer": "Load balancer access and errors",
         "api_gateway": "API Gateway access and execution", "kubernetes_api": "Kubernetes API audit", "vpn": "VPN tunnels", "functions": "Functions output", "dns_queries": "DNS queries"}
LOGS_EACH = {"network_firewall": 2, "load_balancer": 2, "api_gateway": 2}
GONE = {"DELETED", "DELETING", "TERMINATED", "TERMINATING", "PENDING_DELETION", "SCHEDULING_DELETION"}
STACK_NAME = "Abstract Security quick start"
KEY_ANSWERS = ("abstract_api_key", "abstract_api_key_source", "abstract_api_key_secret_ocid")  # never carried over: a stack may hold a typed key
STACK_NOTE = ".abstract-stack"  # OCID and region of the stack this folder made
WAS = {}      # answers of the earlier run, by variable
KEPT = {}     # settings in Abstract of the configuration that is left as it is
OURS = set()  # (kind, name) of what this stack made, from its Terraform state; empty when there is no state
PINK, DIM, BOLD, OFF = ("\033[38;5;198m", "\033[2m", "\033[1m", "\033[0m") if sys.stdout.isatty() and "NO_COLOR" not in os.environ else ("",) * 4


def title(text):
    print(f"\n{PINK}{BOLD}{text}{OFF}")


def ask(question, default="", check=None, hint=""):
    while True:
        if hint:
            print(f"  {DIM}{hint}{OFF}")
        got = input(f"  {question}{f' [{default}]' if default else ''}: ").strip() or default
        problem = check(got) if check else None
        if not problem:
            return got
        print(f"  {problem}")


def optional(question, key, empty):
    """A question that may stay empty. `empty` says what that means. An earlier answer is kept by Enter and cleared by none."""
    was = WAS.get(key, "")
    got = ask(f"{question} ({f'Enter keeps it; none: {empty}' if was else f'Enter: {empty}'})", was)
    return "" if got.lower() == "none" else got


def yes(question, default=True, key=""):
    default = WAS[key] if isinstance(WAS.get(key), bool) else default
    got = ask(f"{question} (y/n)", "y" if default else "n", lambda v: None if v.lower() in ("y", "n", "yes", "no") else "Type y or n.")
    return got.lower().startswith("y")


def pick(question, options, default=0, key=""):
    """options: list of (value, label). Returns the value. The earlier answer to `key` is the suggestion."""
    default = next((i for i, (value, _) in enumerate(options) if key in WAS and value == WAS[key]), default)
    for i, (_, label) in enumerate(options, 1):
        print(f"   {i:>3}  {label}")
    n = ask(question, str(default + 1), lambda v: None if v.isdigit() and 1 <= int(v) <= len(options) else f"Type a number from 1 to {len(options)}.")
    return options[int(n) - 1][0]


class Oci:
    def __init__(self, profile, auth, region):
        self.tail = (["--profile", profile] if profile else []) + (["--auth", auth] if auth else [])
        self.region = region

    def like(self, region):
        other = Oci("", "", region)
        other.tail = self.tail
        return other

    def __call__(self, *args):
        cmd = ["oci", *args, "--region", self.region, *self.tail]
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=180, env={**os.environ, "SUPPRESS_LABEL_WARNING": "True"})
        if p.returncode:
            m = re.search(r'"message": "([^"]*)"', p.stderr)
            raise Stop(m[1] if m else p.stderr.strip()[-300:] or "the OCI CLI failed")
        return json.loads(p.stdout or "{}").get("data", [])

    def raw(self, *args):
        """For the few commands that print a file, not an API answer."""
        p = subprocess.run(["oci", *args, "--region", self.region, *self.tail], capture_output=True, text=True, timeout=180)
        if p.returncode:
            raise Stop("the OCI CLI failed")
        return json.loads(p.stdout.strip() or "{}")


def start(a):
    """Tenancy and region: from Cloud Shell, or from the CLI profile."""
    tenancy, region = os.environ.get("OCI_TENANCY", ""), a.region or os.environ.get("OCI_REGION", "")
    if a.profile or not tenancy:
        import configparser
        c = configparser.ConfigParser()
        c.read(os.environ.get("OCI_CLI_CONFIG_FILE", pathlib.Path.home() / ".oci" / "config"))
        name = a.profile or "DEFAULT"
        if name != "DEFAULT" and not c.has_section(name):
            raise Stop(f"No profile {name} in ~/.oci/config. In Cloud Shell, run this without --profile.")
        tenancy, region = c[name].get("tenancy", ""), region or c[name].get("region", "")
    if not tenancy or not region:
        raise Stop("Cannot tell which tenancy this is. Run it in OCI Cloud Shell, or give --profile and --region.")
    return tenancy, region


def quiet(fn, *args, **kw):
    """The result, or None when this person may not read it."""
    try:
        return fn(*args, **kw)
    except (Stop, subprocess.TimeoutExpired):
        return None


def paths(tenancy, compartments):
    """Every active compartment as (ocid, 'a / b / c'), the root first."""
    by = {c["id"]: c for c in compartments}

    def path(c):
        up = by.get(c["compartment-id"])
        return (path(up) + " / " if up else "") + c["name"]
    return [(tenancy, "root compartment")] + sorted(((c["id"], path(c)) for c in compartments), key=lambda x: x[1].lower())


def below(top, tenancy, compartments):
    if top == tenancy:
        return {tenancy, *(c["id"] for c in compartments)}
    got, more = {top}, True
    while more:
        new = {c["id"] for c in compartments if c["compartment-id"] in got} - got
        got, more = got | new, bool(new)
    return got


def read_answers(path):
    """The answers in a terraform.tfvars, and the lines that could not be read (written by hand, over several lines)."""
    got, odd = {}, []
    for line in path.read_text().splitlines():
        m = re.fullmatch(r"\s*(\w+)\s*=\s*(.+?)\s*", line)
        try:
            if m:
                got[m[1]] = json.loads(m[2].replace("$${", "${").replace("%%{", "%{"))
            elif line.strip() and not line.lstrip().startswith("#"):
                odd.append(line)
        except ValueError:
            try:
                got[m[1]] = json.loads(m[2].split(" #")[0])
            except ValueError:
                odd.append(line)
    return got, odd


def made_by(state):
    """(kind, name) of everything in a Terraform state, and the values needed to keep it as it is."""
    kinds = {"oci_identity_group": "Group", "oci_identity_user": "User", "oci_identity_policy": "Policy"}
    made, kept = set(), {}
    for r in (state or {}).get("resources", []):
        for i in r.get("instances", []) if r.get("mode") == "managed" and r.get("type") in kinds else []:
            x = i.get("attributes") or {}
            made.add((kinds[r["type"]], x.get("name")))
            if r["type"] == "oci_identity_group":
                kept["group_name"] = x.get("name")
            if r["type"] == "oci_identity_user":
                kept.update(user_name=x.get("name"), user_email=x.get("email") or "")
    return made, kept


def from_stack(values):
    """Resource Manager keeps every value as text."""
    kinds = dict(re.findall(r'^variable "(\w+)" \{\n(?:.*\n)*?  type\s+= (\w+)', (HERE / "variables.tf").read_text(), re.M)) if (HERE / "variables.tf").exists() else {}
    out = {}
    for k, x in (values or {}).items():
        try:
            out[k] = json.loads(x) if kinds.get(k) in ("bool", "number") or (kinds.get(k) == "map" and isinstance(x, str)) else x
        except ValueError:
            if kinds.get(k) == "map":  # left out, the update would take the tags off everything
                raise Stop(f"The stack's {k} cannot be read: {x}. Edit this stack in the Console instead.") from None
    return {k: x for k, x in out.items() if x not in ("", None, {}) and kinds.get(k) in ("bool", "number", "string", "map")}


def stacks(oci):
    """Quick start stacks in Resource Manager: [(OCID, name, variables)]. The one this folder made comes first."""
    note = HERE / STACK_NOTE
    mine, there = [*note.read_text().split(), "", ""][:2] if note.exists() else ("", "")
    if there and there != oci.region:
        raise Stop(f"The stack this folder made is in {there}, and this run works in {oci.region}. Run setup.py --region {there} to change it, or use a second folder for another region.")
    known = [{"identifier": mine, "display-name": STACK_NAME}] if mine else []
    found = quiet(search, oci, "query OrmStack resources")
    if found is None and not known:
        print(f"  {BOLD}Resource Manager stacks could not be looked up.{OFF} If you made one before, stop here and change that one.")
    out = {}
    for r in known + [r for r in found or [] if re.search("abstract|quickstart", r["display-name"], re.I) and (r.get("lifecycle-state") or "").upper() not in GONE]:
        got = r["identifier"] not in out and quiet(oci, "resource-manager", "stack", "get", "--stack-id", r["identifier"])
        if got and "log_coverage" in (got.get("variables") or {}):  # only this template has that variable
            out[r["identifier"]] = (r["identifier"], got.get("display-name") or r["display-name"], got["variables"])
    if mine and mine not in out:  # a new stack beside it would not know what the first one made
        raise Stop(f"The stack this folder made cannot be read in {oci.region}: {mine}. Run this again with --region and the region the stack is in. "
                   f"If the stack was deleted, delete the file {STACK_NOTE} in this folder first.")
    return list(out.values())


def stack_state(oci, stack):
    """Its Terraform state, or None when it was never applied. Stops when there is one that cannot be read."""
    jobs = oci("resource-manager", "job", "list", "--stack-id", stack, "--all")
    if not any(j["operation"] == "APPLY" for j in jobs):
        return None
    try:
        return oci.raw("resource-manager", "stack", "get-stack-tf-state", "--stack-id", stack, "--file", "-")
    except (Stop, ValueError):
        raise Stop("This stack was applied, but its state cannot be read, so what it made cannot be told apart from what others made. "
                   "Ask for the right to read the stack's state, or change the stack in the Console.") from None


def has_made(state):
    return any(r.get("mode") == "managed" for r in (state or {}).get("resources", []))


def earlier(oci, out, want_stack):
    """Load an earlier run, from this folder or from a Resource Manager stack. Returns the stack's OCID when there is one."""
    stack, local, got, odd = "", HERE / "terraform.tfstate", {}, []
    try:
        state = json.loads(local.read_text() or "{}") if local.exists() else None
    except ValueError:
        raise Stop(f"{local} cannot be read. Restore it from terraform.tfstate.backup.") from None
    if want_stack or not has_made(state):  # no state here: an earlier run may live in Resource Manager
        state, there = None if want_stack else state, stacks(oci)
        if there:
            title("An earlier Resource Manager stack was found")
            stack = pick("What do you want to do", [(x[0], f"Change or add to: {x[1]}") for x in there] + [("", "Start a new one")])
            if stack:
                got, state = from_stack(next(x[2] for x in there if x[0] == stack)), stack_state(oci, stack)
    if not stack and out.exists():
        got, odd = read_answers(out)
    got = {k: x for k, x in got.items() if k not in KEY_ANSWERS[:2]}  # the secret's OCID is still a useful suggestion
    how = "again"
    if got or odd:
        title("Your earlier answers were found")
        how = pick("What do you want to do", [
            ("again", "Change something or add to it. Your earlier answers are the suggestions"),
            ("fresh", "Answer everything from the start. What was already made is still recognised"),
            ("stop", "Leave it as it is")])
    if how == "stop":
        raise Stop("Nothing was changed.")
    if odd:
        print(f"  {len(odd)} lines in {out.name} were written by hand and cannot be carried over. The old file is kept as {out.name}.before.")
    made, kept = made_by(state)
    if has_made(state):
        OURS.update(made | {("State", "")})  # it made something, so its region and compartment stay
        if not got.get("region") or not got.get("compartment_ocid"):
            raise Stop(f"Something was made here before, but the region and compartment it used are not in {out.name}. Put them back first.")
    if how == "again":
        WAS.update(got)
    elif has_made(state):
        WAS.update({k: got[k] for k in ("region", "compartment_ocid")})
    WAS.update({k: x for k, x in kept.items() if x})
    if made:
        WAS["identity"] = "create" if any(k == "Group" for k, _ in made) else WAS.get("identity", "existing")
    return stack


def look(oci, tenancy, region):
    title("Looking at your tenancy (read-only)")
    types = ", ".join([*KINDS, *OTHERS])
    with ThreadPoolExecutor(6) as pool:
        job = {
            "regions": pool.submit(oci, "iam", "region-subscription", "list", "--tenancy-id", tenancy),
            "compartments": pool.submit(oci, "iam", "compartment", "list", "--compartment-id", tenancy, "--compartment-id-in-subtree", "true", "--access-level", "ANY", "--all"),
            "found": pool.submit(quiet, search, oci, f"query {types} resources"),
            "names": pool.submit(quiet, search, oci, "query Group, User, Policy resources where displayName =~ 'abstract'"),
            "cloud_guard": pool.submit(quiet, oci, "cloud-guard", "configuration", "get", "--compartment-id", tenancy),
        }
        got = {k: v.result() for k, v in job.items()}
    got["compartments"] = [c for c in got["compartments"] if c["lifecycle-state"] == "ACTIVE" and c["name"] != "ManagedCompartmentForPaaS"]
    got["home"] = next((r["region-name"] for r in got["regions"] if r["is-home-region"]), region)
    got["found"] = None if got["found"] is None else [r for r in got["found"] if (r.get("lifecycle-state") or "").upper() not in GONE]
    guard = got["cloud_guard"]
    got["guard_on"] = bool(guard) and guard.get("status") == "ENABLED"
    print(f"  Region {region}, home region {got['home']}, {len(got['regions'])} subscribed, {len(got['compartments'])} compartments below the root")
    print("  Cloud Guard: " + ("enabled" if got["guard_on"] else "not enabled" if guard else "could not be read"))
    if got["found"] is None:
        print("  Resource Search was refused, so nothing could be counted. The stack still finds the resources itself.")
    return got


def search(oci, query):
    items, page = [], None
    while True:
        cmd = ["oci", "search", "resource", "structured-search", "--query-text", query, "--limit", "1000", "--region", oci.region, *oci.tail]
        p = subprocess.run(cmd + (["--page", page] if page else []), capture_output=True, text=True, timeout=180, env={**os.environ, "SUPPRESS_LABEL_WARNING": "True"})
        if p.returncode:
            raise Stop("search refused")
        body = json.loads(p.stdout or "{}")
        items += body.get("data", {}).get("items", [])
        page = body.get("opc-next-page")
        if not page:
            return items


def count(found, inside):
    n = {}
    for r in found or []:
        if r["compartment-id"] in inside:
            n[r["resource-type"]] = n.get(r["resource-type"], 0) + 1
    return n


def names_side(v):
    v["configuration_name"] = ask("Name for the configuration in Abstract", WAS.get("configuration_name", "OCI - Pull"))


def layout_side(v):
    v["configuration_layout"] = pick("Configurations in Abstract", [
        ("single", "One for every source (recommended)"),
        ("service_logs_apart", "Service logs in their own, so they can be routed or paused alone"),
        ("by_source", "One per source")], key="configuration_layout")


def abstract_side(a, v, tenancy):
    title("1. Abstract")
    v["abstract_setup"] = pick("Who does the Abstract side", [
        ("automatic", "This setup: it makes the signing key and creates the configuration. Needs an Abstract API key"),
        ("manual", "You, by hand: no API key needed. You get a sheet with every value to copy into the Abstract form"),
        ("connected", "Nobody: this tenancy is in Abstract already, and this run only adds to OCI (another region, more logs)")], key="abstract_setup")
    if v["abstract_setup"] != "automatic":
        if v["abstract_setup"] == "manual":
            names_side(v)
            layout_side(v)
        return ""
    key = os.environ.get("ABSTRACT_API_KEY", "").strip()
    if key:
        print("  Using the key in ABSTRACT_API_KEY.")
    else:
        print(f"  {DIM}Create an API key in Abstract that expires in a day. Nothing is shown while you paste it.{OFF}")
        key = getpass.getpass("  Abstract API key: ").strip()
    if not re.fullmatch(r"[\x21-\x7e]+", key):
        raise Stop("The API key is empty or holds a space.")
    connect.SECRETS.append(key)
    v["abstract_api_url"] = a.api_url
    status, who = connect.Abstract(a.api_url, "", key).call("GET", "/v2/auth/", timeout=60)
    if status != 200:
        raise Stop(f"Abstract did not accept the key ({status}): {connect.reason(who)}")
    org = who.get("current_organization") or {}
    print(f"  Signed in to Abstract: {org.get('name', 'organization not named')}")
    v["abstract_account_id"] = ask("Abstract account ID", WAS.get("abstract_account_id") or org.get("current_vendor_account_id") or "", lambda x: None if x else "It is needed.")
    api = connect.Abstract(a.api_url, v["abstract_account_id"], key)
    status, body = api.call("GET", f"/v1/integrations/{v['integration_id']}", timeout=60)
    if status == 404:
        raise Stop("The integration Oracle Cloud Infrastructure Security Logs is not available in this account. Ask Abstract to add it.")
    if status != 200:
        raise Stop(f"Abstract refused the account ({status}): {connect.reason(body)}")
    print(f"  Integration ready: {body.get('name')} {body.get('version')}")

    v["when_configuration_exists"] = "keep"
    while True:
        KEPT.clear()
        names_side(v)
        have = api.find(v["configuration_name"])
        if not have:
            break
        now = api.read(have["nanoid"]).get("parameters") or {}
        if now.get("tenancy_ocid") != tenancy:
            print(f"  {BOLD}That name belongs to a configuration that reads something else.{OFF} It will not be touched: choose another name.")
            WAS.pop("configuration_name", None)
            continue
        print(f"  {BOLD}That configuration is in Abstract already{OFF} and reads this tenancy: "
              f"{connect.shown('streams', now.get('streams'))}. Log groups: {now.get('service_log_groups') or 'all'}. Streams: {now.get('stream_ocids') or 'none'}.")
        how = pick("What should happen to it", [
            ("keep", "Leave it as it is. The run prints what differs, and stops when a log group or stream you give here would be missed, or its user no longer exists"),
            ("update", "Overwrite its sources, log groups and streams with your answers. Name, route, tags, parsers and running state stay"),
            ("other", "Leave it and create another one: choose a new name")], key="when_configuration_exists")
        if how == "other":
            WAS.pop("configuration_name", None)
            continue
        v["when_configuration_exists"] = how
        if how == "keep":
            KEPT.update(now)
        if how == "update":
            print(f"  {DIM}Abstract never gives a stored key back, so an update makes a new signing key. The user needs a free slot: OCI allows three.{OFF}")
        break
    layout_side(v)
    return key


def leave_out(places, needed):
    """Compartments the service logs skip, by number. Everything below one is skipped with it."""
    was = [c.strip() for c in WAS.get("skip_compartments_csv", "").split(",") if c.strip()]
    for i, (_, name) in enumerate(places, 1):
        print(f"   {i:>3}  {name}")
    numbers = lambda x: [n for n in re.split(r"[,\s]+", x) if n and n != "none"]  # noqa: E731

    def check(x):
        got = numbers(x)
        if not got:
            return "Type at least one number." if needed else None
        return None if all(n.isdigit() and 1 <= int(n) <= len(places) for n in got) else f"Type numbers from 1 to {len(places)}, separated by commas."
    earlier = ", ".join(str(i) for i, (p, _) in enumerate(places, 1) if p in was)
    got = ask("Numbers of the compartments to leave out, with everything below them" + ("" if needed else " (none for all of them)"), earlier or ("" if needed else "none"), check)
    return [places[int(n) - 1][0] for n in dict.fromkeys(numbers(got))]


def logs_side(v, tenancy, seen):
    title("2. Service logs")
    for k in ("log_compartment_ocid", "skip_compartments_csv", "stream_busy_logs", "stream_filter", "other_log_groups_csv", *[f"log_{k}" for _, ks in KINDS.values() for k in ks]):
        v.pop(k, None)  # asked again below when they still apply
    print(f"  {DIM}OCI writes none of these until they are enabled. The stack enables them for what it finds.{OFF}")
    places = paths(tenancy, seen["compartments"])
    n = count(seen["found"], {p for p, _ in places})
    for t, (label, _) in KINDS.items():
        if n.get(t):
            print(f"    {n[t]:>4}  {label}")
    if seen["found"] is not None and not any(n.get(t) for t in KINDS):
        print("    Nothing to log was found in this region.")
    choices = [("tenancy", "Everywhere: every compartment"),
               ("compartment_tree", "One compartment and everything below it"),
               ("compartment", "One compartment only"),
               ("none", "Nowhere for now: Audit and the other sources only"),
               ("except", "Everywhere, except compartments you name")]
    before = [value for value, _ in choices].index("except") if WAS.get("log_coverage") == "tenancy" and WAS.get("skip_compartments_csv") else None
    where = pick("Where should logs be switched on", choices, before or 0, "" if before else "log_coverage")
    v["log_coverage"] = "tenancy" if where == "except" else where
    if v["log_coverage"] == "none":
        v.pop("more_log_compartments_csv", None)
        return
    top = tenancy
    if v["log_coverage"] != "tenancy":
        top = v["log_compartment_ocid"] = pick("Which compartment", [
            (p, f"{name}  {DIM}{sum(count(seen['found'], {p}).get(t, 0) for t in KINDS)} loggable{OFF}") for p, name in places], key="log_compartment_ocid")
    inside = {top} if v["log_coverage"] == "compartment" else below(top, tenancy, seen["compartments"])
    listed, out = set(inside), []
    if where in ("except", "compartment_tree") and len(inside) > 1:
        out = leave_out([(p, name) for p, name in places if p in inside and p != top], where == "except")
        inside -= {c for o in out for c in below(o, tenancy, seen["compartments"])}
    if where != "tenancy":  # left out below a compartment of more_log_compartments_csv, which only the answer file can name
        more = {c for m in v.get("more_log_compartments_csv", "").split(",") if m.strip() for c in below(m.strip(), tenancy, seen["compartments"])}
        still = [c.strip() for c in WAS.get("skip_compartments_csv", "").split(",") if c.strip() in more - listed]
        if still:
            print("  Still left out, from your answer file: " + ", ".join(dict(places).get(c, c) for c in still))
        out += still
    if out:
        v["skip_compartments_csv"] = ", ".join(out)
    n = count(seen["found"], inside)
    v["log_types"] = pick("Which kinds of log", [
        ("recommended", "Recommended: network flows, bucket writes, Vault, WAF, firewall, load balancers, API Gateway, Kubernetes, VPN"),
        ("everything", "Everything: adds bucket reads, Functions and DNS queries, which can be large"),
        ("choose", "Let me choose")], key="log_types")
    kinds = {k for _, ks in KINDS.values() for k in ks if v["log_types"] == "everything" or k not in LARGE}
    if v["log_types"] == "choose":
        for t, (label, ks) in KINDS.items():
            for k in ks if n.get(t) or seen["found"] is None else []:
                on = v[f"log_{k}"] = yes(f"{NAMES.get(k, k.replace('_', ' ').capitalize())}: {n.get(t, 0)} {label}{', ' + LARGE[k] if k in LARGE else ''}", k not in LARGE, f"log_{k}")
                (kinds.add if on else kinds.discard)(k)
    total = sum(n.get(t, 0) * LOGS_EACH.get(k, 1) for t, (_, ks) in KINDS.items() for k in ks if k in kinds)
    print(f"  Up to {total} logs. A resource that already has its log keeps it: the plan lists those as skipped." + (f" {BOLD}OCI allows 500 per region by default: ask Oracle for more first, or cover less.{OFF}" if total > 500 else ""))
    v["log_group_layout"] = pick("Log groups", [("single", "One: abstract-security (recommended)"), ("by_service", "One per kind of log, to grant access separately")], key="log_group_layout")
    if (n.get("Vcn") and "network_flows" in kinds) or (n.get("NetworkFirewall") and "network_firewall" in kinds):
        print(f"  {DIM}Flow logs are pulled by default. A stream suits busy networks; OCI bills for it. You can add it later.{OFF}")
        v["stream_busy_logs"] = yes("Send flow logs and firewall traffic through a stream", False, "stream_busy_logs")
        if v["stream_busy_logs"]:
            v["other_log_groups_csv"] = optional("Names of your other log groups Abstract should keep reading, comma-separated", "other_log_groups_csv", "no others")
            if connect.pulls_streamed(KEPT):
                print(f"  {BOLD}The configuration in Abstract that you leave as it is pulls every log group, so streamed logs would arrive twice.{OFF}")
                if yes("Overwrite its settings with your answers after all (no: keep pulling, without a stream)"):
                    v["when_configuration_exists"] = "update"
                else:
                    v["stream_busy_logs"] = False
                    v.pop("other_log_groups_csv")
        if v["stream_busy_logs"]:
            v["stream_filter"] = optional("Condition a record must meet to be sent, for example data.action = 'REJECT'", "stream_filter", "send every record")


def sources_side(v, seen):
    title("3. More sources")
    print(f"  {DIM}Audit and sign-ins are always collected, from every region.{OFF}")
    n = count(seen["found"], {r["compartment-id"] for r in seen["found"] or []})
    if seen["guard_on"]:
        v["cloud_guard"] = ("enable" if WAS.get("cloud_guard") == "enable" else "auto") if yes("Cloud Guard is enabled. Collect it", WAS.get("cloud_guard") != "off") else "off"
    elif seen["cloud_guard"]:
        print("  Cloud Guard is not enabled. Switching it on is a tenancy-wide decision and its reporting region cannot be changed later. Oracle does not offer it in a free tenancy.")
        v["cloud_guard"] = "enable" if yes("Switch Cloud Guard on, with Oracle's detector recipes", WAS.get("cloud_guard") == "enable") else "off"
    else:
        print("  Cloud Guard could not be read, so it is left out. Add it in Abstract later.")
        v["cloud_guard"] = "off"
    v["collect_vulnerability_scanning"] = yes(f"Vulnerability Scanning ({n.get('VssHostScanTarget', 0)} host scan targets in this region)", key="collect_vulnerability_scanning")
    if v["collect_vulnerability_scanning"] and (not n.get("VssHostScanTarget") or WAS.get("scan_hosts")):
        v["scan_hosts"] = yes("Create a daily host scan for one compartment (keep yes if this stack made it)" if WAS.get("scan_hosts") else "Create a daily host scan for one compartment", False, "scan_hosts")
    if not v["collect_vulnerability_scanning"]:
        v["scan_hosts"] = False
    v["data_safe"] = "auto" if yes(f"Data Safe, when it is enabled ({n.get('DataSafeTargetDatabase', 0)} registered databases in this region)", WAS.get("data_safe") != "off") else "off"
    v["collect_bastion"] = yes(f"Bastion sessions ({n.get('Bastion', 0)} bastions in this region)", key="collect_bastion")
    v["backfill_hours"] = int(ask("Hours to read back on the first run, 1 to 48", str(WAS.get("backfill_hours", 24)), lambda x: None if x.isdigit() and 1 <= int(x) <= 48 else "1 to 48."))


def public_key_side(v):
    print(f"""  {DIM}The sheet can hold the key's fingerprint when you make the signing key now. In another terminal:
      openssl genrsa -out abstract-oci-key.pem 2048
      openssl rsa -in abstract-oci-key.pem -pubout -out abstract-oci-public.pem
  Give the PUBLIC file here. The private file goes only into the Abstract form.{OFF}""")

    def check(x):
        if not x:
            return None
        try:
            text = pathlib.Path(x).expanduser().read_text()
        except (OSError, UnicodeDecodeError):
            return "That file cannot be read."
        return "That is a private key. Give the public one." if "PRIVATE" in text else None if "BEGIN PUBLIC KEY" in text else "It does not hold a public key."
    path = ask("Path of the PUBLIC key file (Enter: add a key in the OCI Console later)", "", check)
    if path:
        v["api_public_key_pem"] = pathlib.Path(path).expanduser().read_text().strip() + "\n"


def oci_side(v, tenancy, seen):
    title("4. Access and names in OCI")
    if OURS and WAS.get("compartment_ocid"):
        v["compartment_ocid"] = WAS["compartment_ocid"]
        print("  The log groups stay in the compartment this stack uses.")
    else:
        v["compartment_ocid"] = pick("Compartment for the log groups", paths(tenancy, seen["compartments"]), key="compartment_ocid")
    names = {(r["resource-type"], r["display-name"]) for r in seen["names"] or []} - OURS
    users = {r["display-name"]: r["identifier"] for r in seen["names"] or [] if r["resource-type"] == "User"}
    for k in ("identity", "existing_user_ocid", "identity_domain_name", "create_policies", "create_compartment_policies", "api_public_key_pem"):
        v.pop(k, None)
    connected = v.get("abstract_setup") == "connected"
    made = {k for k, _ in OURS} & {"Group", "User"}
    if made == {"Group", "User"}:
        v.update(identity="create", group_name=WAS["group_name"], user_name=WAS["user_name"], user_email=WAS.get("user_email", ""))
        if WAS.get("api_public_key_pem"):  # whoever does the Abstract side now: Abstract may be using this key
            v["api_public_key_pem"] = WAS["api_public_key_pem"]
        print(f"  This stack made group {v['group_name']} and user {v['user_name']}. It keeps them.")
    else:
        taken = [x for x in (("Group", "AbstractSecurity"), ("User", "abstract-security"), ("Policy", "AbstractSecurityPolicy")) if x in names]
        if taken:
            print("  Already in the tenancy, and not made by this stack: " + ", ".join(f"{k.lower()} {n}" for k, n in taken))
        there = {("Group", "AbstractSecurity"), ("User", "abstract-security")} & names
        if made:
            print(f"  An earlier run stopped after it made the {made.copy().pop().lower()}. This run makes the rest.")
        how = "create" if made else "existing" if connected else pick("The read-only group and user", [
            ("create", "Create new ones" + (", with other names" if there else " (recommended)")),
            ("existing", "Use ones that exist, as they are. The stack does not manage them"),
            *([("adopt", "Take over the ones that exist: this stack manages them from now on, for example when its state was lost")] if there else [])],
            1 if there else 0, "identity")
        free = lambda kind: lambda x: f"{kind} {x} exists already." if (kind, x) in names else None if re.fullmatch(r"[\w.@+-]{1,100}", x) else "Use letters, digits, - _ . only."  # noqa: E731
        mail = lambda x: None if re.fullmatch(r"[^@\s]+@[^@\s]+\.[^@\s]+", x) else "An address no other OCI user has."  # noqa: E731
        if how == "create":
            v["group_name"] = ask("Group name", WAS["group_name"] if "Group" in made else "AbstractSecurity" if ("Group", "AbstractSecurity") not in names else "", free("Group"))
            v["user_name"] = ask("User name", "abstract-security" if ("User", "abstract-security") not in names else "", free("User"))
        if how == "adopt":
            take_over.agreed = True
            v["group_name"], v["user_name"] = ask("Group name", "AbstractSecurity"), ask("User name", "abstract-security")
        if how in ("create", "adopt"):
            v["user_email"] = ask("Shared mailbox for the user", WAS.get("user_email", ""), mail,
                                  "OCI sends key notices here. " + ("Give the address the user has now, or it is changed." if how == "adopt" else "A new OCI user needs an address of its own."))
            if v.get("abstract_setup") == "manual":
                public_key_side(v)
        else:
            v["identity"] = "existing"
            if not connected:
                v["existing_user_ocid"] = ask("The user: its OCID, or its name when it is in the Default domain", WAS.get("existing_user_ocid") or users.get("abstract-security", ""), lambda x: None if re.fullmatch(r"ocid1\.user\.\S+|(?!ocid1\.)[\w.@+/-]{1,100}", x) else "An OCID that starts with ocid1.user., or a user name.")
            v["group_name"] = ask("Name of its group", WAS.get("group_name", "AbstractSecurity"))
            v["identity_domain_name"] = optional("Identity domain of the group", "identity_domain_name", "the Default domain")
            if v.get("stream_busy_logs") or v.get("scan_hosts"):
                here = {r["display-name"] for r in seen["names"] or [] if r["resource-type"] == "Policy" and r["compartment-id"] == v["compartment_ocid"]} - {n for _, n in OURS}
                v["create_compartment_policies"] = yes("Create the policies for streaming and the host scan (no when another region's stack made them in this compartment)",
                                                       not here & {"AbstractSecurityStreaming", "AbstractSecurityScanning"}, "create_compartment_policies")
            v["create_policies"] = yes("Create the read-only policies (no when the group has them already)", not connected, "create_policies")
            if not v["create_policies"]:
                return
    single = ("Policy", "AbstractSecurityPolicy") not in names
    v["policy_layout"] = pick("Policies", [("single", "One: AbstractSecurityPolicy" + ("" if single else "  (exists: you can take it over after the plan)")), ("by_source", "One per source")],
                              0 if single else 1, "policy_layout")


def alarms_side(v):
    title("5. Alarms")
    v["create_alarms"] = yes("Mail someone when collection stops", False, "create_alarms")
    if v["create_alarms"]:
        v["alert_emails_csv"] = ask("Addresses, comma-separated", WAS.get("alert_emails_csv", ""), lambda x: None if "@" in x else "At least one address.")
        v["watch_identity_changes"] = yes("Also mail changes to users, API keys, groups and policies", False, "watch_identity_changes")
        v["watch_network_changes"] = yes("Also mail changes to networks, routes, security lists and gateways (frequent where automation builds networks)", False, "watch_network_changes")
        v["watch_cloud_guard_problems"] = v.get("cloud_guard") in ("auto", "enable") and yes("Also mail Cloud Guard problems", False, "watch_cloud_guard_problems")


def write(v, path):
    lines = ["# Written by setup.py. Holds no key. Run it again to change the answers."]
    for k, x in v.items():
        lines.append(f"{k} = {json.dumps(x).replace('${', '$${').replace('%{', '%%{')}")
    path.write_text("\n".join(lines) + "\n")
    path.chmod(0o600)


ADOPT = "# Written by setup.py: things that existed before and are taken over by this run."
# What can be taken over: type -> (list command, name option, name attribute, OCID in the answer). In OCI's home region: identity.
FIND = {
    "oci_identity_group": (("iam", "group", "list"), "--name", "name", "id"),
    "oci_identity_user": (("iam", "user", "list"), "--name", "name", "id"),
    "oci_identity_policy": (("iam", "policy", "list"), "--name", "name", "id"),
    "oci_logging_log_group": (("logging", "log-group", "list"), "--display-name", "display_name", "id"),
    "oci_ons_notification_topic": (("ons", "topic", "list"), "--name", "name", "topic-id"),
    "oci_monitoring_alarm": (("monitoring", "alarm", "list"), "--display-name", "display_name", "id"),
    "oci_events_rule": (("events", "rule", "list"), "--display-name", "display_name", "id"),
}


def twins(plan, oci, home):
    """What the plan would create although it exists: [(address, import id, words, made by one of these templates)]."""
    todo = [r for r in plan.get("resource_changes", []) if r["change"]["actions"] == ["create"] and not r["change"].get("importing")]
    here = Oci.like(oci, home)

    def one(r):
        want, kind = r["change"].get("after") or {}, r["type"]
        at_home = kind.startswith("oci_identity") or re.search(r"\.(identity|cloud_guard)\w*\[", r["address"])
        cli = here if at_home else oci
        if kind in FIND:
            cmd, option, attribute, ident = FIND[kind]
            for x in quiet(cli, *cmd, "--compartment-id", want["compartment_id"], option, want[attribute]) or []:
                if x.get(attribute.replace("_", "-")) == want[attribute] and (x.get("lifecycle-state") or "").upper() not in GONE:
                    return r["address"], x[ident], f"{kind[4:].replace('_', ' ')} {want[attribute]}", "abstract-security" in (x.get("freeform-tags") or {})
        elif kind == "oci_logging_log" and want.get("log_group_id"):
            for x in quiet(cli, "logging", "log", "list", "--log-group-id", want["log_group_id"], "--display-name", want["display_name"]) or []:
                if x["display-name"] == want["display_name"]:
                    return r["address"], f"logGroupId/{want['log_group_id']}/logId/{x['id']}", f"log {want['display_name']}", "abstract-security" in (x.get("freeform-tags") or {})
        elif kind == "oci_ons_subscription" and want.get("topic_id"):
            for x in quiet(cli, "ons", "subscription", "list", "--compartment-id", want["compartment_id"], "--topic-id", want["topic_id"]) or []:
                if x["endpoint"] == want["endpoint"] and x["lifecycle-state"] != "DELETED":
                    return r["address"], x["id"], "mail subscription", True
        elif kind == "oci_identity_user_group_membership" and want.get("user_id") and want.get("group_id"):
            tenancy = next((x["change"]["after"]["compartment_id"] for x in plan["resource_changes"] if x["type"] == "oci_identity_user"), "")
            uri = f"https://identity.{home}.oraclecloud.com/20160918/userGroupMemberships/?compartmentId={tenancy}&userId={want['user_id']}&groupId={want['group_id']}"
            for x in quiet(cli, "raw-request", "--http-method", "GET", "--target-uri", uri) or []:
                return r["address"], x["id"], "membership of the user in the group", True
        return None
    with ThreadPoolExecutor(6) as pool:
        return [x for x in pool.map(one, todo) if x]


def take_over(plan, oci, home):
    """Write adopt.tf for what exists already. True when the plan has to run again."""
    found = twins(plan, oci, home)
    if not found:
        return False
    first = not (HERE / "adopt.tf").exists()
    if first:
        print(f"\n  {BOLD}Already in OCI, and not in this stack's state:{OFF}")
        for _, _, words, ours in found:
            print(f"    {words}{'' if ours else '   (not made by an Abstract template)'}")
        print("  Taking over means that this stack manages them from now on: it changes them to match the plan, and would delete them if you\n"
              "  destroy the stack. Do not take over what another stack still manages.")
        if not pick("What now", [(True, "Take them over, and show the plan again"), (False, "Stop, and choose other names")], 0 if take_over.agreed and all(x[3] for x in found) else 1):
            raise Stop("Nothing was created. Run setup.py again and answer differently: other group and user names or the existing ones, the other policy layout (policy names are fixed), another compartment for the log group.")
    with open(HERE / "adopt.tf", "a") as f:
        if not f.tell():
            f.write(ADOPT + " Made again by each run, and gone after the apply.\n")
        for address, ident, words, _ in found:
            f.write(f"\n# {words}\nimport {{\n  to = {address}\n  id = {json.dumps(ident)}\n}}\n")
    print("  Written to adopt.tf. Planning again ...")
    return True


take_over.agreed = False  # True once "Take over" was chosen in part 4


def forget_take_over():
    """adopt.tf belongs to one run: an old one would import things that were declined since, or that are switched off now."""
    f = HERE / "adopt.tf"
    if f.exists() and not f.read_text().startswith(ADOPT):
        raise Stop("adopt.tf in this folder was not written by setup.py. Give it another name, then run this again.")
    f.unlink(missing_ok=True)


def losses(plan):
    """What the plan would delete or replace. The script's own run marker is not a thing in OCI."""
    return [(r["address"], "replaced" if "create" in r["change"]["actions"] else "deleted") for r in plan.get("resource_changes", [])
            if "delete" in r["change"]["actions"] and r["type"] != "terraform_data"]


def advice(plan):
    """What the stack covers and recommends, from the plan's own outputs. Nothing has to be applied to read it."""
    outputs = {k: x.get("value") for k, x in ((plan or {}).get("planned_values") or {}).get("outputs", {}).items()}
    if outputs.get("compartments_left_out"):
        print("\n  Compartments left out: " + ", ".join(outputs["compartments_left_out"]))
    if outputs.get("recommendations"):
        print(f"\n  {BOLD}Recommended for this tenancy{OFF}")
        for i, line in enumerate(outputs["recommendations"], 1):
            print(f"    {i}. {line}")


def handover(tf, env=None):
    p = subprocess.run([tf, "output", "-no-color", "-raw", "handover"], cwd=HERE, capture_output=True, text=True, env=env)
    if p.returncode or not p.stdout.strip():
        raise Stop("There is no handover sheet yet: it is written by the first apply. For a Resource Manager stack, open the stack's Application Information tab and press Copy beside Handover sheet.")
    path = HERE / "abstract-handover.txt"
    path.write_text(p.stdout + "\n")
    path.chmod(0o600)
    print(f"\n{p.stdout}\n\n  Saved in {path}")


def wait_for(cmd, **kw):
    """Run Terraform to its end. Ctrl+C reaches it as well: it then stops by itself and saves its state, so it is never killed."""
    p = subprocess.Popen(cmd, cwd=HERE, **kw)
    while True:
        try:
            return p.wait()
        except KeyboardInterrupt:
            print("\n  Stopping. Terraform finishes the step it is in and saves its state ...", flush=True)


def find_terraform():
    tf = shutil.which("terraform") or shutil.which("tofu")
    if not tf:
        raise Stop("Terraform is not installed here. Use OCI Cloud Shell, or run it yourself with the terraform.tfvars just written.")
    return tf


def terraform(key, plan_only, auth, oci, home):
    tf = find_terraform()
    forget_take_over()
    env = {**os.environ, "ABSTRACT_API_KEY": key, "TF_IN_AUTOMATION": "1"}
    if auth == "security_token":
        env["TF_VAR_auth"] = "SecurityToken"  # the OCI provider reads its settings from TF_VAR_<name> too
    title("Plan")
    if subprocess.run([tf, "init", "-input=false", "-no-color"], cwd=HERE, stdout=subprocess.DEVNULL).returncode:
        raise Stop("terraform init failed.")
    plan = HERE / "setup.tfplan"
    try:
        for _ in range(5):  # a log is found only after its log group was taken over, so look again after each plan
            print("  Terraform is reading the tenancy, usually under a minute ...", flush=True)
            if wait_for([tf, "plan", "-input=false", f"-out={plan}"], env=env, stdout=subprocess.DEVNULL):
                raise Stop("The plan failed. Nothing was created.")
            p = subprocess.run([tf, "show", "-json", str(plan)], cwd=HERE, env=env, capture_output=True, text=True)
            if p.returncode:
                raise Stop("The plan could not be read back. Nothing was created.")
            told = json.loads(p.stdout)
            if not take_over(told, oci, home):
                break
        subprocess.run([tf, "show", str(plan)], cwd=HERE, env=env)  # the plan alone, without the hundred lines of reading before it
        advice(told)
        gone = losses(told)
        if not gone and any("delete" in r["change"]["actions"] for r in told.get("resource_changes", [])):
            print("\n  Nothing in OCI is deleted. What the plan counts as destroyed is its own note that the Abstract step ran: that step runs again.")
        if gone:
            print(f"\n  {BOLD}Careful: this plan removes things.{OFF}")
            for address, how in gone:
                print(f"    {how}: {address}")
            print("  A replaced group, user or policy stops collection until the new one works. A deleted log stops being written.")
        if plan_only:
            print("\n  Plan only: nothing was created.")
            return
        if gone and input(f"  Type delete to accept the {len(gone)} removals above, or press Enter to stop: ").strip() != "delete":
            print("  Stopped. Nothing was changed.")
            return
        print(f"\n  {BOLD}Nothing has been created yet.{OFF} Read the plan above." + (" The apply waits up to 15 minutes for OCI to accept the new key." if key else ""))
        if input("  Type yes to do all of it: ").strip() != "yes":
            print("  Stopped. Nothing was created.")
            return
        if wait_for([tf, "apply", "-input=false", str(plan)], env=env):
            raise Stop("The apply stopped. The reason is above. Fix it and run setup.py again: what exists is kept."
                       + (" If you stopped it after 'Public key added to the OCI user' and before 'Created in Abstract' or 'Updated in Abstract', delete that API key from the user in the OCI Console." if key else ""))
        forget_take_over()
        handover(tf, env)
        print(f"  Keep {HERE / 'terraform.tfstate'}: Terraform needs it to change, add to or remove this later.")
    finally:
        plan.unlink(missing_ok=True)


def stack_zip(path):
    """The same zip the Deploy to Oracle Cloud button uses, from the files next to this script."""
    maker = HERE / "make-stack-zip.sh"
    if maker.exists():
        subprocess.run([str(maker), str(path)], check=True, stdout=subprocess.DEVNULL)
        if (HERE / "adopt.tf").exists():
            with zipfile.ZipFile(path, "a") as z:
                z.write(HERE / "adopt.tf", "adopt.tf")
        return
    files = [*HERE.glob("*.tf"), HERE / "schema.yaml"]
    for name in ("tenancy", "connect", "monitoring"):
        files += [*(HERE / "modules" / name).glob("*.tf"), *(HERE / "modules" / name).glob("abstract_connect.py")]
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        for f in sorted(files):
            if not f.name.endswith("override.tf"):
                z.write(f, f.relative_to(HERE))


def resource_manager(oci, v, tenancy, seen, stack):
    """Create the stack, or change the earlier one, and run its plan. Applying is left to a person, in the Console."""
    title("6. Resource Manager")
    where = dict(paths(tenancy, seen["compartments"]))
    send = {k: (x if isinstance(x, str) else json.dumps(x)) for k, x in v.items() if k not in ("config_file_profile", "oci_cli_auth")}
    if v.get("abstract_setup") == "automatic":
        print(f"  {DIM}The stack reads the Abstract API key from OCI Vault, so the key must be a secret there.{OFF}")
        secrets = [r for r in quiet(search, oci, "query VaultSecret resources") or [] if (r.get("lifecycle-state") or "").upper() not in GONE]
        secret = pick("Secret with the Abstract API key", [(r["identifier"], f"{r['display-name']}  {DIM}{where.get(r['compartment-id'], '')}{OFF}") for r in secrets]
                      + [("", "Another one: type its OCID")], key="abstract_api_key_secret_ocid") if secrets else ""
        send["abstract_api_key_source"] = "vault_secret"  # an earlier stack may hold a typed key: this leaves it out
        send["abstract_api_key_secret_ocid"] = secret or ask("OCID of the secret", "", lambda x: None if x.startswith("ocid1.vaultsecret.") else "It starts with ocid1.vaultsecret.")
    inside = "" if stack else pick("Compartment to keep the stack in", list(where.items()))
    if not yes("Change the stack and plan it? What it made is not touched yet" if stack else "Create the stack and plan it? Nothing it describes is created yet"):
        print("  Stopped. " + ("The stack was not changed." if stack else "No stack was created."))
        return
    told = {}
    forget_take_over()
    for _ in range(5):
        with tempfile.TemporaryDirectory() as tmp:
            z, f = pathlib.Path(tmp) / "stack.zip", pathlib.Path(tmp) / "variables.json"
            stack_zip(z)
            f.write_text(json.dumps(send))
            files = ("--config-source", str(z), "--variables", f"file://{f}")
            if stack:
                oci("resource-manager", "stack", "update", "--stack-id", stack, *files, "--force")
            else:
                stack = oci("resource-manager", "stack", "create", "--compartment-id", inside, *files, "--display-name", STACK_NAME, "--terraform-version", "1.5.x")["id"]
                (HERE / STACK_NOTE).write_text(f"{stack} {oci.region}\n")
        job = oci("resource-manager", "job", "create-plan-job", "--stack-id", stack)["id"]
        print("  Planning, usually one to two minutes ...")
        state, end = "ACCEPTED", time.time() + 900
        while state not in ("SUCCEEDED", "FAILED", "CANCELED") and time.time() < end:
            time.sleep(float(os.environ.get("SETUP_POLL_SECONDS", "8")))
            state = oci("resource-manager", "job", "get", "--job-id", job)["lifecycle-state"]
        print(f"  Plan job: {state.lower()}")
        if state != "SUCCEEDED":
            break
        told = quiet(oci.raw, "resource-manager", "job", "get-job-tf-plan", "--job-id", job, "--tf-plan-format", "JSON", "--file", "-")
        if told is None:
            print(f"  {BOLD}The plan could not be read back from here.{OFF} Look in it for anything that is destroyed before you apply.")
            break
        if not take_over(told, oci, seen["home"]):
            break
    print(f"  Open it: https://cloud.oracle.com/resourcemanager/stacks/{stack}?region={oci.region}")
    if state != "SUCCEEDED":
        raise Stop("Read the plan job's log at that address. Nothing was created except the stack.")
    advice(told)
    gone = losses(told or {})
    if gone:
        print(f"\n  {BOLD}Careful: this plan removes things. Do not apply it unless you want that:{OFF}")
        for address, how in gone:
            print(f"    {how}: {address}")
    if (HERE / "adopt.tf").exists():
        print("  After the apply, run setup.py --stack once more before you change this stack in the Console: it takes the import list out again.")
    print("  Read the plan there, then Actions, Apply, and set Apply job plan resolution to that plan. The handover sheet is on the stack's Application Information tab: press Copy beside it.")


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--plan-only", action="store_true")
    p.add_argument("--answers-only", action="store_true")
    p.add_argument("--stack", action="store_true", help="run it in OCI Resource Manager, which keeps the Terraform state")
    p.add_argument("--handover", action="store_true", help="print the handover sheet of the last run in this folder")
    p.add_argument("--profile", default="", help="profile in ~/.oci/config; not needed in Cloud Shell")
    p.add_argument("--auth", default="", help="OCI CLI sign-in method, for example security_token")
    p.add_argument("--region", default="", help="region for the service logs")
    p.add_argument("--api-url", default="https://api.abstractsecurity.app", help="Abstract API address")
    a = p.parse_args()
    print(f"{PINK}{BOLD}Abstract Security: connect Oracle Cloud Infrastructure{OFF}\n  Press Enter to take the answer in brackets. Ctrl+C stops at any time.")
    try:
        if a.handover:
            handover(find_terraform())
            return 0
        if not shutil.which("oci"):
            raise Stop("The OCI CLI is not installed here. Use OCI Cloud Shell.")
        tenancy, region = start(a)
        oci = Oci(a.profile, a.auth, region)
        out = HERE / "terraform.tfvars"
        stack = earlier(oci, out, a.stack)
        if OURS and WAS.get("region"):
            region = oci.region = WAS["region"]  # moving to another region would replace everything
            print(f"  This stack works in {region}. For another region, use a second folder.")
        seen = look(oci, tenancy, region)
        if len(seen["regions"]) > 1 and not a.region and not OURS:
            names = sorted(r["region-name"] for r in seen["regions"])
            chosen = pick("Region for the service logs", [(r, r) for r in names], names.index(region) if region in names else 0, "region")
            if chosen != region:
                region = oci.region = chosen
                seen = look(oci, tenancy, region)
        v = {k: x for k, x in WAS.items() if k not in ("config_file_profile", "oci_cli_auth", *KEY_ANSWERS)}  # also what is never asked
        v.update(tenancy_ocid=tenancy, region=region, integration_id=WAS.get("integration_id", "default.oci_security_logs.0_0_1"))
        if a.profile:
            v["config_file_profile"] = a.profile
        if a.auth:
            v["oci_cli_auth"] = a.auth
        key = abstract_side(a, v, tenancy)
        logs_side(v, tenancy, seen)
        sources_side(v, seen)
        oci_side(v, tenancy, seen)
        alarms_side(v)
        if out.exists():
            shutil.copy2(out, out.with_name(out.name + ".before"))
        write(v, out)
        print(f"\n  Answers saved in {out}")
        others = [r["region-name"] for r in seen["regions"] if r["region-name"] != region]
        if others and v["log_coverage"] != "none":
            print(f"  Audit from {', '.join(others)} is collected too. Their service logs need one more run each: choose that the tenancy is in Abstract already.")
        if a.answers_only:
            return 0
        if stack or a.stack or (not a.plan_only and not (HERE / "terraform.tfstate").exists() and pick("Where should Terraform run", [
                (False, "Here, now. You keep the state file"), (True, "In OCI Resource Manager. Oracle keeps the state; the API key must be in OCI Vault")])):
            resource_manager(oci, v, tenancy, seen, stack)
        else:
            terraform(key, a.plan_only, a.auth, oci, seen["home"])
    except Stop as e:
        connect.say(f"\n  Stopped. {e}")
        return 1
    except (KeyboardInterrupt, EOFError):
        print("\n  Stopped.")
        return 130
    except subprocess.TimeoutExpired as e:
        connect.say(f"\n  Stopped. OCI gave no answer within {e.timeout:.0f} seconds to: {' '.join(map(str, e.cmd[:5]))} ... Run setup.py again.")
        return 1
    except OSError as e:
        connect.say(f"\n  Stopped. {getattr(e, 'reason', e)}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
