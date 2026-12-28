#!/usr/bin/env python3
"""Guided setup: looks at the tenancy, asks what to connect, and runs the quick start.

    python3 setup.py                     look, ask, plan, and apply after you say yes
    python3 setup.py --plan-only         stop after the plan
    python3 setup.py --answers-only      write terraform.tfvars and stop
    python3 setup.py --stack             make an OCI Resource Manager stack from the answers and plan it there

Made for OCI Cloud Shell, where you are signed in and nothing needs installing. Elsewhere it needs python3, openssl,
Terraform and the OCI CLI, with --profile (and --auth security_token for a browser sign-in).

Looking is read-only. Every question has a suggested answer: press Enter to take it. Nothing is created before you have
seen the plan and typed yes. The Abstract API key is typed without being shown, is never written to a file, and goes only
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


def yes(question, default=True):
    got = ask(f"{question} (y/n)", "y" if default else "n", lambda v: None if v.lower() in ("y", "n", "yes", "no") else "Type y or n.")
    return got.lower().startswith("y")


def pick(question, options, default=0):
    """options: list of (value, label). Returns the value."""
    for i, (_, label) in enumerate(options, 1):
        print(f"   {i:>3}  {label}")
    n = ask(question, str(default + 1), lambda v: None if v.isdigit() and 1 <= int(v) <= len(options) else f"Type a number from 1 to {len(options)}.")
    return options[int(n) - 1][0]


class Oci:
    def __init__(self, profile, auth, region):
        self.tail = (["--profile", profile] if profile else []) + (["--auth", auth] if auth else [])
        self.region = region

    def __call__(self, *args):
        cmd = ["oci", *args, "--region", self.region, *self.tail]
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=180, env={**os.environ, "SUPPRESS_LABEL_WARNING": "True"})
        if p.returncode:
            m = re.search(r'"message": "([^"]*)"', p.stderr)
            raise Stop(m[1] if m else p.stderr.strip()[-300:] or "the OCI CLI failed")
        return json.loads(p.stdout or "{}").get("data", [])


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


def abstract_side(a, v):
    title("1. Abstract")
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
    v["abstract_account_id"] = ask("Abstract account ID", org.get("current_vendor_account_id") or "", lambda x: None if x else "It is needed.")
    api = connect.Abstract(a.api_url, v["abstract_account_id"], key)
    status, body = api.call("GET", f"/v1/integrations/{v['integration_id']}", timeout=60)
    if status == 404:
        raise Stop("The integration Oracle Cloud Infrastructure Security Logs is not available in this account. Ask Abstract to add it.")
    if status != 200:
        raise Stop(f"Abstract refused the account ({status}): {connect.reason(body)}")
    print(f"  Integration ready: {body.get('name')} {body.get('version')}")

    v["configuration_name"] = ask("Name for the configuration in Abstract", "OCI - Pull")
    if api.find(v["configuration_name"]):
        print(f"  {BOLD}That name exists already and will be left as it is.{OFF} Choose another name to create a new one.")
        v["configuration_name"] = ask("Name", v["configuration_name"])
    v["configuration_layout"] = pick("Configurations to create", [
        ("single", "One for every source (recommended)"),
        ("service_logs_apart", "Service logs in their own, so they can be routed or paused alone"),
        ("by_source", "One per source")])
    return key


def logs_side(v, tenancy, seen):
    title("2. Service logs")
    print(f"  {DIM}OCI writes none of these until they are enabled. The stack enables them for what it finds.{OFF}")
    places = paths(tenancy, seen["compartments"])
    n = count(seen["found"], {p for p, _ in places})
    for t, (label, _) in KINDS.items():
        if n.get(t):
            print(f"    {n[t]:>4}  {label}")
    if seen["found"] is not None and not any(n.get(t) for t in KINDS):
        print("    Nothing to log was found in this region.")
    v["log_coverage"] = pick("Where should logs be switched on", [
        ("tenancy", "Everywhere: every compartment"),
        ("compartment_tree", "One compartment and everything below it"),
        ("compartment", "One compartment only"),
        ("none", "Nowhere for now: Audit and the other sources only")])
    if v["log_coverage"] == "none":
        return
    top = tenancy
    if v["log_coverage"] != "tenancy":
        top = v["log_compartment_ocid"] = pick("Which compartment", [
            (p, f"{name}  {DIM}{sum(count(seen['found'], {p}).get(t, 0) for t in KINDS)} loggable{OFF}") for p, name in places])
    inside = {top} if v["log_coverage"] == "compartment" else below(top, tenancy, seen["compartments"])
    n = count(seen["found"], inside)
    v["log_types"] = pick("Which kinds of log", [
        ("recommended", "Recommended: network flows, bucket writes, Vault, WAF, firewall, load balancers, API Gateway, Kubernetes, VPN"),
        ("everything", "Everything: adds bucket reads, Functions and DNS queries, which can be large"),
        ("choose", "Let me choose")])
    kinds = {k for _, ks in KINDS.values() for k in ks if v["log_types"] == "everything" or k not in LARGE}
    if v["log_types"] == "choose":
        for t, (label, ks) in KINDS.items():
            for k in ks if n.get(t) or seen["found"] is None else []:
                on = v[f"log_{k}"] = yes(f"{NAMES.get(k, k.replace('_', ' ').capitalize())}: {n.get(t, 0)} {label}{', ' + LARGE[k] if k in LARGE else ''}", k not in LARGE)
                (kinds.add if on else kinds.discard)(k)
    total = sum(n.get(t, 0) * LOGS_EACH.get(k, 1) for t, (_, ks) in KINDS.items() for k in ks if k in kinds)
    print(f"  Up to {total} logs. A resource that already has its log keeps it: the plan lists those as skipped." + (f" {BOLD}OCI allows 500 per region by default: ask Oracle for more first, or cover less.{OFF}" if total > 500 else ""))
    v["log_group_layout"] = pick("Log groups", [("single", "One: abstract-security (recommended)"), ("by_service", "One per kind of log, to grant access separately")])
    if (n.get("Vcn") and "network_flows" in kinds) or (n.get("NetworkFirewall") and "network_firewall" in kinds):
        print(f"  {DIM}Flow logs are pulled by default. A stream suits busy networks; OCI bills for it. You can add it later.{OFF}")
        v["stream_busy_logs"] = yes("Send flow logs and firewall traffic through a stream", False)
        if v["stream_busy_logs"]:
            v["other_log_groups_csv"] = ask("Names of your other log groups Abstract should keep reading, comma-separated (Enter for none)")


def sources_side(v, seen):
    title("3. More sources")
    print(f"  {DIM}Audit and sign-ins are always collected, from every region.{OFF}")
    n = count(seen["found"], {r["compartment-id"] for r in seen["found"] or []})
    if seen["guard_on"]:
        v["cloud_guard"] = "auto" if yes("Cloud Guard is enabled. Collect it") else "off"
    elif seen["cloud_guard"]:
        print("  Cloud Guard is not enabled. Switching it on is a tenancy-wide decision and its reporting region cannot be changed later.")
        v["cloud_guard"] = "enable" if yes("Switch Cloud Guard on, with Oracle's detector recipes", False) else "off"
    else:
        print("  Cloud Guard could not be read, so it is left out. Add it in Abstract later.")
        v["cloud_guard"] = "off"
    v["collect_vulnerability_scanning"] = yes(f"Vulnerability Scanning ({n.get('VssHostScanTarget', 0)} host scan targets in this region)")
    if v["collect_vulnerability_scanning"] and not n.get("VssHostScanTarget"):
        v["scan_hosts"] = yes("Create a daily host scan for one compartment", False)
    v["data_safe"] = "auto" if yes(f"Data Safe, when it is enabled ({n.get('DataSafeTargetDatabase', 0)} registered databases in this region)") else "off"
    v["collect_bastion"] = yes(f"Bastion sessions ({n.get('Bastion', 0)} bastions in this region)")
    v["backfill_hours"] = int(ask("Hours to read back on the first run, 1 to 48", "24", lambda x: None if x.isdigit() and 1 <= int(x) <= 48 else "1 to 48."))


def oci_side(v, tenancy, seen):
    title("4. Access and names in OCI")
    v["compartment_ocid"] = pick("Compartment for the log groups", paths(tenancy, seen["compartments"]))
    names = {(r["resource-type"], r["display-name"]) for r in seen["names"] or []}
    users = {r["display-name"]: r["identifier"] for r in seen["names"] or [] if r["resource-type"] == "User"}
    taken = [x for x in (("Group", "AbstractSecurity"), ("User", "abstract-security"), ("Policy", "AbstractSecurityPolicy")) if x in names]
    if taken:
        print("  Already in the tenancy: " + ", ".join(f"{k.lower()} {n}" for k, n in taken))
    mine = yes("Create a new read-only group and user", not {("Group", "AbstractSecurity"), ("User", "abstract-security")} & names)
    free = lambda kind: lambda x: f"{kind} {x} exists already." if (kind, x) in names else None if re.fullmatch(r"[\w.@+-]{1,100}", x) else "Use letters, digits, - _ . only."  # noqa: E731
    if mine:
        v["group_name"] = ask("Group name", "AbstractSecurity" if ("Group", "AbstractSecurity") not in names else "", free("Group"))
        v["user_name"] = ask("User name", "abstract-security" if ("User", "abstract-security") not in names else "", free("User"))
        v["user_email"] = ask("Shared mailbox for the user", "", lambda x: None if re.fullmatch(r"[^@\s]+@[^@\s]+\.[^@\s]+", x) else "An address no other OCI user has.",
                              "OCI sends key notices here. A new OCI user needs an address of its own.")
    else:
        v["identity"] = "existing"
        v["existing_user_ocid"] = ask("OCID of the user", users.get("abstract-security", ""), lambda x: None if x.startswith("ocid1.user.") else "It starts with ocid1.user.")
        v["group_name"] = ask("Name of its group", "AbstractSecurity")
        v["identity_domain_name"] = ask("Identity domain of the group (Enter for Default)")
    single = ("Policy", "AbstractSecurityPolicy") not in names
    v["policy_layout"] = pick("Policies", [("single", "One: AbstractSecurityPolicy" + ("" if single else "  (the name is taken)")), ("by_source", "One per source")], 0 if single else 1)


def alarms_side(v):
    title("5. Alarms")
    v["create_alarms"] = yes("Mail someone when collection stops", False)
    if v["create_alarms"]:
        v["alert_emails_csv"] = ask("Addresses, comma-separated", "", lambda x: None if "@" in x else "At least one address.")
        v["watch_identity_changes"] = yes("Also mail changes to users, API keys, groups and policies", False)


def write(v, path):
    lines = ["# Written by setup.py. Holds no key. Run it again to change the answers."]
    for k, x in v.items():
        lines.append(f"{k} = {json.dumps(x).replace('${', '$${').replace('%{', '%%{')}")
    path.write_text("\n".join(lines) + "\n")
    path.chmod(0o600)


def terraform(key, plan_only, auth):
    tf = shutil.which("terraform") or shutil.which("tofu")
    if not tf:
        raise Stop("Terraform is not installed here. Use OCI Cloud Shell, or run it yourself with the terraform.tfvars just written.")
    env = {**os.environ, "ABSTRACT_API_KEY": key, "TF_IN_AUTOMATION": "1"}
    if auth == "security_token":
        env["TF_VAR_auth"] = "SecurityToken"  # the OCI provider reads its settings from TF_VAR_<name> too
    title("Plan")
    if subprocess.run([tf, "init", "-input=false", "-no-color"], cwd=HERE, stdout=subprocess.DEVNULL).returncode:
        raise Stop("terraform init failed.")
    plan = HERE / "setup.tfplan"
    try:
        if subprocess.run([tf, "plan", "-input=false", f"-out={plan}"], cwd=HERE, env=env).returncode:
            raise Stop("The plan failed. Nothing was created.")
        if plan_only:
            print("\n  Plan only: nothing was created.")
            return
        print(f"\n  {BOLD}Nothing has been created yet.{OFF} Read the plan above. The apply waits up to 15 minutes for OCI to accept the new key.")
        if input("  Type yes to create all of it: ").strip() != "yes":
            print("  Stopped. Nothing was created.")
            return
        if subprocess.run([tf, "apply", "-input=false", str(plan)], cwd=HERE, env=env).returncode:
            raise Stop("The apply stopped. The reason is above. Fix it and run setup.py again: what exists is kept.")
        print(f"\n  Keep {HERE / 'terraform.tfstate'}: Terraform needs it to change or remove this later.")
    finally:
        plan.unlink(missing_ok=True)


def stack_zip(path):
    """The same zip the Deploy to Oracle Cloud button uses, from the files next to this script."""
    maker = HERE / "make-stack-zip.sh"
    if maker.exists():
        subprocess.run([str(maker), str(path)], check=True, stdout=subprocess.DEVNULL)
        return
    files = [*HERE.glob("*.tf"), HERE / "schema.yaml"]
    for name in ("tenancy", "connect", "monitoring"):
        files += [*(HERE / "modules" / name).glob("*.tf"), *(HERE / "modules" / name).glob("abstract_connect.py")]
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        for f in sorted(files):
            if not f.name.endswith("override.tf"):
                z.write(f, f.relative_to(HERE))


def resource_manager(oci, v, tenancy, seen):
    """Create the stack and run its plan. Applying is left to a person, in the Console."""
    title("6. Resource Manager")
    print(f"  {DIM}The stack reads the Abstract API key from OCI Vault, so the key must be a secret there.{OFF}")
    where = dict(paths(tenancy, seen["compartments"]))
    secrets = [r for r in quiet(search, oci, "query VaultSecret resources") or [] if (r.get("lifecycle-state") or "").upper() not in GONE]
    secret = pick("Secret with the Abstract API key", [(r["identifier"], f"{r['display-name']}  {DIM}{where.get(r['compartment-id'], '')}{OFF}") for r in secrets]
                  + [("", "Another one: type its OCID")]) if secrets else ""
    secret = secret or ask("OCID of the secret", "", lambda x: None if x.startswith("ocid1.vaultsecret.") else "It starts with ocid1.vaultsecret.")
    inside = pick("Compartment to keep the stack in", list(where.items()))
    send = {k: (x if isinstance(x, str) else json.dumps(x)) for k, x in v.items() if k not in ("config_file_profile", "oci_cli_auth")}
    send["abstract_api_key_secret_ocid"] = secret
    if not yes("Create the stack and plan it? Nothing it describes is created yet"):
        print("  Stopped. No stack was created.")
        return
    with tempfile.TemporaryDirectory() as tmp:
        z, f = pathlib.Path(tmp) / "stack.zip", pathlib.Path(tmp) / "variables.json"
        stack_zip(z)
        f.write_text(json.dumps(send))
        stack = oci("resource-manager", "stack", "create", "--compartment-id", inside, "--config-source", str(z), "--variables", f"file://{f}",
                    "--display-name", "Abstract Security quick start", "--terraform-version", "1.5.x")["id"]
    job = oci("resource-manager", "job", "create-plan-job", "--stack-id", stack)["id"]
    print("  Planning, usually one to two minutes ...")
    state, end = "ACCEPTED", time.time() + 900
    while state not in ("SUCCEEDED", "FAILED", "CANCELED") and time.time() < end:
        time.sleep(float(os.environ.get("SETUP_POLL_SECONDS", "8")))
        state = oci("resource-manager", "job", "get", "--job-id", job)["lifecycle-state"]
    print(f"  Plan job: {state.lower()}")
    print(f"  Open it: https://cloud.oracle.com/resourcemanager/stacks/{stack}?region={oci.region}")
    if state != "SUCCEEDED":
        raise Stop("Read the plan job's log at that address. Nothing was created except the stack.")
    print("  Read the plan there, then choose Apply and that plan.")


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--plan-only", action="store_true")
    p.add_argument("--answers-only", action="store_true")
    p.add_argument("--stack", action="store_true", help="run it in OCI Resource Manager, which keeps the Terraform state")
    p.add_argument("--profile", default="", help="profile in ~/.oci/config; not needed in Cloud Shell")
    p.add_argument("--auth", default="", help="OCI CLI sign-in method, for example security_token")
    p.add_argument("--region", default="", help="region for the service logs")
    p.add_argument("--api-url", default="https://api.abstractsecurity.app", help="Abstract API address")
    a = p.parse_args()
    print(f"{PINK}{BOLD}Abstract Security: connect Oracle Cloud Infrastructure{OFF}\n  Press Enter to take the answer in brackets. Ctrl+C stops at any time.")
    try:
        if not shutil.which("oci"):
            raise Stop("The OCI CLI is not installed here. Use OCI Cloud Shell.")
        tenancy, region = start(a)
        oci = Oci(a.profile, a.auth, region)
        out = HERE / "terraform.tfvars"
        if out.exists() and not yes(f"{out.name} exists from an earlier run. Replace it", False):
            raise Stop("Kept it. Run terraform plan yourself, or move the file away.")
        seen = look(oci, tenancy, region)
        if len(seen["regions"]) > 1 and not a.region:
            names = sorted(r["region-name"] for r in seen["regions"])
            chosen = pick("Region for the service logs", [(r, r) for r in names], names.index(region) if region in names else 0)
            if chosen != region:
                region = oci.region = chosen
                seen = look(oci, tenancy, region)
        v = {"tenancy_ocid": tenancy, "region": region, "integration_id": "default.oci_security_logs.0_0_1"}
        if a.profile:
            v["config_file_profile"] = a.profile
        if a.auth:
            v["oci_cli_auth"] = a.auth
        key = abstract_side(a, v)
        logs_side(v, tenancy, seen)
        sources_side(v, seen)
        oci_side(v, tenancy, seen)
        alarms_side(v)
        write(v, out)
        print(f"\n  Answers saved in {out}")
        others = [r["region-name"] for r in seen["regions"] if r["region-name"] != region]
        if others and v["log_coverage"] != "none":
            print(f"  Audit from {', '.join(others)} is collected too. Their service logs need the tenancy stack once per region.")
        if a.answers_only:
            return 0
        if a.stack or (not a.plan_only and pick("Where should Terraform run", [
                (False, "Here, now. You keep the state file"), (True, "In OCI Resource Manager. Oracle keeps the state; the API key must be in OCI Vault")])):
            resource_manager(oci, v, tenancy, seen)
        else:
            terraform(key, a.plan_only, a.auth)
    except Stop as e:
        connect.say(f"\n  Stopped. {e}")
        return 1
    except (KeyboardInterrupt, EOFError):
        print("\n  Stopped.")
        return 130
    except OSError as e:
        connect.say(f"\n  Stopped. {getattr(e, 'reason', e)}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
