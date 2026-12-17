#!/usr/bin/env python3
"""Prepare or verify the v2 Windows/Linux/Android release assets. Never publish."""

import argparse
import hashlib
from pathlib import Path
import re
import shutil


CHECKSUMS = "SHA256SUMS.txt"


def staged_assets(tag: str) -> dict[str, tuple[str, set[str]]]:
    if not re.fullmatch(r"v2\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)", tag):
        raise ValueError("Expected an exact stable v2 tag")
    return {
        "v2-staged-linux-x64": (
            "source-linux-x64.sha", {f"lan-audio-sender-{tag}-linux-x64.deb"}
        ),
        "v2-staged-windows-x64": (
            "source-windows-x64.sha", {f"lan-audio-sender-{tag}-windows-x64-setup.exe"}
        ),
        "v2-staged-android": (
            "source-android.sha",
            {f"lan-audio-android-{abi}-{tag}.apk" for abi in ("arm64-v8a", "armeabi-v7a", "x86_64")},
        ),
    }


def exact_members(directory: Path, expected: set[str]) -> None:
    if directory.is_symlink() or not directory.is_dir():
        raise ValueError(f"Not a regular asset directory: {directory}")
    actual = {entry.name for entry in directory.iterdir()}
    if actual != expected:
        raise ValueError(
            f"Unexpected asset entries in {directory}: "
            f"missing={sorted(expected - actual)}, extra={sorted(actual - expected)}"
        )


def regular_file(path: Path) -> None:
    if path.is_symlink() or not path.is_file() or path.stat().st_size == 0:
        raise ValueError(f"Expected a nonempty regular file: {path}")


def parse_checksums(path: Path, expected: set[str]) -> dict[str, str]:
    regular_file(path)
    measured = {}
    for line in path.read_text(encoding="ascii").splitlines():
        entry = re.fullmatch(r"([0-9a-f]{64})  ([A-Za-z0-9_.-]+)", line)
        if entry is None or entry[2] in measured:
            raise ValueError("Invalid or duplicate checksum entry")
        measured[entry[2]] = entry[1]
    if measured.keys() != expected:
        raise ValueError("Checksums must name exactly the five expected assets")
    return measured


def verify_digest(path: Path, expected_digest: str) -> None:
    regular_file(path)
    with path.open("rb") as data:
        if hashlib.file_digest(data, "sha256").hexdigest() != expected_digest:
            raise ValueError(f"SHA-256 mismatch: {path.name}")


def release_names(tag: str) -> set[str]:
    return set().union(*(names for _, names in staged_assets(tag).values()))


def verify_release_directory(tag: str, directory: Path, approved: Path | None = None) -> None:
    """Require the exact file set and bytes approved in the stage, when supplied."""
    expected = release_names(tag)
    exact_members(directory, expected | {CHECKSUMS})
    checksums = directory / CHECKSUMS
    measured = parse_checksums(checksums, expected)
    if approved is not None:
        verify_release_directory(tag, approved)
        if checksums.read_bytes() != (approved / CHECKSUMS).read_bytes():
            raise ValueError("Downloaded checksum file differs from the approved stage")
    for name, digest in measured.items():
        verify_digest(directory / name, digest)


def prepare_verified_stage(
    tag: str, source: str, staged: Path, evidence_manifest: Path | None, output: Path
) -> None:
    if not re.fullmatch(r"[0-9a-f]{40}", source) or source == "0" * 40:
        raise ValueError("Expected the full reviewed commit SHA")
    layout = staged_assets(tag)
    exact_members(staged, set(layout))
    if evidence_manifest is None:
        if tag != "v2.0.0":
            raise ValueError("The code-review-only path applies to v2.0.0 only")
        measured = {}
    else:
        measured = parse_checksums(evidence_manifest, release_names(tag))
    files = {}
    for name, (marker, assets) in layout.items():
        artifact = staged / name
        exact_members(artifact, assets | {marker})
        marker_file = artifact / marker
        regular_file(marker_file)
        if marker_file.read_text(encoding="ascii").strip() != source:
            raise ValueError(f"Stage source does not match for {name}")
        for asset in assets:
            location = artifact / asset
            if evidence_manifest is None:
                regular_file(location)
                with location.open("rb") as stream:
                    measured[asset] = hashlib.file_digest(stream, "sha256").hexdigest()
            else:
                verify_digest(location, measured[asset])
            files[asset] = location
    output.mkdir()
    for name, source_file in files.items():
        shutil.copyfile(source_file, output / name)
    (output / CHECKSUMS).write_text(
        "".join(f"{digest}  {name}\n" for name, digest in sorted(measured.items())),
        encoding="ascii",
    )
    verify_release_directory(tag, output)


def record_v201_stage_hashes(tag: str, source: str, staged: Path, output: Path) -> None:
    """Record five staged asset hashes for the v2.0.1-only virtual acceptance."""
    if tag != "v2.0.1":
        raise ValueError("This stage evidence manifest applies to v2.0.1 only")
    if not re.fullmatch(r"[0-9a-f]{40}", source) or source == "0" * 40:
        raise ValueError("Expected the full reviewed commit SHA")
    layout = staged_assets(tag)
    exact_members(staged, set(layout))
    measured = {}
    for name, (marker, assets) in layout.items():
        artifact = staged / name
        exact_members(artifact, assets | {marker})
        marker_file = artifact / marker
        regular_file(marker_file)
        if marker_file.read_text(encoding="ascii").strip() != source:
            raise ValueError(f"Stage source does not match for {name}")
        for asset in assets:
            path = artifact / asset
            regular_file(path)
            with path.open("rb") as stream:
                measured[asset] = hashlib.file_digest(stream, "sha256").hexdigest()
    with output.open("x", encoding="ascii") as stream:
        stream.writelines(f"{digest}  {name}\n" for name, digest in sorted(measured.items()))


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    prepare = commands.add_parser("prepare")
    prepare.add_argument("tag")
    prepare.add_argument("source")
    prepare.add_argument("staged", type=Path)
    prepare.add_argument("evidence_manifest", type=Path)
    prepare.add_argument("output", type=Path)
    code_review = commands.add_parser("prepare-code-reviewed-v2-0-0")
    code_review.add_argument("tag")
    code_review.add_argument("source")
    code_review.add_argument("staged", type=Path)
    code_review.add_argument("output", type=Path)
    record = commands.add_parser("record-v2-0-1-stage-hashes")
    record.add_argument("tag")
    record.add_argument("source")
    record.add_argument("staged", type=Path)
    record.add_argument("output", type=Path)
    verify = commands.add_parser("verify")
    verify.add_argument("tag")
    verify.add_argument("directory", type=Path)
    verify.add_argument("--approved", type=Path)
    args = parser.parse_args()
    try:
        if args.command == "prepare":
            prepare_verified_stage(args.tag, args.source, args.staged, args.evidence_manifest, args.output)
        elif args.command == "prepare-code-reviewed-v2-0-0":
            prepare_verified_stage(args.tag, args.source, args.staged, None, args.output)
        elif args.command == "record-v2-0-1-stage-hashes":
            record_v201_stage_hashes(args.tag, args.source, args.staged, args.output)
            print("Recorded the source-matched v2.0.1 staged asset digests")
            return
        else:
            verify_release_directory(args.tag, args.directory, args.approved)
    except (OSError, ValueError) as error:
        parser.exit(1, f"Release asset verification failed: {error}\n")
    print(f"Verified {len(release_names(args.tag))} release assets and {CHECKSUMS}")


if __name__ == "__main__":
    main()
