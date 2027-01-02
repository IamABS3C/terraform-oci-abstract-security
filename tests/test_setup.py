"""setup.py against a pretend tenancy: a fake oci command, a fake Abstract and scripted answers. No network, no Terraform."""
import json
import os
import pathlib
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import threading
import time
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
    out({"items": [res("Group", T, "AbstractSecurity"), res("User", T, "abstract-security", "ocid1.user.oc1..u"), res("Policy", T, "AbstractSecurityStreaming")] if os.environ.get("TAKEN") else []})
if "OrmStack" in a:
    out({"items": [{**res("OrmStack", "c1", "Abstract Security quick start", "ocid1.ormstack.oc1..old"), "lifecycle-state": "ACTIVE"}] if os.environ.get("OLDSTACK") else []})
if a.startswith("resource-manager job list"): out([{"operation": "APPLY", "lifecycle-state": "SUCCEEDED"}] if os.environ.get("STATE") else [])
if a.startswith("resource-manager stack get-stack-tf-state"):
    if os.environ["STATE"] == "refused": sys.exit(1)
    print(os.environ["STATE"]); sys.exit(0)
if a.startswith("resource-manager stack get "):
    if os.environ.get("NOSTACK"): sys.exit(1)
    out({"variables": {"log_coverage": "tenancy", "group_name": "AbstractSecurity", "create_alarms": "true", "alert_emails_csv": "soc@example.com", "backfill_hours": "12", "region": "us-ashburn-1", "compartment_ocid": "c2",
         **({"freeform_tags": os.environ["TAGS"], "defined_tags_text": "Finance.CostCenter=42"} if os.environ.get("TAGS") else {}),
         **({"abstract_api_key_source": "typed_here", "abstract_api_key": os.environ["TYPED"]} if os.environ.get("TYPED") else {})}})
if a.startswith("resource-manager job get-job-tf-plan"): print(os.environ.get("PLAN", "{}")); sys.exit(0)
if a.startswith("iam group list"): out([{"id": "ocid1.group.oc1..g", "name": "AbstractSecurity", "lifecycle-state": "ACTIVE", "freeform-tags": {}}])
if "VaultSecret" in a: out({"items": [res("VaultSecret", "c1", "abstract-key", "ocid1.vaultsecret.oc1..k")]})
if "structured-search" in a:
    if os.environ.get("NOSEARCH"): sys.exit(1)
    if os.environ.get("ONLYVCN"): out({"items": [res("Vcn", "c2")]})
    if "--page" in a: out({"items": [res("Bucket", "c2")]})
    out({"items": [res("Vcn", "c2"), res("Bucket", T), {**res("Bucket", "c1"), "lifecycle-state": "DELETED"}]}, **{"opc-next-page": "p2"})
if a.startswith("resource-manager stack create") or a.startswith("resource-manager stack update"):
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
            code, body = self.server.other(self.path)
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
        self.api.other = lambda path: (200, {"configurations": [], "items": [], "total_count": 0})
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

    # who does Abstract, account, name, layout | coverage, kinds, group layout, stream | guard, scan, new scan, safe, bastion, hours | compartment, new user, group, user, mail, policies | alarms
    DEFAULTS = ["", "", "", "", "", "", "", "", "", "", "", "", "", "", "", "", "", "", "sec@example.com", "", ""]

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
        a[2] = "OCI ${x}"
        self.run_it(a)
        self.assertEqual(self.read()["configuration_name"], '"OCI $${x}"')

    def test_choose_asks_only_what_exists(self):
        a = ["", "", "", "", "2", "2", "", "3", "n", "y", "y", "", "", "", "", "", "", "", "", "", "", "", "", "sec@example.com", "", ""]
        p = self.run_it(a)
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        v = self.read()
        self.assertEqual((v["log_compartment_ocid"], v["log_network_flows"], v["log_bucket_reads"]), ('"c1"', "false", "true"))
        self.assertNotIn("log_waf", v)

    def test_compartments_can_be_left_out(self):
        a = ["", "", "", "", "5", "", "9", "2", *self.DEFAULTS[5:]]  # Enter, then a number that does not exist, then a real one
        p = self.run_it(a)
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        self.assertIn("Type at least one number.", p.stdout)
        self.assertIn("Type numbers from 1 to 2", p.stdout)
        v = self.read()
        self.assertEqual((v["log_coverage"], v["skip_compartments_csv"]), ('"tenancy"', '"c2"'))
        self.assertIn("Up to 1 logs", p.stdout)  # the network and the bucket in Net are not counted
        p = self.run_it([""] * 40)  # a second run keeps it
        self.assertEqual((p.returncode, self.read()["skip_compartments_csv"], self.read()["log_coverage"]), (0, '"c2"', '"tenancy"'), p.stdout + p.stderr)
        p = self.run_it(["", "", "", "", "", "1", *[""] * 40])
        self.assertNotIn("skip_compartments_csv", self.read())

    def test_a_tree_can_leave_one_out_and_take_it_back(self):
        a = ["", "", "", "", "2", "2", "1", *[""] * 13, "sec@example.com", "", ""]
        p = self.run_it(a)
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        self.assertEqual((self.read()["log_compartment_ocid"], self.read()["skip_compartments_csv"]), ('"c1"', '"c2"'))

    def test_a_stream_can_carry_a_filter(self):
        p = self.run_it(["3", "", "", "", "y", "", "data.action = 'REJECT'", *[""] * 30], key="", TAKEN="1")
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        self.assertEqual(self.read()["stream_filter"], '"data.action = \'REJECT\'"')
        p = self.run_it([""] * 40, key="", TAKEN="1")  # Enter keeps it, and the question says so
        self.assertIn("Enter keeps it; none: send every record", p.stdout)
        self.assertEqual(self.read()["stream_filter"], '"data.action = \'REJECT\'"', p.stdout + p.stderr)
        p = self.run_it([*[""] * 7, "none", *[""] * 40], key="", TAKEN="1")  # one question more: keep the earlier answers
        self.assertIn(self.read().get("stream_filter", '""'), ('""',), p.stdout + p.stderr)

    def test_a_compartment_left_out_by_hand_survives_a_second_run(self):
        self.run_it(["", "", "", "", "3", "2", *[""] * 13, "sec@example.com", "", ""])
        self.assertEqual((self.read()["log_coverage"], self.read()["log_compartment_ocid"]), ('"compartment"', '"c1"'))
        with open(self.vars, "a") as f:
            f.write('more_log_compartments_csv = "c2"\nskip_compartments_csv = "c2, c9"\n')
        p = self.run_it([""] * 40)
        self.assertEqual(self.read()["skip_compartments_csv"], '"c2"', p.stdout + p.stderr)
        self.assertIn("Still left out, from your answer file: Prod ${x} / Net", p.stdout)

    def test_an_existing_user_can_be_given_by_name(self):
        a = [*self.DEFAULTS[:15], "2", "ocid1.group.oc1..g", "svc-abstract", *[""] * 8]
        p = self.run_it(a)
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        self.assertIn("An OCID that starts with ocid1.user.", p.stdout)
        self.assertEqual(self.read()["existing_user_ocid"], '"svc-abstract"')

    def test_the_plans_advice_is_shown(self):
        for name in ("tenancy", "connect", "monitoring"):
            (self.vars.parent / "modules" / name).mkdir(parents=True)
        (self.vars.parent / "schema.yaml").write_text("")
        plan = {"planned_values": {"outputs": {"recommendations": {"value": ["Turn on the alarms."]}, "compartments_left_out": {"value": ["Prod / Net"]}}}}
        p = self.run_it([*self.DEFAULTS, "", "", ""], args=("--stack",), SETUP_POLL_SECONDS="0", PLAN=json.dumps(plan))
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        self.assertIn("1. Turn on the alarms.", p.stdout)
        self.assertIn("Compartments left out: Prod / Net", p.stdout)

    def test_cloud_guard_off_is_not_enabled_by_default(self):
        p = self.run_it(self.DEFAULTS, GUARD="DISABLED")
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        self.assertEqual(self.read()["cloud_guard"], '"off"')

    def test_existing_user_is_offered(self):
        a = self.DEFAULTS[:16] + [""] * 6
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

    def terraform(self, plan="{}", again=None):
        """A pretend Terraform: notes its commands, and shows `plan`, or `again` from the second time on."""
        (self.dir / "plan1").write_text(plan)
        (self.dir / "plan2").write_text(again or plan)
        tf = self.dir / "bin" / "terraform"
        tf.write_text(f'''#!/bin/sh
echo "$1" >> "$CALLS.tf"
for a in "$@"; do case $a in -out=*) : > "${{a#-out=}}";; esac; done
case $1 in
  show) if [ -f "$CALLS.shown" ]; then cat "{self.dir}/plan2"; else : > "$CALLS.shown"; cat "{self.dir}/plan1"; fi;;
  output) echo "THE SHEET";;
esac
''')
        tf.chmod(0o755)
        return lambda: (self.dir / "calls.tf").read_text().split()

    def test_nothing_is_applied_without_yes(self):
        ran = self.terraform()
        p = self.run_it([*self.DEFAULTS, "1", "y"], args=())  # y is not yes
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        self.assertEqual(ran(), ["init", "plan", "show", "show"])
        self.assertFalse((self.vars.parent / "setup.tfplan").exists())
        self.vars.unlink()
        p = self.run_it([*self.DEFAULTS, "1", "yes"], args=())
        self.assertEqual(ran()[4:], ["init", "plan", "show", "show", "apply", "output"])
        sheet = self.vars.parent / "abstract-handover.txt"
        self.assertEqual((sheet.read_text().strip(), oct(sheet.stat().st_mode & 0o777)), ("THE SHEET", "0o600"))

    @staticmethod
    def change(kind, address, actions, after=None):
        return {"type": kind, "address": address, "change": {"actions": actions, "after": after or {}}}

    def test_a_plan_that_deletes_needs_its_own_word(self):
        plan = json.dumps({"resource_changes": [self.change("oci_identity_user", "user.this", ["delete", "create"]),
                                                self.change("terraform_data", "connect", ["delete", "create"])]})
        ran = self.terraform(plan)
        p = self.run_it([*self.DEFAULTS, "1", "yes", "yes"], args=())
        self.assertIn("replaced: user.this", p.stdout)
        self.assertNotIn("replaced: connect", p.stdout)
        self.assertNotIn("apply", ran())
        self.vars.unlink()
        self.run_it([*self.DEFAULTS, "1", "delete", "yes"], args=())
        self.assertIn("apply", ran())

    def test_take_over_writes_import_blocks(self):
        make = json.dumps({"resource_changes": [self.change("oci_identity_group", "module.tenancy.oci_identity_group.this[0]", ["create"],
                                                           {"compartment_id": "ocid1.tenancy.oc1..t", "name": "AbstractSecurity"})]})
        ran = self.terraform(make, "{}")
        p = self.run_it([*self.DEFAULTS, "1", "1", "no"], args=())
        self.assertIn("not made by an Abstract template", p.stdout)
        text = (self.vars.parent / "adopt.tf").read_text()
        self.assertIn('to = module.tenancy.oci_identity_group.this[0]\n  id = "ocid1.group.oc1..g"', text)
        self.assertEqual(ran(), ["init", "plan", "show", "plan", "show", "show"])

    def test_take_over_is_not_the_default_for_things_of_others(self):
        make = json.dumps({"resource_changes": [self.change("oci_identity_group", "g", ["create"], {"compartment_id": "t", "name": "AbstractSecurity"})]})
        ran = self.terraform(make)
        p = self.run_it([*self.DEFAULTS, "1", ""], args=())
        self.assertEqual(p.returncode, 1)
        self.assertFalse((self.vars.parent / "adopt.tf").exists())
        self.assertNotIn("apply", ran())

    STATE = json.dumps({"resources": [
        {"mode": "managed", "type": "oci_identity_group", "instances": [{"attributes": {"name": "AbstractSecurity"}}]},
        {"mode": "managed", "type": "oci_identity_user", "instances": [{"attributes": {"name": "abstract-security", "email": "sec@example.com"}}]}]})

    def test_a_second_run_keeps_the_group_and_user_it_made(self):
        self.run_it(self.DEFAULTS)
        first = self.read()
        (self.vars.parent / "terraform.tfstate").write_text(self.STATE)
        p = self.run_it([""] * 30, TAKEN="1")
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        self.assertIn("It keeps them", p.stdout)
        self.assertEqual({k: x for k, x in self.read().items() if first.get(k) != x}, {"identity": '"create"'})
        self.assertEqual(set(first) - set(self.read()), set())
        self.assertTrue((self.vars.parent / "terraform.tfvars.before").exists())

    def test_a_public_key_that_is_in_use_stays_when_the_abstract_side_changes(self):
        self.run_it(self.DEFAULTS)
        with open(self.vars, "a") as f:
            f.write('api_public_key_pem = "-----BEGIN PUBLIC KEY-----"\n')
        (self.vars.parent / "terraform.tfstate").write_text(self.STATE)
        for who in ("1", "2", "3"):
            p = self.run_it(["", who, *[""] * 30], TAKEN="1")
            self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
            self.assertIn("BEGIN PUBLIC KEY", self.read().get("api_public_key_pem", "gone"))

    def test_a_run_that_stopped_after_the_group_asks_for_the_user_again(self):
        self.run_it(self.DEFAULTS)
        self.vars.write_text("".join(x for x in self.vars.read_text().splitlines(True) if not x.startswith(("user_name", "user_email"))))
        state = json.loads(self.STATE)
        state["resources"].pop()
        (self.vars.parent / "terraform.tfstate").write_text(json.dumps(state))
        p = self.run_it(["", *[""] * 16, "", "", "new@example.com", "", ""])
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        self.assertEqual((self.read().get("identity", '"create"'), self.read()["user_name"], self.read()["user_email"]), ('"create"', '"abstract-security"', '"new@example.com"'))

    def test_no_to_scanning_takes_the_host_scan_out(self):
        self.run_it(self.DEFAULTS)
        with open(self.vars, "a") as f:
            f.write("scan_hosts = true\n")
        p = self.run_it(["", *[""] * 9, "n", *[""] * 20])
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        self.assertEqual((self.read()["collect_vulnerability_scanning"], self.read()["scan_hosts"]), ("false", "false"))

    def test_a_stack_in_another_region_is_not_doubled(self):
        note = self.vars.parent / ".abstract-stack"
        for text, env, words in (("ocid1.ormstack.oc1..old us-phoenix-1\n", {}, "--region us-phoenix-1"), ("ocid1.ormstack.oc1..old\n", {"NOSTACK": "1"}, "cannot be read in us-ashburn-1")):
            with self.subTest(text=text):
                note.write_text(text)
                p = self.run_it([""] * 40, args=("--stack",), **env)
                self.assertEqual(p.returncode, 1)
                self.assertIn(words, p.stdout)
                self.assertNotIn("stack create", (self.dir / "calls").read_text() if (self.dir / "calls").exists() else "")

    def test_ctrl_c_lets_terraform_finish(self):
        """Terraform stops by itself on Ctrl+C and then saves its state. Killing it would lose what it made."""
        self.terraform()
        tf = self.dir / "bin" / "terraform"
        tf.write_text(tf.read_text().replace("case $1 in\n", f"""case $1 in
  apply) trap 'sleep 1.5; echo saved > "{self.dir}/state"; exit 1' INT; : > "{self.dir}/applying"; while :; do sleep 0.1; done;;
""", 1))
        env = {**os.environ, "PATH": f"{self.dir / 'bin'}:{os.environ['PATH']}", "CALLS": str(self.dir / "calls"), "NO_COLOR": "1",
               "OCI_TENANCY": "ocid1.tenancy.oc1..t", "OCI_REGION": "us-ashburn-1", "ABSTRACT_API_KEY": KEY}
        p = subprocess.Popen([sys.executable, "setup.py", "--api-url", f"http://127.0.0.1:{self.api.server_port}"], cwd=self.vars.parent, stdin=subprocess.PIPE,
                             stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=env, start_new_session=True,
                             preexec_fn=lambda: signal.signal(signal.SIGINT, signal.SIG_DFL))  # a background shell starts its children deaf to Ctrl+C
        p.stdin.write("\n".join([*self.DEFAULTS, "1", "yes"]) + "\n")
        p.stdin.flush()
        end = time.time() + 30
        while not (self.dir / "applying").exists() and time.time() < end:
            time.sleep(0.05)
        time.sleep(1)   # during the apply, not in the instant it starts: see Known limits in docs/ROADMAP.md
        os.killpg(p.pid, signal.SIGINT)
        out = p.communicate(timeout=30)[0]
        self.assertTrue((self.dir / "state").exists(), out)
        self.assertIn("The apply stopped", out)

    def test_answers_written_by_hand_survive_a_second_run(self):
        self.run_it(self.DEFAULTS)
        with open(self.vars, "a") as f:
            f.write("stream_partitions = 3\n")
        self.run_it([""] * 30)
        self.assertEqual(self.read()["stream_partitions"], "3")

    def test_an_earlier_stack_is_changed_not_doubled(self):
        for name in ("tenancy", "connect", "monitoring"):
            (self.vars.parent / "modules" / name).mkdir(parents=True)
            (self.vars.parent / "modules" / name / "main.tf").write_text("")
        shutil.copy(HERE / "variables.tf", self.vars.parent)
        (self.vars.parent / "schema.yaml").write_text("")
        p = self.run_it([""] * 40, args=("--stack",), SETUP_POLL_SECONDS="0", OLDSTACK="1", TAKEN="1", STATE=self.STATE,
                        PLAN=json.dumps({"resource_changes": [self.change("oci_logging_log", "log.a", ["delete"])]}))
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        calls = (self.dir / "calls").read_text()
        self.assertIn("stack update --stack-id ocid1.ormstack.oc1..old", calls)
        self.assertNotIn("stack create", calls)
        self.assertNotIn("apply", calls)
        self.assertIn("deleted: log.a", p.stdout)
        sent = json.loads((self.dir / "calls.json").read_text())
        self.assertEqual((sent["identity"], sent["create_alarms"], sent["alert_emails_csv"], sent["backfill_hours"], sent["compartment_ocid"]),
                         ("create", "true", "soc@example.com", "12", "c2"))

    def modules(self):
        for name in ("tenancy", "connect", "monitoring"):
            (self.vars.parent / "modules" / name).mkdir(parents=True)
            (self.vars.parent / "modules" / name / "main.tf").write_text("")
        (self.vars.parent / "schema.yaml").write_text("")
        shutil.copy(HERE / "variables.tf", self.vars.parent)

    def test_a_plain_second_run_finds_the_stack_of_the_first(self):
        """Answers in the folder, no state there: the first run was sent to Resource Manager from the last menu."""
        self.modules()
        self.run_it(self.DEFAULTS)
        p = self.run_it([""] * 40, args=(), SETUP_POLL_SECONDS="0", OLDSTACK="1", TAKEN="1", STATE=self.STATE)
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        calls = (self.dir / "calls").read_text()
        self.assertIn("stack update --stack-id ocid1.ormstack.oc1..old", calls)
        self.assertNotIn("stack create", calls)
        self.assertEqual(self.read()["identity"], '"create"')

    def test_a_stack_whose_state_is_refused_stops(self):
        self.modules()
        p = self.run_it([""] * 40, args=("--stack",), OLDSTACK="1", TAKEN="1", STATE="refused")
        self.assertEqual(p.returncode, 1)
        self.assertIn("its state cannot be read", p.stdout)
        self.assertNotIn("stack update", (self.dir / "calls").read_text())

    def test_starting_over_keeps_region_and_compartment_of_what_was_made(self):
        self.run_it(self.DEFAULTS)
        self.vars.write_text(self.vars.read_text().replace('compartment_ocid = "ocid1.tenancy.oc1..t"', 'compartment_ocid = "c2"', 1))
        (self.vars.parent / "terraform.tfstate").write_text(self.STATE)
        p = self.run_it(["2", *[""] * 30], TAKEN="1", OCI_REGION="us-phoenix-1")
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        self.assertEqual((self.read()["region"], self.read()["compartment_ocid"]), ('"us-ashburn-1"', '"c2"'))

    def test_a_declined_take_over_leaves_nothing_behind(self):
        old = self.vars.parent / "adopt.tf"
        old.write_text("# Written by setup.py: things that existed before and are taken over by this run. x\nimport {}\n")
        self.terraform()
        self.run_it([*self.DEFAULTS, "1", "no"], args=())
        self.assertFalse(old.exists())
        old.write_text("# mine\n")
        self.vars.unlink()
        p = self.run_it([*self.DEFAULTS, "1", "no"], args=())
        self.assertEqual((p.returncode, old.read_text()), (1, "# mine\n"))

    def test_manual_needs_no_key_and_refuses_a_private_one(self):
        # A throwaway pair, made here and deleted with the folder.
        subprocess.run(["openssl", "genrsa", "-out", str(self.dir / "private.pem"), "2048"], check=True, capture_output=True)
        subprocess.run(["openssl", "rsa", "-in", str(self.dir / "private.pem"), "-pubout", "-out", str(self.dir / "public.pem")], check=True, capture_output=True)
        a = ["2", *self.DEFAULTS[2:18], "sec@example.com", str(self.dir / "private.pem"), str(self.dir / "public.pem"), "", ""]
        p = self.run_it(a, key="")
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        self.assertIn("That is a private key", p.stdout)
        v = self.read()
        self.assertEqual(v["abstract_setup"], '"manual"')
        self.assertIn("BEGIN PUBLIC KEY", v["api_public_key_pem"])
        self.assertNotIn("PRIVATE", self.vars.read_text())

    def test_connected_uses_the_group_that_exists(self):
        p = self.run_it(["3", *[""] * 30], key="", TAKEN="1")
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        v = self.read()
        self.assertEqual((v["identity"], v["create_policies"], v["group_name"]), ('"existing"', "false", '"AbstractSecurity"'))

    def test_a_second_region_with_a_stream_leaves_the_policy_of_the_first(self):
        for taken, made in (("1", "false"), ("", "true")):
            with self.subTest(taken=taken):
                self.vars.unlink(missing_ok=True)
                p = self.run_it(["3", "", "", "", "y", *[""] * 30], key="", TAKEN=taken)
                self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
                self.assertEqual((self.read()["stream_busy_logs"], self.read()["create_compartment_policies"]), ("true", made))

    def test_a_stream_beside_a_configuration_that_reads_everything(self):
        self.in_abstract("ocid1.tenancy.oc1..t", ["service_logs"])
        for answer, want in (("y", ('"update"', "true")), ("n", ('"keep"', "false"))):
            with self.subTest(answer=answer):
                self.vars.unlink(missing_ok=True)
                p = self.run_it(["", "", "", "1", "", "", "", "", "y", "", answer, *([""] if answer == "y" else []), *[""] * 10, "sec@example.com", "", ""])
                self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
                self.assertIn("would arrive twice", p.stdout)
                self.assertEqual((self.read()["when_configuration_exists"], self.read()["stream_busy_logs"]), want)

    def in_abstract(self, tenancy, streams=("audit",)):
        def other(path):
            if path.startswith("/v2/configurations/?"):
                items = [{"name": "OCI - Pull", "nanoid": "n1"}] if "OCI+-+Pull&" in path else []
                return 200, {"items": items, "total_count": len(items)}
            return 200, {"nanoid": "n1", "parameters": {"tenancy_ocid": tenancy, "streams": list(streams)}}
        self.api.other = other

    def test_an_existing_configuration_can_be_updated(self):
        self.in_abstract("ocid1.tenancy.oc1..t")
        p = self.run_it([*self.DEFAULTS[:3], "2", *self.DEFAULTS[3:]])
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        self.assertIn("reads this tenancy: ", p.stdout)
        self.assertEqual(self.read()["when_configuration_exists"], '"update"')

    def test_another_tenancys_configuration_is_never_touched(self):
        self.in_abstract("ocid1.tenancy.oc1..other")
        p = self.run_it([*self.DEFAULTS[:3], "OCI two", *self.DEFAULTS[3:]])
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        self.assertIn("reads something else", p.stdout)
        self.assertEqual((self.read()["configuration_name"], self.read()["when_configuration_exists"]), ('"OCI two"', '"keep"'))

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

    def test_a_key_typed_into_an_earlier_stack_is_never_carried_over(self):
        self.modules()
        # run_it also looks for the key in the answer file and on the screen
        p = self.run_it([""] * 40, args=("--stack",), OLDSTACK="1", TYPED=KEY, TAKEN="1", STATE=self.STATE, SETUP_POLL_SECONDS="0")
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        self.assertIn("alert_emails_csv", self.read())  # the stack's other answers did come over
        self.assertNotIn("abstract_api_key_source", self.read())
        sent = json.loads((self.dir / "calls.json").read_text())
        self.assertEqual((sent["abstract_api_key_source"], "abstract_api_key" in sent), ("vault_secret", False))
        self.assertNotIn(KEY, json.dumps(sent))

    def test_the_tags_of_an_earlier_stack_are_carried_over(self):
        self.modules()
        again = dict(args=("--stack",), OLDSTACK="1", TAKEN="1", STATE=self.STATE, SETUP_POLL_SECONDS="0")
        p = self.run_it([""] * 40, TAGS='{"cost": "42"}', **again)
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        sent = json.loads((self.dir / "calls.json").read_text())
        self.assertEqual((json.loads(sent["freeform_tags"]), sent["defined_tags_text"]), ({"cost": "42"}, "Finance.CostCenter=42"))
        p = self.run_it([""] * 40, TAGS="{cost=42}", **again)  # not readable: stop, or the update would take the tags off
        self.assertEqual(p.returncode, 1)
        self.assertIn("freeform_tags cannot be read", p.stdout + p.stderr)

    def test_an_oci_call_that_hangs_ends_in_a_sentence(self):
        code = ("import subprocess, sys, setup\n"
                "def hang(cmd, **kw): raise subprocess.TimeoutExpired(cmd, 180)\n"
                "setup.subprocess.run = hang\nsys.argv = ['setup.py']\nsys.exit(setup.main())")
        env = {**os.environ, "PATH": f"{self.dir / 'bin'}:{os.environ['PATH']}", "OCI_TENANCY": "ocid1.tenancy.oc1..t", "OCI_REGION": "us-ashburn-1"}
        p = subprocess.run([sys.executable, "-c", code], cwd=self.vars.parent, capture_output=True, text=True, env=env, timeout=60)
        self.assertEqual(p.returncode, 1, p.stderr)
        self.assertIn("gave no answer within 180 seconds", p.stdout)
        self.assertNotIn("Traceback", p.stderr)

    def test_an_earlier_answer_file_is_kept(self):
        self.vars.write_text("mine = [\n  1\n]\n")
        p = self.run_it(["3"])
        self.assertEqual((p.returncode, self.vars.read_text()), (1, "mine = [\n  1\n]\n"))


if __name__ == "__main__":
    unittest.main()
