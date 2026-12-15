#!/usr/bin/env bash
# Virtual UDP on an Android emulator, with the actual APK and Linux sender.
# This test is not a physical USB, physical Wi-Fi, or signed package test.
set -euo pipefail
pkg=com.example.lan_audio_android_mvp
serial="${ANDROID_SERIAL:-$(adb get-serialno | tr -d '\r')}"
adb_at=(adb -s "$serial")
apk="${LAN_AUDIO_TEST_APK:-apps/android_flutter/build/app/outputs/flutter-apk/app-debug.apk}"
logs=artifacts/emulator-test
mkdir -p "$logs"
sender_pid=
guest_port=
cleanup() {
  timeout 15s "${adb_at[@]}" logcat -d -v threadtime > "$logs/logcat.txt" 2>&1 || true
  timeout 15s "${adb_at[@]}" shell dumpsys activity activities > "$logs/activities.txt" 2>&1 || true
  pactl list short sink-inputs > "$logs/audio-sink-inputs.txt" 2>&1 || true
  if [[ -n "$guest_port" ]]; then "${adb_at[@]}" emu redir del "udp:$guest_port" >/dev/null 2>&1 || true; fi
  if [[ -n "$sender_pid" ]]; then kill "$sender_pid" 2>/dev/null || true; fi
}
trap cleanup EXIT

"${adb_at[@]}" install -r -g "$apk"
"${adb_at[@]}" reverse --remove-all
[[ -z "$("${adb_at[@]}" reverse --list)" ]]
"${adb_at[@]}" logcat -c
timeout 15s "${adb_at[@]}" shell am start -n "$pkg/.MainActivity" | tee "$logs/start.txt"
started=0
for _ in {1..30}; do
  timeout 10s "${adb_at[@]}" shell dumpsys activity activities > "$logs/start-activity.txt"
  timeout 10s "${adb_at[@]}" logcat -d -v brief -s flutter:I > "$logs/start-flutter.txt"
  if grep -Eq '(topResumedActivity|mResumedActivity).*com[.]example[.]lan_audio_android_mvp/[.]MainActivity' "$logs/start-activity.txt" &&
     grep -Fq 'UI build: audio-console-dark-' "$logs/start-flutter.txt"; then
    started=1
    break
  fi
  sleep 2
done
if [[ "$started" != 1 ]]; then
  echo "Android did not resume MainActivity and initialize the Flutter UI" >&2
  exit 1
fi
timeout 12s "${adb_at[@]}" exec-out screencap -p > "$logs/started.png" || true
RUST_LOG=info target/debug/desktop_headless --audio-source synthetic --no-audio-fallback \
  --data-plane v2_header --codec opus --transport wifi \
  > "$logs/sender.txt" 2>&1 &
sender_pid=$!
ready=0
for _ in {1..20}; do
  kill -0 "$sender_pid"
  if [[ -n "$(ss -Hln 'sport = :39991')" ]]; then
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
debug_broadcast -a lan_audio.debug.START_PLAYBACK --es host 10.0.2.2 \
  --ei ws_port 39991 --ei udp_port 39992 --es transport_mode wifi --es server_name actions-emulator
for _ in {1..40}; do
  "${adb_at[@]}" logcat -d -v brief -s lan_audio_stream:I > "$logs/udp-bind.txt"
  guest_port="$(sed -nE 's/.*udp receiver started localPort=([0-9]+).*/\1/p' "$logs/udp-bind.txt" | tail -n 1)"
  if [[ "$guest_port" =~ ^[0-9]+$ && "$guest_port" -ge 1024 && "$guest_port" -le 65535 ]]; then break; fi
  sleep .5
done
[[ "$guest_port" =~ ^[0-9]+$ && "$guest_port" -ge 1024 && "$guest_port" -le 65535 ]]
"${adb_at[@]}" emu redir add "udp:$guest_port:$guest_port" | tee "$logs/udp-redir.txt"
grep -q '^OK' "$logs/udp-redir.txt"
"${adb_at[@]}" emu redir list
sudo timeout 10s tcpdump -ni lo -c 3 "udp and dst port $guest_port" > "$logs/udp-packets.txt" 2>&1
for attempt in {1..6}; do
  sleep 5
  debug_broadcast -a lan_audio.debug.DUMP_METRICS --es reason "ci_udp_$attempt"
  sleep 1
  "${adb_at[@]}" logcat -d -v threadtime > "$logs/playback.txt"
  if python3 - "$logs/playback.txt" <<'PY'
import re
import sys
from pathlib import Path

log = Path(sys.argv[1]).read_text(errors="replace")
playing = {
    reason for reason, received, written in re.findall(
        r"playback_summary reason=(ci_udp_\d+) playback=playing[^\n]*?"
        r"rx_frames_per_sec=(\d+(?:\.\d+)?) audio_track_write_frames_per_sec=(\d+(?:\.\d+)?)",
        log,
    )
    if float(received) > 0 and float(written) > 0
}
decoded = re.findall(r"decode_summary[^\n]*?produced=([1-9]\d*)[^\n]*?decode_fail_count=0(?:\s|$)", log)
if len(playing) < 2 or len(decoded) < 2:
    sys.exit(1)
print(f"Virtual UDP playback: {len(playing)} active playback samples and {len(decoded)} successful decode intervals")
PY
  then
    pactl list short sink-inputs > "$logs/playback-sink-inputs.txt" 2>&1 || true
    debug_broadcast -a lan_audio.debug.STOP_PLAYBACK
    exit 0
  fi
done
echo "Expected consecutive playback samples and successful decoded frames" >&2
exit 1
