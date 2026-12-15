#!/usr/bin/env bash
# Virtual ADB on an Android emulator, with the actual APK and Linux sender.
# This test is not a physical USB, physical Wi-Fi, or signed package test.
set -euo pipefail
pkg=com.example.lan_audio_android_mvp
serial="${ANDROID_SERIAL:-$(adb get-serialno | tr -d '\r')}"
adb_at=(adb -s "$serial")
apk="${LAN_AUDIO_TEST_APK:-apps/android_flutter/build/app/outputs/flutter-apk/app-debug.apk}"
logs=artifacts/emulator-test
mkdir -p "$logs"
sender_pid=
cleanup() {
  "${adb_at[@]}" logcat -d -v threadtime > "$logs/logcat.txt" 2>&1 || true
  if [[ -n "$sender_pid" ]]; then kill "$sender_pid" 2>/dev/null || true; fi
}
trap cleanup EXIT

"${adb_at[@]}" install -r -g "$apk"
"${adb_at[@]}" logcat -c
"${adb_at[@]}" shell am start -W -n "$pkg/.MainActivity" | tee "$logs/start.txt"
grep -Eq '^Status: ok' "$logs/start.txt"
RUST_LOG=info target/debug/desktop_headless --audio-source synthetic --no-audio-fallback \
  --data-plane v2_header --codec opus --transport usb --adb-serial "$serial" \
  > "$logs/sender.txt" 2>&1 &
sender_pid=$!
ready=0
for _ in {1..20}; do
  kill -0 "$sender_pid"
  reverse="$("${adb_at[@]}" reverse --list)"
  if [[ "$reverse" == *'tcp:39991 tcp:39991'* && "$reverse" == *'tcp:39992 tcp:39992'* ]]; then
    ready=1
    break
  fi
  sleep 1
done
[[ "$ready" == 1 ]]
sleep 2
debug_broadcast() {
  "${adb_at[@]}" shell am broadcast -f 0x10000000 -n "$pkg/.DebugPlaybackReceiver" "$@"
}
debug_broadcast -a lan_audio.debug.START_PLAYBACK --es host 127.0.0.1 \
  --ei ws_port 39991 --ei udp_port 39992 --es transport_mode usb --es server_name actions-emulator
for attempt in {1..6}; do
  sleep 5
  debug_broadcast -a lan_audio.debug.DUMP_METRICS --es reason "ci_usb_$attempt"
  sleep 1
  "${adb_at[@]}" logcat -d -v threadtime > "$logs/playback.txt"
  if python3 - "$logs/playback.txt" <<'PY'
import re
import sys
from pathlib import Path

log = Path(sys.argv[1]).read_text(errors="replace")
playing = {
    reason for reason, received, written in re.findall(
        r"playback_summary reason=(ci_usb_\d+) playback=playing[^\n]*?"
        r"rx_frames_per_sec=(\d+(?:\.\d+)?) audio_track_write_frames_per_sec=(\d+(?:\.\d+)?)",
        log,
    )
    if float(received) > 0 and float(written) > 0
}
decoded = re.findall(r"decode_summary[^\n]*?produced=([1-9]\d*)[^\n]*?decode_fail_count=0(?:\s|$)", log)
if len(playing) < 2 or len(decoded) < 2:
    sys.exit(1)
print(f"Virtual ADB playback: {len(playing)} active playback samples and {len(decoded)} successful decode intervals")
PY
  then
    debug_broadcast -a lan_audio.debug.STOP_PLAYBACK
    exit 0
  fi
done
echo "Expected consecutive playback samples and successful decoded frames" >&2
exit 1
