#!/usr/bin/env python3
"""Create the Abstract Security configuration for an OCI tenancy, with a new API signing key.

The signing key is made in memory. Its public half goes to the OCI user, its private half only to Abstract, over HTTPS,
while Abstract validates and saves the configuration. The private key is never written to a file, printed or logged.

Runs in OCI Cloud Shell, in OCI Resource Manager and on a workstation. Needs python3, openssl and the OCI CLI.
The Abstract API key is read from ABSTRACT_API_KEY, or from an OCI Vault secret (ABSTRACT_API_KEY_SECRET_OCID).

Running it again is safe. A configuration with the same name is left alone, and what differs is printed. With
--when-exists update its settings are overwritten instead, with a new signing key: Abstract never gives a stored key back.
It stops when that configuration would miss something given here: a stream, a log group, or a user that still exists.
"""
import argparse
import base64
import hashlib
import http.client
import json
import os
import pathlib
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

SOURCES = ("audit", "cloud_guard", "service_logs", "vss", "data_safe", "bastion")
DEFAULT_SOURCES = "audit,cloud_guard,service_logs"  # what the Abstract form ticks for you
LABELS = {"audit": "Audit", "cloud_guard": "Cloud Guard", "service_logs": "Service logs", "vss": "Vulnerability Scanning",
          "data_safe": "Data Safe", "bastion": "Bastion"}
FIELDS = {"streams": "Sources", "service_log_groups": "Service log groups", "stream_ocids": "Stream OCIDs", "user_ocid": "User OCID",
          "home_region": "Home region"}  # what an update may change, by form label
LAYOUTS = ("single", "service_logs_apart", "by_source")
STREAM_LOG_GROUP = "abstract-security-stream"
SHARED_LOG_GROUP = "abstract-security-shared-stream"  # made by the shared-stream spoke: its logs go to the hub's stream
UPDATE = "choose update for a configuration that exists (when_configuration_exists = update)"
SECRETS = []  # values that must never reach the output


class Stop(Exception):
    """A problem the person running this can act on."""


def clean(text):
    for s in SECRETS:
        if s:
            text = text.replace(s, "[hidden]")
    return re.sub(r"-----BEGIN [A-Z ]*PRIVATE KEY-----.*?(-----END [A-Z ]*PRIVATE KEY-----|$)", "[hidden]", text, flags=re.S)


def say(text):
    print(clean(text), flush=True)


def run(cmd, what, stdin=None):
    try:
        p = subprocess.run(cmd, input=stdin, capture_output=True, text=True, timeout=120)
    except FileNotFoundError:
        raise Stop(f"{what}: '{cmd[0]}' is not installed here. Run this in OCI Cloud Shell instead.") from None
    except subprocess.TimeoutExpired:
        raise Stop(f"{what}: no answer after two minutes.") from None
    if p.returncode:
        raise Stop(f"{what}: {clean(p.stderr.strip())[-600:]}")
    return p.stdout


class NoRedirect(urllib.request.HTTPRedirectHandler):
    """A redirect would send the API key and the signing key to another host."""

    def redirect_request(self, *_):
        return None


class Abstract:
    def __init__(self, url, account, key):
        u = urllib.parse.urlsplit(url)
        local = u.hostname in ("127.0.0.1", "localhost")
        if u.scheme != "https" and not local:
            raise Stop("The Abstract API URL must start with https://")
        self.url, self.account, self.key = url.rstrip("/"), account, key
        self.open = urllib.request.build_opener(NoRedirect).open

    def call(self, method, path, form=None, timeout=300):
        head = {"Authorization": f"Bearer {self.key}", "X-AS-Vendor-Account-ID": self.account,
                "Accept": "application/json", "User-Agent": "abstract-oci-connect"}
        body = None
        if form is not None:
            mark = uuid.uuid4().hex
            body = "".join(f'--{mark}\r\nContent-Disposition: form-data; name="{k}"\r\n\r\n{v}\r\n' for k, v in form.items())
            body = (body + f"--{mark}--\r\n").encode()
            head["Content-Type"] = f"multipart/form-data; boundary={mark}"
        req = urllib.request.Request(self.url + path, data=body, headers=head, method=method)
        try:
            with self.open(req, timeout=timeout) as r:
                status, raw = r.status, r.read()
        except urllib.error.HTTPError as e:
            status, raw = e.code, e.read()
        try:
            return status, json.loads(raw or b"{}")
        except ValueError:
            return status, {"detail": clean(raw.decode(errors="replace"))[:300]}

    def read(self, nanoid):
        status, body = self.call("GET", f"/v2/configurations/{nanoid}", timeout=60)
        if status != 200:
            raise Stop(f"Abstract refused to show the configuration {nanoid} ({status}): {reason(body)}")
        return body

    def every(self, **only):
        """Every configuration of the account, page by page."""
        page = 1
        while True:
            q = urllib.parse.urlencode({**only, "page_number": page, "page_size": 100})
            status, body = self.call("GET", f"/v2/configurations/?{q}", timeout=60)
            if status != 200:
                raise Stop(f"Abstract refused the list of configurations ({status}): {reason(body)}")
            items = body.get("items", [])
            yield from items
            if page * 100 >= int(body.get("total_count") or 0) or not items:
                return
            page += 1

    def find(self, name):
        """The configuration with exactly this name, or None."""
        return next((c for c in self.every(name=name) if c.get("name") == name), None)


def split(text):
    return {x.strip().lower() for x in (text or "").split(",") if x.strip()}


def shown(field, value):
    if field == "streams":
        return ", ".join(LABELS.get(s, s) for s in SOURCES if s in (value or [])) or "none"
    return value or "(empty)"


def differences(now, want):
    """[(form label, value in Abstract, value wanted)]. Order and spacing of a list do not count."""
    out = []
    for f, label in FIELDS.items():
        a, b = now.get(f), want.get(f)
        same = set(a or []) == set(b or []) if f == "streams" else split(a) == split(b)
        if not same:
            out.append((label, shown(f, a), shown(f, b)))
    return out


def pulls_streamed(now):
    """True when a configuration with these settings also pulls the log group whose logs go through the stream."""
    groups = split(now.get("service_log_groups"))
    return "service_logs" in (now.get("streams") or []) and (not groups or STREAM_LOG_GROUP in groups)


def twice(kept, todo, shared=False):
    """[(kept name, what it would collect a second time)] once the configurations in todo exist. With shared, the streams
    carry logs of other tenancies, so pulling this tenancy's log groups beside them is no double."""
    out = []
    for name, now in kept:
        for _, new, _ in todo:
            both = [LABELS[s] for s in SOURCES if s in (now.get("streams") or []) and s in new["streams"]]
            if new["stream_ocids"] and (pulls_streamed(now) and not shared or split(now.get("stream_ocids")) & split(new["stream_ocids"])):
                both.append("the streamed logs")
            elif split(now.get("stream_ocids")) and pulls_streamed(new) and not shared:  # the other way round: a new pull beside a stream
                both.append("the streamed logs (leave the log group abstract-security-stream out of the service log groups, or set "
                            "stream_is_shared = true when that stream carries only the logs of other tenancies)")
            out += [(name, x) for x in both]
    return out


def missed(now, want):
    """What is asked for here and a configuration that is left alone does not read. More than asked for is fine: streams
    and log groups of other regions are added by hand."""
    out = []
    streams = split(want.get("stream_ocids")) - split(now.get("stream_ocids"))
    if streams:
        out.append(f"does not read the stream {', '.join(sorted(streams))}")
    if "service_logs" in (now.get("streams") or []) and "service_logs" in want["streams"]:
        has, asked = split(now.get("service_log_groups")), split(want.get("service_log_groups"))
        if has and not asked:
            out.append(f"reads only the log groups {', '.join(sorted(has))}, and here it is every log group")
        elif has and asked - has:
            out.append(f"does not read the log groups {', '.join(sorted(asked - has))}")
    return out


def user_gone(a, user):
    """True when OCI says the user does not exist. An unclear answer is not a yes."""
    try:
        state = (oci(["iam", "user", "get", "--user-id", user], a, "Looking up the user").get("data") or {}).get("lifecycle-state", "")
    except Stop as e:
        return "NotAuthorizedOrNotFound" in str(e)
    return state in ("DELETED", "DELETING")


def fingerprint_of(public_pem):
    """The name OCI gives a key: the MD5 of its public half. Known before the upload, so a key can always be named."""
    der = base64.b64decode("".join(x for x in public_pem.splitlines() if not x.startswith("-----")))
    try:
        digest = hashlib.md5(der, usedforsecurity=False)
    except TypeError:  # Python before 3.9
        digest = hashlib.md5(der)
    h = digest.hexdigest()
    return ":".join(h[i:i + 2] for i in range(0, len(h), 2))


def interrupted(*_):
    for s in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(s, signal.SIG_IGN)  # the clean-up is not interrupted a second time
    raise Stop("It was interrupted.")


def reason(body):
    if not isinstance(body, dict):
        return clean(str(body))[:300]
    d = body.get("message") or body.get("detail") or body
    if body.get("missing_permissions"):
        d = f"{d}; missing permissions: {body['missing_permissions']}"
    if isinstance(d, list):  # a 422 echoes the form, key included: keep only the field and the message
        d = "; ".join(f"{'.'.join(str(x) for x in i.get('loc', []))}: {i.get('msg')}" for i in d if isinstance(i, dict))
    return clean(str(d))[:400]  # hidden first: a cut through a key would leave half of it readable


def oci(args, a, what, region=None):
    cmd = ["oci", *args, "--region", region or a.home_region]
    if a.oci_profile:
        cmd += ["--profile", a.oci_profile]
    if a.oci_auth:
        cmd += ["--auth", a.oci_auth]
    out = run(cmd, what)
    return json.loads(out) if out.strip() else {}


def api_key(a):
    key = os.environ.get("ABSTRACT_API_KEY", "").strip()
    secret = os.environ.get("ABSTRACT_API_KEY_SECRET_OCID", "").strip()
    if not key and secret:
        region = secret.split(".")[3] if secret.count(".") >= 4 else ""  # ocid1.vaultsecret.oc1.<region>.<id>
        b = oci(["secrets", "secret-bundle", "get", "--secret-id", secret], a, "Reading the Vault secret", region)
        key = base64.b64decode(b["data"]["secret-bundle-content"]["content"]).decode().strip()
    if not key:
        raise Stop("No Abstract API key. In the form, choose typed_here or vault_secret in step 1 and give the key. On the command line, set ABSTRACT_API_KEY or ABSTRACT_API_KEY_SECRET_OCID."
                   + (f" Is this tenancy in Abstract already, and did you change its user, log groups or a stream here? Then also {UPDATE}: keep "
                      "leaves the configuration with its old values." if a.when_exists == "keep" else ""))
    if not re.fullmatch(r"[\x21-\x7e]+", key):
        raise Stop("The Abstract API key holds a space or a line break. Copy it again.")
    SECRETS.append(key)
    return key


def wanted(a):
    base = {"tenancy_ocid": a.tenancy_ocid, "user_ocid": a.user_ocid, "home_region": a.home_region,
            "backfill_hours": a.backfill_hours}
    groups = split(a.service_log_groups)
    if "service_logs" in a.sources and SHARED_LOG_GROUP in groups:
        raise Stop(f"Leave {SHARED_LOG_GROUP} out of --service-log-groups: its logs go to the stream in the hub tenancy, so every event would arrive twice.")
    if a.stream_ocids and not a.stream_is_shared and "service_logs" in a.sources and (not groups or STREAM_LOG_GROUP in groups):
        raise Stop("Every streamed event would arrive twice. List the log groups to pull in --service-log-groups (for "
                   f"example abstract-security) and leave out the ones that go through the stream ({STREAM_LOG_GROUP}).")
    out = []
    if a.layout == "by_source" and len(a.sources) > 1:
        parts = [(f"{a.name} - {LABELS[s]}", [s]) for s in a.sources]
    elif a.layout == "service_logs_apart" and "service_logs" in a.sources and len(a.sources) > 1:
        parts = [(a.name, [s for s in a.sources if s != "service_logs"]), (f"{a.name} - {LABELS['service_logs']}", ["service_logs"])]
    else:
        parts = [(a.name, a.sources)] if a.sources else []
    for name, sources in parts:
        out.append((name, {**base, "streams": sources, "stream_ocids": "",
                           "service_log_groups": a.service_log_groups if "service_logs" in sources else ""}))
    if a.stream_ocids:
        out.append((f"{a.name} - streams", {**base, "streams": [], "service_log_groups": "", "stream_ocids": a.stream_ocids}))
    if not out:
        raise Stop("Nothing to collect: give at least one source or stream OCID.")
    return out


def connect(a):
    plan = wanted(a)
    api = Abstract(a.api_url, a.vendor_account_id, api_key(a))
    status, who = api.call("GET", "/v2/auth/", timeout=60)
    if status != 200:
        todo = ("Check that it was copied whole, has not expired and belongs to this account ID, or make a new one. In the form: Edit the stack, "
                "give the key in step 1, and apply again.") if status in (401, 403) else "Try again later."
        raise Stop(f"Abstract did not accept the API key ({status}): {reason(who)}. Nothing was changed in Abstract and no signing key was made. {todo}")
    todo, kept, paused, replaced, short = [], [], [], set(), []
    for name, params in plan:
        have = api.find(name)
        if not have:
            todo.append((name, params, None))
            continue
        have = api.read(have["nanoid"])
        now = have.get("parameters") or {}
        if ".oci_security_logs." not in f".{have.get('integration_id')}.":
            raise Stop(f"The name {name} is used by a configuration of another integration ({have.get('integration_id')}). Choose another name.")
        if now.get("tenancy_ocid") != params["tenancy_ocid"]:
            raise Stop(f"The configuration {name} reads another tenancy. It was not touched. Choose another name for this one.")
        changes = differences(now, params)
        off = have.get("active") is False
        if not changes:
            say(f"Already there with these settings, but switched off in Abstract, so nothing is collected: {name} ({have['nanoid']}). Switch it on there." if off else
                f"Already there and up to date: {name} ({have['nanoid']})")
            (paused if off else kept).append((name, now))
            continue
        say(f"Already there: {name} ({have['nanoid']}). What differs:")
        for label, old, new in changes:
            say(f"    {label}: in Abstract {old}; here {new}")
        if a.when_exists == "update":
            todo.append((name, params, have))
            replaced.add(now.get("fingerprint"))
        else:
            (paused if off else kept).append((name, now))
            say("    Left as it is. To overwrite it with the values here, choose update for a configuration that exists.")
            short += [f"{name} {x}" for x in missed(now, params)]
            if split(now.get("user_ocid")) != split(a.user_ocid) and now.get("user_ocid") and user_gone(a, now["user_ocid"]):
                short.append(f"{name} signs in as a user that no longer exists in OCI, so it collects nothing")
        if off:
            say(f"    {name} is switched off in Abstract, so nothing is collected until you switch it on there.")
    if short:
        raise Stop(f"Nothing was changed in Abstract, and logs would be missed: {'; '.join(short)}. Give an Abstract API key, {UPDATE}, and run this "
                   "again. Or make the change in Abstract by hand, and then run this again.")
    if not todo:
        return
    for name, what in twice(paused, todo, a.stream_is_shared):
        say(f"Before you switch {name} on in Abstract: it would collect {what} a second time.")
    double = twice(kept, todo, a.stream_is_shared)
    if double:
        raise Stop("Nothing was changed in Abstract, because these would arrive twice: " + "; ".join(f"{what}, which {name} collects already" for name, what in double)
                   + f". {UPDATE[0].upper() + UPDATE[1:]}, and run this again.")
    # Any other name that collects this tenancy: made with another layout, another template, by hand, or renamed since.
    old = []
    for c in api.every():
        if c["name"] in [n for n, _ in plan] or c.get("active") is False or ".oci_security_logs." not in f".{c.get('integration_id', 'oci_security_logs')}.":
            continue
        have = api.read(c["nanoid"])
        now = have.get("parameters") or {}
        if have.get("active") and now.get("tenancy_ocid") == a.tenancy_ocid and ".oci_security_logs." in f".{have.get('integration_id')}.":
            old.append((c["name"], now))
    double = twice(old, todo, a.stream_is_shared)
    if double:
        raise Stop("Nothing was changed in Abstract, because these would arrive twice: " + "; ".join(f"{what}, which {name} collects already" for name, what in double)
                   + ". It reads the same tenancy under another name. Use that name and layout here (configuration_name, configuration_layout), or switch it off in Abstract, and run this again.")
    keys = oci(["iam", "user", "api-key", "list", "--user-id", a.user_ocid], a, "Listing the user's API keys").get("data", [])
    if len(keys) >= 3:
        raise Stop("The OCI user already has three API keys, the most OCI allows. Delete an unused one first.")

    work = pathlib.Path(tempfile.mkdtemp(prefix="abstract-"))  # mode 0700
    fingerprint, created = None, []
    maybe_created, uploaded = False, False
    try:
        pem = run(["openssl", "genrsa", "2048"], "Making the signing key")  # in memory: only the public half becomes a file
        SECRETS.extend([pem, pem.strip(), json.dumps(pem)[1:-1]])
        public = run(["openssl", "rsa", "-pubout"], "Reading the public key", pem)
        (work / "public.pem").write_text(public)
        fingerprint = fingerprint_of(public)
        say(f"Adding the public key {fingerprint} to the OCI user")
        fingerprint = oci(["iam", "user", "api-key", "upload", "--user-id", a.user_ocid, "--key-file",
                           str(work / "public.pem")], a, "Adding the public key to the OCI user")["data"]["fingerprint"]
        uploaded = True
        say(f"Public key added to the OCI user: {fingerprint}")
        for name, params, have in todo:
            params = {**params, "fingerprint": fingerprint, "private_key_file": {"content": pem, "name": "oci-api-key.pem"}}
            # An update keeps the version the configuration runs: upgrading is a separate decision, made in Abstract.
            form = {"name": name, "integration_id": have["integration_id"] if have else a.integration_id, "parameters": json.dumps(params)}
            # A new key, user or policy takes a few minutes to reach every OCI server. Create runs the same check as
            # validate and can meet a server that does not know the key yet, so its 400 is tried again too.
            end, noted = time.monotonic() + a.wait_seconds, set()
            while True:
                try:
                    status, body = api.call("POST", "/v2/configurations/validate", form)
                except (OSError, http.client.HTTPException) as e:  # nothing was made yet, so asking again is safe
                    status, body = 0, {"detail": f"no answer from Abstract: {getattr(e, 'reason', e)}"}
                problem, final = f"Validation of {name} failed", status in (401, 403, 404, 422)
                if status == 200 and body.get("success"):
                    for w in body.get("warnings") or []:
                        if w not in noted:
                            noted.add(w)
                            say(f"Note from validation: {w}")
                    maybe_created = True
                    if have:  # only the settings; "active" is required, so the current state is sent back
                        status, body = api.call("PATCH", f"/v2/configurations/{have['nanoid']}",
                                                {"parameters": form["parameters"], "active": "true" if have.get("active") else "false"})
                    else:
                        status, body = api.call("POST", "/v2/configurations/", {**form, "active": "true", "store_raw_event": "true"})
                    if status in (200, 201):
                        break
                    maybe_created = not 400 <= status < 500
                    problem, final = f"Abstract did not {'update' if have else 'create'} {name}", status != 400
                if status not in (200, 201) and "reached limit" in reason(body).lower():  # waiting cannot help
                    one = "" if created or a.layout == "single" else ", or collect every source with one configuration (configuration_layout = single)"
                    raise Stop(f"Abstract did not {'update' if have else 'create'} {name}, because the Abstract account is full: {reason(body)}. "
                               f"In Abstract, switch off a source that is no longer needed{one}. Then run this again.")
                if final or time.monotonic() + a.retry_seconds > end:
                    raise Stop(f"{problem} ({status}): {reason(body)}")
                say(f"Not ready yet, trying again. A new key takes a few minutes to work everywhere. Reason: {reason(body)}")
                time.sleep(a.retry_seconds)
            nanoid = have["nanoid"] if have else body.get("nanoid")
            created.append(nanoid)
            maybe_created = False
            if have:
                saved = (api.read(nanoid).get("parameters")) or {}
                left = differences(saved, params)
                if saved.get("fingerprint") != fingerprint or left:
                    raise Stop(f"Abstract answered yes, but {name} does not hold the new values: {', '.join(x[0] for x in left) or 'Key fingerprint'}. "
                               "Open it in Abstract before you run this again.")
            say(f"{'Updated' if have else 'Created'} in Abstract: {name} ({nanoid})")
        for old in sorted(x for x in replaced if x and x != fingerprint):
            say(f"The key {old} was replaced in the configurations above and is still on the OCI user. Delete it there once events "
                "arrive and nothing else uses it: OCI allows three keys.")
    except BaseException as why:
        if fingerprint and not uploaded and re.search(r'"status": 4\d\d', str(why)):
            pass  # OCI refused the key, so there is none to remove
        elif fingerprint and not created and not maybe_created:
            try:
                oci(["iam", "user", "api-key", "delete", "--user-id", a.user_ocid, "--fingerprint", fingerprint, "--force"],
                    a, "Removing the unused public key")
                say("The unused public key was removed from the OCI user.")
            except Stop as e:
                say(f"Delete the unused API key {fingerprint} by hand{'' if uploaded else ', if the OCI user shows it'}. {e}")
        elif maybe_created:
            say(f"Abstract may have created or updated the configuration before it stopped answering, so API key {fingerprint} was "
                "kept. Look in Abstract before you run this again.")
        elif created:
            say(f"Done before it stopped: {', '.join(created)}. They use API key {fingerprint}, so it was kept. Run this again for the rest.")
        raise
    finally:
        shutil.rmtree(work, ignore_errors=True)


def main():
    env = os.environ.get
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--api-url", default=env("ABSTRACT_API_URL", "https://api.abstractsecurity.app"))
    p.add_argument("--vendor-account-id", default=env("ABSTRACT_ACCOUNT_ID", ""), help="Abstract account ID")
    p.add_argument("--integration-id", default=env("ABSTRACT_INTEGRATION_ID", "default.oci_security_logs.0_0_1"))
    p.add_argument("--name", default=env("CONFIGURATION_NAME", "Oracle Cloud Infrastructure"))
    p.add_argument("--tenancy-ocid", default=env("TENANCY_OCID", ""))
    p.add_argument("--user-ocid", default=env("USER_OCID", ""), help="the read-only OCI user abstract-security")
    p.add_argument("--home-region", default=env("HOME_REGION", ""))
    p.add_argument("--sources", default=env("SOURCES", DEFAULT_SOURCES), help="comma-separated: " + ", ".join(SOURCES))
    p.add_argument("--layout", default=env("CONFIGURATION_LAYOUT") or "single", choices=LAYOUTS,
                   help="one configuration, service logs in their own, or one per source; all share one signing key")
    p.add_argument("--when-exists", default=env("WHEN_EXISTS") or "keep", choices=("keep", "update"),
                   help="a configuration that already has the name: leave it, or overwrite its settings with a new signing key")
    p.add_argument("--service-log-groups", default=env("SERVICE_LOG_GROUPS", ""))
    p.add_argument("--stream-ocids", default=env("STREAM_OCIDS", ""), help="creates a second configuration for the streams")
    p.add_argument("--stream-is-shared", action="store_true", default=env("STREAM_IS_SHARED", "") == "true",
                   help="the streams carry only the logs of other tenancies (the shared-stream hub), so this tenancy's log groups may be pulled beside them")
    p.add_argument("--backfill-hours", type=int, default=int(env("BACKFILL_HOURS", "24")), choices=range(1, 49), metavar="1-48")
    p.add_argument("--oci-profile", default=env("OCI_PROFILE_NAME", ""))
    p.add_argument("--oci-auth", default=env("OCI_AUTH_TYPE", ""))
    p.add_argument("--wait-seconds", type=int, default=900, help="how long to wait for OCI to accept the new key")
    p.add_argument("--retry-seconds", type=float, default=20)
    a = p.parse_args()
    for s in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
        signal.signal(s, interrupted)  # so that a key nobody uses is taken off the user again
    a.vendor_account_id = a.vendor_account_id.strip()
    a.sources = [s.strip() for s in a.sources.split(",") if s.strip()]
    try:
        for k in ("vendor_account_id", "tenancy_ocid", "user_ocid", "home_region"):
            if not getattr(a, k):
                raise Stop(f"Missing --{k.replace('_', '-')}")
        if not re.fullmatch(r"[\x21-\x7e]+", a.vendor_account_id):
            raise Stop("The Abstract account ID holds a space or an invisible character. Copy it again.")
        bad = set(a.sources) - set(SOURCES)
        if bad:
            raise Stop(f"Unknown source: {', '.join(sorted(bad))}")
        connect(a)
    except Stop as e:
        say(f"Stopped. {e}")
        return 1
    except (OSError, http.client.HTTPException) as e:
        say(f"Stopped. No answer from Abstract: {getattr(e, 'reason', e)}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
