from copy import deepcopy
import unittest

from assert_v2_0_1_virtual_evidence import REPO_ID, REQUIRED, TESTED, check_run, validate_diff


def example(run_id):
    path, required = REQUIRED[run_id]
    run = {
        "id": run_id, "path": path, "head_sha": TESTED, "event": "pull_request",
        "status": "completed", "conclusion": "success", "run_attempt": 1,
        "repository": {"id": REPO_ID}, "head_repository": {"id": REPO_ID},
    }
    jobs = [
        {"name": name, "status": "completed", "conclusion": "success", "steps": [
            {"name": step, "status": "completed", "conclusion": "success"} for step in steps
        ]}
        for name, steps in required.items()
    ]
    return run, {"total_count": len(jobs), "jobs": jobs}


class V201VirtualEvidenceTests(unittest.TestCase):
    def test_all_expected_runs_can_be_verified(self):
        for run_id in REQUIRED:
            with self.subTest(run_id=run_id):
                check_run(run_id, *example(run_id))

    def test_changed_provenance_is_rejected(self):
        run_id = 49959640448
        original, jobs = example(run_id)
        for key, value in [
            ("head_sha", "a" * 40), ("head_repository", {"id": 1}), ("repository", {"id": 1}),
            ("path", ".github/workflows/untrusted.yml"), ("event", "push"),
            ("status", "in_progress"), ("conclusion", "cancelled"), ("run_attempt", 2),
        ]:
            with self.subTest(key=key), self.assertRaises(ValueError):
                check_run(run_id, dict(original, **{key: value}), jobs)

    def test_skipped_failed_duplicate_and_incomplete_jobs_are_rejected(self):
        run_id = 49959640448
        run, outcomes = example(run_id)
        for key, value in [("status", "queued"), ("conclusion", "skipped"), ("conclusion", "failure")]:
            jobs = deepcopy(outcomes)
            jobs["jobs"][0][key] = value
            with self.subTest(key=key, value=value), self.assertRaises(ValueError):
                check_run(run_id, run, jobs)
        duplicate = outcomes["jobs"] * 2
        with self.assertRaises(ValueError):
            check_run(run_id, run, {"total_count": 2, "jobs": duplicate})
        with self.assertRaises(ValueError):
            check_run(run_id, run, dict(outcomes, total_count=3))

    def test_required_steps_cannot_be_skipped_or_missing(self):
        run_id = 49959640448
        run, jobs = example(run_id)
        jobs["jobs"][0]["steps"][0]["conclusion"] = "skipped"
        with self.assertRaises(ValueError):
            check_run(run_id, run, jobs)
        jobs["jobs"][0]["steps"] = []
        with self.assertRaises(ValueError):
            check_run(run_id, run, jobs)

    def test_only_explicit_normal_policy_files_can_change(self):
        def change(path, before="100644", after="100644", status="M"):
            return f":{before} {after} {'1'*40} {'2'*40} {status}\0{path}\0".encode()
        validate_diff(b"")
        validate_diff(change(".github/workflows/vnext-release.yml"))
        validate_diff(change("scripts/assert_v2_0_1_virtual_evidence.py", before="000000", status="A"))
        for other in [
            change("apps/android_flutter/lib/main.dart"), change("scripts/test_android_release_upgrade.sh"),
            change(".github/workflows/mdns-android-virtual-wifi.yml"), change("VERSION"),
            change(".github/workflows/vnext-release.yml", after="120000"),
            change(".github/workflows/vnext-release.yml", after="160000"),
            change(".github/workflows/vnext-release.yml", after="100755"),
            change(".github/workflows/vnext-release.yml", after="000000", status="D"),
        ]:
            with self.subTest(change=other), self.assertRaises(ValueError):
                validate_diff(other)
