#!/usr/bin/env python3
"""Compare two synthetic LAN Audio baseline records without touching a device.

Usage: python scripts/compare_audio_baseline.py baseline.json candidate.json

For a complete sample input, see make_record() in test_compare_audio_baseline.py.
Each record declares schema_version=1, evidence_kind="synthetic", a revision,
and a list of scenarios. Scenario IDs and all test conditions must match between
revisions. Latency arrays contain observations from the same scenario-specific
sampling plan; these are distinct signals, not interchangeable measurements.

Exit 0: candidate passes the synthetic gates below.
Exit 1: stop; a candidate underrun, excess silence, or p95 regression was found.
Exit 2: invalid or incomplete evidence; do not compare or release from it.
This script never grants release approval or claims real-device performance.
"""

import argparse
import json
import math
import sys


CONDITION_FIELDS = (
    "transport",
    "source",
    "sender_profile",
    "receiver_profile",
    "network_profile",
    "output",
    "protocol",
    "codec",
    "mode",
    "receiver_count",
    "sample_plan",
)
MODES = {"ultra_low_latency", "low_latency", "balanced", "high_quality"}
METRICS = (
    "connect_to_audio_ms",
    "reconnect_to_audio_ms",
    "source_to_speaker_ms",
)
MIN_SAMPLES = 30
MIN_DURATION_SEC = 1800
MAX_SILENCE_PER_5S_EXCLUSIVE = 5
MAX_P95_REGRESSION_MS = 5.0
MAX_P95_REGRESSION_RATIO = 0.10


def require_mapping(value, path):
    if not isinstance(value, dict):
        raise ValueError(f"{path} must be an object")
    return value


def require_string(value, path):
    if not isinstance(value, str) or not value.strip():
        raise ValueError(f"{path} must be a nonempty string")
    return value


def require_int(value, path, minimum=0, maximum=None):
    if type(value) is not int or value < minimum or (
        maximum is not None and value > maximum
    ):
        limit = f"{minimum}..{maximum}" if maximum is not None else f">= {minimum}"
        raise ValueError(f"{path} must be an integer {limit}")
    return value


def require_samples(value, path):
    if not isinstance(value, list) or len(value) < MIN_SAMPLES:
        raise ValueError(f"{path} must contain at least {MIN_SAMPLES} samples")
    for sample in value:
        if (
            type(sample) not in (int, float)
            or not 0 <= sample <= sys.float_info.max
        ):
            raise ValueError(f"{path} samples must be finite nonnegative numbers")
    return value


def validate_record(document, label):
    document = require_mapping(document, label)
    require_int(document.get("schema_version"), f"{label}.schema_version", 1, 1)
    if document.get("evidence_kind") != "synthetic":
        raise ValueError(f"{label}.evidence_kind must be synthetic")
    revision = require_string(document.get("revision"), f"{label}.revision")
    scenarios = document.get("scenarios")
    if not isinstance(scenarios, list) or not scenarios:
        raise ValueError(f"{label}.scenarios must be a nonempty list")
    indexed = {}
    transports = set()
    for index, scenario in enumerate(scenarios):
        location = f"{label}.scenarios[{index}]"
        scenario = require_mapping(scenario, location)
        scenario_id = require_string(scenario.get("id"), f"{location}.id")
        if scenario_id in indexed:
            raise ValueError(f"{label} repeats scenario ID {scenario_id!r}")
        conditions = require_mapping(scenario.get("conditions"), f"{location}.conditions")
        if set(conditions) != set(CONDITION_FIELDS):
            missing = sorted(set(CONDITION_FIELDS) - set(conditions))
            extra = sorted(set(conditions) - set(CONDITION_FIELDS))
            raise ValueError(f"{location}.conditions missing={missing} extra={extra}")
        for field in CONDITION_FIELDS:
            path = f"{location}.conditions.{field}"
            if field == "receiver_count":
                require_int(conditions[field], path, 1, 4)
            else:
                require_string(conditions[field], path)
        if conditions["transport"] not in {"wifi", "usb"}:
            raise ValueError(f"{location}.conditions.transport must be wifi or usb")
        if conditions["mode"] not in MODES:
            raise ValueError(f"{location}.conditions.mode is not a known playback mode")
        require_int(scenario.get("duration_sec"), f"{location}.duration_sec", MIN_DURATION_SEC)
        for counter in ("underrun_delta", "silence_fill_delta_max_per_5s"):
            require_int(scenario.get(counter), f"{location}.{counter}")
        latency = require_mapping(scenario.get("latency_ms"), f"{location}.latency_ms")
        if set(latency) != set(METRICS):
            missing = sorted(set(METRICS) - set(latency))
            extra = sorted(set(latency) - set(METRICS))
            raise ValueError(f"{location}.latency_ms missing={missing} extra={extra}")
        for metric in METRICS:
            require_samples(latency[metric], f"{location}.latency_ms.{metric}")
        indexed[scenario_id] = scenario
        transports.add(conditions["transport"])
    if transports != {"wifi", "usb"}:
        raise ValueError(f"{label} needs separate wifi and usb scenarios")
    return revision, indexed


def summarize(samples):
    """Nearest-rank percentiles; keeps exact input observations."""
    values = sorted(samples)
    return {
        f"p{pct}": values[math.ceil(len(values) * pct / 100) - 1]
        for pct in (50, 95, 99)
    }


def compare(baseline, candidate):
    baseline_revision, baseline_scenarios = validate_record(baseline, "baseline")
    candidate_revision, candidate_scenarios = validate_record(candidate, "candidate")
    if baseline_revision == candidate_revision:
        raise ValueError("baseline and candidate must name distinct revisions")
    if baseline_scenarios.keys() != candidate_scenarios.keys():
        missing = sorted(baseline_scenarios.keys() - candidate_scenarios.keys())
        extra = sorted(candidate_scenarios.keys() - baseline_scenarios.keys())
        raise ValueError(f"candidate scenarios do not match: missing={missing} extra={extra}")

    stops = []
    reports = []
    for scenario_id, before in sorted(baseline_scenarios.items()):
        after = candidate_scenarios[scenario_id]
        mismatched = [
            key for key in CONDITION_FIELDS
            if before["conditions"][key] != after["conditions"][key]
        ]
        if mismatched:
            raise ValueError(f"{scenario_id}: conditions differ: {', '.join(mismatched)}")
        if before["duration_sec"] != after["duration_sec"]:
            raise ValueError(f"{scenario_id}: durations differ")
        if after["underrun_delta"] != 0:
            stops.append({"scenario": scenario_id, "reason": "candidate_underrun"})
        if after["silence_fill_delta_max_per_5s"] >= MAX_SILENCE_PER_5S_EXCLUSIVE:
            stops.append({"scenario": scenario_id, "reason": "candidate_silence_fill"})

        latencies = {}
        for metric in METRICS:
            samples_before = before["latency_ms"][metric]
            samples_after = after["latency_ms"][metric]
            if len(samples_before) != len(samples_after):
                raise ValueError(f"{scenario_id}: sample count differs for {metric}")
            before_percentiles = summarize(samples_before)
            after_percentiles = summarize(samples_after)
            delta = after_percentiles["p95"] - before_percentiles["p95"]
            allowed = max(
                MAX_P95_REGRESSION_MS,
                before_percentiles["p95"] * MAX_P95_REGRESSION_RATIO,
            )
            if delta > allowed:
                stops.append({"scenario": scenario_id, "metric": metric, "reason": "p95_regression"})
            latencies[metric] = {
                "samples_per_revision": len(samples_before),
                "baseline": before_percentiles,
                "candidate": after_percentiles,
                "p95_delta_ms": round(delta, 3),
                "p95_allowed_regression_ms": round(allowed, 3),
            }

        reports.append({
            "id": scenario_id,
            "conditions": before["conditions"],
            "duration_sec_per_revision": before["duration_sec"],
            "latency_ms": latencies,
            "counters": {
                field: {"baseline": before[field], "candidate": after[field]}
                for field in ("underrun_delta", "silence_fill_delta_max_per_5s")
            },
        })
    return {
        "schema_version": 1,
        "evidence_kind": "synthetic",
        "physical_device_evidence": False,
        "release_approval": False,
        "baseline_revision": baseline_revision,
        "candidate_revision": candidate_revision,
        "percentile_method": "nearest-rank",
        "decision": "stop" if stops else "synthetic_pass",
        "stop_reasons": stops,
        "scenarios": reports,
    }


def reject_duplicate_json_keys(pairs):
    value = {}
    for key, entry in pairs:
        if key in value:
            raise ValueError(f"duplicate JSON key: {key!r}")
        value[key] = entry
    return value


def read_record(path):
    with open(path, encoding="utf-8") as handle:
        return json.load(handle, object_pairs_hook=reject_duplicate_json_keys)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("baseline")
    parser.add_argument("candidate")
    args = parser.parse_args(argv)
    try:
        report = compare(read_record(args.baseline), read_record(args.candidate))
    except (OSError, ValueError) as error:
        print(f"invalid evidence: {error}", file=sys.stderr)
        return 2
    print(json.dumps(report, ensure_ascii=False, indent=2, allow_nan=False))
    return 1 if report["decision"] == "stop" else 0


if __name__ == "__main__":
    raise SystemExit(main())
