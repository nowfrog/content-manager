import json
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts" / "ci" / "ui-shards.py"
PREFIX = "-only-testing:ContentManagerUITests/"
# 5 files, 7 classes.
FILES = {
    "ATests.swift": ["Alpha", "Bravo"],
    "BTests.swift": ["Charlie"],
    "CTests.swift": ["Delta", "Echo"],
    "DTests.swift": ["Foxtrot"],
    "ETests.swift": ["Golf"],
}
CLASSES = sorted(name for names in FILES.values() for name in names)


class UIShardsTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)
        for file, names in FILES.items():
            body = "import XCTest\n" + "".join(f"\nfinal class {n}: XCTestCase {{\n}}\n" for n in names)
            (self.dir / file).write_text(body, encoding="utf-8")
        (self.dir / "Helper.swift").write_text("final class Helper: NSObject {}\n", encoding="utf-8")

    def tearDown(self):
        self.tmp.cleanup()

    def run_script(self, count, directory=None):
        return subprocess.run(
            [sys.executable, str(SCRIPT), "--count", str(count), "--dir", str(directory or self.dir)],
            capture_output=True, text=True, check=True).stdout

    def shards(self, count, directory=None):
        include = json.loads(self.run_script(count, directory))["include"]
        self.assertEqual([s["index"] for s in include], list(range(len(include))))
        result = []
        for shard in include:
            flags = shard["only"].split()
            self.assertTrue(all(f.startswith(PREFIX) for f in flags), flags)
            result.append([f[len(PREFIX):] for f in flags])
        return result

    def test_every_class_in_exactly_one_shard(self):
        shards = self.shards(3)
        self.assertEqual(len(shards), 3)
        self.assertEqual(sorted(n for s in shards for n in s), CLASSES)

    def test_round_robin_by_name(self):
        self.assertEqual(self.shards(3), [CLASSES[0::3], CLASSES[1::3], CLASSES[2::3]])

    def test_deterministic(self):
        self.assertEqual(self.run_script(3), self.run_script(3))

    def test_count_larger_than_classes_gives_no_empty_shard(self):
        shards = self.shards(20)
        self.assertEqual(shards, [[n] for n in CLASSES])

    def test_no_classes_is_an_error(self):
        with tempfile.TemporaryDirectory() as empty:
            with self.assertRaises(subprocess.CalledProcessError):
                self.run_script(3, empty)

    def test_every_real_ui_test_file_is_sharded(self):
        # A test class declared another way would be silently skipped by CI.
        ui = ROOT / "Tests" / "UI"
        sharded = {n for s in self.shards(3, ui) for n in s}
        for file in ui.rglob("*.swift"):
            source = file.read_text(encoding="utf-8")
            if re.search(r"\bfunc test\w*\(", source):
                self.assertEqual(file.parent, ui, f"{file.name} is in a subfolder")
                declared = set(re.findall(r"\bclass (\w+)\s*:", source))
                self.assertTrue(declared and declared <= sharded, f"{file.name}: {declared - sharded}")


if __name__ == "__main__":
    unittest.main()
