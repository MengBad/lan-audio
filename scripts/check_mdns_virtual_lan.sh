#!/usr/bin/env bash
# Resolve production DNS-SD registration over isolated virtual Ethernet.
set -euo pipefail
server=$(realpath "${1:?expected desktop_headless binary}")
scenario="${2:-normal}"
case "$scenario" in normal|late) ;; *) echo "Invalid scenario: $scenario" >&2; exit 2;; esac
tx=lan-audio-tx-$$
rx=lan-audio-rx-$$
pid=
change_pid=
cleanup() {
  if [[ -n "$change_pid" ]]; then kill "$change_pid" 2>/dev/null || true; wait "$change_pid" 2>/dev/null || true; fi
  if [[ -n "$pid" ]]; then kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; fi
  ip netns del "$tx" 2>/dev/null || true
  ip netns del "$rx" 2>/dev/null || true
}
[[ $EUID == 0 ]] || { echo "This integration requires ip netns privileges"; exit 1; }
trap cleanup EXIT
ip netns add "$tx"
ip netns add "$rx"
ip link add "lst$$" type veth peer name "lsr$$"
ip link set "lst$$" netns "$tx"
ip link set "lsr$$" netns "$rx"
for ns in "$tx" "$rx"; do ip -n "$ns" link set lo up; done
add_sender_address() { ip -n "$tx" addr add 192.0.2.10/24 dev "lst$$"; }
if [[ "$scenario" == normal ]]; then add_sender_address; fi
ip -n "$rx" addr add 192.0.2.20/24 dev "lsr$$"
ip -n "$tx" link set "lst$$" up
ip -n "$rx" link set "lsr$$" up
ip -n "$tx" route add 224.0.0.0/4 dev "lst$$"
ip -n "$rx" route add 224.0.0.0/4 dev "lsr$$"
ip netns exec "$tx" "$server" --audio-source synthetic --transport wifi --data-plane v2_header --codec opus &
pid=$!
if [[ "$scenario" == late ]]; then
  ( sleep 4; kill -0 "$pid"; add_sender_address ) &
  change_pid=$!
fi
ip netns exec "$rx" /usr/bin/python3 - "$scenario" <<'PY'
import ipaddress
import queue
import socket
import sys
import time
from zeroconf import IPVersion, ServiceBrowser, ServiceListener, Zeroconf

events = queue.Queue()

class Listener(ServiceListener):
    def add_service(self, zc, service_type, name):
        events.put((service_type, name))

    update_service = add_service

    def remove_service(self, zc, service_type, name):
        pass

start = time.monotonic()
deadline = start + 35
zc = Zeroconf(ip_version=IPVersion.V4Only)
browser = ServiceBrowser(zc, "_lan-audio._tcp.local.", Listener())
try:
    while time.monotonic() < deadline:
        try:
            service_type, name = events.get(timeout=max(0, deadline - time.monotonic()))
        except queue.Empty:
            break
        info = zc.get_service_info(service_type, name, timeout=1500)
        if not info or not info.port:
            continue
        assert info.properties.get(b"version"), "missing DNS-SD version TXT"
        assert info.properties.get(b"mode"), "missing DNS-SD mode TXT"
        udp_port = info.properties.get(b"udp_port", b"")
        assert udp_port.isdigit() and 1 <= int(udp_port) <= 65535, f"invalid DNS-SD UDP port: {udp_port!r}"
        for address in info.parsed_addresses():
            ip = ipaddress.ip_address(address)
            assert ip in ipaddress.ip_network("192.0.2.0/24") and address != "192.0.2.20", address
            try:
                with socket.create_connection((address, info.port), timeout=2):
                    pass
            except OSError:
                continue
            print(f"Scenario={sys.argv[1]}: independent peer resolved {name} and connected to its DNS-SD endpoint in {time.monotonic()-start:.3f} s")
            raise SystemExit(0)
    raise SystemExit("No reachable LAN Audio endpoint resolved from multicast DNS-SD")
finally:
    browser.cancel()
    zc.close()
PY
