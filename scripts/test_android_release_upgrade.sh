#!/usr/bin/env bash
# Run only on a fresh CI Android emulator; never accepts a physical target.
set -euo pipefail
apk=$(realpath "${1:?usage: test_android_release_upgrade.sh CANDIDATE_X86_64.apk EXPECTED_CODE EMULATOR_SERIAL}")
code="${2:?expected candidate version code required}"
serial="${3:?fresh emulator serial required}"
[[ -f "$apk" && "$code" =~ ^[0-9]{1,10}$ && "$serial" =~ ^emulator-[0-9]+$ ]]
sdk="${ANDROID_SDK_ROOT:-${ANDROID_HOME:?Android SDK required}}"
tools="$sdk/build-tools/35.0.1"
adb="$sdk/platform-tools/adb"
aapt="$tools/aapt"
signer="$tools/apksigner"
package=com.example.lan_audio_android_mvp
cert=4d3fc0d74e62e543e3fd037fa5af922c6a2a2366718b4894d74da87402fdf508
rx() { "$adb" -s "$serial" "$@"; }
[[ "$(rx shell getprop ro.kernel.qemu | tr -d '\r')" == 1 ]]
[[ "$(rx shell getprop ro.product.cpu.abi | tr -d '\r')" == x86_64 ]]
[[ -z "$(rx shell pm list packages "$package" | tr -d '\r')" ]] ||
    { echo 'Emulator must start without LAN Audio installed.' >&2; exit 1; }
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
tags=(v1.23 v2.0.0-rc.1 v2.0.0)
digests=(
  cf257e33562dc42a7654e95516f12c88ca82e2d6ad73e44eb994debdb14e1280
  da1a39dff8425dbd2152eca290cb2c68afcfece53b9edbe6a2613dcf2cad3c88
  fe64894a7af5dad42105320fe3f64aee9d5fc2ff722142082eab03424bcb4819
)
codes=(7230 8000 4000)
check_apk() {
  local file="$1" expected="$2" info signers
  info=$("$aapt" dump badging "$file")
  grep -Fq "package: name='$package' versionCode='$expected'" <<< "$info"
  grep -Eq "^native-code:.*'x86_64'" <<< "$info"
  signers=$("$signer" verify --print-certs "$file")
  [[ "$(awk '/^Signer #[0-9]+ certificate SHA-256 digest:/ {print tolower($NF)}' <<< "$signers")" == "$cert" ]]
}
installed_code() {
  rx shell dumpsys package "$package" | tr -d '\r' |
    sed -n 's/^ *versionCode=\([0-9][0-9]*\).*/\1/p' | sed -n '1p'
}
first_install() {
  rx shell dumpsys package "$package" | tr -d '\r' |
    sed -n 's/^ *firstInstallTime=//p' | sed -n '1p'
}
check_apk "$apk" "$code"
for i in "${!tags[@]}"; do
  tag="${tags[$i]}"
  historical="$dir/$tag.apk"
  old_code="${codes[$i]}"
  ((10#$code > old_code)) || { echo "Candidate $code is not higher than $tag ($old_code)" >&2; exit 1; }
  curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
    --retry 3 --max-time 120 \
    "https://github.com/MengBad/lan-audio/releases/download/$tag/lan-audio-android-x86_64-$tag.apk" \
    --output "$historical"
  printf '%s  %s\n' "${digests[$i]}" "$historical" | sha256sum --check --status
  check_apk "$historical" "$old_code"
  rx install "$historical"
  [[ "$(installed_code)" == "$old_code" ]]
  before=$(first_install)
  [[ -n "$before" ]]
  sleep 2 # ensure that reinstalling would change the observed timestamp
  rx install -r "$apk"
  [[ "$(installed_code)" == "$code" ]]
  [[ "$(first_install)" == "$before" ]]
  echo "Verified $tag: $old_code -> $code, same package and pinned signer, firstInstallTime retained."
  rx uninstall "$package"
done
