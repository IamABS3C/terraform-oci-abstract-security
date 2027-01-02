"""Runs abstract_connect.py as a program against a fake Abstract API and a fake `oci` command. Needs openssl only.

    python3 -m unittest discover -s tests
"""
import base64
import http.server
import json
import os
import pathlib
import re
import signal
import stat
import subprocess
import sys
import tempfile
import threading
import time
import unittest

SCRIPT = pathlib.Path(__file__).resolve().parents[1] / "abstract_connect.py"
KEY = "test-key-7f3a"
FAKE_OCI = """#!{python}
import json, os, pathlib, sys, time
d = pathlib.Path(os.environ["FAKE_DIR"]); a = sys.argv[1:]
with open(d / "oci.log", "a") as f: f.write(json.dumps(a) + "\\n")
if "list" in a: print(json.dumps({{"data": [{{}}] * int(os.environ.get("FAKE_KEYS", "0"))}}))
elif "upload" in a:
    (d / "files.log").write_text("".join(f.read_text() for f in pathlib.Path(a[a.index("--key-file") + 1]).parent.iterdir()))
    (d / "public.pem").write_text(pathlib.Path(a[a.index("--key-file") + 1]).read_text()); time.sleep(float(os.environ.get("FAKE_SLOW", "0"))); print('{{"data": {{"fingerprint": "aa:bb"}}}}')
elif "get" in a and "user" in a:
    if os.environ.get("FAKE_GONE"): sys.exit('ServiceError: {{"code": "NotAuthorizedOrNotFound", "status": 404}}')
    print(json.dumps({{"data": {{"lifecycle-state": "ACTIVE"}}}}))
elif "secret-bundle" in a: print(json.dumps({{"data": {{"secret-bundle-content": {{"content": "{secret}"}}}}}}))
"""


class Connect(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = pathlib.Path(self.tmp.name)
        (self.dir / "bin").mkdir()
        (self.dir / "work").mkdir()
        fake = self.dir / "bin" / "oci"
        fake.write_text(FAKE_OCI.format(python=sys.executable, secret=base64.b64encode(KEY.encode()).decode()))
        fake.chmod(fake.stat().st_mode | stat.S_IXUSR)
        self.seen, self.existing, self.validate, self.create = [], [], [(200, {"success": True})], (201, None)
        self.auth = (200, {})
        self.stored, self.patch, self.ignore_patch = {}, (200, {}), False
        test = self

        class Handler(http.server.BaseHTTPRequestHandler):
            def log_message(self, *_):
                pass

            def answer(self, status, body):
                raw = json.dumps(body).encode()
                self.send_response(status)
                if status == 302:
                    self.send_header("Location", "/stolen")
                self.send_header("Content-Length", str(len(raw)))
                self.end_headers()
                self.wfile.write(raw)

            def do_GET(self):
                test.seen.append((self.path, dict(self.headers), {}))
                if self.path == "/v2/auth/":
                    return self.answer(*test.auth)
                if self.path.count("/") == 3 and "?" not in self.path:
                    return self.answer(200, test.stored[self.path.split("/")[-1]])
                self.answer(200, {"total_count": len(test.existing), "items": test.existing})

            def do_POST(self):
                raw = self.rfile.read(int(self.headers["Content-Length"])).decode()
                form = dict(re.findall(r'name="(\w+)"\r\n\r\n(.*?)\r\n--', raw, re.S))
                test.seen.append((self.path, dict(self.headers), form))
                if self.path.endswith("/validate"):
                    status, body = test.validate.pop(0) if len(test.validate) > 1 else test.validate[0]
                    return self.answer(status, body) if status else self.connection.close()
                status, body = test.create.pop(0) if isinstance(test.create, list) else test.create
                if status == 0:
                    return self.connection.close()
                self.answer(status, body or {"nanoid": f"cfg{len(test.seen)}"})

            def do_PATCH(self):
                raw = self.rfile.read(int(self.headers["Content-Length"])).decode()
                form = dict(re.findall(r'name="(\w+)"\r\n\r\n(.*?)\r\n--', raw, re.S))
                test.seen.append((self.path, dict(self.headers), form))
                status, body = test.patch.pop(0) if isinstance(test.patch, list) else test.patch
                if status == 200 and not test.ignore_patch:
                    test.stored[self.path.split("/")[-1]]["parameters"] = json.loads(form["parameters"])
                self.answer(status, body)

        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        self.tmp.cleanup()

    def go(self, *args, code=0, **env):
        e = {**os.environ, "PATH": f"{self.dir / 'bin'}:{os.environ['PATH']}", "FAKE_DIR": str(self.dir),
             "TMPDIR": str(self.dir / "work"), "ABSTRACT_API_KEY": KEY, **env}
        p = subprocess.run([sys.executable, str(SCRIPT), "--api-url", f"http://127.0.0.1:{self.server.server_port}",
                            "--vendor-account-id", "acct", "--tenancy-ocid", "t", "--user-ocid", "u", "--home-region",
                            "us-ashburn-1", "--retry-seconds", "0.1", "--wait-seconds", "2", *args],
                           capture_output=True, text=True, env=e, timeout=60)
        out = p.stdout + p.stderr
        self.assertEqual(p.returncode, code, out)
        self.assertNotIn(KEY, out)
        self.assertNotIn("PRIVATE KEY", out)
        self.assertNotIn("Traceback", out)
        self.assertEqual(list((self.dir / "work").iterdir()), [], "the temporary folder was left behind")
        return out

    def oci(self, word):
        log = self.dir / "oci.log"
        return [json.loads(x) for x in log.read_text().splitlines() if word in json.loads(x)] if log.exists() else []

    def posts(self, end):
        return [f for p, _, f in self.seen if p == end]

    def test_creates_one_configuration_and_the_keys_are_a_pair(self):
        self.go()
        made = self.posts("/v2/configurations/")
        self.assertEqual(len(made), 1)
        self.assertEqual((made[0]["active"], made[0]["integration_id"]), ("true", "default.oci_security_logs.0_0_1"))
        params = json.loads(made[0]["parameters"])
        self.assertEqual(params["streams"], ["audit", "cloud_guard", "service_logs"])
        self.assertEqual(params["fingerprint"], "aa:bb")
        public = subprocess.run(["openssl", "rsa", "-pubout"], input=params["private_key_file"]["content"], text=True,
                                capture_output=True, check=True).stdout
        self.assertEqual(public, (self.dir / "public.pem").read_text())
        self.assertNotIn("PRIVATE", (self.dir / "oci.log").read_text())
        self.assertTrue(all({k.lower(): v for k, v in h.items()}["x-as-vendor-account-id"] == "acct" for _, h, _ in self.seen))

    def test_streams_get_their_own_configuration_with_no_source_ticked(self):
        self.go("--stream-ocids", "s1,s2", "--service-log-groups", "abstract-security")
        one, two = [json.loads(f["parameters"]) for f in self.posts("/v2/configurations/")]
        self.assertEqual((one["stream_ocids"], two["stream_ocids"], two["streams"]), ("", "s1,s2", []))
        self.assertEqual(len(self.oci("upload")), 1)

    def test_layouts_split_the_sources_and_share_one_key(self):
        for layout, names in (("service_logs_apart", [("N", ["audit", "bastion"], ""), ("N - Service logs", ["service_logs"], "g")]),
                              ("by_source", [("N - Audit", ["audit"], ""), ("N - Service logs", ["service_logs"], "g"), ("N - Bastion", ["bastion"], "")])):
            with self.subTest(layout=layout):
                self.seen.clear()
                (self.dir / "oci.log").unlink(missing_ok=True)
                self.go("--name", "N", "--layout", layout, "--sources", "audit,service_logs,bastion", "--service-log-groups", "g")
                made = [(f["name"], json.loads(f["parameters"])) for f in self.posts("/v2/configurations/")]
                self.assertEqual([(n, p["streams"], p["service_log_groups"]) for n, p in made], names)
                self.assertEqual((len(self.oci("upload")), len({p["fingerprint"] for _, p in made})), (1, 1))

    def test_a_streamed_log_group_is_never_pulled_as_well(self):
        for groups in ("", "abstract-security, Abstract-Security-Stream"):
            with self.subTest(groups=groups):
                self.assertIn("arrive twice", self.go("--stream-ocids", "s1", "--service-log-groups", groups, code=1))
        self.assertEqual(self.seen, [])

    def have(self, name="Oracle Cloud Infrastructure", nanoid="old", active=True, integration="default.oci_security_logs.0_0_1", **params):
        self.existing.append({"name": name, "nanoid": nanoid})
        self.stored[nanoid] = {"name": name, "nanoid": nanoid, "active": active, "integration_id": integration, "parameters": {
            "tenancy_ocid": "t", "user_ocid": "u", "home_region": "us-ashburn-1", "streams": ["service_logs", "audit", "cloud_guard"],
            "service_log_groups": "", "stream_ocids": "", "fingerprint": "old:key", "private_key_file": {"content": "***************"}, **params}}

    def test_a_second_run_changes_nothing(self):
        for mode in ("keep", "update"):
            with self.subTest(mode=mode):
                self.existing = []
                self.have()
                self.assertIn("up to date", self.go("--when-exists", mode))
                self.assertEqual((self.oci("upload"), self.posts("/v2/configurations/"), self.posts("/v2/configurations/old")[0]), ([], [], {}))
                self.seen.clear()

    def test_keep_says_what_differs_and_writes_nothing(self):
        self.have(streams=["audit"])
        out = self.go()
        self.assertIn("Sources: in Abstract Audit; here Audit, Cloud Guard, Service logs", out)
        self.assertIn("Left as it is", out)
        self.assertEqual((self.oci("upload"), [f for *_, f in self.seen if f]), ([], []))

    def test_update_sends_a_new_key_and_never_the_mask(self):
        for active in (True, False):
            with self.subTest(active=active):
                self.existing, self.seen = [], []
                self.have(streams=["audit"], active=active, integration="default.oci_security_logs.0_0_2")
                out = self.go("--when-exists", "update")
                sent = [f for f in self.posts("/v2/configurations/old") if f]
                self.assertEqual(len(sent), 1)
                self.assertEqual((sent[0]["active"], set(sent[0])), (str(active).lower(), {"active", "parameters"}))
                new = json.loads(sent[0]["parameters"])
                self.assertIn("PRIVATE KEY", new["private_key_file"]["content"])
                self.assertNotIn("***", json.dumps(new))
                self.assertEqual((new["fingerprint"], new["streams"]), ("aa:bb", ["audit", "cloud_guard", "service_logs"]))
                self.assertEqual(self.posts("/v2/configurations/validate")[0]["integration_id"], "default.oci_security_logs.0_0_2")
                self.assertEqual((self.posts("/v2/configurations/"), self.oci("delete")), ([], []))
                self.assertIn("Updated in Abstract", out)
                self.assertIn("old:key", out)

    def test_a_configuration_left_alone_never_collects_twice_with_a_new_one(self):
        for case, args, words in (
                ({}, ("--stream-ocids", "s1", "--service-log-groups", "abstract-security"), "the streamed logs"),
                ({"service_log_groups": "abstract-security, Abstract-Security-Stream"}, ("--stream-ocids", "s1", "--service-log-groups", "abstract-security"), "the streamed logs"),
                ({"streams": ["audit"], "stream_ocids": "s1"}, ("--stream-ocids", "s1", "--service-log-groups", "abstract-security"), "the streamed logs"),
                ({}, ("--layout", "service_logs_apart"), "Service logs")):
            with self.subTest(case=case, args=args):
                self.existing, self.seen = [], []
                self.have(**case)
                out = self.go(*args, code=1)
                self.assertIn(words, out)
                self.assertIn("arrive twice", out)
                self.assertEqual((self.oci("upload"), [f for *_, f in self.seen if f]), ([], []))

    def test_another_layout_does_not_leave_the_old_configurations_collecting(self):
        for mode in ("keep", "update"):
            for old, sources, layout in (("N", ["audit", "service_logs"], "by_source"), ("N - Service logs", ["service_logs"], "single")):
                with self.subTest(mode=mode, old=old):
                    self.existing, self.seen = [], []
                    self.have(name=old, streams=sources)
                    out = self.go("--name", "N", "--layout", layout, "--when-exists", mode, code=1)
                    self.assertIn("under another name", out)
                    self.assertNotIn("Choose update", out)
                    self.assertEqual((self.oci("upload"), [f for *_, f in self.seen if f]), ([], []))
        self.existing, self.seen = [], []
        self.have(name="N", active=False)  # switched off: it collects nothing
        self.go("--name", "N", "--layout", "by_source")
        self.assertEqual(len(self.posts("/v2/configurations/")), 3)

    def test_any_other_name_that_reads_the_tenancy_is_found(self):
        self.have(name="made by hand", streams=["audit"])
        self.assertIn("Audit, which made by hand collects already", self.go("--name", "N", code=1))
        self.assertEqual((self.oci("upload"), [f for *_, f in self.seen if f]), ([], []))
        for case in ({"tenancy_ocid": "another"}, {"active": False}, {"integration": "default.oci_other.0_0_1"}, {"streams": ["bastion"]}):
            with self.subTest(case=case):
                self.existing, self.seen = [], []
                self.have(**{"name": "made by hand", "streams": ["audit"], **case})
                self.go("--name", "N")
                self.assertEqual(len(self.posts("/v2/configurations/")), 1)

    def test_a_new_pull_never_reads_what_a_stream_brings_already(self):
        self.have(name="N - streams", streams=[], stream_ocids="s1")
        self.assertIn("abstract-security-stream", self.go("--name", "N", code=1))
        self.assertEqual((self.oci("upload"), [f for *_, f in self.seen if f]), ([], []))
        self.go("--name", "N", "--service-log-groups", "abstract-security")
        self.assertEqual(len(self.posts("/v2/configurations/")), 1)

    def test_a_configuration_that_names_its_groups_gets_a_stream_beside_it(self):
        self.have(service_log_groups="abstract-security")
        self.go("--stream-ocids", "s1", "--service-log-groups", "abstract-security")
        self.assertEqual(len(self.posts("/v2/configurations/")), 1)

    def test_no_source_chosen_means_none(self):
        """The template passes SOURCES empty when every source is off. That is not the same as not passing it."""
        for groups in ("", "abstract-security"):
            with self.subTest(groups=groups):
                self.seen.clear()
                self.go("--name", "N", "--stream-ocids", "s1", "--service-log-groups", groups, SOURCES="")
                self.assertEqual([(f["name"], json.loads(f["parameters"])["streams"]) for f in self.posts("/v2/configurations/")], [("N - streams", [])])
        self.assertIn("Nothing to collect", self.go(SOURCES="", code=1))

    def test_a_stream_with_logs_of_other_tenancies_is_no_double(self):
        self.have(name="N")  # pulls every log group of this tenancy
        args = ("--name", "N", "--stream-ocids", "s1")
        self.assertIn("the streamed logs", self.go(*args, SOURCES="", code=1))
        self.go(*args, SOURCES="", STREAM_IS_SHARED="true")
        self.assertEqual([f["name"] for f in self.posts("/v2/configurations/")], ["N - streams"])
        self.seen.clear()
        self.go("--name", "M", "--stream-ocids", "s2", SOURCES="bastion,service_logs", STREAM_IS_SHARED="true", code=1)  # N still collects Service logs
        self.existing = []
        self.go("--name", "M", "--stream-ocids", "s2", SOURCES="service_logs", STREAM_IS_SHARED="true")  # pull everything here, and the shared stream
        self.assertEqual(len(self.posts("/v2/configurations/")), 2)
        self.existing, self.seen = [], []
        self.have(name="by hand", streams=[], stream_ocids="s1")
        self.assertIn("stream_is_shared", self.go("--name", "N", code=1))
        self.go("--name", "N", STREAM_IS_SHARED="true")
        self.assertIn("by hand collects already", self.go("--name", "N", "--stream-ocids", "s1", SOURCES="", STREAM_IS_SHARED="true", code=1))

    def test_the_group_a_spoke_sends_to_the_hub_is_never_pulled(self):
        self.assertIn("abstract-security-shared-stream", self.go("--service-log-groups", "a, Abstract-Security-Shared-Stream", code=1))
        self.assertEqual(self.seen, [])

    def test_keep_stops_when_the_configuration_would_miss_what_is_here(self):
        s = {"streams": [], "stream_ocids": "old-stream"}
        for have, args, env, words in (
                ({"service_log_groups": "a"}, ("--service-log-groups", "a,b"), {}, "does not read the log groups b"),
                ({"service_log_groups": "a"}, (), {}, "reads only the log groups a"),
                ({"name": "N - streams", **s}, ("--name", "N", "--stream-ocids", "new-stream"), {"SOURCES": ""}, "does not read the stream new-stream"),
                ({"user_ocid": "deleted"}, (), {"FAKE_GONE": "1"}, "no longer exists")):
            with self.subTest(words=words):
                self.existing, self.seen = [], []
                self.have(**have)
                out = self.go(*args, code=1, **env)
                self.assertIn(words, out)
                self.assertIn("when_configuration_exists = update", out)
                self.assertEqual((self.oci("upload"), [f for *_, f in self.seen if f]), ([], []))

    def test_keep_leaves_more_than_asked_for_and_a_user_that_exists(self):
        """Streams and groups of other regions are added by hand, and a configuration made by hand can have its own user."""
        for have, args in (({"service_log_groups": "a,b"}, ("--service-log-groups", "a")), ({"user_ocid": "by-hand"}, ()),
                           ({"streams": ["audit"], "service_log_groups": ""}, ("--service-log-groups", "a"))):
            with self.subTest(have=have):
                self.existing = []
                self.have(**have)
                self.assertIn("Left as it is", self.go(*args))

    def test_without_a_key_keep_says_to_choose_update(self):
        self.assertIn("when_configuration_exists = update", self.go(ABSTRACT_API_KEY="", code=1))
        self.assertNotIn("when_configuration_exists = update", self.go("--when-exists", "update", ABSTRACT_API_KEY="", code=1))

    def test_a_paused_configuration_is_said_and_collects_nothing(self):
        self.have(name="N", active=False)
        out = self.go("--name", "N")
        self.assertIn("switched off in Abstract", out)
        self.assertNotIn("up to date", out)
        out = self.go("--name", "N", "--layout", "service_logs_apart")
        self.assertIn("Before you switch N on", out)
        self.assertEqual([f["name"] for f in self.posts("/v2/configurations/")], ["N - Service logs"])

    def test_an_interrupted_upload_names_the_key_and_removes_it(self):
        env = {**os.environ, "PATH": f"{self.dir / 'bin'}:{os.environ['PATH']}", "FAKE_DIR": str(self.dir), "TMPDIR": str(self.dir / "work"), "ABSTRACT_API_KEY": KEY, "FAKE_SLOW": "20"}
        p = subprocess.Popen([sys.executable, str(SCRIPT), "--api-url", f"http://127.0.0.1:{self.server.server_port}", "--vendor-account-id", "acct", "--tenancy-ocid", "t",
                              "--user-ocid", "u", "--home-region", "us-ashburn-1"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=env)
        end = time.time() + 20
        while not (self.dir / "public.pem").exists() and time.time() < end:
            time.sleep(0.05)
        time.sleep(0.2)
        p.send_signal(signal.SIGTERM)
        out = p.communicate(timeout=20)[0]
        der = subprocess.run(["openssl", "rsa", "-pubin", "-in", str(self.dir / "public.pem"), "-outform", "DER"], capture_output=True, check=True).stdout
        want = subprocess.run(["openssl", "md5", "-c"], input=der, capture_output=True, check=True).stdout.decode().split()[-1]
        self.assertIn(want, out)
        self.assertEqual(len(self.oci("delete")), 1, out)
        self.assertIn(want, self.oci("delete")[0])
        self.assertEqual(p.returncode, 1, out)

    def test_a_dropped_connection_during_validation_is_tried_again(self):
        self.validate = [(0, None), (200, {"success": True})]
        self.assertIn("Created in Abstract", self.go())
        self.assertEqual((len(self.oci("upload")), self.oci("delete")), (1, []))

    def test_a_key_is_hidden_before_a_long_answer_is_cut(self):
        for pad in (400, 300):
            with self.subTest(pad=pad):
                self.auth = (401, {"detail": "x" * (pad - 8) + KEY})
                self.assertNotIn(KEY[:8], self.go(code=1))

    def test_an_invisible_character_in_the_account_id(self):
        self.assertIn("account ID", self.go("--vendor-account-id", "acct\u200b", code=1))

    def test_the_private_key_is_never_a_file(self):
        self.go()
        self.assertIn("BEGIN PUBLIC KEY", (self.dir / "files.log").read_text())
        self.assertNotIn("PRIVATE", (self.dir / "files.log").read_text())

    def test_a_signal_takes_the_unused_key_off_the_user(self):
        for sig in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT):
            with self.subTest(sig=sig):
                (self.dir / "oci.log").unlink(missing_ok=True)
                self.validate = [(200, {"success": False, "message": "not yet"})]
                env = {**os.environ, "PATH": f"{self.dir / 'bin'}:{os.environ['PATH']}", "FAKE_DIR": str(self.dir), "TMPDIR": str(self.dir / "work"), "ABSTRACT_API_KEY": KEY}
                p = subprocess.Popen([sys.executable, str(SCRIPT), "--api-url", f"http://127.0.0.1:{self.server.server_port}", "--vendor-account-id", "acct", "--tenancy-ocid", "t",
                                      "--user-ocid", "u", "--home-region", "us-ashburn-1", "--retry-seconds", "0.2", "--wait-seconds", "30"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=env)
                end = time.time() + 20
                while not self.posts("/v2/configurations/validate") and time.time() < end:
                    time.sleep(0.05)
                p.send_signal(sig)
                out = p.communicate(timeout=20)[0]
                self.assertEqual(p.returncode, 1, out)
                self.assertNotIn("Traceback", out)
                self.assertEqual((len(self.oci("delete")), list((self.dir / "work").iterdir())), (1, []))
                self.seen.clear()

    def test_another_tenancy_or_integration_is_never_overwritten(self):
        for case, words in (({"tenancy_ocid": "other"}, "another tenancy"), ({"integration": "default.aws.1_0_0"}, "another integration")):
            for mode in ("keep", "update"):
                with self.subTest(case=case, mode=mode):
                    self.existing = []
                    self.have(**case)
                    self.assertIn(words, self.go("--when-exists", mode, code=1))
        self.assertEqual((self.oci("upload"), [f for *_, f in self.seen if f]), ([], []))

    def test_a_partial_update_keeps_the_key(self):
        self.have(name="N", nanoid="one", user_ocid="before")
        self.have(name="N - Service logs", nanoid="two", user_ocid="before")
        self.patch = [(200, {}), (403, {"detail": "no"})]
        out = self.go("--name", "N", "--layout", "service_logs_apart", "--when-exists", "update", code=1)
        self.assertIn("Done before it stopped: one", out)
        self.assertEqual(self.oci("delete"), [])

    def test_a_refused_update_removes_the_new_key(self):
        self.have(streams=["audit"])
        self.patch = (403, {"detail": "no"})
        self.assertIn("did not update", self.go("--when-exists", "update", code=1))
        self.assertEqual(len(self.oci("delete")), 1)

    def test_an_update_that_did_not_stick_is_reported(self):
        self.have(streams=["audit"])
        self.ignore_patch = True
        self.assertIn("does not hold the new values", self.go("--when-exists", "update", code=1))
        self.assertEqual(self.oci("delete"), [])

    def test_a_similar_name_is_not_a_match(self):
        self.have(name="Oracle Cloud Infrastructure 2", nanoid="x", tenancy_ocid="another")
        self.go()
        self.assertEqual(len(self.posts("/v2/configurations/")), 1)

    def test_waits_for_oci_to_accept_the_key(self):
        self.validate = [(200, {"success": False, "message": "not yet"}), (200, {"success": True})]
        self.assertIn("not yet", self.go())
        self.assertEqual(len(self.posts("/v2/configurations/validate")), 2)

    def test_failed_validation_creates_nothing_and_removes_the_key(self):
        self.validate = [(200, {"success": False, "message": "no Data Safe statement"})]
        self.assertIn("no Data Safe statement", self.go(code=1))
        self.assertEqual((len(self.oci("delete")), self.posts("/v2/configurations/")), (1, []))

    def test_a_422_that_echoes_the_form_does_not_print_the_key(self):
        header = "-----BEGIN " + "PRIVATE KEY-----"
        self.validate = [(422, {"detail": [{"loc": ["body", "x"], "msg": "bad", "input": header + "echoed"}]})]
        output = self.go(code=1)
        self.assertIn("body.x: bad", output)
        self.assertNotIn(header, output)
        self.assertNotIn("echoed", output)

    def test_a_create_that_meets_a_server_without_the_key_is_tried_again(self):
        """Seen on a real account: validation passed, then create checked again and OCI rejected the new key."""
        self.create = [(400, {"detail": "OCI rejected the API key"}), (201, None)]
        out = self.go()
        self.assertIn("OCI rejected the API key", out)
        self.assertIn("Created in Abstract", out)
        self.assertEqual((len(self.posts("/v2/configurations/")), len(self.oci("upload")), len(self.oci("delete"))), (2, 1, 0))

    def test_a_full_account_stops_at_once_and_says_what_to_do(self):
        """Seen on a real account: the fifth of six was refused, and waiting could not help."""
        full = (400, {"detail": "User has reached limit of 50 for integrations"})
        self.create = full
        out = self.go("--layout", "by_source", code=1)
        self.assertIn("limit of 50", out)
        self.assertIn("switch off a source", out)
        self.assertIn("configuration_layout = single", out)
        self.assertNotIn("Not ready yet", out)
        self.assertEqual((len(self.posts("/v2/configurations/")), len(self.oci("delete"))), (1, 1))
        self.assertNotIn("configuration_layout", self.go(code=1))  # already one configuration

    def test_a_full_account_halfway_keeps_what_was_made(self):
        self.create = [(201, None), (400, {"detail": "User has reached limit of 50 for integrations"})]
        out = self.go("--layout", "by_source", code=1)
        self.assertIn("switch off a source", out)
        self.assertNotIn("configuration_layout", out)  # one configuration would now collect the first source twice
        self.assertIn("Run this again for the rest", out)
        self.assertEqual(self.oci("delete"), [])

    def test_a_create_that_keeps_failing_stops_and_removes_the_key(self):
        self.create = (400, {"detail": "OCI rejected the API key"})
        self.assertIn("did not create", self.go(code=1))
        self.assertEqual(len(self.oci("delete")), 1)

    def test_refused_create_removes_the_key(self):
        self.create = (403, {"detail": "no", "missing_permissions": ["configurations.create"]})
        self.assertIn("configurations.create", self.go(code=1))
        self.assertEqual(len(self.oci("delete")), 1)

    def test_an_unclear_create_keeps_the_key(self):
        for answer in ((500, {"detail": "error"}), (0, None)):
            with self.subTest(answer=answer):
                self.create = answer
                self.assertIn("may have created", self.go(code=1))
                self.assertEqual(self.oci("delete"), [])

    def test_a_bad_abstract_key_stops_before_oci_is_touched(self):
        self.auth = (401, {"detail": "Unauthorized: " + KEY})  # a server that repeats the key
        said = self.go(code=1)
        self.assertFalse((self.dir / "oci.log").exists())
        self.assertIn("give the key in step 1, and apply again", said)
        self.assertNotIn(KEY, said)

    def test_a_redirect_is_not_followed(self):
        self.auth = (302, {})
        self.go(code=1)
        self.assertNotIn("/stolen", [p for p, _, _ in self.seen])

    def test_three_keys_already(self):
        self.assertIn("three API keys", self.go(code=1, FAKE_KEYS="3"))
        self.assertEqual(self.oci("upload"), [])

    def test_key_from_a_vault_secret_in_its_own_region(self):
        self.go(ABSTRACT_API_KEY="", ABSTRACT_API_KEY_SECRET_OCID="ocid1.vaultsecret.oc1.phx.abc")
        self.assertEqual(self.oci("secret-bundle")[0][-1], "phx")
        self.assertEqual(self.seen[0][1]["Authorization"], f"Bearer {KEY}")

    def test_plain_http_is_refused(self):
        self.assertIn("https://", self.go("--api-url", "http://example.com", code=1))


if __name__ == "__main__":
    unittest.main()
