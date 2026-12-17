"""Offline regression fixtures. Do not use to produce release evidence."""

import hashlib
from pathlib import Path
import shutil
import tempfile
import unittest

import v2_release_assets as assets


TAG = "v2.0.0"
SOURCE = "1" * 40
LINUX = "lan-audio-sender-v2.0.0-linux-x64.deb"
WINDOWS = "lan-audio-sender-v2.0.0-windows-x64-setup.exe"
ANDROID = {
    "lan-audio-android-arm64-v8a-v2.0.0.apk",
    "lan-audio-android-armeabi-v7a-v2.0.0.apk",
    "lan-audio-android-x86_64-v2.0.0.apk",
}
EXPECTED = {LINUX, WINDOWS} | ANDROID


def write_manifest(paths: list[Path], manifest: Path) -> None:
    manifest.write_text(
        "".join(
            f"{hashlib.sha256(path.read_bytes()).hexdigest()}  {path.name}\n"
            for path in sorted(paths, key=lambda p: p.name)
        ),
        encoding="ascii",
    )


class ReleaseAssetsTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.staged = self.root / "staged"
        self.staged.mkdir()
        self.evidence = self.root / "evidence.sha256"
        self.approved = self.root / "approved"
        self.draft = self.root / "draft"
        files = []
        for directory, marker, names in (
            ("v2-staged-linux-x64", "source-linux-x64.sha", {LINUX}),
            ("v2-staged-windows-x64", "source-windows-x64.sha", {WINDOWS}),
            ("v2-staged-android", "source-android.sha", ANDROID),
        ):
            entry = self.staged / directory
            entry.mkdir()
            (entry / marker).write_text(f"{SOURCE}\n", encoding="ascii")
            for name in names:
                path = entry / name
                path.write_bytes(f"offline test fixture: {name}".encode("ascii"))
                files.append(path)
        write_manifest(files, self.evidence)

    def prepare(self):
        assets.prepare_verified_stage(TAG, SOURCE, self.staged, self.evidence, self.approved)
        shutil.copytree(self.approved, self.draft)

    def verify_draft(self):
        assets.verify_release_directory(TAG, self.draft, self.approved)

    def test_exact_six_member_roundtrip(self):
        self.prepare()
        self.assertEqual({path.name for path in self.draft.iterdir()}, EXPECTED | {"SHA256SUMS.txt"})
        self.verify_draft()

    def test_missing_draft_member_rejected(self):
        self.prepare()
        (self.draft / LINUX).unlink()
        with self.assertRaisesRegex(ValueError, "missing="):
            self.verify_draft()

    def test_extra_or_historical_macos_members_rejected(self):
        self.prepare()
        for arch in ("arm64", "x64"):
            (self.draft / f"lan-audio-sender-v2.0.0-macos-{arch}-app.zip").write_bytes(b"unexpected")
        with self.assertRaisesRegex(ValueError, "extra="):
            self.verify_draft()

    def test_same_count_substitution_rejected(self):
        self.prepare()
        (self.draft / LINUX).rename(self.draft / "different.deb")
        with self.assertRaisesRegex(ValueError, "missing=.*extra="):
            self.verify_draft()

    def test_changed_payload_rejected(self):
        self.prepare()
        (self.draft / WINDOWS).write_bytes(b"changed")
        with self.assertRaisesRegex(ValueError, "SHA-256 mismatch"):
            self.verify_draft()

    def test_changed_payload_with_rewritten_checksums_rejected(self):
        self.prepare()
        (self.draft / WINDOWS).write_bytes(b"changed")
        write_manifest([self.draft / name for name in EXPECTED], self.draft / assets.CHECKSUMS)
        with self.assertRaisesRegex(ValueError, "differs from the approved stage"):
            self.verify_draft()

    def test_duplicate_checksum_entry_rejected(self):
        self.prepare()
        manifest = self.draft / assets.CHECKSUMS
        with manifest.open("a", encoding="ascii") as stream:
            stream.write(f"{'a' * 64}  {WINDOWS}\n")
        with self.assertRaisesRegex(ValueError, "duplicate"):
            self.verify_draft()

    def test_extra_directory_rejected(self):
        self.prepare()
        (self.draft / "extra").mkdir()
        with self.assertRaisesRegex(ValueError, "extra="):
            self.verify_draft()

    def test_symlink_to_approved_asset_rejected(self):
        self.prepare()
        (self.draft / LINUX).unlink()
        (self.draft / LINUX).symlink_to(self.approved / LINUX)
        with self.assertRaisesRegex(ValueError, "nonempty regular file"):
            self.verify_draft()

    def test_stage_source_mismatch_rejected_before_output_created(self):
        (self.staged / "v2-staged-linux-x64" / "source-linux-x64.sha").write_text("bad", encoding="ascii")
        with self.assertRaisesRegex(ValueError, "Stage source does not match"):
            self.prepare()
        self.assertFalse(self.approved.exists())

    def test_stage_payload_mismatch_rejected_before_output_created(self):
        (self.staged / "v2-staged-windows-x64" / WINDOWS).write_bytes(b"changed")
        with self.assertRaisesRegex(ValueError, "SHA-256 mismatch"):
            self.prepare()
        self.assertFalse(self.approved.exists())

    def test_stage_extra_member_rejected(self):
        (self.staged / "v2-staged-android" / "extra.apk").write_bytes(b"unexpected")
        with self.assertRaisesRegex(ValueError, "extra="):
            self.prepare()

    def test_incomplete_evidence_manifest_rejected(self):
        self.evidence.write_text(f"{'a' * 64}  {WINDOWS}\n", encoding="ascii")
        with self.assertRaisesRegex(ValueError, "exactly the five"):
            self.prepare()

    def test_v201_manifest_keeps_stage_hash_checks_and_is_version_scoped(self):
        tag = "v2.0.1"
        with self.assertRaisesRegex(ValueError, "v2.0.1 only"):
            assets.record_v201_stage_hashes(TAG, SOURCE, self.staged, self.root / "manifest")
        for path in self.staged.glob("*/*"):
            if TAG in path.name:
                path.rename(path.with_name(path.name.replace(TAG, tag)))
        stage_manifest = self.root / "v201.sha256"
        assets.record_v201_stage_hashes(tag, SOURCE, self.staged, stage_manifest)
        self.assertEqual(set(assets.parse_checksums(stage_manifest, assets.release_names(tag))),
                         assets.release_names(tag))
        with self.assertRaises(FileExistsError):
            assets.record_v201_stage_hashes(tag, SOURCE, self.staged, stage_manifest)
        with self.assertRaisesRegex(ValueError, "code-review-only path"):
            assets.prepare_verified_stage(tag, SOURCE, self.staged, None, self.approved)
        altered = self.staged / "v2-staged-linux-x64" / LINUX.replace(TAG, tag)
        altered.write_bytes(b"changed after recording")
        with self.assertRaisesRegex(ValueError, "SHA-256 mismatch"):
            assets.prepare_verified_stage(tag, SOURCE, self.staged, stage_manifest, self.approved)

    def test_prerelease_uses_a_different_process(self):
        with self.assertRaisesRegex(ValueError, "exact stable"):
            assets.release_names("v2.0.0-rc.1")


if __name__ == "__main__":
    unittest.main()
