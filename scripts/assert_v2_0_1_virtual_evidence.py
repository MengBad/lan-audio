#!/usr/bin/env python3
"""Validate the owner's one-version virtual acceptance for v2.0.1 only."""

import argparse
import json
import re
import subprocess


REPO = "MengBad/lan-audio"
REPO_ID = 1208045517
TESTED = "042cbb0f8100028961b16c390de1c557ca18d400"
# Exact files for this policy change. No app, dependency, packaging or test
# runner code may differ, nor may an allowed file be deleted, made executable
# or replaced with a symlink/submodule.
POLICY_ONLY = frozenset([
    ".github/workflows/vnext-release.yml",
    ".github/workflows/v2-0-1-virtual-evidence-check.yml",
    "scripts/assert_v2_0_1_virtual_evidence.py",
    "scripts/test_v2_0_1_virtual_evidence.py",
    "scripts/v2_release_assets.py",
    "scripts/test_v2_release_assets.py",
    "docs/v2_0_1_ui_release.md"
])
# Pinned successful PR #27 runs and exact required jobs/steps in their first
# attempts. Optional experimental macOS jobs are not used as evidence.
REQUIRED = {
    49959640196: (".github/workflows/desktop-quick-report.yml", {"chromium":["Chromium dashboard and quick-report checks"]}),
    49959640137: (".github/workflows/mdns-virtual-lan.yml", {"dns-sd":["Resolve the sender on a separate virtual NIC and verify endpoint reachability"]}),
    49959640448: (".github/workflows/mdns-android-virtual-wifi.yml", {"android-mdns":["Discover and auto-connect over shared virtual Wi-Fi"]}),
    49959640129: (".github/workflows/build-android.yml", {"android-apk":["Flutter Test"],"Install Android app and play audio over virtual ADB":["Boot emulator and run the app"],"Verify signed Android upgrade candidate":["Run exact APK upgrades on a disposable emulator"]}),
    49959640204: (".github/workflows/vnext-sender-ci.yml", {"Sender / Windows x64":["Run protocol and sender tests"],"Sender / Linux x64":["Run protocol and sender tests"]}),
    49959640225: (".github/workflows/vnext-sender-package.yml", {"Package / windows / x64":["Verify v2.0.1 Windows signing policy on actual bytes"],"Package / linux / x64":["Inspect and collect installer or application bundle"]}),
}


def require(value: bool, message: str) -> None:
    if not value:
        raise ValueError(message)


def validate_diff(diff: bytes) -> None:
    if not diff:
        return
    chunks = diff.rstrip(b"\0").split(b"\0")
    require(len(chunks) % 2 == 0, "Malformed Git source comparison")
    for description, raw_path in zip(chunks[::2], chunks[1::2], strict=True):
        path = raw_path.decode("utf-8")
        match = re.fullmatch(rb":(000000|100644) 100644 [0-9a-f]{40} [0-9a-f]{40} ([AM])", description)
        require(match is not None and path in POLICY_ONLY,
                f"Product, test or unexpected file differs from the accepted build: {path}")
        require((match[1] == b"000000") == (match[2] == b"A"),
                f"Unexpected policy file mode or status: {path}")


def compare_source(source: str) -> None:
    require(re.fullmatch(r"[0-9a-f]{40}", source) is not None and source != "0" * 40,
            "Expected a full reviewed source hash")
    subprocess.run(["git", "merge-base", "--is-ancestor", TESTED, source], check=True)
    diff = subprocess.check_output([
        "git", "diff", "--raw", "-z", "--no-renames", "--no-abbrev", TESTED, source, "--"
    ])
    validate_diff(diff)


def successful(record: dict) -> bool:
    return record.get("status") == "completed" and record.get("conclusion") == "success"


def check_run(run_id: int, run: dict, response: dict) -> None:
    workflow, required = REQUIRED[run_id]
    require(
        run.get("id") == run_id and run.get("head_sha") == TESTED
        and run.get("path") == workflow and run.get("run_attempt") == 1
        and run.get("event") == "pull_request" and successful(run)
        and (run.get("repository") or {}).get("id") == REPO_ID
        and (run.get("head_repository") or {}).get("id") == REPO_ID,
        f"Wrong or unsuccessful workflow evidence: {run_id}",
    )
    jobs = response.get("jobs")
    require(isinstance(jobs, list) and len(jobs) == response.get("total_count") and len(jobs) <= 100,
            f"Incomplete jobs in {run_id}")
    for name, steps in required.items():
        entries = [job for job in jobs if job.get("name") == name]
        require(len(entries) == 1 and successful(entries[0]), f"Required job did not pass in {run_id}: {name}")
        for step in steps:
            matches = [item for item in (entries[0].get("steps") or []) if item.get("name") == step]
            require(len(matches) == 1 and successful(matches[0]), f"Required step did not pass in {run_id}: {step}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tag")
    parser.add_argument("source")
    parser.add_argument("repository")
    args = parser.parse_args()
    try:
        require(args.tag == "v2.0.1" and args.repository == REPO, "Virtual evidence is authorized only for this release")
        compare_source(args.source)
        for run_id in REQUIRED:
            def gh(suffix: str) -> dict:
                data = subprocess.check_output(["gh", "api", f"repos/{REPO}/actions/runs/{run_id}{suffix}"])
                return json.loads(data)
            check_run(run_id, gh(""), gh("/attempts/1/jobs?per_page=100"))
            print(f"Verified retained CI evidence: {run_id} at {TESTED}, attempt 1")
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"Virtual release evidence verification failed: {error}\n")


if __name__ == "__main__":
    main()
