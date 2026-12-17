<p align="center">
  <h1 align="center">LAN Audio</h1>
  <p align="center">
    Stream system audio from Windows or Linux to Android over Wi-Fi or USB.<br/>
    Turn any Android device into a wireless speaker.
  </p>
</p>

<p align="center">
  <a href="https://github.com/MengBad/lan-audio/releases"><img alt="Release" src="https://img.shields.io/github/v/release/MengBad/lan-audio?color=6366f1" /></a>
  <a href="https://github.com/MengBad/lan-audio/blob/main/LICENSE"><img alt="License" src="https://img.shields.io/github/license/MengBad/lan-audio?color=22c55e" /></a>
  <img alt="Platform" src="https://img.shields.io/badge/platform-Windows%20%7C%20Linux%20%7C%20Android-8b5cf6" />
</p>

<p align="center">
  <a href="#quick-start">Quick Start</a> &nbsp;|&nbsp;
  <a href="https://github.com/MengBad/lan-audio/releases">Download</a> &nbsp;|&nbsp;
  <a href="CHANGELOG.md">Changelog</a> &nbsp;|&nbsp;
  <a href="README.zh-CN.md">中文文档</a>
</p>

---

Current version: `2.0.1`

The latest stable release is v1.23. [v2.0.0-rc.1](https://github.com/MengBad/lan-audio/releases/tag/v2.0.0-rc.1) is out as a preview. The planned stable v2 sender platforms are Windows and Linux; macOS remains experimental.

## Overview

LAN Audio captures the desktop’s system output, not the microphone, and streams it to an Android receiver. Wi-Fi uses local-network discovery (mDNS), with manual connection available. USB uses Android Debug Bridge (ADB).

**Use cases:**
- PC speakers are weak, but your phone/tablet sounds better
- Listen to PC audio from another room
- Quick wireless speaker setup without extra hardware

## Features

### Audio Pipeline
- **Opus codec** — 48kHz VBR encoding with sinc resampler for non-48kHz sources
- **PCM16 lossless** — uncompressed fallback for maximum compatibility
- **Four playback modes** — ultra_low_latency / low_latency / balanced / high_quality
- **5ms frame duration** — ultra-low-latency mode uses 5ms capture and transport frames for minimal pipeline delay
- **Native 3-band EQ** — biquad peaking filter on Oboe path (60Hz / 1kHz / 10kHz) with presets
- **Loudness normalization** — auto gain control in balanced/high_quality modes
- **Adaptive runtime** — server-side CPU + queue watchdog auto-downgrades codec under pressure
- **Auto-degradation** — ultra-low-latency mode automatically falls back to low_latency when network jitter is too high

### Connectivity
- **Auto-discovery** — mDNS scan finds nearby servers, no manual IP needed
- **USB mode** — stable wired connection via adb, no Wi-Fi required
- **Auto-reconnect** — exponential backoff on network interruptions
- **Multi-device** — up to 4 phones receiving simultaneously
- **Remote volume** — control phone volume from PC tray menu

### Android Client
- **Codec picker** — choose Auto / Opus / PCM 16 from the UI
- **Latency chart** — real-time smooth curve with dashed baseline reference and live ms readout
- **Audio quality strip** — shows negotiated codec, sample rate, channels
- **Reverse mic** — stream Android microphone back to PC (port 7878)
- **Background playback** — ForegroundService with MediaSession, survives screen-off

### Desktop Sender
- **System tray** — quick access to the window and controls; availability depends on the desktop environment
- **Connection workspace** — see whether the sender is ready, waiting for a phone, streaming, or reconnecting
- **Quick connection** — one-click start/stop, QR code, manual address, and USB setup
- **Windows settings** — launch at sign-in and auto-start streaming are separate; safe mode restores the legacy path

## Quick Start

### Install

The [Releases page](https://github.com/MengBad/lan-audio/releases) shows what is actually available. The table describes the **v2 candidate**, not the v1.23 downloads. Candidate packages in GitHub Actions are for validation only. They have not passed the full physical-device release matrix.

| Role | Platform | v2 package and setup |
| :--- | :--- | :--- |
| Sender | Windows 10/11 x64 | Setup `.exe`; captures the Windows output device via WASAPI. |
| Sender | Linux x64 | `.deb` built on Ubuntu 24.04. Install with `sudo apt install ./<package>.deb`. Requires an active PulseAudio or PipeWire-Pulse session and a monitor for the default audio output. |
| Experimental (RC only) | macOS 13+ | Match the App ZIP to Apple Silicon (arm64) or Intel (x64). Unzip, move the app to Applications, and grant screen recording or system audio capture permission when macOS prompts. The RC is ad hoc signed and not notarized; no supported stable macOS installer is planned for v2.0.0. |
| Receiver | Android 7.0+ | Install the matching APK; most physical phones use `arm64-v8a`. Android may ask you to allow installation from the app opening the APK. |

### Connect and play

1. **Wi-Fi:** Connect the desktop and phone to the same local network. Start the desktop sender, then use **Connect** on Android to discover the sender, scan its QR code, or enter the displayed address manually.
2. **USB:** Install [Android platform tools](https://developer.android.com/tools/releases/platform-tools) on the desktop and make `adb` available on its PATH. Enable USB debugging on Android, use a data-capable cable, and authorize the computer on the phone. Select the authorized phone in the desktop USB panel, enable USB, and confirm the USB connection in the Android app. If the device is missing or unauthorized, check `adb devices` before retrying.

Running from source? `cargo run -p lan_audio_server --bin desktop_headless -- --audio-source system_audio` selects the native backend. The macOS CLI additionally needs the bundled or separately built capture helper. See the [v2 migration and verification notes](docs/vnext_2_0.md).

## Tech Stack

| Component | Technology |
| :--- | :--- |
| Audio capture | WASAPI (Windows), PulseAudio monitor (Linux), ScreenCaptureKit (macOS) |
| Desktop GUI | Tauri 2 + Rust |
| Transport | UDP data + WebSocket control, Protocol v2/v3 |
| Codec | Opus 48kHz VBR, PCM16 |
| Android client | Flutter + Kotlin |
| Audio output | Oboe (NDK), AudioTrack fallback |
| Discovery | mDNS |

## Project Structure

```
apps/
  android_flutter/       Android client (Flutter + Kotlin Native)
  desktop/               Desktop sender (Tauri + Rust)

crates/
  lan_audio_protocol/    Protocol definitions & wire format parsing
  lan_audio_server/      Audio capture, encoding, transport, adaptive runtime
  lan_audio_domain/      Shared types & constants

docs/                    Protocol specs, architecture, design docs
scripts/                 Build, validation & release scripts
```

## Development

### Requirements

- Rust 1.75+
- Flutter 3.x
- Android SDK + NDK (for Oboe)
- Platform-specific dependencies: see [v2 migration and verification notes](docs/vnext_2_0.md)

### Build & Test

```powershell
# One-step validation (format + check + test)
powershell -ExecutionPolicy Bypass -File .\scripts\validate_local.ps1

# Or manually
cargo fmt --all -- --check
cargo check
cargo test -p lan_audio_protocol -p lan_audio_server
```

### Build the legacy v1 release locally

The script below is the Windows/Android v1 process. The [v2 signed staging workflow](.github/workflows/vnext-release.yml) handles the cross-platform release.

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\package_release.ps1 -Clean
```

## Documentation

| Document | Description |
| :--- | :--- |
| [Protocol Spec](docs/protocol.md) | Wire format, packet structure, negotiation |
| [Protocol v2 Migration](docs/protocol_v2_migration.md) | Migration guide from v1 to v2 |
| [Architecture](docs/architecture.md) | System architecture overview |
| [Desktop UI Design](docs/desktop_ui.md) | Desktop client UI spec |
| [Dev Setup](docs/dev_setup.md) | Development environment setup |
| [Known Issues](docs/known_issues.md) | Known bugs and limitations |
| [Roadmap](docs/roadmap.md) | Feature roadmap |
| [Release Policy](docs/RELEASE_POLICY.md) | Versioning & release process |
| [Maintenance Plan](docs/MAINTENANCE_PLAN.md) | Handover baseline, maintenance cadence, red lines |
| [Update & Maintenance Plan](docs/UPDATE_AND_MAINTENANCE_PLAN.md) | Issue-driven roadmap and long-term maintenance cadence |

> For Chinese documentation, see [README.zh-CN.md](README.zh-CN.md)

## License

[MIT](LICENSE)
