#!/usr/bin/env python3
"""Fail closed unless GitHub reports the approved v2 production policy."""

import argparse
import json
from pathlib import Path


def assert_v2_production_environment(ref: str, environment: dict, policies: dict) -> None:
    if ref != "refs/heads/main":
        raise ValueError("The v2 formal release workflow must run from the main branch")
    if not isinstance(environment, dict) or environment.get("name") != "v2-production":
        raise ValueError("Configure the v2-production environment before running publish")

    rules = environment.get("protection_rules")
    if not isinstance(rules, list) or not any(
        isinstance(rule, dict)
        and rule.get("type") == "required_reviewers"
        and isinstance(rule.get("reviewers"), list)
        and any(
            isinstance(entry, dict)
            and entry.get("type") in ("User", "Team")
            and isinstance(entry.get("reviewer"), dict)
            and type(entry["reviewer"].get("id")) is int
            and entry["reviewer"]["id"] > 0
            for entry in rule["reviewers"]
        )
        for rule in rules
    ):
        raise ValueError("v2-production must require at least one deployment reviewer")

    deployment = environment.get("deployment_branch_policy")
    if (
        not isinstance(deployment, dict)
        or deployment.get("custom_branch_policies") is not True
        or deployment.get("protected_branches") is not False
    ):
        raise ValueError("v2-production must use a custom main-only deployment branch policy")

    if (
        not isinstance(policies, dict)
        or type(policies.get("total_count")) is not int
        or policies["total_count"] != 1
        or not isinstance(policies.get("branch_policies"), list)
        or len(policies["branch_policies"]) != 1
        or not isinstance(policies["branch_policies"][0], dict)
        or policies["branch_policies"][0].get("name") != "main"
        or policies["branch_policies"][0].get("type") != "branch"
    ):
        raise ValueError("v2-production must permit exactly the branch main and no tag or wildcard")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ref")
    parser.add_argument("environment_json", type=Path)
    parser.add_argument("policies_json", type=Path)
    args = parser.parse_args()
    try:
        assert_v2_production_environment(
            args.ref,
            json.loads(args.environment_json.read_bytes()),
            json.loads(args.policies_json.read_bytes()),
        )
    except (OSError, ValueError) as error:
        parser.exit(1, f"Cannot verify v2 production deployment protection: {error}\n")
    print("Verified main-only v2-production environment with a required reviewer")


if __name__ == "__main__":
    main()
