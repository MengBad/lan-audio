# LAN Audio 发布与版本设计规范

> 对应版本：v1.19｜整理日期：2026-12-12
> 事实来源：`AGENTS.md`、`docs/RELEASE_POLICY.md`、`docs/MAINTENANCE_PLAN.md`、`docs/UPDATE_AND_MAINTENANCE_PLAN.md`、`scripts/*.ps1`、`.github/workflows/*`、`CHANGELOG.md`
> 核心原则：**发布决策来自门控 artifact，不来自文档措辞。**

---

## 0. 给 agent 的使用说明

1. 你不是在"发布一个版本"，而是在**判断是否满足发布条件**。不满足就明确停在"继续灰度 / 继续修复"，不要硬发。
2. 每次任务都按 `AGENTS.md` 的顺序执行：读规则文档 → 判断主线 → 实现与验证（改代码、补测试、更新文档、跑本地检查）→ 判断发布条件 → 必要时按流程发布 → 按固定格式汇报。
3. 禁止：绕过 CI 直接发布；删除回滚路径；把"未验证"写成"已稳定"；只改文档不改脚本；只改代码不更新文档。
4. 涉及 Windows 编译的改动，登记开发机缺 MSVC 链接器，**必须经 CI 编译验证后才能宣称完成**。

---

## 1. 版本号规则

**唯一版本源**：仓库根目录 `VERSION`（纯 ASCII、无 BOM），当前为 `1.19`。

| 同步目标 | 规则 |
|---|---|
| 短版本 | `major.minor` 或 `major.minor.patch` |
| Git tag / GitHub Release | `v<major.minor>` 或 `v<major.minor.patch>` |
| Rust / Tauri semver | `<major.minor>.0` 或 `<major.minor.patch>`（当前 `1.19.0`） |
| Android `versionCode` | `2000 + major × 1000 + minor × 10 + patch`（patch 缺省为 0；当前 `3190`） |
| Android 版本面 | `pubspec.yaml` + `local.properties` + `kAppVersion` |
| 文档 | 文档中的"当前版本"标记 |
| mDNS `version` 字段 | 必须由 `env!("CARGO_PKG_VERSION")` 派生，**禁止硬编码** |

- 默认递增：`1.3 → 1.4 → 1.5 …`。
- 改版本一律用 `scripts/bump_version.ps1`；校验用 `scripts/check_version_sync.ps1`（覆盖 13 个版本面）。
- `bump_version.ps1` 曾出现 UTF-8 损坏（PowerShell 5.1 按 ANSI 误读中文），已修复；**不要绕开脚本手改版本号**。

---

## 2. 发布条件（全部满足才允许发布）

- `release_decision = allow_release`（来源：`artifacts/release/acceptance_gate.json`）
- 本地验证通过（`validate_local_passed`）
- rewrite 验证通过
- 真机验收通过（`artifacts/release/device_acceptance.json`）
- 回滚验证通过（`rollback_verified`）
- Android release APK 与 Windows release EXE 均已生成
- 无严重 bug，无阻塞失败码

**门控事实来源**（唯一）：`artifacts/release/acceptance_gate.json`、`artifacts/release/device_acceptance.json`。

### 2.1 UI 与入口门控 checklist（发布前逐项确认）

- [ ] `main.dart` 仍调用 `buildAudioConsoleTheme()`
- [ ] 生产入口挂载 3-tab `IndexedStack`：`PlayPage` / `ConnectPage` / `SettingsPage`
- [ ] `MoreServerData` 仍是 `ConnectPage` 的数据契约
- [ ] `PlayPage` 挂载 `ModeSelectorWidget` / `DangerActionButton` / `LatencyChartWidget`
- [ ] `PlaybackForegroundService.onCreate()` 不含 `FOREGROUND_SERVICE_TYPE_MICROPHONE`
- [ ] `MicCaptureService.start()` 的权限检查先于 `AudioRecord` 采集
- [ ] Kotlin TCP 写帧与 Rust 读帧均为小端
- [ ] `LatencyChartWidget` 实时数据链路端到端联通
- [ ] `ReverseChannelServer::start/stop` 已接入服务生命周期
- [ ] `VERSION` 为纯 ASCII 无 BOM
- [ ] `app_entry_smoke_test` 覆盖当前生产入口全部核心 widget
- [ ] 生产入口不出现 `MVP` 标题
- [ ] `scripts/check_version_sync.ps1` 与 `scripts/assert_release_gate.ps1` 通过
- [ ] 发布前单独运行 `flutter test test/app_entry_smoke_test.dart`

> v1.7.2 就是因为合并时"UI 入口被悄悄回滚"才加了入口冒烟测试，这一组检查不得删减。

---

## 3. 本地检查

每次任务能运行就必须运行，可用 `scripts/validate_local.ps1` 一键执行：

1. `scripts/check_version_sync.ps1`
2. `cargo fmt --all -- --check`
3. `cargo check`
4. `cargo test -p lan_audio_protocol -p lan_audio_server`
5. `cargo check -p lan_audio_desktop`
6. `flutter analyze`
7. `flutter test`
8. `android/gradlew.bat assembleDebug`

CI 的 `version-sync` job 同样执行版本一致性与门控契约检查。

---

## 4. 发布流程（按顺序）

1. `scripts/validate_local.ps1`
2. `scripts/package_release.ps1 -Clean`（本地 release 产物预检）
   - 产物：`dist/release/android/`、`dist/release/windows/`、`dist/release/SHA256SUMS.txt`
   - 仅当非 artifact 的门控字段已通过时才允许打包；打包成功后更新本地 artifact-presence 字段
3. `scripts/release.ps1 -Version <版本>`：断言门控 → 验证 → 递增版本 → 打包 → 提交 → 打 tag → 推送分支与 tag
4. 检查 GitHub Actions
5. Actions 通过后，由 `.github/workflows/release.yml` 发布 Release

`release.yml` 是 **tag 驱动**：`push.tags` 是正常路径；`workflow_dispatch` 只接受已存在的 tag，用于重建 / 重发，并可补充"修复摘要 / 已验证范围 / 已知限制"；发布前必须校验 `VERSION` 与 tag 一致。

**Release 资产**（每个版本）：

- `lan-audio-android-arm64-v8a-v<版本>.apk`
- `lan-audio-android-armeabi-v7a-v<版本>.apk`
- `lan-audio-android-x86_64-v<版本>.apk`
- `lan-audio-desktop-v<版本>.exe`（Windows **仅 exe**，不做 MSI / NSIS）
- `SHA256SUMS.txt`

Android release 签名在 GitHub Actions 中使用固定 keystore 对应的 `local.properties` 契约。

---

## 5. FORCE_RELEASE（人工强制覆盖）

触发：任务 prompt 含 `FORCE_RELEASE=true`，或设环境变量 `FORCE_RELEASE=true`，或 `scripts/release.ps1 -ForceRelease`。

**只覆盖**：`device_acceptance_passed`、`rewrite_validate_passed`、`acceptance_json_present`、真机决策、`release_decision=continue_fixing`。

**绝不跳过**：`validate_local_passed`、`rollback_verified`、编译、打包、CI、阻塞码、主路径与回滚契约检查。

规则：

- `release.ps1` 把 `human_override` 写回 `artifacts/release/acceptance_gate.json` 并随发布提交。
- 未完成的人工验收项标注 `[human-override]`，**不得写成 `[x]`**。
- Release 说明必须写明："本版本经人工判定发布，部分验收项以 human-override 标记"。

---

## 6. 回滚验证

回滚路径必须始终保留且可验证：

```powershell
cargo run -p lan_audio_server --bin desktop_headless -- --audio-source synthetic --force-rollback
```

必须产出证据：`active_data_plane = legacy_las1`、`codec = pcm16`、`rollback_state = active`。其他回滚入口：

```powershell
# 显式老路径
cargo run -p lan_audio_server --bin desktop_headless -- --data-plane legacy_las1 --codec pcm16 --audio-source windows_loopback
# 仅关闭自适应运行时
cargo run -p lan_audio_server --bin desktop_headless -- --no-adaptive-runtime
```

桌面 UI 的"安全模式"按钮是同一路径的图形入口。**发布流程不得削弱或隐藏回滚路径。**

---

## 7. Release 说明必含内容

- 当前 Protocol v2 / v3 状态
- codec 状态：Opus 默认、PCM16 回滚、PCM24 能力门控（默认关闭）
- 默认主路径：`windows_loopback + v2_header + opus`
- 回滚路径与回滚方式：`legacy_las1 + pcm16`
- MediaSession / 更新检测的状态，以及**已验证 / 未验证范围**
- 延迟探针数值（来自 `export_latency_probe.ps1`）
- 本版本新功能清单
- 已知限制
- APK 签名说明

更新检测约束：静默后台请求，不阻塞启动；**不自动下载安装**，只引导跳转 GitHub Release 页。

---

## 8. 周期化维护

| 周期 | 动作 |
|---|---|
| 每次改动 | 读规则文档 → 归属主线 → 改代码 + 补测试 + 更新文档 + 跑本地检查 → 判断发布条件 → 9 段汇报 |
| 每周 | 复核 `acceptance_gate.json` 与真机样本日期（> 30 天无新样本则降级为"继续灰度"）；跑一次 `--force-rollback` 冒烟；确认 `VERSION` / tag / `CHANGELOG.md` / 文档标记一致 |
| 每个 minor | 完整发布流程（第 4 节） |
| 每次真机 | 在登记设备上记录样本到 `device_acceptance.json`，Wi-Fi 与 USB **分开记** |

近期排期（`docs/UPDATE_AND_MAINTENANCE_PLAN.md`，2026-12-01）：v1.18 主增益（已发）→ v1.19 开机自启与启动自动推流（已发）→ **v1.20 稳定性收尾**：设备热插拔（`IMMNotificationClient` 或经 CI 验证的轮询版）、mDNS 网络变化重绑、重复 `client_key` 替换时关闭旧 writer / UDP pipeline、门控证据诚实化（artifact-presence 字段改为 CI 产出阶段写入，真机样本更新到当前 UI 构建）。

---

## 9. 汇报格式（每次任务结束必须使用）

1. 本轮总览
2. 代码改动
3. 协议 / 模式 / codec 当前状态
4. 稳定性与延迟相关影响
5. 本地验证结果
6. 文档更新
7. 是否达到发布条件
8. 若已发布：版本号、Actions、Release 结果
9. 下一步唯一建议

---

## 10. 当前状态与待补证据

- 最新发布：`v1.19`；`RELEASE_POLICY.md` 记录的门控决策为 `allow_release`，`FORCE_RELEASE` 为 `false`。
- **待补证据**（不得因"代码没改"自动放行）：当前 UI 构建的 30+ 分钟真机长稳；USB direct 10 分钟样本；4 档模式切换重同步回归；`ultra_low_latency` 真机 p95。
- 视觉回归基线（Before / After，同场景同视口同主题）尚未建立，见《UI设计规范.md》T12。
