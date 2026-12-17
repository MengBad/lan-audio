当前版本（短版本）：`2.0.1`

最新稳定版仍为 v1.23。[v2.0.0-rc.1](https://github.com/MengBad/lan-audio/releases/tag/v2.0.0-rc.1) 已预发布。正式 v2 的发送端范围为 Windows 和 Linux；macOS 仍为实验功能。

<p align="center">
  <h1 align="center">LAN Audio</h1>
  <p align="center">
    把 Windows 或 Linux 的系统声音通过 Wi-Fi 或 USB 传到 Android 手机播放。
  </p>
</p>

<p align="center">
  <a href="https://github.com/MengBad/lan-audio/releases"><img alt="Release" src="https://img.shields.io/github/v/release/MengBad/lan-audio?color=6366f1" /></a>
  <a href="https://github.com/MengBad/lan-audio/blob/main/LICENSE"><img alt="License" src="https://img.shields.io/github/license/MengBad/lan-audio?color=22c55e" /></a>
  <img alt="Platform" src="https://img.shields.io/badge/platform-Windows%20%7C%20Linux%20%7C%20Android-8b5cf6" />
</p>

<p align="center">
  <a href="#快速开始">快速开始</a> &nbsp;|&nbsp;
  <a href="https://github.com/MengBad/lan-audio/releases">下载</a> &nbsp;|&nbsp;
  <a href="CHANGELOG.md">更新日志</a> &nbsp;|&nbsp;
  <a href="README.md">English</a>
</p>

---

## 简介

LAN Audio 采集电脑的系统输出而不是麦克风，将声音传到 Android。Wi-Fi 支持 mDNS 局域网发现和手动连接；USB 通过 Android 调试桥（adb）连接。

**使用场景：**
- 电脑音响不行，手机/平板扬声器还不错
- 躺床上想听电脑的声音
- 临时需要个无线音响，不想买硬件

## 特性

### 音频管线
- **Opus 编码** — 48kHz VBR，非 48kHz 源自动 sinc 重采样
- **PCM16 无损** — 无压缩回退路径，最大兼容性
- **四种播放模式** — 极速 / 低延迟/ 均衡 / 高质量
- **5ms 帧长** — 极速模式使用 5ms 采集和传输帧，最小化管线延迟
- **原生 3 段 EQ** — Oboe 路径上的 biquad 峰值滤波器（60Hz / 1kHz / 10kHz）+ 预设
- **响度归一化** — 均衡/高质量模式下自动增益控制
- **自适应运行时** — 服务端 CPU + 队列压力看门狗，压力大时自动降级编码
- **自动降级** — 极速模式在网络抖动过大时自动回退到低延迟模式

### 连接
- **自动发现** — mDNS 局域网扫描，不用手动输 IP
- **USB 模式** — 数据线直连（通过 adb），更稳定
- **断线重连** — 指数退避自动恢复
- **多设备** — 最多 4 台手机同时收听
- **PC 控音量** — 托盘菜单直接调手机音量

### Android 客户端
- **编码器选择** — UI 上可选 Auto / Opus / PCM 16
- **延迟图表** — 平滑实时曲线 + 虚线基线参考 + 右上角实时 ms 数值
- **音质指示条** — 显示协商的编码器、采样率、声道数
- **反向麦克风** — 手机麦克风传回电脑（端口 7878）
- **后台播放** — ForegroundService + MediaSession，锁屏后继续播放

### 桌面发送端
- **系统托盘** — 快捷打开窗口和控制项，是否可用取决于桌面环境
- **连接工作台** — 区分准备就绪、等待手机、正在推流和正在重连
- **快速连接** — 一键启停、扫码、手动地址和 USB 设置
- **Windows 设置** — 登录时启动和自动推流独立设置，安全模式可回到旧兼容路径

## 快速开始

### 安装

[Releases](https://github.com/MengBad/lan-audio/releases) 页面显示已发布下载。下表描述的是 **v2 候选版**，不是 v1.23 的下载内容。Actions 中的候选包仅供验证，尚未通过完整真机验收。

| 用途 | 平台 | v2 安装包和要求 |
| :--- | :--- | :--- |
| 发送 | Windows 10/11 x64 | `.exe` 安装程序，通过 WASAPI 采集系统输出。 |
| 发送 | Linux x64 | 基于 Ubuntu 24.04 构建的 `.deb`，可用 `sudo apt install ./<安装包>.deb` 安装。需要正在运行的 PulseAudio 或 PipeWire-Pulse 会话，且默认输出有 monitor 音源。 |
| 实验功能（仅 RC） | macOS 13+ | 选择 Apple Silicon（arm64）或 Intel（x64）的 App ZIP。解压后移到「应用程序」，按系统提示授予屏幕录制或系统音频权限。RC 仅临时签名、未公证，v2.0.0 正式版不提供受支持的 macOS 安装包。 |
| 接收 | Android 7.0+ | 安装与设备架构匹配的 APK，大多数真机选 `arm64-v8a`。系统可能要求允许打开 APK 的应用安装未知来源应用。 |

### 连接播放

1. **Wi-Fi：** 电脑和手机连同一个局域网，启动电脑发送端。在 Android 的「连接」页面发现电脑、扫描桌面二维码，或手动输入桌面显示的地址。
2. **USB：** 电脑安装 [Android 平台工具](https://developer.android.com/tools/releases/platform-tools)，确保能运行 `adb`。手机开启 USB 调试，用可传数据的线连接，并在手机上授权这台电脑。在桌面 USB 面板选择已授权的手机、启用 USB，再在 Android App 确认连接。未找到设备或未授权时，先用 `adb devices` 排查。

从源码运行可用 `cargo run -p lan_audio_server --bin desktop_headless -- --audio-source system_audio` 选择本机采集后端。macOS 命令行还需要随应用提供或单独构建的采集助手，见 [v2 迁移和验证说明](docs/vnext_2_0.md)。

## 技术栈

| 组件 | 技术 |
| :--- | :--- |
| 音频采集 | Windows WASAPI、Linux PulseAudio monitor、macOS ScreenCaptureKit |
| 桌面 GUI | Tauri 2 + Rust |
| 传输协议 | UDP 数据 + WebSocket 控制，Protocol v2/v3 |
| 编码 | Opus 48kHz VBR, PCM16 |
| Android 客户端 | Flutter + Kotlin |
| 音频输出 | Oboe (NDK), AudioTrack 回退 |
| 设备发现 | mDNS |

## 项目结构

```
apps/
  android_flutter/       Android 客户端 (Flutter + Kotlin Native)
  desktop/               桌面发送端 (Tauri + Rust)

crates/
  lan_audio_protocol/    协议定义与数据包解析
  lan_audio_server/      音频采集、编码、传输、自适应运行时
  lan_audio_domain/      共享类型与常量

docs/                    协议规范、架构设计、设计文档
scripts/                 构建、验证与发布脚本
```

## 开发

### 环境要求

- Rust 1.75+
- Flutter 3.x
- Android SDK + NDK（Oboe 需要）
- 各平台依赖见 [v2 迁移和验证说明](docs/vnext_2_0.md)

### 构建与测试

```powershell
# 一键验证（格式检查 + 编译 + 测试）
powershell -ExecutionPolicy Bypass -File .\scripts\validate_local.ps1

# 或手动执行
cargo fmt --all -- --check
cargo check
cargo test -p lan_audio_protocol -p lan_audio_server
```

### 本地构建旧版 v1 Release

下方脚本用于 Windows/Android v1 流程；跨平台 v2 由 [签名发布工作流](.github/workflows/vnext-release.yml) 构建。

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\package_release.ps1 -Clean
```

## 文档

| 文档 | 说明 |
| :--- | :--- |
| [协议规范](docs/protocol.md) | 数据包格式、协商流程 |
| [协议 v2 迁移](docs/protocol_v2_migration.md) | v1 到 v2 迁移指南 |
| [架构设计](docs/architecture.md) | 系统架构概览 |
| [桌面端 UI 设计](docs/desktop_ui.md) | 桌面客户端 UI 规范 |
| [开发环境搭建](docs/dev_setup.md) | 开发环境配置指南 |
| [已知问题](docs/known_issues.md) | 已知 Bug 与限制 |
| [路线图](docs/roadmap.md) | 功能路线图 |
| [发布策略](docs/RELEASE_POLICY.md) | 版本号与发布流程 |
| [维护计划](docs/MAINTENANCE_PLAN.md) | 接手基线、维护节奏、不可动红线 |
| [更新与维护计划](docs/UPDATE_AND_MAINTENANCE_PLAN.md) | 基于 issues 的版本排期与长期维护节奏 |

> 英文文档请参阅 [README.md](README.md)

## 协议

[MIT](LICENSE)
