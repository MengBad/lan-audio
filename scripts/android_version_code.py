#!/usr/bin/env python3
"""Canonical Android versionCode for VERSION and build workflows."""

import argparse
import re

# Google Play rejects codes above this (also below Android's signed int limit).
MAX_VERSION_CODE = 2_100_000_000
_LAST_RC_VERSION_CODE = 8_000
_PART = r"(0|[1-9][0-9]{0,8})"
_VERSION = re.compile(rf"{_PART}\.{_PART}(?:\.{_PART})?")


def android_version_code(version: str) -> int:
    match = _VERSION.fullmatch(version)
    if match is None:
        raise ValueError("expected major.minor or major.minor.patch without leading zeros")
    major, minor, patch = (int(part or "0") for part in match.groups())
    if major < 2:
        # Preserve the original v1 build formula; older published artifacts
        # could set a release-specific build code, so this is not a catalog.
        code = 2_000 + major * 1_000 + minor * 10 + patch
    elif (major, minor, patch) == (2, 0, 0):
        code = 4_000  # Immutable historical artifact.
    else:
        if minor >= 1_000 or patch >= 10_000:
            raise ValueError("current series requires minor < 1000 and patch < 10000")
        code = _LAST_RC_VERSION_CODE + (major - 2) * 10_000_000 + minor * 10_000 + patch
    if not 0 < code <= MAX_VERSION_CODE:
        raise ValueError(f"Android versionCode exceeds supported range: {code}")
    return code


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version")
    args = parser.parse_args()
    try:
        print(android_version_code(args.version))
    except ValueError as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
