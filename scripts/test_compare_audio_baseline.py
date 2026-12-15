"""Synthetic-only fixtures and regression tests for compare_audio_baseline.py."""

import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

from compare_audio_baseline import compare


def make_record(revision, offset=0):
    def make_scenario(transport):
        values = range(30)
        return {
            "id": f"{transport}-balanced",
            "conditions": {
                "transport": transport,
                "source": "synthetic",
                "sender_profile": "fake-win-host",
                "receiver_profile": "fake-android",
                "network_profile": f"fake-{transport}-clean",
                "output": "fake-speaker",
                "protocol": "v2_header",
                "codec": "opus",
                "mode": "balanced",
                "receiver_count": 1,
                "sample_plan": "synthetic-30-per-signal",
            },
            "duration_sec": 1800,
            "underrun_delta": 0,
            "silence_fill_delta_max_per_5s": 0,
            "latency_ms": {
                "connect_to_audio_ms": [400 + n + offset for n in values],
                "reconnect_to_audio_ms": [600 + n + offset for n in values],
                "source_to_speaker_ms": [45 + n + offset for n in values],
            },
        }

    return {
        "schema_version": 1,
        "evidence_kind": "synthetic",
        "revision": revision,
        "scenarios": [make_scenario("wifi"), make_scenario("usb")],
    }


class BaselineComparisonTest(unittest.TestCase):
    def setUp(self):
        self.before = make_record("mock-base")
        self.after = make_record("mock-candidate", -2)

    def test_pass_and_nearest_rank_percentiles(self):
        report = compare(self.before, self.after)
        self.assertFalse(report["physical_device_evidence"])
        self.assertFalse(report["release_approval"])
        self.assertEqual(report["decision"], "synthetic_pass")
        self.assertEqual(report["stop_reasons"], [])
        self.assertEqual(len(report["scenarios"]), 2)
        latency = report["scenarios"][0]["latency_ms"]
        self.assertEqual(latency["source_to_speaker_ms"]["baseline"], {"p50": 59, "p95": 73, "p99": 74})
        self.assertEqual(latency["reconnect_to_audio_ms"]["candidate"]["p95"], 626)
        self.assertEqual(latency["connect_to_audio_ms"]["p95_delta_ms"], -2)

    def test_stops_on_latency_regression_underrun_and_silence(self):
        self.after["scenarios"][0].update(underrun_delta=1, silence_fill_delta_max_per_5s=5)
        self.after["scenarios"][0]["latency_ms"]["source_to_speaker_ms"] = [200] * 30
        report = compare(self.before, self.after)
        self.assertEqual(report["decision"], "stop")
        self.assertEqual(
            {entry["reason"] for entry in report["stop_reasons"]},
            {"candidate_underrun", "candidate_silence_fill", "p95_regression"},
        )

    def test_rejects_different_transport_conditions(self):
        self.after["scenarios"][1]["conditions"]["output"] = "other-speaker"
        with self.assertRaisesRegex(ValueError, "conditions differ: output"):
            compare(self.before, self.after)

    def test_rejects_missing_transport_and_missing_pair(self):
        del self.after["scenarios"][0]
        with self.assertRaisesRegex(ValueError, "separate wifi and usb"):
            compare(self.before, self.after)
        self.after = make_record("mock-candidate")
        self.after["scenarios"][0]["id"] = "wifi-unmatched"
        with self.assertRaisesRegex(ValueError, "missing=.*wifi-balanced"):
            compare(self.before, self.after)

    def test_rejects_missing_signals_and_truncated_samples(self):
        latency = self.after["scenarios"][0]["latency_ms"]
        del latency["source_to_speaker_ms"]
        with self.assertRaisesRegex(ValueError, "missing=.*source_to_speaker_ms"):
            compare(self.before, self.after)
        latency["source_to_speaker_ms"] = [45] * 29
        with self.assertRaisesRegex(ValueError, "at least 30 samples"):
            compare(self.before, self.after)
        latency["source_to_speaker_ms"] = [45] * 31
        with self.assertRaisesRegex(ValueError, "sample count differs"):
            compare(self.before, self.after)

    def test_rejects_missing_short_and_unequal_durations(self):
        scenario = self.after["scenarios"][0]
        del scenario["duration_sec"]
        with self.assertRaisesRegex(ValueError, "duration_sec"):
            compare(self.before, self.after)
        scenario["duration_sec"] = 1799
        with self.assertRaisesRegex(ValueError, ">= 1800"):
            compare(self.before, self.after)
        scenario["duration_sec"] = 1801
        with self.assertRaisesRegex(ValueError, "durations differ"):
            compare(self.before, self.after)

    def test_rejects_real_device_evidence_and_nonfinite_samples(self):
        self.after["evidence_kind"] = "physical"
        with self.assertRaisesRegex(ValueError, "evidence_kind must be synthetic"):
            compare(self.before, self.after)
        self.after["evidence_kind"] = "synthetic"
        self.after["scenarios"][0]["latency_ms"]["connect_to_audio_ms"][0] = float("nan")
        with self.assertRaisesRegex(ValueError, "finite nonnegative"):
            compare(self.before, self.after)

    def test_cli_exit_codes_and_no_partial_output_for_invalid_evidence(self):
        script = Path(__file__).with_name("compare_audio_baseline.py")
        with tempfile.TemporaryDirectory() as directory:
            before = Path(directory) / "before.json"
            after = Path(directory) / "after.json"
            before.write_text(json.dumps(self.before), encoding="utf-8")

            def run_candidate():
                return subprocess.run(
                    [sys.executable, str(script), str(before), str(after)],
                    capture_output=True, text=True, check=False,
                )

            after.write_text(json.dumps(self.after), encoding="utf-8")
            result = run_candidate()
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(json.loads(result.stdout)["decision"], "synthetic_pass")

            self.after["scenarios"][0]["underrun_delta"] = 1
            after.write_text(json.dumps(self.after), encoding="utf-8")
            result = run_candidate()
            self.assertEqual(result.returncode, 1, result.stderr)
            self.assertEqual(json.loads(result.stdout)["decision"], "stop")

            after.write_text('{"revision":"one","revision":"two"}', encoding="utf-8")
            result = run_candidate()
            self.assertEqual(result.returncode, 2, result.stderr)
            self.assertIn("duplicate JSON key", result.stderr)
            self.assertEqual(result.stdout, "")


if __name__ == "__main__":
    unittest.main()
