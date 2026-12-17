#!/usr/bin/env bash
# Run only on a fresh CI Android emulator; never accepts a physical target.
set -euo pipefail
apk=$(realpath "${1:?usage: test_android_release_upgrade.sh CANDIDATE_X86_64.apk EXPECTED_BASE_CODE EMULATOR_SERIAL}")
base="${2:?expected candidate base build number required}"
serial="${3:?fresh emulator serial required}"
fail() { echo "Android upgrade check: $*" >&2; exit 1; }
[[ -f "$apk" && "$base" =~ ^[1-9][0-9]{0,9}$ && "$serial" =~ ^emulator-[0-9]+$ ]] ||
  fail "missing candidate APK, invalid base build number, or not an emulator serial"
script_dir=$(dirname -- "${BASH_SOURCE[0]}")
code=$(python3 "$script_dir/android_version_code.py" --base-code "$base" --abi x86_64) ||
  fail "invalid x86_64 split version code"
sdk="${ANDROID_SDK_ROOT:-${ANDROID_HOME:?Android SDK required}}"
tools="$sdk/build-tools/35.0.1"
adb="$sdk/platform-tools/adb"
aapt="$tools/aapt"
signer="$tools/apksigner"
package=com.example.lan_audio_android_mvp
cert=4d3fc0d74e62e543e3fd037fa5af922c6a2a2366718b4894d74da87402fdf508
rx() { "$adb" -s "$serial" "$@"; }
prop() { rx shell getprop "$1" | tr -d '\r'; }
qemu_kernel=$(prop ro.kernel.qemu) || fail "cannot read emulator properties"
qemu_boot=$(prop ro.boot.qemu) || fail "cannot read emulator properties"
[[ "$qemu_kernel" == 1 || "$qemu_boot" == 1 ]] || fail "target is not a QEMU emulator"
abi=$(prop ro.product.cpu.abi) || fail "cannot read emulator ABI"
[[ "$abi" == x86_64 ]] || fail "emulator primary ABI is not x86_64"
prior=$(rx shell pm list packages "$package" | tr -d '\r') || fail "cannot check fresh emulator state"
[[ -z "$prior" ]] || fail "emulator must start without LAN Audio installed"
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
tags=(v1.23 v2.0.0-rc.1 v2.0.0)
digests=(
  cf257e33562dc42a7654e95516f12c88ca82e2d6ad73e44eb994debdb14e1280
  da1a39dff8425dbd2152eca290cb2c68afcfece53b9edbe6a2613dcf2cad3c88
  fe64894a7af5dad42105320fe3f64aee9d5fc2ff722142082eab03424bcb4819
)
# Published x86_64 split version codes, not their base build numbers.
codes=(7230 8000 8000)
check_apk() {
  local file="$1" expected="$2" label="$3" info signers
  info=$("$aapt" dump badging "$file") || fail "$label: aapt failed"
  grep -Fq "package: name='$package' versionCode='$expected'" <<< "$info" ||
    fail "$label: package or version mismatch (expected split code $expected)"
  grep -Fxq "native-code: 'x86_64'" <<< "$info" || fail "$label: APK is not a thin x86_64 split"
  signers=$("$signer" verify --print-certs "$file") || fail "$label: APK signature verification failed"
  [[ "$(awk '/^Signer #[0-9]+ certificate SHA-256 digest:/ {print tolower($NF)}' <<< "$signers")" == "$cert" ]] ||
    fail "$label: APK must have exactly the expected release signer"
}
installed_code() {
  rx shell dumpsys package "$package" | tr -d '\r' |
    sed -n 's/^ *versionCode=\([0-9][0-9]*\).*/\1/p' | sed -n '1p'
}
first_install() {
  rx shell dumpsys package "$package" | tr -d '\r' |
    sed -n 's/^ *firstInstallTime=//p' | sed -n '1p'
}
echo "Checking x86_64 candidate (base $base, split $code)"
check_apk "$apk" "$code" candidate
for i in "${!tags[@]}"; do
  tag="${tags[$i]}"
  historical="$dir/$tag.apk"
  old_code="${codes[$i]}"
  ((10#$code > old_code)) || { echo "Candidate $code is not higher than $tag ($old_code)" >&2; exit 1; }
  curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
    --retry 3 --max-time 120 \
    "https://github.com/MengBad/lan-audio/releases/download/$tag/lan-audio-android-x86_64-$tag.apk" \
    --output "$historical"
  printf '%s  %s\n' "${digests[$i]}" "$historical" | sha256sum --check --status ||
    fail "$tag: published APK digest mismatch"
  check_apk "$historical" "$old_code" "$tag"
  rx install "$historical"
  [[ "$(installed_code)" == "$old_code" ]] || fail "$tag: unexpected installed historical version"
  before=$(first_install)
  [[ -n "$before" ]] || fail "$tag: no observed firstInstallTime"
  sleep 2 # ensure that reinstalling would change the observed timestamp
  rx install -r "$apk"
  [[ "$(installed_code)" == "$code" ]] || fail "$tag: unexpected installed candidate version"
  [[ "$(first_install)" == "$before" ]] || fail "$tag: firstInstallTime changed"
  echo "Verified $tag: $old_code -> $code, same package and pinned signer, firstInstallTime retained."
  rx uninstall "$package"
done
