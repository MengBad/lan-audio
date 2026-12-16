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

# Flutter 3.41's split-per-abi Gradle plugin adds the ABI ID times
# 1000 to the base code. Keep the IDs aligned with the installed v1 APKs.
case "$abi" in
  armeabi-v7a) offset=1000 ;;
  arm64-v8a) offset=2000 ;;
  x86_64) offset=4000 ;;
  *) echo "Unknown Android ABI: $abi" >&2; exit 2 ;;
esac
expected=$((base + offset))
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
