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
tmp="$(mktemp -d)"
rx=emulator-5554
tx=emulator-5556
for serial in "$rx" "$tx"; do
    if "$adb" devices | grep -q "^${serial}[[:space:]]"; then
        echo "ADB target already in use: $serial" >&2; exit 1
    fi
done
rx_pid='' tx_pid=''
cleanup() {
    for pair in "$rx:$rx_pid" "$tx:$tx_pid"; do
        serial="${pair%:*}"; pid="${pair#*:}"
        if [[ -n "$pid" ]]; then
            timeout 10 "$adb" -s "$serial" logcat -d -t 1200 > "$tmp/$serial.log" 2>&1 || true
            kill "$pid" 2>/dev/null || true
        fi
    done
    if [[ -n "${GITHUB_WORKSPACE:-}" ]]; then
        mkdir -p "$GITHUB_WORKSPACE/mdns-android-logs"
        cp "$tmp"/*.log "$GITHUB_WORKSPACE/mdns-android-logs/" 2>/dev/null || true
    fi
    rm -rf "$tmp"
}
trap cleanup EXIT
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
    "$emu" -avd "$1" -port "$2" -feature WiFiPacketStream -no-window -no-snapshot \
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
"$adb" -s "$tx" logcat -c
"$adb" -s "$rx" shell am start -n com.example.lan_audio_android_mvp/.MainActivity
# Late advertisement exercises discovery started before a sender appears.
sleep 8
start_ms="$(date +%s%3N)"
"$adb" -s "$tx" shell am start -n ci.lanaudio.mdns/.Publisher
for _ in $(seq 1 60); do
    logs="$("$adb" -s "$tx" logcat -d -s LanAudioCiMdns:I)"
    advertised="$(sed -n 's/.*ADVERTISED .* port=\([0-9][0-9]*\).*/\1/p' <<< "$logs" | tail -n1)"
    if [[ -n "$advertised" ]] && grep -Fq "AUTO_CONNECTED peer=$rx_ip advertised_port=$advertised" <<< "$logs"; then
        echo "Actual receiver discovered DNS-SD and emitted protocol v2 hello via shared virtual Wi-Fi; fixture launch to observation $(( $(date +%s%3N) - start_ms )) ms"
        exit 0
    fi
    sleep 1
done
echo "Timed out waiting for actual auto-connect from receiver's shared-WiFi address (no endpoint injected)." >&2
exit 1
