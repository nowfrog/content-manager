import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts" / "ci" / "update-source.py"
INITIAL = {
    "name": "Content Manager",
    "identifier": "com.nowfrog.contentmanager.source",
    "apps": [{"name": "Content Manager", "bundleIdentifier": "com.nowfrog.contentmanager", "versions": []}],
    "news": [],
}


class UpdateSourceTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.path = Path(self.tmp.name) / "source.json"
        self.path.write_text(json.dumps(INITIAL), encoding="utf-8")

    def tearDown(self):
        self.tmp.cleanup()

    def run_raw(self, version, build, date="2026-12-13", size="1000", notes="Notes", extra=()):
        return subprocess.run(
            [sys.executable, str(SCRIPT), "--source", str(self.path), "--version", version,
             "--build", str(build), "--date", date, "--url", f"https://example.com/{version}.ipa",
             "--size", str(size), "--notes", notes, *extra],
            capture_output=True, text=True,
        )

    def run_script(self, version, build, **kw):
        r = self.run_raw(version, build, **kw)
        self.assertEqual(r.returncode, 0, r.stderr)
        return json.loads(self.path.read_text(encoding="utf-8"))

    def test_adds_first_version(self):
        data = self.run_script("0.1.0", 42)
        versions = data["apps"][0]["versions"]
        self.assertEqual(len(versions), 1)
        v = versions[0]
        self.assertEqual(v["version"], "0.1.0")
        self.assertEqual(v["buildVersion"], "42")
        self.assertEqual(v["size"], 1000)
        self.assertEqual(v["downloadURL"], "https://example.com/0.1.0.ipa")
        self.assertEqual(v["minOSVersion"], "26.0")

    def test_newest_version_first(self):
        self.run_script("0.1.0", 42)
        data = self.run_script("0.2.0", 50)
        self.assertEqual([v["version"] for v in data["apps"][0]["versions"]], ["0.2.0", "0.1.0"])

    def test_same_version_is_replaced_not_duplicated(self):
        self.run_script("0.1.0", 42, size=1000)
        data = self.run_script("0.1.0", 43, size=2000)
        versions = data["apps"][0]["versions"]
        self.assertEqual(len(versions), 1)
        self.assertEqual(versions[0]["buildVersion"], "43")
        self.assertEqual(versions[0]["size"], 2000)

    def test_output_is_valid_json_with_required_keys(self):
        data = self.run_script("0.1.0", 42)
        for key in ("name", "identifier", "apps"):
            self.assertIn(key, data)
        required = {"version", "buildVersion", "date", "downloadURL", "size", "localizedDescription", "minOSVersion"}
        self.assertTrue(required <= set(data["apps"][0]["versions"][0]))

    def test_rerunning_older_version_keeps_newest_first(self):
        self.run_script("0.1.0", 42)
        self.run_script("0.2.0", 50)
        data = self.run_script("0.1.0", 60)
        self.assertEqual([v["version"] for v in data["apps"][0]["versions"]], ["0.2.0", "0.1.0"])

    def test_versions_sorted_semantically_not_lexically(self):
        self.run_script("0.9.0", 1)
        data = self.run_script("0.10.0", 2)
        self.assertEqual([v["version"] for v in data["apps"][0]["versions"]], ["0.10.0", "0.9.0"])

    def test_missing_bundle_id_gives_clear_error(self):
        self.path.write_text(json.dumps({"name": "x", "identifier": "y", "apps": []}), encoding="utf-8")
        r = self.run_raw("0.1.0", 1)
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("com.nowfrog.contentmanager", r.stderr)
        self.assertNotIn("StopIteration", r.stderr)

    def test_tag_matching_version_is_accepted(self):
        data = self.run_script("0.1.0", 1, extra=("--tag", "v0.1.0"))
        self.assertEqual(len(data["apps"][0]["versions"]), 1)

    def test_tag_mismatch_fails_and_leaves_source_untouched(self):
        r = self.run_raw("0.1.0", 1, extra=("--tag", "v0.2.0"))
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("v0.2.0", r.stderr)
        self.assertEqual(json.loads(self.path.read_text(encoding="utf-8")), INITIAL)


if __name__ == "__main__":
    unittest.main()
