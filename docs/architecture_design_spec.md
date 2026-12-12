# LAN Audio 架构设计规范

> 对应版本：v1.19（`VERSION` = `1.19`）｜整理日期：2026-12-12
> 事实来源：`docs/architecture.md`、`docs/MAINTENANCE_PLAN.md`、`docs/protocol.md`、`docs/known_issues.md`、`AGENTS.md`、各 `Cargo.toml`、`CHANGELOG.md`
> 本文是"改代码前必须遵守的结构规则"。协议字段细节见《协议设计规范.md》，音频链路见《音频链路设计规范.md》，发布流程见《发布与版本设计规范.md》。

---

## 0. 给 agent 的使用说明

1. 先判断任务属于哪条主线（见第 8 节 P0–P5），再动手。不属于任何主线的改动，先回头确认需求。
2. 改动落点以第 2 节"模块边界"为准；**共享类型只能放在 `lan_audio_domain`**，不得在其他 crate 或 Flutter 端重复定义。
3. 红线见第 7 节。任何一条被触碰，立即停下并在汇报里写明，不要"先做了再说"。
4. 本文标注为"未验证"的事项，不得在文档、Release 说明或汇报中写成"已稳定"。

---

## 1. 产品目标与设计约束

**目标**：Windows 电脑在局域网（Wi-Fi 或 USB adb）把系统音频实时推给 Android 手机，手机当音箱。

**长期主线**（`AGENTS.md`）：播放稳定性 → 延迟优化 → 多策略模式（`ultra_low_latency` / `low_latency` / `balanced` / `high_quality`）→ Protocol v2/v3 演进 → 产品化 UI 与桌面交付。

**设计约束**

| 约束 | 含义 |
|---|---|
| 低延迟 | 所有模式参数、播放后端偏好、数据面灰度都围绕降低端到端延迟设计 |
| 播放稳定 | 稳定性优先于新特性；证据不足不改主路径 |
| 可协商 | 模式与能力通过握手协商，取双方能力交集 |
| 可回滚 | 回滚路径长期保留且可一键触发 |
| 可诊断 | 运行状态通过稳定 snapshot 暴露，UI 只读 snapshot |

---

## 2. 仓库与模块边界

| 模块 | 职责 | 不应承担 |
|---|---|---|
| `crates/lan_audio_domain` | 模式契约、连接状态机、回滚状态、失败码、service snapshot、发布门控 schema（含 `export_contracts` 导出） | 任何 I/O、网络、平台代码 |
| `crates/lan_audio_protocol` | WebSocket JSON 控制面消息；UDP 二进制头（LAS1 / LAV2 / v3 分片） | 采集、编码、会话管理 |
| `crates/lan_audio_server` | 音频采集、编码、传输、会话、自适应运行时（sync engine / watchdog）、反向麦克风通道、mDNS、USB 传输；`desktop_headless` 调试入口 | UI 展示逻辑 |
| `apps/desktop/src-tauri`（`lan_audio_desktop`） | Windows Tauri 2 桌面端：生命周期、命令、托盘、更新检查、设置持久化；前端为 `apps/desktop/web/index.html` | 协议编解码、音频处理 |
| `apps/android_flutter` | Flutter UI（`lib/`）+ Kotlin 播放服务（`android/app/src/main/kotlin/…`，含 Oboe / AudioTrack / jitter / EQ / 响度 / MediaSession） | 重复定义服务端契约 |

### 依赖方向（已核对 `Cargo.toml`）

```
lan_audio_domain  ←  lan_audio_protocol  ←  lan_audio_server  ←  lan_audio_desktop
```

- `lan_audio_domain` 无内部依赖；`lan_audio_protocol` 依赖 domain；`lan_audio_server` 依赖 protocol；桌面端依赖 protocol 与 server。
- **依赖只能沿箭头方向向左指**。不得让 domain 依赖 protocol，不得让 protocol 依赖 server。
- Workspace 的 `default-members` 只有 protocol 与 server；桌面端需显式 `-p lan_audio_desktop`。
- Android 不是 Rust crate：它通过**线协议**（WebSocket JSON + UDP/TCP 二进制）和**稳定 snapshot**（`MethodChannel` / `EventChannel`）与服务端交互。

---

## 3. 四个平面

| 平面 | 载体 | 规则 |
|---|---|---|
| **控制面** | WebSocket JSON，`serde(tag = "type")` | 未知 tag 必须安静忽略，保证旧端兼容；新增消息只能是**增量** |
| **数据面** | UDP 二进制（Wi-Fi）；TCP `4 字节大端长度 + 帧`（USB adb reverse） | LAS1（legacy）、LAV2（`v2_header`，默认）、v3（37 字节头 + 分片，仅 `supports_hires_pcm24` 双端开启时） |
| **契约面** | `lan_audio_domain` 的 snapshot 类型 | UI 与服务端都读同一份；禁止各端重复定义 |
| **发现面** | mDNS `_lan-audio._tcp.local.` + UDP 广播 + 手动 IPv4 + QR | mDNS TXT 的 `version` 必须由 `env!("CARGO_PKG_VERSION")` 派生，**禁止硬编码** |

---

## 4. 端到端数据路径（当前主路径）

1. Windows WASAPI Loopback 采集 PCM（默认 10 ms 一帧；`ultra_low_latency` 为 5 ms）。
2. `AudioFrameEncoder` 按协商 codec 编码（默认 Opus 48 kHz VBR；非 48 kHz 输入走 sinc 重采样，重采样器实例跨帧复用）。
3. `DataPlaneRouter` 按 `ServerConfig` 选择发送格式（`v2_header`）；UDP 推流，**最多 4 个客户端会话**。
4. 控制面 WebSocket 完成 `hello` / `hello_ack`、capabilities、`set_audio_mode` / `audio_mode_changed`、参数重同步（`config_changed` / `discontinuity`）。
5. Android `PlaybackForegroundService` 收包 → `LasPacketParser` 解析 v2/v3 → 解码 / PLC → jitter buffer → playout pacing → Oboe callback 或 AudioTrack 写入。
6. 客户端按 ping 节奏回传 `client_watermark`；服务端 `AudioSyncEngine`（Kalman + PID）与 CPU / queue watchdog 产出 Green / Yellow / Red 档位，动态下调编码器档位。
7. Flutter 通过 `MethodChannel` / `EventChannel` 消费稳定 snapshot，渲染 3-tab UI 与实时延迟图。

---

## 5. 运行路径矩阵

| 路径 | 状态 | 备注 |
|---|---|---|
| `windows_loopback + v2_header + opus` | **默认主路径** | 证据不足不得更改 |
| `legacy_las1 + pcm16` | **永久回滚** | `--force-rollback` 或桌面"安全模式" |
| `synthetic + v2_header` | 测试 / 回归路径 | 必须长期可用 |
| `--no-adaptive-runtime` | 关闭 watchdog 的应急回滚 | 必须长期可用 |
| USB（adb）/ `usb_direct` | 连接方式；`usb_direct` **不作默认** | 10 分钟真机样本未采集 |
| v3 + PCM24 | 能力门控，默认关闭 | Android 直通已回退到 v1.9.4 基线；UI 入口已移除（v1.11） |

回滚证据（必须同时成立）：`active_data_plane = legacy_las1`、`codec = pcm16`、`rollback_state = active`。

---

## 6. 各端架构规则

### 6.1 桌面端（Tauri）

- **生命周期状态**：`not_started` → `starting` → `running` → `stopping` → `error`。
- **不得阻塞窗口线程**：启动必须立即返回并显示 `starting`；停止不得长到触发 Windows"未响应"；手动更新检查走异步路径。
- **更新检测**：静默后台请求；不自动下载安装；只引导跳转 GitHub Release 页；GitHub API 仓库为 `MengBad/lan-audio`。
- **持久化**：设置存于 Tauri app config 目录的 `settings.json`（v1.19 引入"随 Windows 启动"和"启动时自动推流"两个**独立**开关；前者是用户级启动项快捷方式，不需要管理员权限，关闭时必须清理）。
- **UI 读 snapshot**：运行时状态面板只消费共享 `service snapshot`；服务控制、本机地址、adb 设备列表等管理类数据不进入 snapshot 契约。
- **已知缺口**：Windows GUI 构建启动 `adb` 时尚未使用 `CREATE_NO_WINDOW`（`docs/desktop_ui.md` 已登记，未实现）。
- **单设备断开命令**：无稳定的 per-client 命令契约，保持 deferred，**不要临时加半成品命令**。

### 6.2 Android 端

- **后台承载**：`PlaybackForegroundService` + MediaSession / MediaStyle 通知（`kUseBackgroundPlaybackService = true`）。
- **双 sink**：Oboe callback 为维护方向，AudioTrack 为回退。
- **PCM 处理顺序**：解码 → 三段 EQ（60 Hz / 1 kHz / 10 kHz）→ 响度归一化 + 主增益（0–30 dB，共用软削波限幅）→ 写入 sink；`low_latency` 旁路响度，且不引入额外缓冲。
- **保活**：`PARTIAL_WAKE_LOCK` + `WifiLock`。
- **前台服务类型**：`PlaybackForegroundService.onCreate()` **不得**声明 microphone 类型；麦克风能力只在反向通道实际开启时升级；`MicCaptureService.start()` 的权限检查必须在 `AudioRecord` 采集之前。
- **字节序**：Kotlin TCP 写帧与 Rust 读帧均为**小端**，两端必须一致。
- **MediaSession 集成不得影响 AudioTrack / Oboe 播放路径。**
- **Flutter 层**：生产入口为 `IndexedStack`（`PlayPage` / `ConnectPage` / `SettingsPage`）；`MoreServerData` 是 `ConnectPage` 的数据契约。

### 6.3 反向通道（手机 → PC 麦克风）

`ReverseChannelServer::start/stop` 必须接入服务生命周期；该功能为实验性，需要 VB-Cable 虚拟音频设备，不属于产品化主线（路线图"不在近期范围"）。

---

## 7. 不可动红线

1. 默认主路径 `windows_loopback + v2_header + opus` 不在证据不足时切换。
2. 回滚路径 `legacy_las1 + pcm16`、`synthetic + v2_header`、协议灰度开关、`--force-rollback`、`--no-adaptive-runtime` 长期保留。
3. 不删除回滚路径；不绕过 CI 直接发布；**不把"未验证"写成"已稳定"**。
4. v3 / PCM24 不碰默认主路径；`supports_hires_pcm24` 默认 `false`；若要重启，必须有独立播放路径与真机样本。
5. `VERSION` 是唯一版本源，所有版本面由 `bump_version.ps1` + `check_version_sync.ps1` 约束。
6. 用灰度替代一次性硬切；新协议能力必须是增量、向后兼容。
7. 不要只写计划不落地；不要只改文档不改脚本；不要只改代码不更新文档。

---

## 8. 变更规则

### 8.1 改动落点速查

| 要做的事 | 落点 |
|---|---|
| 新增/修改状态字段、模式契约、失败码 | `crates/lan_audio_domain`（并更新两端消费方） |
| 新增控制消息 | `lan_audio_protocol`，只增不改，旧端忽略未知 tag |
| 改数据面头部 | 先写协议文档与迁移策略，再改 `lan_audio_protocol`；必须保留 LAS1 / LAV2 解析 |
| 采集、编码、会话、watchdog | `lan_audio_server` |
| 桌面窗口、命令、设置持久化 | `apps/desktop/src-tauri` |
| 桌面界面 | `apps/desktop/web/index.html` |
| Android 界面 | `apps/android_flutter/lib/ui` |
| Android 播放 | `apps/android_flutter/android/app/src/main/kotlin` |

### 8.2 主线编号

| # | 主线 | 当前事实 | 下一个可交付物 |
|---|---|---|---|
| P0 | 播放稳定性 | 短探针通过；30+ 分钟长稳在 v1.4 周期为 `continue_fix`，之后没有当前 UI 构建的新样本 | 补 30 分钟 `windows_loopback + v2_header + opus` + balanced 长稳，写回 `artifacts/release/device_acceptance.json` |
| P1 | 延迟优化 | `low_latency p95=64 ms` / `balanced 185 ms` / `high_quality 505 ms`（v1.7 记录）；`ultra_low_latency` ≤ 30 ms 仅为设计目标 | 用 `scripts/export_latency_probe.ps1` 补 ultra 档真机数据 |
| P2 | 多策略模式 | 4 档已落地；auto-degradation（jitter p95 > 10 ms）已实现 | 补 4 档切换重同步回归 |
| P3 | Protocol v2 / v3 | v2 稳定；v3 保留、默认关闭 | 保持现状 |
| P4 | UI 产品化 | 3-tab Android + 单页桌面已发 | 补视觉回归基线（见《UI设计规范.md》） |
| P5 | 发布管理 | 门控由 artifact 驱动，版本一致性已自动化 | 每次发版前跑完整 `validate_local.ps1` |

### 8.3 检查矩阵

| 改动范围 | 必跑检查 |
|---|---|
| 任何改动 | `scripts/check_version_sync.ps1` |
| Rust | `cargo fmt --all -- --check`、`cargo check`、`cargo test -p lan_audio_protocol -p lan_audio_server` |
| 桌面 Rust | `cargo check -p lan_audio_desktop` |
| Flutter | `flutter analyze`、`flutter test`（发版前单独跑 `flutter test test/app_entry_smoke_test.dart`） |
| Android 原生 | `android/gradlew.bat assembleDebug` |
| 一键 | `scripts/validate_local.ps1`；发版前再加 `scripts/assert_release_gate.ps1` |

### 8.4 文档同步

每次改动都要更新受影响的文档，并保持版本号一致。`docs/desktop_ui.md`、`docs/protocol.md`、`CHANGELOG.md` 是最常需要同步的三份。

---

## 9. 已知未验证事项与文档滞后

**未验证（不得写成已稳定）**

1. 当前 UI 构建的 30+ 分钟主路径真机长稳（`device_acceptance.json` 只有 2026-04-22 的两条 2 分钟样本）。
2. USB direct 10 分钟真机样本。
3. 4 档模式切换后的重同步回归（历史上曾复现 `audio_track_write_frames_per_sec = 0` 与大量 silence fill）。
4. `ultra_low_latency` 端到端 p95 延迟实测。
5. v1.17 起设备热插拔采用轮询实现，完整 `IMMNotificationClient` 版本待在可编译环境实现。
6. 重复 `client_key` 替换时旧 writer / UDP pipeline 是否关闭（v1.20 规划项）。

**文档滞后（修代码时顺手更新）**

- `docs/architecture.md` 标题仍为 v1.15；`docs/roadmap.md` 的"Current Position"标题写 v1.16.1，但正文版本为 v1.19；`docs/known_issues.md` 基线为 v1.15。
- `docs/MAINTENANCE_PLAN.md` 的真机验收引用了登记设备 `5391d451`，更换验收设备时需同步更新。

**开发环境限制**（`docs/known_issues.md` 记载，不是产品缺陷）：登记的开发机缺 MSVC `link.exe` / Windows SDK，`cargo check` / `cargo test` 无法在本机链接，需经 CI 验证；涉及 Windows 编译的改动**禁止未经 CI 验证宣称完成**。
