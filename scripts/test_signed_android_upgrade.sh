#!/usr/bin/env bash
set -euo pipefail
pkg=com.example.lan_audio_android_mvp
adb_at=(adb -s "${ANDROID_SERIAL:-$(adb get-serialno | tr -d '\r')}")
logs=artifacts/android-upgrade-test
mkdir -p "$logs"
trap 'timeout 15s "${adb_at[@]}" logcat -d -v threadtime > "$logs/logcat.txt" || true' EXIT
"${adb_at[@]}" install -g "$UPGRADE_WORK/stable.apk" | tee "$logs/install.txt"
"${adb_at[@]}" shell dumpsys package "$pkg" > "$logs/before.txt"
grep -Eq 'versionCode=7230([[:space:]]|$)' "$logs/before.txt"

# No uninstall, clear-data, or re-signing is permitted between installs.
"${adb_at[@]}" install -r "$UPGRADE_WORK/candidate.apk" | tee "$logs/upgrade.txt"
"${adb_at[@]}" shell dumpsys package "$pkg" > "$logs/after.txt"
grep -Eq 'versionCode=8000([[:space:]]|$)' "$logs/after.txt"
python3 - "$logs/before.txt" "$logs/after.txt" <<'PY'
import re,sys
from pathlib import Path
pattern=r"(?m)^\s*firstInstallTime=(.+)$"
before,after=[re.search(pattern,Path(p).read_text()) for p in sys.argv[1:]]
assert before and after and before[1]==after[1], "Android first-install time changed or is missing"
PY
"${adb_at[@]}" shell am start -n "$pkg/.MainActivity"
for _ in {1..30}; do
  timeout 10s "${adb_at[@]}" shell dumpsys activity activities > "$logs/activity.txt"
  if grep -Eq '(topResumedActivity|mResumedActivity).*com[.]example[.]lan_audio_android_mvp/[.]MainActivity' "$logs/activity.txt"; then
    echo "Signed x86_64 Android APK upgraded in place: stable 7230 -> candidate 8000, firstInstallTime retained."
    exit 0
  fi
  sleep 2
done
echo 'The upgraded app did not resume' >&2
exit 1
