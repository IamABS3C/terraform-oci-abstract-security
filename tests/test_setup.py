"""setup.py against a pretend tenancy: a fake oci command, a fake Abstract and scripted answers. No network, no Terraform."""
import json
import os
import pathlib
import shutil
import stat
import subprocess
import sys
import tempfile
import threading
import unittest
import zipfile
from http.server import BaseHTTPRequestHandler, HTTPServer

HERE = pathlib.Path(__file__).resolve().parents[1]
CLIENT = next(p for p in (HERE / "modules/connect/abstract_connect.py", HERE.parent / "oci-connect-abstract-tenancy/abstract_connect.py") if p.exists())
KEY = "test-key-never-printed"
FAKE = r'''#!/usr/bin/env python3
import json, os, sys
a = " ".join(sys.argv[1:])
open(os.environ["CALLS"], "a").write(a + "\n")
T = "ocid1.tenancy.oc1..t"
def out(d, **k): print(json.dumps({"data": d, **k})); sys.exit(0)
def res(t, c, n="x", i="ocid1.x"): return {"resource-type": t, "compartment-id": c, "display-name": n, "identifier": i, "lifecycle-state": "AVAILABLE"}
if a.startswith("iam region-subscription"):
    out([{"region-name": "us-ashburn-1", "is-home-region": True}])
if a.startswith("iam compartment"):
    out([{"id": "c1", "name": "Prod ${x}", "compartment-id": T, "lifecycle-state": "ACTIVE"},
         {"id": "c2", "name": "Net", "compartment-id": "c1", "lifecycle-state": "ACTIVE"},
         {"id": "c3", "name": "Old", "compartment-id": T, "lifecycle-state": "DELETED"}])
if a.startswith("cloud-guard"):
    if os.environ.get("GUARD") == "refused":
        sys.stderr.write('ServiceError: {"message": "Not authorized"}'); sys.exit(1)
    out({"status": os.environ.get("GUARD", "ENABLED")})
if "Group, User, Policy" in a:
    out({"items": [res("Group", T, "AbstractSecurity"), res("User", T, "abstract-security", "ocid1.user.oc1..u")] if os.environ.get("TAKEN") else []})
if "VaultSecret" in a: out({"items": [res("VaultSecret", "c1", "abstract-key", "ocid1.vaultsecret.oc1..k")]})
if "structured-search" in a:
    if os.environ.get("NOSEARCH"): sys.exit(1)
    if "--page" in a: out({"items": [res("Bucket", "c2")]})
    out({"items": [res("Vcn", "c2"), res("Bucket", T), {**res("Bucket", "c1"), "lifecycle-state": "DELETED"}]}, **{"opc-next-page": "p2"})
if a.startswith("resource-manager stack create"):
    import shutil
    shutil.copy(sys.argv[sys.argv.index("--config-source") + 1], os.environ["CALLS"] + ".zip")
    shutil.copy(sys.argv[sys.argv.index("--variables") + 1][7:], os.environ["CALLS"] + ".json")
    out({"id": "ocid1.ormstack.oc1..s"})
if a.startswith("resource-manager job create-plan-job"): out({"id": "job1"})
if a.startswith("resource-manager job get "): out({"lifecycle-state": os.environ.get("JOB", "SUCCEEDED")})
sys.exit("unexpected: " + a)
'''


class Api(BaseHTTPRequestHandler):
    def do_GET(self):
        ok = self.headers.get("Authorization") == f"Bearer {KEY}"
        if not ok:
            code, body = 401, {"detail": "no"}
        elif self.path.startswith("/v2/auth"):
            code, body = 200, {"current_organization": {"name": "Test", "current_vendor_account_id": "acct1"}}
        elif self.path.startswith("/v1/integrations/"):
            code, body = (200, {"name": "OCI", "version": "0.0.1"}) if self.server.has else (404, {"detail": "Integration not found"})
        else:
            code, body = 200, {"configurations": [], "items": [], "total_count": 0}
        raw = json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def log_message(self, *_):
        pass


class Setup(unittest.TestCase):
    def setUp(self):
        self.dir = pathlib.Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.dir)
        for name in (HERE.name, "oci-connect-abstract-tenancy"):
            (self.dir / name).mkdir()
        shutil.copy(HERE / "setup.py", self.dir / HERE.name)
        shutil.copy(CLIENT, self.dir / "oci-connect-abstract-tenancy")
        (self.dir / "bin").mkdir()
        fake = self.dir / "bin" / "oci"
        fake.write_text(FAKE)
        fake.chmod(fake.stat().st_mode | stat.S_IXUSR)
        self.api = HTTPServer(("127.0.0.1", 0), Api)
        self.api.has = True
        threading.Thread(target=self.api.serve_forever, daemon=True).start()
        self.addCleanup(self.api.server_close)
        self.addCleanup(self.api.shutdown)
        self.vars = self.dir / HERE.name / "terraform.tfvars"

    def run_it(self, answers, key=KEY, args=("--answers-only",), **env):
        env = {**os.environ, "PATH": f"{self.dir / 'bin'}:{os.environ['PATH']}", "CALLS": str(self.dir / "calls"), "NO_COLOR": "1",
               "OCI_TENANCY": "ocid1.tenancy.oc1..t", "OCI_REGION": "us-ashburn-1", "ABSTRACT_API_KEY": key, **env}
        p = subprocess.run([sys.executable, "setup.py", "--api-url", f"http://127.0.0.1:{self.api.server_port}", *args], cwd=self.vars.parent,
                           input="\n".join(answers) + "\n", capture_output=True, text=True, env=env, timeout=60)
        self.assertNotIn(KEY, p.stdout + p.stderr)
        if self.vars.exists():
            self.assertNotIn(KEY, self.vars.read_text())
        return p

    def read(self):
        return dict(line.split(" = ", 1) for line in self.vars.read_text().splitlines() if " = " in line)

    # account, name, layout | coverage, kinds, group layout, stream | guard, scan, new scan, safe, bastion, hours | compartment, new user, group, user, mail, policies | alarms
    DEFAULTS = ["", "", "", "", "", "", "", "", "", "", "", "", "", "", "", "", "", "sec@example.com", "", ""]

    def test_enter_all_the_way(self):
        p = self.run_it(self.DEFAULTS)
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        v = self.read()
        self.assertEqual((v["log_coverage"], v["log_types"], v["cloud_guard"], v["policy_layout"]), ('"tenancy"', '"recommended"', '"auto"', '"single"'))
        self.assertEqual(v["abstract_account_id"], '"acct1"')
        self.assertEqual(oct(self.vars.stat().st_mode & 0o777), "0o600")
        self.assertIn("2  buckets", p.stdout)  # both pages, and not the deleted one
        self.assertNotIn("Old", p.stdout)

    def test_only_reads(self):
        self.run_it(self.DEFAULTS)
        for call in (self.dir / "calls").read_text().splitlines():
            self.assertRegex(call, r"^(iam (region-subscription|compartment) list|cloud-guard configuration get|search resource structured-search) ")

    def test_answers_match_the_variables(self):
        self.run_it(self.DEFAULTS)
        known = (HERE / "variables.tf").read_text()
        for name in self.read():
            self.assertIn(f'variable "{name}"', known)

    def test_a_dollar_sign_is_not_read_as_terraform(self):
        a = list(self.DEFAULTS)
        a[1] = "OCI ${x}"
        self.run_it(a)
        self.assertEqual(self.read()["configuration_name"], '"OCI $${x}"')

    def test_choose_asks_only_what_exists(self):
        a = ["", "", "", "2", "2", "3", "n", "y", "y", "", "", "", "", "", "", "", "", "", "", "", "", "sec@example.com", "", ""]
        p = self.run_it(a)
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        v = self.read()
        self.assertEqual((v["log_compartment_ocid"], v["log_network_flows"], v["log_bucket_reads"]), ('"c1"', "false", "true"))
        self.assertNotIn("log_waf", v)

    def test_cloud_guard_off_is_not_enabled_by_default(self):
        p = self.run_it(self.DEFAULTS, GUARD="DISABLED")
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        self.assertEqual(self.read()["cloud_guard"], '"off"')

    def test_existing_user_is_offered(self):
        a = self.DEFAULTS[:15] + ["", "", "", "", ""]
        p = self.run_it(a, TAKEN="1")
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        self.assertEqual((self.read()["identity"], self.read()["existing_user_ocid"]), ('"existing"', '"ocid1.user.oc1..u"'))

    def test_search_refused_still_works(self):
        p = self.run_it(self.DEFAULTS, NOSEARCH="1")
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        self.assertIn("Resource Search was refused", p.stdout)

    def test_wrong_key_and_missing_integration_stop(self):
        p = self.run_it(self.DEFAULTS, key="wrong")
        self.assertEqual(p.returncode, 1)
        self.assertIn("did not accept the key", p.stdout)
        self.api.has = False
        p = self.run_it(self.DEFAULTS)
        self.assertIn("Ask Abstract to add it", p.stdout)
        self.assertFalse(self.vars.exists())

    def test_nothing_is_applied_without_yes(self):
        tf = self.dir / "bin" / "terraform"
        tf.write_text('#!/bin/sh\necho "$1" >> "$CALLS.tf"\nfor a in "$@"; do case $a in -out=*) : > "${a#-out=}";; esac; done\n')
        tf.chmod(0o755)
        p = self.run_it([*self.DEFAULTS, "1", "y"], args=())  # y is not yes
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        self.assertEqual((self.dir / "calls.tf").read_text().split(), ["init", "plan"])
        self.assertFalse((self.vars.parent / "setup.tfplan").exists())
        self.vars.unlink()
        p = self.run_it([*self.DEFAULTS, "1", "yes"], args=())
        self.assertEqual((self.dir / "calls.tf").read_text().split()[2:], ["init", "plan", "apply"])

    def test_resource_manager_plans_and_never_applies(self):
        for name in ("tenancy", "connect", "monitoring"):
            (self.vars.parent / "modules" / name).mkdir(parents=True)
            (self.vars.parent / "modules" / name / "main.tf").write_text("")
        (self.vars.parent / "schema.yaml").write_text("")
        (self.vars.parent / "local_override.tf").write_text("")
        p = self.run_it([*self.DEFAULTS, "", "", ""], args=("--stack",), SETUP_POLL_SECONDS="0")
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        with zipfile.ZipFile(self.dir / "calls.zip") as z:
            self.assertEqual(sorted(z.namelist()), ["modules/connect/main.tf", "modules/monitoring/main.tf", "modules/tenancy/main.tf", "schema.yaml"])
        sent = json.loads((self.dir / "calls.json").read_text())
        self.assertEqual(sent["abstract_api_key_secret_ocid"], "ocid1.vaultsecret.oc1..k")
        self.assertTrue(all(isinstance(x, str) for x in sent.values()))
        calls = (self.dir / "calls").read_text()
        self.assertIn("create-plan-job", calls)
        self.assertNotIn("apply", calls)
        self.assertNotIn(KEY, calls + json.dumps(sent))

    def test_an_earlier_answer_file_is_kept(self):
        self.vars.write_text("mine = 1\n")
        p = self.run_it([""])
        self.assertEqual((p.returncode, self.vars.read_text()), (1, "mine = 1\n"))


if __name__ == "__main__":
    unittest.main()
