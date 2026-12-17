#!/usr/bin/env bash
# Usage: check_android_split_apk.sh AAPT APK ABI VERSION BASE_BUILD_NUMBER
set -euo pipefail

[[ $# == 5 ]] || { echo "Expected AAPT, APK, ABI, VERSION, and BASE_BUILD_NUMBER" >&2; exit 2; }
aapt=$1
apk=$2
abi=$3
version=$4
base=$5
[[ $base =~ ^[1-9][0-9]*$ && $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 2

# The release upgrade smoke and this packaging check use the same split ABI rule.
script_dir=$(dirname -- "${BASH_SOURCE[0]}")
expected=$(python3 "$script_dir/android_version_code.py" --base-code "$base" --abi "$abi")
# The released v1.23 APKs use base 3230. Do not let v2 break upgrades.
if [[ $version == 2.* && $base -le 3230 ]]; then
  echo "Android build number must exceed v1.23 for in-place upgrades" >&2
  exit 1
fi
badging="$("$aapt" dump badging "$apk")"
if ! grep -Fq "package: name='com.example.lan_audio_android_mvp' versionCode='$expected' versionName='$version'" <<< "$badging" ||
   ! grep -Fxq "native-code: '$abi'" <<< "$badging"; then
  echo "Unexpected package, ABI, or version in $apk (expected $abi, $version, code $expected)" >&2
  exit 1
fi
