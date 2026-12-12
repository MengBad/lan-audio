# 更新计划与后续维护计划（2026-12-01）

> 基线：v1.17 已发布（tag `v1.17`，Release 四平台产物齐全）。
> 输入：GitHub open issues #19 / #20 + 四维度深度体检 + MAINTENANCE_PLAN §1–11。
> 原则：主路径 `windows_loopback + v2_header + opus` 与回滚 `legacy_las1 + pcm16` 不变；不把未验证写成已稳定；每项都给代码落点与验收标准。

## 1. Issue 盘点（GitHub，2026-12-01）

| Issue | 标题 | 状态 | 标签 | 提出者 | Owner 态度 |
|---|---|---|---|---|---|
| #20 | Windows 开机自启 + 启动时自动开流 | OPEN | enhancement | Dreamboat-Q | Owner 评论：已知问题，随缘更新 |
| #19 | 独立 Master Gain（0～+30 dB） | OPEN | enhancement | Dreamboat-Q | 无评论 |

两个 issue 都是 enhancement，无协议改动要求，都要求保持主/回滚路径兼容。下面把它们转成可派工任务。

## 2. 更新计划（按版本排期）

### v1.18 — Issue #19：独立 Master Gain / Preamp（推荐先做，纯 Android、风险低）

- **目标**：Android 增加 0～+30 dB 独立总增益控制，默认 0 dB；统一作用于 Oboe / AudioTrack；持久化；低延迟档不引入额外缓冲；带软削波/限幅。
- **代码落点**（已核实）：
  - 播放契约 `apps/android_flutter/android/.../PlaybackContracts.kt`：在 `PlaybackEqSettings` 旁新增 `masterGainDb`（默认 0.0，范围 0..30），写进 `toMap()`/`fromMap()`；稳定 snapshot 增 `master_gain_db`。
  - 平台通道 `MainActivity.kt`：`setMasterGain` 方法分支，调用 `PlaybackForegroundService.setMasterGain(context, db)`，写入 SharedPreferences。
  - 播放服务 `PlaybackForegroundService.kt`：启动时读持久化值并下发到 `sessionController.setMasterGain(db)`，ACTION_SET_OPTIONS 支持 `masterGainDb`。
  - 音频处理 `PlaybackLoudnessNormalizer.kt`：已有 `softClip()` / `SOFT_CLIP_THRESHOLD=28000` / `SOFT_CLIP_CEILING=0.92` —— 复用同一限幅器；新增 `setMasterGainDb()`，与现有 `currentGain` 组合为 `effectiveGain = masterLinear * autoGain`，不重复分配缓冲。
  - sink：`PlaybackAudioSink.kt` 接口加 `setMasterGainDb(db)` 默认实现；`AudioTrackController.kt`（有 Equalizer + normalizer）与 `OboeAudioTrackController.kt`（native 写入前按同一 normalizer 处理）都接入；Oboe 只做样本级乘加，不改 ring buffer 大小。
  - UI：`settings_page.dart` 在 EQ 区加 slider（0..30 dB，`tr()` 中英），显示"实际增益受限幅影响"提示；`main.dart` 状态字段 `_masterGainDb` + `onMasterGainChanged`，写进 `debugData`。
  - 持久化：`SharedPreferences` key `master_gain_db`（Float），冷启动恢复；与 EQ/loudness 存储并列。
- **验收**：flutter analyze/test 全过（含新 widget test 覆盖 slider 与默认值）；增益链路在两 backend 都有调用点（grep 证据）；`low_latency` 档下 buffer 参数不变；软削波阈值/上限与现有一致；文档说明增益范围与限幅行为。
- **不建议**：改服务端/协议；用 EQ 频带模拟总增益；去掉限幅。

### v1.19 — Issue #20：Windows 开机自启 + 启动时自动开流（风险中，需 CI 编译）

- **目标**：两个**独立**开关：① 随 Windows 用户登录自启（用户级、不需管理员）；② 应用启动时自动开流（加载上次配置、无需点 Start、无客户端时服务常驻等待、客户端连接/重连自动推流）。保留手动 Start/Stop。
- **代码落点**（已核实）：
  - 配置：`apps/desktop/src-tauri/src/lib.rs` 的 `DesktopServiceConfig`（:144）与 `ServiceSettingsInput`（:182）加 `start_with_windows` / `auto_start_streaming` 两个 bool；`update_service_settings`（:601）持久化。
  - 持久化：当前 `DesktopServiceConfig::default()` 无磁盘读写；用 Tauri `app.path().app_config_dir()` + `std::fs` 在 lib.rs 现有 `use std::fs` 基础上读写 `settings.json`（用户级路径，无管理员权限）。
  - 自启：用户级 `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`（需 windows crate registry feature）——**先在 Cargo.toml 加 `Win32_System_Registry` feature 并在 CI 验证**，或退而用 Startup 文件夹快捷方式（无新 feature）。两种都必须可关闭且卸载时清理。
  - 自动开流：在 `setup` 闭包（:1080 附近，`spawn_silent_startup_update_check` 旁）读持久化配置，若 `auto_start_streaming` 则调用 `start_service_impl(&state)`；用 `state.inner.status` 防重复启动；无客户端时保持 Running（现有行为已支持）。
  - UI：`index.html` 设置卡加两个开关，i18n zh/en 成对，不引入新的未转义 innerHTML。
  - 文档：`docs/desktop_ui.md` 增"启动选项"节。
- **验收**：CI windows-latest 编译通过；两个开关独立可切换；关闭自启后注册表/启动项不残留；自动开流在冷启动无客户端时服务保持 Running；主/回滚路径不变；手动 Start/Stop 仍可用。
- **注意**：此功能本地无 MSVC linker，必须走 CI 编译验证，禁止未验证宣称完成。

### v1.20 — 稳定性收尾（来自深度体检，非 issue）

- 补 v1.17 回退的设备热插拔：在可编译环境实现 IMMNotificationClient（需 `Win32_UI_Shell_PropertiesSystem` feature）或经 CI 验证 polling 版本；mDNS 网络变化重绑。
- 修后端 FIX2：重复 client_key 替换时关闭旧 writer/UDP pipeline（扩展 `ClientHandle` 存 shutdown 信号），消除双活跃会话风险。
- 门控证据诚实化：`artifacts/release/acceptance_gate.json` 的 artifact-presence 字段改为 CI 产出阶段写入；device_acceptance 真机样本更新到当前 UI 构建。

## 3. 后续维护节奏（长期）

- **每次任务**：按 AGENTS.md 默认路径（读文档→判主线→实现+验证→判断发布→9 段汇报）。
- **每次发版**：CI 全绿（flutter analyze/test + cargo fmt/check/test + windows/android build）才允许 tag；本地缺 linker 时用 CI 结果作为编译证据并如实标注。
- **每周**：看 GitHub issues 新条目；复核门控 artifact 新鲜度；跑一次回滚冒烟。
- **每月**：审视依赖（Flutter pin / Cargo.lock / pubspec.lock）、issue 优先级重排；把"已知未验证"逐项推进或明确放弃。
- **红线**：不改主路径/回滚；不绕过 CI；不把未验证写成已稳定；i18n zh/en 对齐；FORCE_RELEASE 只覆盖人工验收字段。

## 4. 本轮不做什么

- 不改协议 wire 格式（只加 additive JSON tag，旧端忽略）。
- 不在本地未编译验证的情况下宣称 v1.19 完成。
- 不关闭 issue（功能实现并经用户确认后再关）。

## 10.1 产品决策已拍板（2026-12-13，用户选 A/A/A）

1. **Play 页双按钮 → 合并**：已连接时"断开连接"即停止播放（两者本就共用 `_stopPlayback`），连接态隐藏 DangerActionButton；仅在"未连接但本地播放残留"的少数状态下显示停止按钮。
2. **桌面布局 → 保持窄窗单栏**，宽窗双栏不做。
3. **浅色主题 → v1.22 排期落地**：按规范 4.6 浅色调色板实现 Android `buildAudioConsoleLightTheme()` + ThemeMode 持久化（跟随系统/浅色/深色）+ 桌面 `[data-theme=light]`，并恢复设置页主题选择器。

