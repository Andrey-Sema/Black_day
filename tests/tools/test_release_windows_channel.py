"""The Windows channel must not publish without the exact successful main push CI."""
import copy
import importlib.util
import json
import os
from pathlib import Path
import unittest
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("windows_channel", ROOT / "tools/release/windows_channel.py")
channel = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(channel)

SHA = "0123456789abcdef0123456789abcdef01234567"
REPO = "Andrey-Sema/Black_day"
ENV = {"GITHUB_SHA": SHA, "GITHUB_REPOSITORY": REPO, "GITHUB_REF": "refs/heads/main"}
JOBS = (
    "lint", "native", "native-windows", "native-platforms",
    "test (0)", "test (1)", "test (2)",
    "windows (0)", "windows (1)", "windows (2)", "windows (3)",
)


def run(**changes):
    result = dict(id=123, run_number=45, head_sha=SHA, head_branch="main",
                  event="push", path=".github/workflows/ci.yml",
                  status="completed", conclusion="success")
    result.update(changes)
    return result


def jobs(names=JOBS, **changes):
    result = []
    for name in names:
        row = dict(name=name, run_id=123, head_sha=SHA, status="completed", conclusion="success")
        row.update(changes)
        result.append(row)
    return result


def envelope(field, rows):
    return {"total_count": len(rows), field: rows}


class WindowsChannelCiTest(unittest.TestCase):
    def check(self, run_rows=None, job_rows=None, run_payload=None, job_payload=None, env=None):
        run_rows = [run()] if run_rows is None else run_rows
        job_rows = jobs() if job_rows is None else job_rows
        run_payload = envelope("workflow_runs", run_rows) if run_payload is None else run_payload
        job_payload = envelope("jobs", job_rows) if job_payload is None else job_payload
        with patch.dict(os.environ, ENV if env is None else env, clear=True), patch.object(
                channel, "gh", side_effect=[json.dumps(run_payload), json.dumps(job_payload)]) as gh:
            result = channel.require_ci()
            gh.assert_any_call(
                "api", f"repos/{REPO}/actions/workflows/ci.yml/runs?head_sha={SHA}"
                       "&branch=main&event=push&per_page=100"
            )
            gh.assert_any_call("api", f"repos/{REPO}/actions/runs/{result}/jobs?filter=latest&per_page=100")
            return result

    def test_actual_eleven_green_jobs_are_accepted(self):
        self.assertEqual(self.check(), 123)

    def test_all_additional_jobs_must_pass(self):
        self.assertEqual(self.check(job_rows=jobs(JOBS + ("new validation",))), 123)
        rows = jobs(JOBS + ("new validation",))
        rows[-1]["conclusion"] = "failure"
        with self.assertRaisesRegex(RuntimeError, "not completed successfully"):
            self.check(job_rows=rows)

    def test_old_nine_and_missing_job_refused(self):
        for names in (JOBS[:-2], JOBS[:-1]):
            with self.subTest(names=names), self.assertRaisesRegex(RuntimeError, "missing required CI jobs"):
                self.check(job_rows=jobs(names))

    def test_eleven_with_duplicate_name_refused(self):
        with self.assertRaisesRegex(RuntimeError, "wrong or duplicate"):
            self.check(job_rows=jobs(JOBS[:-1] + (JOBS[-2],)))

    def test_duplicate_extra_job_refused(self):
        with self.assertRaisesRegex(RuntimeError, "wrong or duplicate"):
            self.check(job_rows=jobs(JOBS + ("lint",)))

    def test_wrong_run_or_sha_job_refused(self):
        for changes in ({"run_id": 456}, {"head_sha": "a" * 40}):
            rows = jobs()
            rows[-1].update(changes)
            with self.subTest(changes=changes), self.assertRaisesRegex(RuntimeError, "wrong or duplicate"):
                self.check(job_rows=rows)

    def test_any_failed_skipped_pending_or_cancelled_job_refused(self):
        for state in ("failure", "skipped", "cancelled", None):
            rows = jobs()
            rows[-1]["conclusion"] = state
            if state is None:
                rows[-1]["status"] = "in_progress"
            with self.subTest(state=state), self.assertRaisesRegex(RuntimeError, "not completed successfully"):
                self.check(job_rows=rows)

    def test_wrong_push_identity_refused(self):
        for changes in ({"head_branch": "feature/test"}, {"head_sha": "a" * 40},
                        {"event": "pull_request"}, {"path": ".github/workflows/other.yml"}):
            with self.subTest(changes=changes), self.assertRaisesRegex(RuntimeError, "wrong or ambiguous"):
                self.check(run_rows=[run(**changes)])

    def test_latest_run_must_be_green_not_an_older_one(self):
        rows = [run(id=124, run_number=46, conclusion="failure"), run()]
        with self.assertRaisesRegex(RuntimeError, "latest main CI push run 124"):
            self.check(run_rows=rows)
        rows[0].update(status="queued", conclusion=None)
        with self.assertRaisesRegex(RuntimeError, "latest main CI push run 124"):
            self.check(run_rows=rows)
        rows[0].update(status="completed", conclusion="success")
        self.assertEqual(self.check(run_rows=rows, job_rows=jobs(run_id=124)), 124)

    def test_no_run_or_duplicate_runs_refused(self):
        with self.assertRaisesRegex(RuntimeError, "no CI push run"):
            self.check(run_rows=[])
        with self.assertRaisesRegex(RuntimeError, "wrong or ambiguous"):
            self.check(run_rows=[run(), copy.deepcopy(run())])

    def test_truncated_api_collections_refused(self):
        with self.assertRaisesRegex(RuntimeError, "incomplete CI API response"):
            self.check(run_payload={"total_count": 2, "workflow_runs": [run()]})
        with self.assertRaisesRegex(RuntimeError, "incomplete CI API response"):
            self.check(job_payload={"total_count": len(JOBS) + 1, "jobs": jobs()})

    def test_not_official_main_refused_without_api(self):
        for changes in ({"GITHUB_REF": "refs/heads/feature/test"},
                        {"GITHUB_REPOSITORY": "someuser/Black_day"}, {"GITHUB_SHA": "123"}):
            with self.subTest(changes=changes), self.assertRaisesRegex(RuntimeError, "official main"):
                self.check(env={**ENV, **changes})


if __name__ == "__main__":
    unittest.main()
