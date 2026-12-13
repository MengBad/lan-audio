# LAN Audio 维护闭环设计规范

> 对应版本：v1.19｜整理日期：2026-12-13
> 锚点文件：`AGENTS.md`、`docs/MAINTENANCE_PLAN.md`、`docs/RELEASE_POLICY.md`、`scripts/*.ps1`、`.github/workflows/{ci,ci-smoke,release,build-android,build-windows-client}.yml`、`artifacts/release/{acceptance_gate,device_acceptance}.json`
> 配套文档：《架构设计规范》《协议设计规范》《音频链路设计规范》《UI设计规范》《发布与版本设计规范》

---

## 0. 使用说明与诚实声明

1. **"闭环"指：每一个问题都从发现走到证据，再回写到文档和基线，下一轮能据此继续，而不是依赖谁的记忆。** 本文定义这个循环的每一步、每一步的产出物和退出条件。
2. 本文描述的是**流程规范**。仓库里现有的自动化只覆盖其中一部分（见第 9 节的缺口清单），缺口处必须由人或 agent 手工补做，并明确写"手工验证"。
3. agent 没有持久运行环境：**不能"盯着"线上**。凡是需要持续观察的事项，只能落成"下一次任务开始时必须检查的清单"（第 8 节），不得宣称"持续监控中"。
4. 任何一环缺证据，结论只能写"未验证"，不能写"已稳定"。

---

## 1. 闭环总图

```
 ① 感知 ─► ② 分诊 ─► ③ 方案 ─► ④ 实施 ─► ⑤ 验证 ─► ⑥ 门控 ─► ⑦ 发布 ─► ⑧ 观察 ─┐
   ▲                                                                        │
   └──────────────── ⑨ 回写（文档 / 证据账本 / 基线 / 回归用例）◄────────────┘
```

**闭环成立的判据**：每个问题在第 ⑨ 步结束时，必须同时具备 ——
- 一条可复现的**回归手段**（测试、脚本、基线截图或明确的真机步骤）；
- 一条**证据记录**（artifact、CHANGELOG 或汇报）；
- 受影响文档**已同步**；
- 若是用户可见问题：**观察窗口**已登记。

四项缺任何一项，该问题状态为"已处理，未闭环"。

---

## 2. ① 感知：信号源

| 信号源 | 怎么获取 | 典型内容 |
|---|---|---|
| GitHub Issues / 用户反馈 | `github.com/MengBad/lan-audio/issues` | 无声、卡顿、连接失败、功能请求（例：主增益来自 Issue #19） |
| CI 失败 | `ci.yml`：`version-sync` / `rust-core` / `rust-desktop` / `flutter` / `android-debug`；`ci-smoke.yml` | 编译、测试、版本不一致 |
| 门控 artifact | `artifacts/release/acceptance_gate.json`、`device_acceptance.json` | 样本过期、决策变化 |
| 真机日志 | `scripts/tail_android_playback_logs.ps1`；Android 设置页"调试信息"；桌面诊断区 | underrun、silence fill、jitter、`rollback_state` |
| 代码巡检 | 第 9 节的 lint 命令 | 硬编码颜色、空 `onTap`、未注册资源 |
| 文档巡检 | 版本标记与代码的差异 | 例：`architecture.md` 标 v1.15、`protocol.md` 模式表与代码不一致 |
| 依赖与环境 | `scripts/check_env.ps1` | 工具链缺失（登记开发机缺 MSVC 链接器，需走 CI） |

规则：**任何信号都要落成一条带编号的任务**（见第 3 节模板），不得只在对话里提一句。

---

## 3. ② 分诊

### 3.1 严重度

| 级别 | 定义 | 例 | 响应 |
|---|---|---|---|
| **S0** | 主路径不可用、崩溃、数据损坏、安全风险 | 手机无声、启动闪退、更新检测导致窗口无响应 | 立即处理；必要时先回滚，再修 |
| **S1** | 主路径可用但稳定性 / 延迟明显劣化；回滚路径失效 | 模式切换后持续 underrun；`--force-rollback` 证据不成立 | 当前周期内修复 |
| **S2** | 功能缺陷、体验问题，有 workaround | 假控件、对比度不达标、字体未加载 | 排入下一个 minor |
| **S3** | 清理、文档滞后、重构 | 死代码、文档版本标记 | 顺手或批量处理 |

### 3.2 归属

每个任务必须填：**主线**（P0 稳定 / P1 延迟 / P2 模式 / P3 协议 / P4 UI / P5 发布）+ **模块**（domain / protocol / server / desktop / flutter-ui / android-native）+ **是否触碰红线**。触碰红线（见《架构设计规范》第 7 节）的任务，先停下，在汇报里写明，等待确认。

### 3.3 任务模板

```
ID:          M-<年月>-<序号>
来源:        Issue #… / CI run … / 巡检 / 真机
严重度:      S0–S3
主线 / 模块:  P? / …
现象:        可复现的描述（附日志、截图、版本号）
证据等级:    代码核对 / 本地测试 / CI / 真机    ← 写实际拥有的，不写期望的
触碰红线:    否 / 是（哪一条）
回归手段:    将新增的测试 / 脚本 / 基线（必填，见 ⑨）
```

---

## 4. ③ 方案与 ④ 实施

- **先写验收，再写代码**：方案里先写"怎样算修好"（指标、测试名、截图位置），再动手。
- **最小改动**：一个任务一个提交；不要顺手重构；不动与任务无关的文件。
- **灰度优先**：行为变化先走开关或能力协商，保留回滚；不一次性硬切。
- **契约先行**：涉及共享类型先改 `lan_audio_domain`，涉及线协议先改文档与 `lan_audio_protocol`（见《协议设计规范》第 0 节顺序）。
- **UI 任务**：遵守《UI设计规范》第 0 节，不改既有 widget Key，通过 token 取色。
- **音频链路任务**：遵守《音频链路设计规范》第 0 节，不在音频线程里阻塞，不给低延迟模式加缓冲。

---

## 5. ⑤ 验证与 ⑥ 门控（分层）

| 层 | 内容 | 手段 | 通过才能进入 |
|---|---|---|---|
| **L0 本地** | 格式、编译、单测、版本一致 | `scripts/validate_local.ps1`（含 `check_version_sync.ps1`、`cargo fmt/check/test`、`cargo check -p lan_audio_desktop`、`flutter analyze/test`、`assembleDebug`） | L1 |
| **L1 CI** | 同上，在干净环境重跑；Windows 编译只能在这里验证 | `ci.yml` 五个 job；`ci-smoke.yml` | L2 |
| **L2 真机** | 30+ 分钟主路径、Wi-Fi 与 USB 分开记、模式切换、回滚 | 登记设备；样本写入 `device_acceptance.json` | L3 |
| **L3 发布门控** | `release_decision`、`rollback_verified`、产物齐全 | `scripts/assert_release_gate.ps1` | 发布 |

规则：

- **证据等级不得跨层冒充**：只通过 L0 的改动，汇报里写"本地验证通过，CI 与真机未验证"。
- **涉及 Windows 编译的改动**，开发机无法链接时，必须等 L1 通过才能说"完成"。
- **回滚验证每次发布前必跑**：`desktop_headless --audio-source synthetic --force-rollback`，核对 `active_data_plane = legacy_las1`、`codec = pcm16`、`rollback_state = active`。
- **UI 任务额外**：至少一组 Before / After 截图（同场景、同视口、同主题）；有单测的补单测。
- **延迟数字只来自脚本**（`scripts/export_latency_probe.ps1` → `artifacts/latency/latency_probe_latest.json`），不得手写。

---

## 6. ⑦ 发布

按《发布与版本设计规范》第 4 节执行。闭环相关的补充约束：

1. 发布前复核"证据账本"（第 7 节）：样本日期、门控决策、版本一致性。
2. Release 说明必须写**已验证 / 未验证范围**，并列出本版本"待补证据"。
3. 触发 `FORCE_RELEASE` 时，未完成项一律标 `[human-override]`，且在下一个版本的第一个任务里**补证据或明确放弃**。

---

## 7. 证据账本（Evidence Ledger）

账本不是新文件，而是现有产物的集合：

| 证据 | 位置 | 新鲜度要求 | 过期后果 |
|---|---|---|---|
| 门控决策 | `artifacts/release/acceptance_gate.json` | 每次发布前重算 | 不得沿用旧决策 |
| 真机样本 | `artifacts/release/device_acceptance.json` | ≤ **30 天** | 超期 → 发布决策降级为"继续灰度" |
| 延迟探针 | `artifacts/latency/latency_probe_latest.json`（由脚本生成，本地产物） | 与被发布版本同一构建 | 超期不得引用旧数值 |
| 回滚证据 | `desktop_headless --force-rollback` 输出 | 每周 + 每次发布 | 失败 = S1 |
| 版本一致性 | `check_version_sync.ps1`（13 个版本面） | 每次改动 | 失败不得合入 |
| 视觉基线 | `screenshots/`（**当前是旧版，需重建**） | 每次 UI 改动 | 与代码不符的基线视为无效 |

**当前账本的已知空洞**（不得因"代码没改"自动放行）：当前 UI 构建的 30+ 分钟真机长稳；USB direct 10 分钟样本；4 档模式切换重同步回归；`ultra_low_latency` 真机 p95；视觉基线。

---

## 8. ⑧ 观察与 ⑨ 回写

### 8.1 观察窗口（落成清单，而不是"持续监控"）

每次任务开始时，agent 必须先检查：

1. 上一个已发布版本是否有新 Issue / 新 CI 失败；
2. 真机样本日期是否超过 30 天；
3. `VERSION`、tag、`CHANGELOG.md`、文档版本标记是否一致；
4. 上一次汇报里的"下一步唯一建议"是否已处理。

### 8.2 回滚触发条件（满足任一条，先回滚再分析）

- 新版本出现 S0；
- `--force-rollback` 证据不成立；
- 新版本在同一台登记设备、同一场景下，underrun / silence fill 明显高于上一版本的样本；
- 默认主路径被意外改变（`windows_loopback + v2_header + opus` 不再成立）。

回滚手段：停止推广该版本 → 回退到上一 tag → 用户侧用桌面"安全模式"或 `--force-rollback` 临时恢复 → 写入 `known_issues.md`。

### 8.3 回写矩阵（改了什么，必须同步什么）

| 改动 | 必须同步 |
|---|---|
| 桌面 UI | `docs/desktop_ui.md`、`screenshots/`、`CHANGELOG.md` |
| Android UI | `screenshots/`、`CHANGELOG.md`、`app_entry_smoke_test` |
| 控制 / 数据面协议 | `docs/protocol.md`、《协议设计规范》、round-trip 测试 |
| 模式契约（`mode_contract`） | `docs/protocol.md` 模式表、《协议设计规范》第 6 节、《音频链路设计规范》第 7 节 |
| 版本 | 只通过 `bump_version.ps1`；`CHANGELOG.md`、文档版本标记 |
| 发现的新限制 | `docs/known_issues.md`、Release 说明"已知限制" |
| 任何回归 bug | **新增一条会失败的测试或脚本检查**（先红后绿） |

### 8.4 复盘（每个 minor 一次）

回答四个问题，写进 `CHANGELOG.md` 或 `known_issues.md`：这轮哪些问题"处理了但没闭环"？哪些证据已过期？哪个自动化缺口造成了漏检？下一轮第一个任务是什么？

---

## 9. 现有闭环缺口与补齐任务

| ID | 缺口 | 为什么这是缺口 | 补齐方式 |
|---|---|---|---|
| **G1** | 字体未注册却通过测试 | `audio_console_theme_fonts_test` 只断言字体族名字符串，不检查 `pubspec.yaml` | 新增测试：读取 `pubspec.yaml`，断言已注册 `DM Sans` 与 `IBM Plex Mono`（族名与 `AudioConsoleType` 一致）；见下方片段 |
| **G2** | token 被绕过无人发现 | 硬编码色值散落在 5 个文件 | 在 `validate_local.ps1` 或 CI 加 token lint（见下方命令） |
| **G3** | 假控件无人发现 | 设置页三个主题按钮 `onTap` 为空 | lint：`grep -rn "onTap: () {}" lib` 必须为空（或白名单） |
| **G4** | 对比度只靠人工 | `text3` 低于 3:1 一直存在 | 新增单测：对 token 组合计算 WCAG 对比度并断言阈值（正文 ≥ 4.5、图形 ≥ 3） |
| **G5** | 无视觉基线 | `screenshots/` 与现状不符，UI 改动无法比对 | 重建基线；可选引入 Flutter golden 测试（固定视口 360×800、固定字体） |
| **G6** | 样本过期无自动提示 | 30 天规则只在文档里 | 在 `assert_release_gate.ps1` 中检查 `tested_at`，超期时输出明确告警 |
| **G7** | 文档版本滞后无检查 | `architecture.md`、`roadmap.md`、`known_issues.md` 版本标记过期 | 在 `check_version_sync.ps1` 增加"文档版本标记"校验 |
| **G8** | 门控 artifact 的"存在性"字段由本地写入 | `RELEASE_POLICY` 已计划改为 CI 产出阶段写入 | 按 `UPDATE_AND_MAINTENANCE_PLAN` v1.20 项落实 |
| **G9** | 文档与代码常量不一致无检查 | 例：`high_quality` 起始缓冲 120 vs 140 | 在 `export_contracts` 输出基础上，加一个对比 `protocol.md` 模式表的检查脚本（可选） |

**G1 测试片段**（放入 `apps/android_flutter/test/`）：

```dart
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pubspec.yaml 已注册设计系统字体', () {
    final yaml = File('pubspec.yaml').readAsStringSync();
    expect(yaml, contains('fonts:'));
    expect(yaml, contains('family: DM Sans'));
    expect(yaml, contains('family: IBM Plex Mono'));
  });
}
```

**G2 / G3 lint 命令**（在 `apps/android_flutter` 下执行，期望输出为空）：

```powershell
Select-String -Path lib\ui\**\*.dart, lib\widgets\*.dart, lib\main.dart -Pattern 'Color\(0x|Colors\.(white|black|red|blue|green|grey|orange)' |
  Where-Object { $_.Path -notmatch 'audio_console_theme|audio_console_status' }
Select-String -Path lib\**\*.dart -Pattern 'onTap:\s*\(\)\s*\{\s*\}'
```

> 初次运行会命中《UI设计规范》第 2 节 D5 / D4 列出的位置，这正是预期；修复后把它纳入 `validate_local.ps1`。

---

## 10. 单任务执行模板（给 agent）

**开始前**

1. 读 `AGENTS.md` → `docs/MAINTENANCE_PLAN.md` → 与任务相关的设计规范。
2. 跑 8.1 的四项检查。
3. 填第 3.3 节任务模板；写清"回归手段"。

**执行中**

4. 先写验收（测试 / 脚本 / 截图位置），再改代码。
5. 一个任务一个提交，不夹带无关改动。
6. 跑 L0；有 CI 则看 L1；真机项明确标"未验证"或补样本。

**结束时（用《发布与版本设计规范》第 9 节的 9 段汇报）**

- 在"本地验证结果"里逐项写：通过 / 失败 / **未运行（原因）**。
- 在"是否达到发布条件"里引用门控字段，不凭印象。
- "下一步唯一建议"只写一件事，并作为下次任务的 8.1 第 4 项检查。

**示例：《UI设计规范》T1（注册字体）走一遍闭环**

| 环节 | 内容 |
|---|---|
| 感知 | 巡检：`assets/fonts/` 有文件，`pubspec.yaml` 无 `fonts:` |
| 分诊 | S2；P4 UI；flutter-ui；不触碰红线 |
| 方案 | 验收：真机上数字等宽；G1 测试通过 |
| 实施 | `pubspec.yaml` 增加 `fonts:`；新增 G1 测试 |
| 验证 | L0：`flutter analyze`、`flutter test` 通过；L1：CI `flutter` job；真机：对比 Before / After 截图 |
| 门控 | 不影响发布门控；`app_entry_smoke_test` 必须通过 |
| 发布 | 随下个 minor |
| 观察 | 下次任务 8.1：确认无字体相关新 Issue |
| 回写 | `CHANGELOG.md`；重建 `screenshots/`；G1 成为永久回归手段 → **闭环成立** |

---

## 11. 反模式（出现即视为未闭环）

- 修完问题但没有任何回归手段。
- 用"代码没改"为由沿用过期的真机样本或旧延迟数字。
- 只改文档不改脚本，或只改代码不更新文档。
- 把本地通过写成"已验证"，把 CI 未跑写成"已通过"。
- 为了发布顺畅削弱回滚路径或门控检查。
- 在汇报里宣称"持续监控"，却没有对应的下一次任务检查项。
- 一个提交同时做 UI 重构、协议改动和版本递增。
