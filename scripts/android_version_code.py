#!/usr/bin/env python3
"""Canonical Android versionCode for VERSION and build workflows."""

import argparse
import re

# Google Play rejects codes above this (also below Android's signed int limit).
MAX_VERSION_CODE = 2_100_000_000
_LAST_RC_BASE_CODE = 8_000
# Flutter split-per-abi adds the published ABI ID times 1000 to the base.
SPLIT_ABI_OFFSETS = {"armeabi-v7a": 1_000, "arm64-v8a": 2_000, "x86_64": 4_000}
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
        code = _LAST_RC_BASE_CODE + (major - 2) * 10_000_000 + minor * 10_000 + patch
    if not 0 < code <= MAX_VERSION_CODE:
        raise ValueError(f"Android versionCode exceeds supported range: {code}")
    return code


def android_split_version_code(base: int, abi: str) -> int:
    if abi not in SPLIT_ABI_OFFSETS:
        raise ValueError(f"unknown Android ABI: {abi}")
    code = base + SPLIT_ABI_OFFSETS[abi]
    if not 0 < base < code <= MAX_VERSION_CODE:
        raise ValueError(f"Android split versionCode exceeds supported range: {code}")
    return code


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("version", nargs="?")
    source.add_argument("--base-code", type=int)
    parser.add_argument("--abi", choices=SPLIT_ABI_OFFSETS)
    args = parser.parse_args()
    try:
        if args.base_code is not None:
            if not args.abi:
                parser.error("--base-code requires --abi")
            code = android_split_version_code(args.base_code, args.abi)
        else:
            code = android_version_code(args.version)
            if args.abi:
                code = android_split_version_code(code, args.abi)
        print(code)
    except ValueError as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
