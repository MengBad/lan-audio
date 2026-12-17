#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
sdk="${ANDROID_SDK_ROOT:-${ANDROID_HOME:?Android SDK required}}"
emu="$sdk/emulator/emulator"
adb="$sdk/platform-tools/adb"
image='system-images;android-34;google_apis;x86_64'
bt="$sdk/build-tools/35.0.0"
jar="$sdk/platforms/android-35/android.jar"
if [[ ! -x "$emu" ]]; then echo "Android emulator executable missing: $emu" >&2; exit 1; fi
if ! banner="$("$emu" -version 2>&1)"; then
    printf '%s\n' "$banner" >&2
    ldd "$sdk/emulator/qemu/linux-x86_64/qemu-system-x86_64" >&2 || true
    exit 1
fi
printf '%s\n' "$banner"
version="$(sed -n 's/.*Android emulator version \([0-9][0-9.]*\).*/\1/p' <<< "$banner")"
if [[ -z "$version" || "$(printf '%s\n' 36.5 "$version" | sort -V | head -n1)" != 36.5 ]]; then
    echo "Shared Wi-Fi NSD requires Android Emulator >=36.5; found ${version:-unknown}" >&2
    exit 1
fi
[[ -r /dev/kvm && -w /dev/kvm ]] || { echo "KVM not available for current runner" >&2; exit 1; }
if [[ "${1:-}" == "--check-runner" ]]; then exit 0; fi
apk="$(realpath "${1:?usage: check_mdns_android_wifi.sh receiver.apk}")"
trap 'printf "Android Wi-Fi fixture stopped at script line %s (exit %s)\n" "$LINENO" "$?" >&2' ERR
rx=emulator-5554
tx=emulator-5556
for serial in "$rx" "$tx"; do
    if "$adb" devices | grep -q "^${serial}[[:space:]]"; then
        echo "ADB target already in use: $serial" >&2; exit 1
    fi
done
tmp="$(mktemp -d)"
rx_pid='' tx_pid='' rx_log_pid='' tx_log_pid=''

# A launcher can have a live QEMU child. Wait for its whole private session
# to stop writing AVD files, not just for the launcher to receive a signal.
fixture_running() {
    ps -e -o pid=,pgid=,stat= | awk -v id="$1" '
        ($1 == id || $2 == id) && $3 !~ /^Z/ {running=1}
        END {exit !running}'
}
signal_fixture() {
    local sig="$1" pid="$2"
    kill "-$sig" -- "-$pid" 2>/dev/null || kill "-$sig" "$pid" 2>/dev/null || true
}
wait_fixtures() {
    local deadline=$((SECONDS + $1)) pid active
    shift
    while :; do
        active=0
        for pid in "$@"; do if fixture_running "$pid"; then active=1; fi; done
        ((active)) || return 0
        ((SECONDS < deadline)) || return 1
        sleep 0.25
    done
}
cleanup() {
    local status=$? pair serial pid
    local -a pids=()
    trap - EXIT ERR
    for pair in "$rx:$rx_pid" "$tx:$tx_pid"; do
        serial="${pair%:*}"; pid="${pair#*:}"
        if [[ -n "$pid" ]] && fixture_running "$pid"; then
            # These serials belong only to the two disposable CI emulators.
            timeout -k 2 5 "$adb" -s "$serial" shell dumpsys nsd \
                > "$tmp/$serial-nsd.log" 2>&1 || true
            timeout -k 2 5 "$adb" -s "$serial" shell dumpsys activity activities \
                | grep -Ei 'topResumedActivity|mResumedActivity|ResumedActivity' \
                > "$tmp/$serial-resumed.log" || true
        fi
    done
    for pid in "$rx_pid" "$tx_pid" "$rx_log_pid" "$tx_log_pid"; do
        if [[ -n "$pid" ]]; then
            pids+=("$pid")
            signal_fixture TERM "$pid"
        fi
    done
    if ! wait_fixtures 8 "${pids[@]}"; then
        for pid in "${pids[@]}"; do
            if fixture_running "$pid"; then signal_fixture KILL "$pid"; fi
        done
    fi
    local stopped=1
    if wait_fixtures 4 "${pids[@]}"; then
        for pid in "${pids[@]}"; do wait "$pid" 2>/dev/null || true; done
    else
        stopped=0
        echo 'Test emulator or log session did not stop; leaving temporary AVD files for the runner.' >&2
        ((status != 0)) || status=1
    fi
    if [[ -n "${GITHUB_WORKSPACE:-}" ]]; then
        mkdir -p "$GITHUB_WORKSPACE/mdns-android-logs" &&
            cp "$tmp"/*.log "$GITHUB_WORKSPACE/mdns-android-logs/" 2>/dev/null || true
    fi
    if ((stopped)) && ! rm -rf -- "$tmp"; then
        echo 'Could not remove the stopped test emulators’ temporary directory.' >&2
        ((status != 0)) || status=1
    fi
    exit "$status"
}
trap cleanup EXIT
# Non-interactive launches must not get a shell-created job process group;
# setsid makes each recorded $! the leader of its own disposable session.
set +m
export ANDROID_AVD_HOME="$tmp/avd"
mkdir -p "$ANDROID_AVD_HOME" "$tmp/classes" "$tmp/dex"
fixture="$root/scripts/mdns-android"
javac --release 11 -classpath "$jar" -d "$tmp/classes" "$fixture/Publisher.java"
"$bt/d8" --min-api 34 --lib "$jar" --output "$tmp/dex" "$tmp"/classes/ci/lanaudio/mdns/*.class
"$bt/aapt2" link -I "$jar" --manifest "$fixture/AndroidManifest.xml" -o "$tmp/unsigned.apk"
(cd "$tmp/dex"; zip -q "$tmp/unsigned.apk" classes.dex)
"$bt/zipalign" -f 4 "$tmp/unsigned.apk" "$tmp/aligned.apk"
keytool -genkeypair -keystore "$tmp/ci.jks" -storepass testonly -keypass testonly \
    -alias fixture -keyalg RSA -dname CN=LAN-Audio-CI -validity 1 >/dev/null 2>&1
"$bt/apksigner" sign --ks "$tmp/ci.jks" --ks-pass pass:testonly \
    --out "$tmp/publisher.apk" "$tmp/aligned.apk"

for name in lan_ci_rx lan_ci_tx; do
    echo no | "$sdk/cmdline-tools/latest/bin/avdmanager" create avd -n "$name" -k "$image"
done
start() {
    setsid -- "$emu" -avd "$1" -port "$2" -feature WiFiPacketStream -no-window -no-snapshot \
        -no-audio -no-boot-anim -gpu swiftshader_indirect -memory 2048 -cores 2 > "$tmp/$1.log" 2>&1 &
    emulator_pid=$!
}
start lan_ci_rx 5554; rx_pid=$emulator_pid
start lan_ci_tx 5556; tx_pid=$emulator_pid

boot() {
    local serial="$1" end=$((SECONDS + 180))
    timeout 180 "$adb" -s "$serial" wait-for-device
    until [[ "$("$adb" -s "$serial" shell getprop sys.boot_completed | tr -d '\r')" == 1 ]]; do
        ((SECONDS < end)) || return 1
        sleep 2
    done
    "$adb" -s "$serial" shell input keyevent 82
}
boot "$rx" & boot_rx=$!
boot "$tx" & boot_tx=$!
wait "$boot_rx"
wait "$boot_tx"

ip_for() {
    "$adb" -s "$1" shell ip -4 addr show wlan0 | awk '/inet / {split($2,a,"/"); print a[1]; exit}'
}
rx_ip='' tx_ip=''
for _ in $(seq 1 40); do
    rx_ip="$(ip_for "$rx")"; tx_ip="$(ip_for "$tx")"
    [[ -n "$rx_ip" && -n "$tx_ip" && "$rx_ip" != "$tx_ip" ]] && break
    sleep 2
done
[[ -n "$rx_ip" && -n "$tx_ip" && "$rx_ip" != "$tx_ip" ]] || {
    echo "Missing distinct shared-WiFi addresses: rx=$rx_ip tx=$tx_ip" >&2; exit 1;
}
# IP above is evidence only: neither endpoint is passed into the app.
"$adb" -s "$rx" install "$apk"
"$adb" -s "$tx" install "$tmp/publisher.apk"
# Stream the relevant logs continuously: a late ring-buffer dump can miss startup.
for serial in "$rx" "$tx"; do "$adb" -s "$serial" logcat -c; done
setsid -- "$adb" -s "$rx" logcat -v threadtime -s \
    'lan_audio_activity:V' 'flutter:I' 'AndroidRuntime:E' 'NsdService:V' \
    'ActivityTaskManager:I' '*:S' > "$tmp/receiver-targeted.log" 2>&1 &
rx_log_pid=$!
setsid -- "$adb" -s "$tx" logcat -v threadtime -s \
    'LanAudioCiMdns:V' 'AndroidRuntime:E' 'NsdService:V' \
    'ActivityTaskManager:I' '*:S' > "$tmp/publisher-targeted.log" 2>&1 &
tx_log_pid=$!

wait_for_log() {
    local file="$1" needle="$2" seconds="$3" deadline
    deadline=$((SECONDS + seconds))
    while ! grep -Fq -- "$needle" "$file"; do
        if ((SECONDS >= deadline)); then return 1; fi
        sleep 1
    done
}

echo "Shared-WiFi test: disposable receivers have distinct wlan0 addresses."
"$adb" -s "$rx" shell am start -n com.example.lan_audio_android_mvp/.MainActivity
if ! wait_for_log "$tmp/receiver-targeted.log" 'NSD discovery started type=' 35; then
    echo "Receiver did not start DNS-SD browsing." >&2
    tail -n 25 "$tmp/receiver-targeted.log" >&2
    exit 1
fi
echo "Receiver confirmed that DNS-SD browsing started."

# Late advertisement is gated on the actual receiver callback, not a fixed delay.
start_ms="$(date +%s%3N)"
"$adb" -s "$tx" shell am start -n ci.lanaudio.mdns/.Publisher
if ! wait_for_log "$tmp/publisher-targeted.log" 'ADVERTISED ' 25; then
    echo "Publisher did not confirm DNS-SD registration." >&2
    tail -n 25 "$tmp/publisher-targeted.log" >&2
    exit 1
fi
advertised="$(sed -n 's/.*ADVERTISED .* port=\([0-9][0-9]*\).*/\1/p' "$tmp/publisher-targeted.log" | tail -n1)"
if [[ -z "$advertised" || "$advertised" -lt 1 || "$advertised" -gt 65535 ]]; then
    echo "The registration callback did not report a valid TCP port." >&2
    exit 1
fi
echo "Publisher confirmed DNS-SD registration on TCP port $advertised."
if wait_for_log "$tmp/publisher-targeted.log" "AUTO_CONNECTED peer=$rx_ip advertised_port=$advertised" 60; then
    echo "Actual receiver discovered DNS-SD and emitted protocol v2 hello via shared virtual Wi-Fi; fixture launch to observation $(( $(date +%s%3N) - start_ms )) ms"
    exit 0
fi
echo "No verified v2 hello from the receiver's wlan0 after browsing and registration. Neither an address nor a forwarding rule was injected." >&2
grep -E 'NSD |ui_startPlayback|FATAL EXCEPTION' "$tmp/receiver-targeted.log" | tail -n 30 >&2 || true
grep -E 'LanAudioCiMdns|FATAL EXCEPTION' "$tmp/publisher-targeted.log" | tail -n 30 >&2 || true
exit 1
