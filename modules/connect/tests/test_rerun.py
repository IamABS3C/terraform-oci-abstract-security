"""When the Abstract step runs again, and when it must not: real applies with a stand-in for abstract_connect.py.

states_1_3_4.json holds states written by release 1.3.4 itself. No tenancy, no provider, no key that works.
Uses the Terraform in TERRAFORM, or the one on PATH. Resource Manager runs 1.5.
"""
import json
import os
import pathlib
import shutil
import subprocess
import tempfile
import unittest

HERE = pathlib.Path(__file__).resolve().parents[1]
TF = os.environ.get("TERRAFORM") or shutil.which("terraform")
STATES = json.loads((HERE / "tests" / "states_1_3_4.json").read_text())["states"]
# Like the real script: it needs a key. It notes each run.
STAND_IN = """import os, sys
open(os.environ["RAN"], "a").write(os.environ["WHEN_EXISTS"] + "\\n")
sys.exit(0 if os.environ.get("ABSTRACT_API_KEY") else "Stopped. No Abstract API key.")
"""
STREAM = {"stream_ocids": "ocid1.stream.oc1.iad.s", "service_log_groups": "abstract-security"}
KEEP, UPDATE = {"when_configuration_exists": "keep"}, {"when_configuration_exists": "update"}


@unittest.skipUnless(TF, "no terraform")
class Rerun(unittest.TestCase):
    def setUp(self):
        self.dir = pathlib.Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.dir)
        for f in HERE.glob("*.tf"):
            if not f.name.endswith("override.tf"):
                shutil.copy(f, self.dir)
        (self.dir / "abstract_connect.py").write_text(STAND_IN)
        self.tf("init", "-backend=false", "-input=false")

    def tf(self, *args, **env):
        base = {k: x for k, x in os.environ.items() if not k.startswith("ABSTRACT_")}
        p = subprocess.run([TF, *args], cwd=self.dir, capture_output=True, text=True, timeout=120, env={**base, "RAN": str(self.dir / "ran"), "TF_IN_AUTOMATION": "1", **env})
        return p.returncode, p.stdout + p.stderr

    def start(self, state=None):
        """A stack that release 1.3.4 left behind, or none yet."""
        for f in self.dir.glob("terraform.tfstate*"):
            f.unlink()
        if state:
            (self.dir / "terraform.tfstate").write_text(json.dumps(STATES[state]))

    def apply(self, *answers, key=False):
        """(how often the step ran, whether the apply succeeded)"""
        (self.dir / "ran").write_text("")
        values = {"tenancy_ocid": "ocid1.tenancy.oc1..t", "user_ocid": "ocid1.user.oc1..u", "home_region": "us-ashburn-1", "abstract_account_id": "acct"}
        for a in answers:
            values.update(a)
        (self.dir / "terraform.tfvars.json").write_text(json.dumps(values))
        code, self.said = self.tf("apply", "-auto-approve", "-no-color", "-input=false", **({"ABSTRACT_API_KEY": "dummy"} if key else {}))
        return len((self.dir / "ran").read_text().split()), code == 0

    def quiet(self, *answers):
        self.assertEqual(self.apply(*answers), (0, True), self.said)

    def test_a_stack_made_with_this_code(self):
        """No state of an older release: the first run needs the key, the same answers run nothing, a change runs once."""
        changes = ({"service_log_groups": "abstract-security,abstract-security-network"}, {"stream_ocids": "ocid1.stream.oc1.iad.new"}, {"user_ocid": "ocid1.user.oc1..new"},
                   {"abstract_account_id": "other"}, {"configuration_name": "Other"}, {"configuration_layout": "service_logs_apart"}, {"run_again": "1"})
        for mode in (KEEP, UPDATE):
            with self.subTest(mode=mode, what="first run"):
                self.start()
                self.assertEqual(self.apply(mode, STREAM), (1, False), "the first run needs a key")
                self.assertEqual(self.apply(mode, STREAM, key=True), (1, True), self.said)
                self.quiet(mode, STREAM)
            made = (self.dir / "terraform.tfstate").read_text()
            for what in changes:
                with self.subTest(mode=mode, what=what):
                    (self.dir / "terraform.tfstate").write_text(made)
                    self.assertEqual(self.apply(mode, STREAM, what), (1, False), self.said)
                    self.assertEqual(self.apply(mode, STREAM, what), (1, False), "a stopped run must be tried again")
                    self.assertEqual(self.apply(mode, STREAM, what, key=True), (1, True), self.said)
                    self.quiet(mode, STREAM, what)
            with self.subTest(mode=mode, what="switched off and on again"):
                (self.dir / "terraform.tfstate").write_text(made)
                self.quiet(mode, STREAM, {"enabled": False})
                self.assertEqual(self.apply(mode, STREAM, key=True), (1, True), self.said)

    def test_a_an_upgrade_with_keep_runs_nothing(self):
        for state, answers in (("keep", {}), ("keep_stream", STREAM), ("keep_by_source", {"configuration_layout": "by_source"})):
            with self.subTest(state=state):
                self.start(state)
                self.quiet(KEEP, answers)
                self.quiet(KEEP, answers)

    def test_b_an_upgrade_with_update_runs_nothing(self):
        for state, answers in (("update", {}), ("update_stream", STREAM)):
            with self.subTest(state=state):
                self.start(state)
                self.quiet(UPDATE, answers)
                self.quiet(UPDATE, answers)

    def test_c_going_back_to_keep_runs_nothing(self):
        for state, answers in (("update", {}), ("update_stream", STREAM)):
            with self.subTest(state=state, when="with the upgrade"):
                self.start(state)
                self.quiet(KEEP, answers)
                self.quiet(KEEP, answers)
            with self.subTest(state=state, when="after the upgrade"):
                self.start(state)
                self.quiet(UPDATE, answers)
                self.quiet(KEEP, answers)
        with self.subTest("a stack that started on this release"):
            self.start()
            self.assertEqual(self.apply(UPDATE, key=True), (1, True), self.said)
            self.quiet(KEEP)

    def test_d_keep_runs_when_the_groups_a_stream_or_the_user_change(self):
        for what in ({"service_log_groups": "abstract-security,abstract-security-network"}, {"stream_ocids": "ocid1.stream.oc1.iad.new"}, {"user_ocid": "ocid1.user.oc1..new"}):
            for state in ("keep_stream", "update_stream"):
                with self.subTest(what=what, state=state):
                    self.start(state)
                    self.quiet(KEEP, STREAM)
                    self.assertEqual(self.apply(KEEP, STREAM, what), (1, False), self.said)
                    self.assertEqual(self.apply(KEEP, STREAM, what), (1, False), "a stopped run must be tried again")
                    self.assertEqual(self.apply(UPDATE, STREAM, what, key=True), (1, True), self.said)
                    self.quiet(KEEP, STREAM, what)

    def test_a_change_made_together_with_the_upgrade_is_not_lost(self):
        for state, what in (("keep", {"user_ocid": "ocid1.user.oc1..new"}), ("keep", UPDATE), ("keep_stream", {"stream_ocids": ""}), ("update", {"collect_bastion": True}),
                            ("update_stream", {**KEEP, "service_log_groups": "abstract-security,more"})):
            with self.subTest(state=state, what=what):
                self.start(state)
                base = {**(STREAM if "stream" in state else {}), **(UPDATE if "update" in state else KEEP)}
                self.assertEqual(self.apply(base, what, key=True), (1, True), self.said)
                self.quiet(base, what)

    def test_a_first_run_that_failed_on_the_old_release_is_tried_again(self):
        self.start("keep_failed")
        self.assertEqual(self.apply(KEEP, key=True), (1, True), self.said)
        self.quiet(KEEP)

    def test_choosing_update_always_runs(self):
        for state in (None, "keep", "update"):
            with self.subTest(state=state):
                self.start(state)
                self.apply(KEEP, key=True)
                self.assertEqual(self.apply(UPDATE, key=True), (1, True), self.said)
                self.quiet(UPDATE)
                self.quiet(KEEP)
                self.assertEqual(self.apply(UPDATE, key=True), (1, True), self.said)

    def test_sources_count_only_with_update(self):
        self.start()
        self.assertEqual(self.apply(KEEP, key=True), (1, True), self.said)
        self.quiet(KEEP, {"collect_bastion": True})  # OCI can change this by itself: Cloud Guard enabled, for example
        self.apply(UPDATE, {"collect_bastion": True}, key=True)
        self.assertEqual(self.apply(UPDATE, {"collect_data_safe": True}, key=True), (1, True), self.said)

    def test_a_failed_update_is_not_forgotten_by_going_back_to_keep(self):
        self.start()
        self.assertEqual(self.apply(UPDATE), (1, False), self.said)
        self.assertEqual(self.apply(KEEP), (1, False), "nothing was ever created in Abstract, so a green apply would be untrue")
        self.start("update")
        self.quiet(UPDATE)
        new = {"user_ocid": "ocid1.user.oc1..new"}
        self.assertEqual(self.apply(UPDATE, new), (1, False), self.said)
        self.assertEqual(self.apply(KEEP, new), (1, False), "Abstract still has the old user")

    def test_the_order_and_spelling_of_a_list_do_not_count(self):
        self.start()
        self.apply(KEEP, {"stream_ocids": "ocid1.stream.a,ocid1.stream.b", "service_log_groups": "a,b"}, key=True)
        self.quiet(KEEP, {"stream_ocids": "ocid1.stream.b, ocid1.stream.a", "service_log_groups": "B, a"})

    def test_switched_off_runs_nothing_and_on_again_runs(self):
        self.start("keep")
        self.quiet({"enabled": False})
        self.assertEqual(self.apply(KEEP, key=True), (1, True), self.said)

    def test_run_again_runs_again(self):
        for mode, state in ((KEEP, "keep"), (UPDATE, "update")):
            with self.subTest(state=state):
                self.start(state)
                self.quiet(mode)
                self.assertEqual(self.apply(mode, {"run_again": "1"}, key=True), (1, True), self.said)
                self.quiet(mode, {"run_again": "1"})


if __name__ == "__main__":
    unittest.main()
