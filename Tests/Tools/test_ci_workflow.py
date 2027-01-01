import re
import unittest
from pathlib import Path

WORKFLOWS = Path(__file__).resolve().parents[2] / ".github" / "workflows"
CONCURRENCY = """concurrency:
  group: ci-${{ github.ref }}
  cancel-in-progress: ${{ !startsWith(github.ref, 'refs/tags/') }}
"""


def job(text, name):
    """The block of one job: from its two-space key to the next one."""
    match = re.search(rf"^  {name}:\n((?:(?:    .*)?\n)*)", text.split("\njobs:\n", 1)[1], re.M)
    assert match, f"job {name} not found"
    return match.group(1)


def job_if(block):
    match = re.search(r"^    if: (.*)$", block, re.M)
    return match.group(1) if match else None


class CIWorkflowTests(unittest.TestCase):
    def setUp(self):
        self.ci = (WORKFLOWS / "ci.yml").read_text(encoding="utf-8")

    def test_superseded_runs_are_cancelled_except_tags(self):
        self.assertIn("\n" + CONCURRENCY, self.ci)

    def test_release_job_unchanged(self):
        release = job(self.ci, "release")
        self.assertEqual(job_if(release), "startsWith(github.ref, 'refs/tags/v')")
        self.assertIn("needs: ipa\n", release)
        self.assertIn("scripts/ci/update-source.py", release)

    def test_unit_always_runs(self):
        self.assertIsNone(job_if(job(self.ci, "unit")))

    def test_ui_runs_on_pull_requests_and_version_tags(self):
        condition = job_if(job(self.ci, "ui"))
        self.assertIn("pull_request", condition)
        self.assertIn("workflow_dispatch", condition)
        self.assertIn("refs/tags/v", condition)

    def test_ipa_needs_both_test_jobs(self):
        ipa = job(self.ci, "ipa")
        self.assertIn("needs: [unit, ui]\n", ipa)
        self.assertEqual(job_if(ipa), "needs.unit.result == 'success' && needs.ui.result == 'success'")

    def test_manual_ipa_has_no_tests(self):
        text = (WORKFLOWS / "test-ipa.yml").read_text(encoding="utf-8")
        self.assertIn("workflow_dispatch", text)
        self.assertNotIn("xcodebuild test", text)
        self.assertIn("ContentManager-test-ipa", text)


if __name__ == "__main__":
    unittest.main()
