中文摘要：本文档记录 Windows Tauri 桌面端的产品化 UI 规范，包括 Audio Console Dark 主界面、运行状态、数据面路径、回滚入口、QR 连接入口和诊断导出。桌面端应面向日常操作，而不是只作为开发调试面板。

---

# Windows Desktop UI (Tauri)

## Scope

Windows desktop is the primary user entry for starting and controlling the LAN audio sender. `desktop_headless` remains a debug and regression entry, but it is no longer the normal user path.

The desktop app should feel like an audio streaming console, not a developer panel.

Phase 0 / Phase 1 update:

- Runtime status panels should consume the shared `service snapshot` contract only.
- The runtime snapshot field set is now:
  - `transport`
  - `mode`
  - `data_plane`
  - `active_data_plane`
  - `rollback_available`
  - `codec`
  - `effective_codec`
  - `state`
  - `rollback_state`
  - `metrics.{buffered_ms, underrun, late_packets, dropped_packets, rtt_ms, reconnect_count, decode_errors, sink_write_gap_ms_p95}`
- Service controls, local address, adb device listing, and similar management data stay outside the runtime snapshot contract.

Post-`v1.4` regression update:

- The Windows first screen uses the Audio Console Dark visual structure.
- The top status area, key runtime metrics, audio mode, connection address, and stop action must remain visible without opening diagnostics.
- Diagnostics remain collapsed by default and continue to use the existing desktop snapshot data.

## 2.0 Development Preview

The next-version station keeps the single-column layout and existing Tauri
commands. Its headline distinguishes waiting for a phone from connecting,
streaming and recovering. Runtime numbers are not rendered as audio latency
unless actually measured end to end: the canvas only shows actual samples
of the sender's capture buffer. Backends that do not report a measurement show
no chart. The base and release gates are unchanged. See the [2.0 migration
and verification plan](vnext_2_0.md).

## First Screen

The first screen keeps four pieces of information visible:

- Service status
- Current audio source
- Local connection address
- Connected device count and active device list (up to 4 clients)

Layout:

- Left: main status and service control
- Right: connection information and recent devices
- Bottom: collapsed debug area

## User Actions

- Start service
- Stop streaming
- Select audio source: `windows_loopback` or `synthetic`
- Select audio mode: `low_latency`, `balanced`, `high_quality`
- Select codec: default `opus` on the recommended V2 path, with `pcm16` retained for explicit rollback
- Copy connection address
- Open diagnostics/logs when needed
- Check updates manually from tray menu

Only one primary button should be visually dominant:

- Service stopped: Start service
- Service running: Stop streaming

Restart and debug actions must stay secondary.

Service lifecycle actions should remain non-blocking on the window thread:

- Start should return immediately with a visible `starting` state while runtime setup continues in the background.
- Stop should avoid blocking the desktop window long enough to trigger a Windows "not responding" warning.

## State Sources

- Service status: desktop lifecycle state (`not_started`, `starting`, `running`, `stopping`, `error`)
- Connected devices: `metrics.active_sessions`
- Recent clients / active device labels: `metrics.recent_clients`; the first `metrics.active_sessions` entries are rendered as the active device list.
- Local address: runtime IPv4 detection
- Audio mode: Protocol v2 `current_audio_mode`, synchronized through `set_audio_mode/audio_mode_changed`
- Mode strategy: `AudioModeProfile` summary, including start/max buffer and batch size
- Data plane: configured packet format (`legacy_las1` or `v2_header`)
- Active data plane: actual runtime path (`legacy_las1`, `v2_header`, or `usb_direct`)
- Codec: requested codec and effective codec; Opus is the recommended default on `v2_header`, with PCM16 as rollback
- Rollback state: recommended path vs safe rollback path must stay explicit and visible
- Recommended connection: Wi-Fi by default, USB tethering for lower latency testing
- Multi-device state: desktop shows up to 4 active Android clients with mode and RTT summary; per-device disconnect control is deferred until a stable per-client command contract exists.

## V2 Product Display

The UI should explain V2 as product state rather than raw protocol fields:

- Current service state: whether the PC is streaming
- Current connection state: whether a phone is connected
- Protocol path: recommended V2 path or explicit rollback path
- Current mode: `low_latency`, `balanced`, `high_quality`
- Current source: `synthetic`, `windows_loopback`
- Current codec: Opus by default on the recommended path; PCM16 remains available for rollback
- Rollback hint: switch back to `legacy_las1 + pcm16` if the recommended path is unstable
- Recommended connection: same Wi-Fi, 5GHz Wi-Fi, or USB tethering
- Update banner: when a newer GitHub release is detected, show in-window banner with a release-page jump action (no auto-download)

These fields should be shown as compact text rows, not as many separate cards.

## Diagnostics

Diagnostics are collapsed by default and should not compete with the main controls.

When expanded, group metrics by user-friendly categories:

- Sending: packets, bytes, active sessions
- Capture: frames, errors, source state, peak/RMS
- Playback/control: mode, codec, protocol path, recent events
- Logs: timestamped scrollable log lines

Raw engineering labels may remain available, but the visible label should be readable. Example: `tx_packets` is displayed as `Sent packets`.

Latency revalidation is exported outside the UI by `scripts/export_latency_probe.ps1` (manual step; the desktop UI does not call the script directly). The script consumes desktop diagnostics or Android snapshot JSON and writes `artifacts/latency/latency_probe_latest.json` with per-mode latency proxy results for `low_latency`, `balanced`, and `high_quality`.

## USB Device Refresh

- ADB device discovery should not interrupt normal streaming UX.
- The desktop UI may refresh ADB devices on manual demand, and can do a low-frequency background refresh while USB mode is active.
- Windows GUI builds should launch `adb` without a visible console window. Status: not implemented in the current desktop process layer (no `CREATE_NO_WINDOW` usage in `apps/desktop`); kept as a known gap, not claimed as shipped.

## Release Packaging

Current GitHub release strategy for Windows is exe-only:

- Local: `scripts/package_release.ps1`
- CI: `.github/workflows/build-windows-client.yml`
- Release: `.github/workflows/release.yml`

Windows release artifact:

- `lan-audio-desktop-<version>.exe`

MSI/NSIS packaging is intentionally not part of the current release path. If installer packaging returns later, it should be added as a separate, explicit release track.

## i18n

Current languages:

- Chinese
- English

Language defaults should follow the system locale (`zh*` -> Chinese, otherwise English), with a visible switch in the UI.

## TODO

- [x] QR code connection entry (landed in v1.15)
- [x] Richer session detail — active/recent device list, recommended connection, protocol path, mode profile, gray mode rendered from snapshot (2026-05-25 UI completion)
- [ ] Per-device disconnect command for multi-client sessions (needs stable per-client command contract)
- [ ] More guided USB tethering help
- [x] Firewall help text (renderFirewallGuidance)
- Structured diagnostics export (desktop JSON snapshot export is available; Android bundle still pending)
- Keep feeding real diagnostics snapshots into `scripts/export_latency_probe.ps1` before release sign-off
