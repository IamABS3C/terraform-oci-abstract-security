"""A real apply of this module with a stand-in for abstract_connect.py: where each key source ends up. No tenancy, no provider.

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
KEY = "dummy-typed-key-5c1e"
STAND_IN = """import json, os
json.dump({k: os.environ.get(k) for k in ("ABSTRACT_API_KEY", "ABSTRACT_API_KEY_SECRET_OCID")}, open(os.environ["GOT"], "w"))
print("Not ready yet, trying again")
"""


@unittest.skipUnless(TF, "no terraform")
class TypedKey(unittest.TestCase):
    def setUp(self):
        self.dir = pathlib.Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.dir)
        for f in HERE.glob("*.tf"):
            if not f.name.endswith("override.tf"):
                shutil.copy(f, self.dir)
        (self.dir / "abstract_connect.py").write_text(STAND_IN)
        self.vars = {"tenancy_ocid": "ocid1.tenancy.oc1..t", "user_ocid": "ocid1.user.oc1..u", "home_region": "us-ashburn-1", "abstract_account_id": "acct"}

    def tf(self, *args, **env):
        base = {k: x for k, x in os.environ.items() if not k.startswith("ABSTRACT_")}
        p = subprocess.run([TF, *args], cwd=self.dir, capture_output=True, text=True, timeout=120, env={**base, "GOT": str(self.dir / "got.json"), "TF_IN_AUTOMATION": "1", **env})
        return p.returncode, p.stdout + p.stderr

    def apply(self, env=None, **more):
        """(what the script was given, everything Terraform printed)"""
        (self.dir / "terraform.tfvars.json").write_text(json.dumps({**self.vars, **more}))
        said = ""
        for step in (("init", "-backend=false", "-input=false"), ("plan", "-no-color", "-input=false", "-out=p"), ("apply", "-no-color", "-input=false", "p"), ("output", "-no-color", "-json")):
            code, text = self.tf(*step, **(env or {}))
            self.assertEqual(code, 0, text)
            said += text
        return json.loads((self.dir / "got.json").read_text()), said

    def test_a_typed_key_reaches_the_script_and_nothing_else(self):
        got, said = self.apply(abstract_api_key_source="typed_here", abstract_api_key=KEY, abstract_api_key_secret_ocid="ocid1.vaultsecret.oc1.iad.s")
        self.assertEqual(got, {"ABSTRACT_API_KEY": KEY, "ABSTRACT_API_KEY_SECRET_OCID": None})
        self.assertIn("Not ready yet, trying again", said)  # a secret in the environment normally hides the script's lines
        self.assertNotIn(KEY, said)
        self.assertNotIn(KEY, (self.dir / "terraform.tfstate").read_text())
        # What the documents say about the plan file: the key is in it.
        self.assertIn(KEY, self.tf("show", "-json", "p")[1])

    def test_the_secret_and_the_shell_still_work(self):
        got, _ = self.apply(abstract_api_key_secret_ocid="ocid1.vaultsecret.oc1.iad.s", abstract_api_key=KEY)
        self.assertEqual(got, {"ABSTRACT_API_KEY": None, "ABSTRACT_API_KEY_SECRET_OCID": "ocid1.vaultsecret.oc1.iad.s"})

    def test_the_shell_key_counts_by_default(self):
        got, _ = self.apply(env={"ABSTRACT_API_KEY": "from-the-shell"})
        self.assertEqual(got["ABSTRACT_API_KEY"], "from-the-shell")

    def test_typed_here_without_a_key_stops_the_plan(self):
        (self.dir / "terraform.tfvars.json").write_text(json.dumps({**self.vars, "abstract_api_key_source": "typed_here"}))
        self.tf("init", "-backend=false", "-input=false")
        code, text = self.tf("plan", "-no-color", "-input=false")
        self.assertEqual(code, 1, text)
        self.assertIn("abstract_api_key is empty", " ".join(text.replace("│", "").split()))

    def test_a_key_in_the_wrong_shape_or_field_is_never_printed(self):
        """Terraform 1.5 prints the value of a variable whose own validation fails, a sensitive one too."""
        self.tf("init", "-backend=false", "-input=false")
        for bad, words in (({"abstract_api_key_source": "typed_here", "abstract_api_key": "DUMMY KEY"}, "without spaces"),
                           ({"abstract_api_key_secret_ocid": "DUMMY-KEY"}, "not the API key")):
            with self.subTest(bad=bad):
                (self.dir / "terraform.tfvars.json").write_text(json.dumps({**self.vars, **bad}))
                code, text = self.tf("plan", "-no-color", "-input=false")
                self.assertEqual(code, 1, text)
                self.assertIn(words, " ".join(text.replace("│", "").split()))
                self.assertNotIn("DUMMY", text)


if __name__ == "__main__":
    unittest.main()
