# Release Policy

## Current Release State

- Latest shipped release: `v1.23`
- Current version (short version): `2.0.1`
- Candidate state: unreleased; new evidence required before publishing
- Tracked gate decision for the latest shipped release: `allow_release` (historical; does not apply to v2.0.0)
- FORCE_RELEASE: `false` (set `FORCE_RELEASE=true` or pass `-ForceRelease` to `scripts/release.ps1`; only manual acceptance fields are overridden and recorded as `human_override` in `artifacts/release/acceptance_gate.json`; validation, packaging, CI, blocking codes and rollback-contract checks still run)
- Main path: `windows_loopback + v2_header + opus`
- Rollback path: `legacy_las1 + pcm16`

Release decisions are artifact-driven. The source of truth is:

- `artifacts/release/acceptance_gate.json`
- `artifacts/release/device_acceptance.json`

## Version Source

The single version source is the repository root `VERSION` file.

Rules:

- short version: `major.minor` or `major.minor.patch`
- git tag: `v<major.minor>` or `v<major.minor.patch>`
- Rust/Tauri semver: `<major.minor>.0` or `<major.minor.patch>`
- Android `versionCode`: derive it from `VERSION` with `python3 scripts/android_version_code.py <version>` (Python 3; an omitted patch is zero). The original v1 build formula and historical v2.0.0 code (4000) are preserved. From v2.0.1 onward use `8000 + (major - 2) * 10000000 + minor * 10000 + patch` (minor < 1000, patch < 10000, code ≤ 2100000000). Thus v2.0.1 uses 8001, above the published v1.23 (7230) and v2.0.0-rc.1 (8000); all subsequent supported stable versions increase.

## Required Local Validation

Use:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\validate_local.ps1
```

This runs:

1. `scripts/check_version_sync.ps1`
2. `cargo fmt --all -- --check`
3. `cargo check`
4. `cargo test -p lan_audio_protocol -p lan_audio_server`
5. `cargo check -p lan_audio_desktop`
6. `flutter analyze`
7. `flutter test`
8. `android/gradlew.bat assembleDebug`

Before tagging, `scripts/assert_release_gate.ps1` must also pass. Both checks run in CI (`.github/workflows/ci.yml`, job `version-sync`).

## Packaging

Use:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\package_release.ps1 -Clean
```

Outputs:

- `dist/release/android/`
- `dist/release/windows/`
- `dist/release/SHA256SUMS.txt`

`package_release.ps1` is allowed to build artifacts only when the non-artifact gate fields already pass. After a successful package run it updates local artifact-presence fields in the tracked gate file.

## Release Entry

Use:

```powershell
 powershell -ExecutionPolicy Bypass -File .\scripts\release.ps1 -Version <major.minor-or-patch>
```

The release flow:

1. asserts the release gate
2. validates the local workspace
3. bumps version metadata
4. packages local release artifacts
5. commits release-tracked files
6. creates the git tag
7. pushes branch and tag
8. lets GitHub Actions publish the GitHub Release

`.github/workflows/release.yml` is intentionally tag-driven:

- `push.tags` is the normal publish path after `scripts/release.ps1`
- `workflow_dispatch` only accepts an existing tag and is meant for rebuild/re-publish scenarios
- manual dispatch can add release-note sections for:
  - fix summary
  - verified scope
  - known limitations
- the workflow must verify `VERSION` matches the requested tag before it publishes artifacts

## Conditions To Release

A release is allowed only when all of the following are true:

- `release_decision = allow_release`
- local validation has passed
- rewrite validation has passed
- device acceptance has passed
- rollback verification has passed
- Android release APKs are present
- Windows release EXE is present
- there are no critical bugs
- there are no blocking failure codes

## v1.7 Release Record (historical)

`v1.7` is a standard release, not a FORCE_RELEASE.

- Date: `2026-05-10`
- Theme 1 gate: passed
- Theme 2 gate: passed
- Theme 3 gate: passed
- Theme 4 gate: passed
- Latency probe: `low_latency p95=64ms`, `balanced p95=185ms`, `high_quality p95=505ms`
- Known issue: desktop per-device disconnect command is deferred to v1.8.
- Required release assets:
  - `lan-audio-android-arm64-v8a-v1.7.apk`
  - `lan-audio-android-armeabi-v7a-v1.7.apk`
  - `lan-audio-android-x86_64-v1.7.apk`
  - `lan-audio-desktop-v1.7.exe`
  - `SHA256SUMS.txt`

## v1.7.1 Patch Release Record

`v1.7.1` is a standard patch release for the v1.7 line, not a FORCE_RELEASE.

- Date: `2026-05-11`
- Scope: update-check correctness and release pipeline hardening.
- Fixed update checker GitHub API owner/repo: `MengBad/lan-audio`.
- Android update checks run on `Dispatchers.IO` and return results to `Dispatchers.Main`.
- Desktop manual update checks use the asynchronous/non-blocking path.
- Android release signing in GitHub Actions uses the fixed keystore-backed `local.properties` contract.
- Required release assets:
  - `lan-audio-android-arm64-v8a-v1.7.1.apk`
  - `lan-audio-android-armeabi-v7a-v1.7.1.apk`
  - `lan-audio-android-x86_64-v1.7.1.apk`
  - `lan-audio-desktop-v1.7.1.exe`
  - `SHA256SUMS.txt`

## v1.7.2 Patch Release Record

`v1.7.2` is a standard patch release for the v1.7 line, not a FORCE_RELEASE.

- Date: `2026-05-11`
- Scope: Android UI entry regression after merging v1.7 into main.
- Restored Audio Console Dark as the production Android UI shell.
- Preserved v1.7 feature logic: mDNS discovery, smart reconnect, history/favorites, EQ, and loudness normalization.
- Added an app-entry smoke test and merge validation checklist to prevent another hidden UI-entry rollback.
- Required release assets:
  - `lan-audio-android-arm64-v8a-v1.7.2.apk`
  - `lan-audio-android-armeabi-v7a-v1.7.2.apk`
  - `lan-audio-android-x86_64-v1.7.2.apk`
  - `lan-audio-desktop-v1.7.2.exe`
  - `SHA256SUMS.txt`

## Rollback Rule

The release process must not weaken or hide the rollback path.

Maintained rollback path:

- `legacy_las1 + pcm16`

Rollback verification depends on:

```powershell
cargo run -p lan_audio_server --bin desktop_headless -- --audio-source synthetic --force-rollback
```

This must produce evidence showing:

- `active_data_plane = legacy_las1`
- `codec = pcm16`
- `rollback_state = active`

## Release Notes Minimum Content

Release notes should include:

- current Protocol v2 / v3 status
- codec status (opus default, pcm16 rollback, pcm24 capability-gated)
- MediaSession / update-detection status and verified / unverified scope
- default main path
- rollback path
- latency probe values
- shipped feature list for the tagged version
- verified scope
- known limitations
- APK signing note
- rollback method
