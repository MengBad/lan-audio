# LAN Audio UI 设计规范

## 当前设计候选：小岛 / 控制台

- **Android 与桌面默认小岛。** 旧外观设置安全迁移。Android 的控制台提供深色和浅色，桌面提供深青控制台。颜色由 token 提供，形态由 ThemeExtension / CSS 提供；沿用有许可证的现有 DM Sans 和系统中文回退。原创音箱是矢量装饰，不作为唯一状态提示。
- **Android 播放。** PC 到手机拓扑、响应速度至音质的四档命名、三项现有数据、断开连接主操作。折线只绘制服务端回传的接收抖动指标（毫秒），不使用 RTT/缓冲推断端到端延迟，不画虚构基准。无数据使用占位或空图；缓冲仍使用实际毫秒数据，而非虚构帧数。
- **Android 连接。** 同一个可滚动布局保留自动发现、手动 IP 和 USB；明确选中与连接，发现来源只来自已有发现元数据。桌面也保留原有运行和 IPC 状态映射，停止推流用危险描边。
- **验证。** 中文/英文、高字号、窄屏、减少动效和主题对比度。仓库 `screenshots/` 的桌面推流画面是已运行前端的测试夹具；Android 的 `android-ui-widget-renders` 来自实际 Flutter 组件的测试渲染，不代表实机音频；独立的 APK 虚拟 ADB 回归验证音频写入。
- 这是独立 **UI** 候选，不覆盖已发布的 v2.0.0，不改协议、采集/播放、编码、回滚、权限或正式发布设置。


> 对应版本：v1.19｜整理日期：2026-12-12
> 适用范围：`apps/android_flutter`（Flutter）与 `apps/desktop`（Tauri + `web/index.html`）
> 事实来源：`lib/ui/audio_console_theme.dart`、`lib/ui/audio_console_status.dart`、`lib/ui/pages/*`、`lib/widgets/*`、`apps/desktop/web/index.html`、`docs/desktop_ui.md`、`.github/copilot-instructions.md`
> 冲突规则：本文第 2 节描述"现状"，第 9 节描述"要改成什么"。第 9 节未列出的现状视为合法，不要顺手重构。

---

## 0. 给 agent 的使用说明

1. 本项目已有设计系统 **Audio Console Dark**（深色，teal 强调色）。本规范是在它之上收敛和修正，**不要新建第二套设计系统，也不要换品牌色**。
2. 开始任何 UI 任务前，先按 `AGENTS.md` 的"默认执行路径"读完规则文档，并遵守它的发布门控。与 UI 相关的门控项：
   - `main.dart` 仍调用 `buildAudioConsoleTheme()`
   - 生产入口是 3-tab `IndexedStack`：`PlayPage` / `ConnectPage` / `SettingsPage`
   - `PlayPage` 仍挂载 `ModeSelectorWidget` / `DangerActionButton` / `LatencyChartWidget`
   - `MoreServerData` 仍是 `ConnectPage` 的数据契约（`more_page.dart` 文件必须保留）
   - 生产入口不得出现 `MVP` 标题
3. 不得改动的 widget Key（测试依赖）：`primary_action`、`danger_action`、`retry_action`、`play_status_chip`、`play_status_chip_label`、`play_status_text`、`mode_button_<id>`。
4. 不属于本规范的范围：协议、播放链路、主路径与回滚路径的逻辑。UI 只能通过 `lan_audio_domain` 的 snapshot 契约读取状态。
5. 每项改动必须可独立提交。改完运行：`flutter analyze`、`flutter test`（含 `test/app_entry_smoke_test.dart`）、`scripts/check_version_sync.ps1`；若改了桌面 Rust 代码，再跑 `cargo check -p lan_audio_desktop`。同时更新 `docs/desktop_ui.md`。
6. 汇报格式沿用 `AGENTS.md` 的 9 段结构。不要把"未验证"写成"已完成"。

---

## 1. 设计背景与原则

### 1.1 用户与气质（来自 `.github/copilot-instructions.md`）

- 主要用户：普通非技术用户，场景是"把手机快速变成电脑的局域网音箱"。
- 品牌气质：**简洁、专业、可信赖**。情绪目标：一眼看懂、连接时不焦虑、确信播放稳定。
- 视觉反方向：花哨装饰、首屏堆满调试信息、含义模糊的控件。
- 主题策略：项目既定方向是**深浅双主题，默认跟随系统，可手动覆盖**（当前只实现了深色，见 D4）。

### 1.2 设计原则

1. **状态先行**：3 秒内能回答"现在在不在推流 / 连上了没有 / 延迟多少 / 下一步做什么"。
2. **一屏一个主操作**：每屏最多一个实心强调色按钮。
3. **主路径明确，回滚显式**：界面必须能区分"推荐路径"和"安全模式（回滚）"，回滚入口放在高级区并二次确认。
4. **工程细节折叠**：`windows_loopback`、`v2_header`、`legacy_las1` 等字段只出现在诊断区，并翻译成人话。
5. **两端同源**：Android 与桌面共用同一套 token（同名同值），只在交互形态上遵循各自平台。
6. **诚实**：没有接通的控件不展示，没有数据时显示 `--` 而不是假曲线。

---

## 2. 现状诊断（以代码为准，已逐项核对）

| ID | 问题 | 位置 | 影响 |
|---|---|---|---|
| D1 | **字体从未被加载**：`pubspec.yaml` 的 `flutter:` 段只有 `uses-material-design: true`，没有 `fonts:`。`assets/fonts/` 下的 DM Sans、IBM Plex Mono 文件存在，但未注册；`audio_console_theme_fonts_test.dart` 只断言字体族名字符串，所以测试通过。 | `apps/android_flutter/pubspec.yaml` | Android 实际显示系统字体，数字不等宽，与设计系统不符；这是"看起来不精致"的主因之一 |
| D2 | **text3 对比度不达标**：`#4A5568` 在 bg 上 2.55:1，在 surface 上 2.06:1。它被 `AudioConsoleType.caption`（10px）和桌面 `.latency-meta` 用来显示可读文字。 | `audio_console_theme.dart`、`index.html` | 小号灰字几乎看不见 |
| D3 | **状态球图标对比度不足**：播放中图标是 `Colors.white`，底色 teal，对比度 1.91:1。 | `play_page.dart` | 核心状态图标发虚 |
| D4 | **假控件**：设置页"主题：浅色 / 深色 / 自动"三个按钮 `onTap` 都是空函数，"深色"被硬编码选中。 | `settings_page.dart`（约 610-635 行） | 用户点了没反应，损害可信感 |
| D5 | **越界色值（绕过 token）**：`#FF4444`、`#FFB300`、`#6B7A99`、`#00D4AA`、`#1A2035` 出现在 `mic_status_widget.dart` 与 `main.dart`（约 2064-2070 行）；`#60A5FA` 出现在 `latency_chart_widget.dart`；`danger_action_button.dart` 内联 `rgba(239,68,68,…)`；`power_saving_guide_page.dart` 使用 `Colors.black54` / `Colors.blueAccent`（按浅色主题写的，放在深色底上几乎不可读）。 | 见左 | 同一语义出现多种色值；省电指引页可读性差 |
| D6 | **两端 token 漂移**：字体（Android DM Sans + IBM Plex Mono / 桌面系统字体 + SF Mono）、卡片圆角（14 / 10）、按钮圆角（10 / 8）、`--card-radius:12px` 已定义但未使用、边框透明度（0.07、0.12 / 0.09、0.14）、最小字号（10 / 9px，桌面有 18 处 9-11px）。 | `audio_console_theme.dart`、`index.html` | 两端像两个产品 |
| D7 | **桌面"停止推流"是实心红按钮**（`.primary.stop`）。停止是常规操作，而 Android 端把"停止"做成危险描边按钮，两端语义不一致；实心红与主按钮争夺注意力。白字在 `#EF4444` 上仅 3.76:1。 | `index.html` | 视觉噪音、不一致 |
| D8 | **桌面控件观感粗糙**：原生 `select` / `checkbox`；章节标题用 emoji（🎤 🔊）；更新提示只有一行带色文字，没有容器；焦点样式只有 `1px outline`。 | `index.html` | 廉价感、键盘可见性差 |
| D9 | **Android 可达性**：`CapsuleButton` 是 `GestureDetector`，无 Ink 反馈、无语义，高度约 38dp（小于 48dp）；`ModeSelectorWidget` 一行排 4 个胶囊（水平 padding 16），窄屏有溢出风险（未实测）。 | `capsule_button.dart`、`mode_selector_widget.dart` | 误触、读屏不可用 |
| D10 | **`screenshots/` 是旧版**：5 张图显示 4 个 tab（Discover/History/EQ/Settings）与渐变状态球，与 v1.19 的 3 tab 不符。`docs/MAINTENANCE_PLAN.md` 的 P4 要求补视觉回归基线。 | `screenshots/` | README 展示与真实界面不符 |
| D11 | **Play 页语义重叠**：主按钮"断开连接"与危险按钮"停止播放"同屏并列，两者的区别对用户不清晰。 | `play_page.dart` | 需产品确认，见第 10 节 |
| D12 | **体量与遗留**：`main.dart` 2201 行、`index.html` 1886 行；`apps/desktop/web/index_full.html`（1135 行）没有任何引用；`MorePage` 自 v1.15 起不再挂载，但 `more_page.dart` 仍承载 `MoreServerData`。 | 见左 | 维护成本，非视觉问题 |

---

## 3. 视觉方向

**暗色控制台**：低饱和中性底色 + 单一强调色 teal。用"信号感"的元素做点缀：状态点、延迟曲线、等宽数字。

- 层级靠明度差（bg → bg2 → surface → surface2）和 1px 细边框表达，不靠重阴影。
- 渐变：不使用。glow 只用于"正在工作"的状态（状态球、运行中状态点）。
- teal 只代表"正常工作 / 主操作 / 选中"；amber 代表"需注意"；红色代表"错误或破坏性操作"。
- 数字（延迟、缓冲、地址、日志）一律等宽。

---

## 4. 设计 Token

### 4.1 颜色（深色，唯一已实现的主题）

| Token | 值 | 用途 | 与现状 |
|---|---|---|---|
| `bg` | `#0C0F14` | 页面底 | 不变 |
| `bg2` | `#131720` | 内嵌底、图表底 | 不变（桌面延迟卡应改用它，现为硬编码 `#131720`） |
| `bg3` | `#1A1F2C` | 更深的内嵌块 | 不变 |
| `surface` | `#1E2433` | 卡片 | 不变 |
| `surface2` | `#252B3B` | 输入框、chip、hover | 不变 |
| `border` | `rgba(255,255,255,0.07)` | 卡片描边、分割线 | 不变；桌面 0.09 统一为 0.07 |
| `borderStrong` | `rgba(255,255,255,0.12)` | 输入框、次按钮描边 | 不变；桌面 0.14 统一为 0.12 |
| `text` | `#F0F2F7` | 主文字 | 不变 |
| `text2` | `#8892A4` | 次要文字（所有需要阅读的灰字都用它） | 不变 |
| `text3` | **`#6B7789`** | 仅用于禁用态与装饰，**禁止用于需要阅读的文字** | **变更**（原 `#4A5568`） |
| `teal` | `#00D4AA` | 强调、主按钮、运行中 | 不变 |
| `tealDim` | `rgba(0,212,170,0.12)` | 强调底色 | 不变 |
| `tealGlow` | `rgba(0,212,170,0.25)` | 运行中光晕 | 不变 |
| `amber` | `#F59E0B` | 警告、连接中 | 不变 |
| `error` | `#EF4444` | 错误的图形、边框、图标 | 不变 |
| `errorText` | **`#F87171`** | 错误文字、危险按钮文字 | **新增** |
| `dangerSolid` | **`#DC2626`** | 实心危险按钮背景（仅确认对话框内） | **新增** |
| `info` | **`#60A5FA`** | 基线曲线、中性提示 | **新增**（取代散落的 `#60A5FA`） |

**对比度（WCAG 相对亮度实算）**

| 前景 / 背景 | 对比度 | 结论 |
|---|---|---|
| `text` / bg | 17.14 | 通过 |
| `text` / surface | 13.83 | 通过 |
| `text2` / bg | 6.12 | 通过 |
| `text2` / surface | 4.94 | 通过 |
| `text2` / surface2 | 4.50 | 刚好，仅用于 12px 及以上 |
| `teal` / surface | 8.11 | 通过 |
| bg 色文字 / teal 按钮 | 10.05 | 通过（主按钮标签用 bg 色） |
| `amber` / surface | 7.21 | 通过 |
| `errorText` / surface | 5.60 | 通过 |
| `error` / surface | 4.12 | 仅用于图形与 ≥18px 文字 |
| 白 / `dangerSolid` | 4.83 | 通过 |
| 白 / teal | **1.91** | **禁止**（D3） |
| 旧 `text3` / surface | **2.06** | **禁止**（D2） |
| 新 `text3` / surface | 3.41 | 仅图形与禁用态（≥3:1） |

### 4.2 状态色映射（两端统一）

| 语义 | Android `ConsoleUiState` | 桌面 `service_status` / 会话状态 | 颜色 | 必须附带的非颜色线索 |
|---|---|---|---|---|
| 空闲 | `idle` | `not_started` / `disconnected` | `text2` | 空心点 + 文案"空闲 / 未启动" |
| 连接中 / 启动中 | `connecting` | `starting` / `handshaking` / `negotiated` | `amber` | 旋转指示器 |
| 缓冲 / 恢复 | `buffering` | `reconfiguring` / `recovering` | `teal`（淡） | **旋转指示器**（不能只靠透明度和"推流中"区分） |
| 推流中 | `streaming` | `running` / `streaming` | `teal` + glow | 呼吸动画 + 文案 |
| 停止中 | — | `stopping` | `amber` | 旋转指示器 |
| 错误 | `error` | `error` | `error` / `errorText` | 错误图标 + 原因 + 下一步 |
| 安全模式（回滚） | — | `rollback_state = active` | `amber` | 显式标签"安全模式" |

信号质量（`ServerCard`、Play 页网络图标，按 RTT）：`< 30 ms` teal；`30–100 ms` amber；`> 100 ms` error；未知 `text3`。**必须同时显示数值或换图标**，不能只靠色点。

### 4.3 字体

| 用途 | 字体 | 说明 |
|---|---|---|
| 界面文字 | **DM Sans** | 文件已在 `apps/android_flutter/assets/fonts/dm_sans/`，许可证见 `docs/licenses/` |
| 数字、地址、日志、指标 | **IBM Plex Mono**（Regular + Medium） | 同上 |
| 中文及缺字回退 | 系统字体（Android Noto Sans CJK；Windows `Microsoft YaHei UI`） | DM Sans 不含中文字形 |

**必须修复（D1）**：Android 在 `pubspec.yaml` 注册字体；桌面通过 `@font-face` 内嵌同一批字体文件（拷贝到 `apps/desktop/web/fonts/`，随附 OFL 许可文件）。

字号阶梯（两端共用；桌面正文可用 13，Android 用 14）：

| 角色 | 字号 / 字重 | 用途 |
|---|---|---|
| hero-number | 28 / 600 mono | 单个核心数字（延迟） |
| title | 20 / 600 | 页面标题、状态标题（现 Play 页用 700，统一为 600） |
| subtitle | 16 / 600 | 卡片标题 |
| body | 14 / 400（桌面 13） | 正文、设置项 |
| meta | 12 / 400 mono | 指标行、地址、副文本 |
| caption | **11** / 500 | 区块小标题（现 Android 10、桌面 9-10，**最小字号提升到 11**） |

规则：全应用最小 11；字重只用 400/500/600/700（700 仅限强调数字）；中文不加字距、不用斜体；中文正文行高 ≥ 1.5；英文小标题可大写 + `letterSpacing 0.6`，中文标题不大写。

### 4.4 间距、圆角、尺寸、动效

| 类别 | Token |
|---|---|
| 间距 | `xxs 4`、`xs 8`、`sm 10`、`md 12`、`lg 16`、`xl 20`（现有）；**新增 `xxl 24`**。新代码优先用 4/8/12/16/24。 |
| 圆角 | chip/输入框 **6**；按钮 **10**；卡片 **14**；胶囊 **20**。桌面卡片 10 → 14，按钮 8 → 10。 |
| 尺寸 | 状态球 100；底栏 56；服务器卡最小高 64；Android 触控目标 ≥ 48dp（胶囊 ≥ 44）；桌面主按钮高 40（现 36），次级控件高 32。 |
| 阴影 | Android 卡片沿用 `AudioConsoleShadow.section`；桌面不加阴影，用边框。 |
| 动效 | 状态过渡 200 ms；指标淡入 150 ms；状态球呼吸 2000 ms；桌面 hover/按压 150 ms。缓动用 ease-in-out。 |
| 减少动效 | Flutter：`MediaQuery.disableAnimations` 为真时关闭呼吸与位移；桌面：`prefers-reduced-motion`。只保留颜色变化。 |

### 4.5 图标

- Android：沿用 Material Icons（现用 `volume_up`、`wifi_off`、`error`、`signal_wifi_*`、`play_circle_outline`、`link`、`settings`）。
- 桌面：用内联 SVG，16px，1.5px 描边，默认 `text2`，激活 `teal`。**替换所有 emoji 图标**（🎤、🔊）。

### 4.6 浅色主题调色板（目标态，P3 落地）

项目既定"深浅双主题、跟随系统"，下面是经对比度校验的浅色值：

| Token | 值 | 校验 |
|---|---|---|
| `bg` | `#F5F7FA` | — |
| `bg2` / `surface2` | `#EEF1F5` | — |
| `surface` | `#FFFFFF` | — |
| `border` | `rgba(15,20,27,0.10)` | — |
| `text` | `#0F141B` | 18.48:1（白底） |
| `text2` | `#4A5568` | 7.53:1（白底），6.64:1（surface2） |
| `text3` | `#6B7789` | 4.54:1（白底），仅禁用/装饰 |
| `teal` | `#00806A` | 4.89:1（白底）；白字在其上 4.89:1 |
| `amber` | `#B45309` | 5.02:1（白底） |
| `error` / `errorText` | `#B91C1C` | 6.47:1（白底） |

---

## 5. 布局

### 5.1 Android（3 tab，不得增减）

底栏：**播放 / 连接 / 设置**（`BottomNavigationBar`，`IndexedStack`），底栏高 56，选中 teal，未选 `text2`。

- **播放页**（水平边距 24，垂直 16），自上而下：状态球 → 状态标题（"正在播放 / 未连接"）→ 状态 chip + 详情行 → 服务器名 + 网络质量图标 → 模式胶囊 → 主按钮（连接 / 断开）→ （错误时）重试 → 停止播放 → 分割线 → 单行指标（仅已连接）→ 蓝牙延迟提示（amber）→ 延迟曲线 → 音质条（codec · 采样率 · 声道）。
- **连接页**（边距 16）：可用服务器（mDNS 自动发现）→ 最近连接 → 手动输入 IPv4 → USB 连接 / 状态 → 扫描。
- **设置页**（边距 16）：播放设置 → 音频处理（均衡器：60 Hz / 1 kHz / 10 kHz 三段 + 预设"平直 / 低音增强 / 人声清晰 / 高频亮丽"；响度标准化；主增益 0–30 dB）→ 应用设置（语言、主题、后台播放、自动连接、独占音频焦点、麦克风、检查更新、版本、调试信息）。

### 5.2 桌面（Tauri 单页）

- 窗口默认 480×580，最小 400×500；内容区 `max-width: 560px` 居中；断点 580px / 360px。
- 自上而下：Header（标题 + 语言）→ 更新 banner（条件）→ **Hero 卡**（状态点 + 标题、连接地址、推荐连接、活跃设备列表 ≤ 4、QR（运行时）、主按钮、下一步提示、错误与防火墙指引）→ 延迟卡（运行时）→ 麦克风卡 / 音量卡（条件）→ 设置卡（音频源、模式、codec、开机自启、启动时自动推流）→ 诊断（默认折叠）。
- **首屏必须可见**（`docs/desktop_ui.md`）：服务状态、当前音频源、本机连接地址、已连接设备数与列表。
- 主按钮：未运行 = "启动推流"（teal 实心）；运行中 = "停止推流"（**危险描边**，见 D7）。

---

## 6. 组件规范

### 6.1 按钮

| 类型 | 样式 | 用法 |
|---|---|---|
| 主按钮 | teal 底，标签色 `bg`，圆角 10，Android 高 ≈ 48，桌面 40；disabled 透明度 0.4；加载中显示旋转圈（桌面 `.primary.loading`） | 每屏最多 1 个 |
| 次按钮 | `surface2` 底，`borderStrong` 描边，文字 `text` | 取消、导出 |
| 文字 / tonal 按钮 | 无底或 `tealDim` 底，teal 文字（桌面 `.copy-btn`） | 复制地址、前往下载 |
| 危险描边 | `error` 10% 底，`error` 30% 描边，文字 `errorText`，圆角 14 | **停止推流 / 停止播放**（`DangerActionButton` 是基准实现） |
| 危险实心 | `dangerSolid` 底，白字 | 仅限确认对话框内的破坏性操作 |

### 6.2 胶囊选择器 `CapsuleButton`

选中：teal 底 + `bg` 色文字；未选：透明底 + `text3` 30% 描边 + `text` 文字；圆角 20；高度 ≥ 44。必须使用 `Material` + `InkWell` 并包 `Semantics(button: true, selected: …)`。`ModeSelectorWidget` 在窄屏必须不溢出（用 `Wrap` 或横向滚动）；禁用时整体透明度 0.5，但允许断开时预选模式。

### 6.3 状态元素

- **状态球（Android，100px）**：推流中 = teal 实心 + `tealGlow`（blur 24 / spread 4）+ **图标用 `bg` 色（D3）**；空闲 = 透明 + `text2` 2px 描边 + `text2` 图标；错误 = `error` 实心 + 白色图标（图形对比度 3.76 可接受）。呼吸动画仅在推流中。
- **状态 chip**：`surface2` 底，`border` 描边，圆角 10，mono 12，teal 文字。
- **状态点（桌面，8px）**：空闲 `text2`；运行中 teal + `0 0 8px rgba(0,212,170,.6)`；处理中 amber；错误 `error`。

### 6.4 卡片

`surface` 底，1px `border`，圆角 14，内边距 16。桌面区块小标题：英文大写 11px `text2`，中文不大写。卡片之间间距 8–16。

### 6.5 `ServerCard`

最小高 64；选中 = teal 1.5px 描边，未选 = `border` 1px。左 wifi 图标 22；中间"名称（14/600）+ `IP:端口 · 来源`（mono）"；右侧"信号点 + RTT 数值（mono）"，颜色规则见 4.2。

### 6.6 延迟曲线（`LatencyChartWidget` / 桌面 `#latencyCanvas`）

当前延迟 = teal 实线；基线 = `info` 虚线；网格 = 白 5%；曲线为 Catmull-Rom 平滑；标题 + 当前值（mono teal）+ 图例；无数据显示 `--` 且不画线；桌面高度 70。刷新不超过 30 fps。

### 6.7 设备列表（桌面 `recentClientsList`）

最多 4 行；每行：设备名、模式、RTT。**不得出现"断开该设备"按钮**——单设备断开命令尚无稳定契约（`docs/desktop_ui.md` TODO，已 deferred）。

### 6.8 Banner

容器：1px 描边 + 12% 语义色底 + 圆角 10 + 内边距 8×12；左图标，中文案，右文字按钮。类型：错误 / 安全模式 / 更新可用。**同屏最多 1 条**，优先级：错误 > 安全模式 > 更新。更新 banner 必须是静默后台检测，只跳转 GitHub Release 页，**不自动下载安装**（`AGENTS.md` 禁止事项）。

### 6.9 表单控件

- 桌面 `select`：自绘箭头，高 32，圆角 6，`surface` 底，`borderStrong` 描边，聚焦 2px teal 环；禁用透明度 0.5。
- 桌面 `checkbox` → 开关（28×16，开启 teal）。
- 滑块：teal（桌面已用 `accent-color`）；Android 用主题 primary。
- 桌面全局 `:focus-visible { outline: 2px solid var(--teal); outline-offset: 2px; }`。

### 6.10 安全模式（回滚）

入口放在设置 / 高级区，amber 文字按钮。点击必须二次确认，文案沿用现有 `rollbackConfirm`；确认后顶部显示"安全模式（兼容通道）"banner 与恢复入口。

### 6.11 诊断区

默认折叠；分组 Sending / Capture / Playback-control / Logs；标签人话化（`tx_packets` 显示为"已发送包数"）；mono，字号 ≥ 11。

### 6.12 空状态与错误

三段式：**发生了什么 → 可能原因 → 怎么办**，并给一个操作按钮。例：未发现设备 →"请确认手机与电脑在同一 Wi-Fi，或改用 USB 连接"→「重新扫描」「USB 连接」。防火墙指引沿用折叠 `details`。

---

## 7. 文案与国际化

- **中英双语必须成对**：Android 用 `tr('中文', 'English')`；桌面在 `index.html` 的 `zh` / `en` 字典里成对添加。默认跟随系统语言（`zh*` → 中文，否则英文），并保留可见的语言切换。
- **术语**（新文案遵循；已有字符串不要为改名而改动，以免破坏测试）：

| 概念 | 用词 |
|---|---|
| PC 向手机发送音频 | 推流（桌面"启动推流 / 停止推流"，Android 状态"推流中"） |
| 手机侧播放 | 播放 |
| 回滚路径 | 安全模式 |
| 手机连接的 PC | Android 端沿用"服务器"，桌面端用"本机 / 发送端" |

- 按钮以动词开头；数字与单位之间加空格（新文案写"64 ms"）。
- 错误文案不暴露 snake_case 字段名；字段名只在诊断区出现。
- 现有状态词：Android `空闲 / 连接中 / 缓冲中 / 推流中 / 异常`；桌面 `未启动 / 启动中 / 运行中 / 停止中 / 错误`。

---

## 8. 无障碍

- 正文对比度 ≥ 4.5:1，图形与控件边界 ≥ 3:1（以 4.1 节表格为准）。
- 触控目标：Android ≥ 48dp；桌面可点击区域 ≥ 28px。
- 状态必须有第二通道（图标、文案或数值），不能只靠颜色。
- 系统字体放大到 1.3 倍时，布局不得截断关键文字（Play 页必须可滚动）。
- 所有可点击控件有语义标签；滑块朗读当前值与单位（dB / %）。
- 桌面全程键盘可操作，焦点环始终可见。

---

## 9. 迁移任务（按优先级）

### P0 — token 与可读性（不改布局，风险最低）

| 任务 | 文件 | 验收 |
|---|---|---|
| **T1** 注册字体：`pubspec.yaml` 增加 `fonts:`（DM Sans 变量字体；IBM Plex Mono 的 Regular=400、Medium=500）；确认 `flutter test` 通过 | `apps/android_flutter/pubspec.yaml` | 真机上数字为等宽；`audio_console_theme_fonts_test` 通过 |
| **T2** `text3` 改为 `#6B7789`；`caption` 默认色改 `text2`、字号 10 → 11 | `audio_console_theme.dart`；桌面 `.latency-meta`、`.group-title` 等 9-10px 样式 | 全应用无低于 11 的文字；无用 `text3` 渲染的可读文字 |
| **T3** 状态球图标在推流中用 `AudioConsoleColors.bg` | `play_page.dart` | 对比度 ≥ 3:1 |
| **T4** 新增 `errorText` / `dangerSolid` / `info` token，替换 D5 列出的全部硬编码色值 | `audio_console_theme.dart`、`mic_status_widget.dart`、`main.dart`、`latency_chart_widget.dart`、`danger_action_button.dart` | `grep -rn "Color(0x" lib/ui lib/widgets lib/main.dart` 只剩 `audio_console_theme.dart` 与 `audio_console_status.dart` |
| **T5** 省电指引页改用 token（`black54` → `text2`，`blueAccent` → `teal`） | `power_saving_guide_page.dart` | 深色底上可读；`power_saving_guide_test` 通过 |
| **T6** 桌面补全 token（见第 11 节）、统一边框透明度与最小字号、加 `:focus-visible` 与 `prefers-reduced-motion` | `apps/desktop/web/index.html` | 与 Android 同名同值 |
| **T7** 桌面内嵌 DM Sans / IBM Plex Mono（`@font-face`） | `apps/desktop/web/fonts/` | 离线可用，无外部请求 |

### P1 — 组件一致性

| 任务 | 验收 |
|---|---|
| **T8** 桌面"停止推流"改危险描边（`.primary.stop`）；主按钮高 36 → 40；卡片圆角 → 14，按钮 → 10；延迟卡底色用 `var(--bg2)` | 两端"停止"视觉一致 |
| **T9** 桌面 select / checkbox 自绘；emoji 标题改 SVG；更新提示改 banner 容器 | 无原生控件外观，无 emoji 图标 |
| **T10** `CapsuleButton` 改 Material + InkWell + Semantics，最小高 44；`ModeSelectorWidget` 窄屏不溢出 | 新增 360dp 宽度的 widget test |

### P2 — 诚实与基线

| 任务 | 验收 |
|---|---|
| **T11** 主题选择器：真正实现之前，**隐藏**（或置灰并标"即将推出"），不保留无效点击；同步 `settings_page_test.dart` | 设置页无空 `onTap` |
| **T12** 重新生成 `screenshots/`：桌面 480×580；Android 360×800；至少覆盖 Play（推流中、空闲）、Connect、Settings；更新 README 引用，作为视觉回归基线 | `screenshots/` 与 v1.19 UI 一致 |

### P3 — 扩展与清理

| 任务 | 说明 |
|---|---|
| **T13** 浅色主题 | 按 4.6 节落地：`buildAudioConsoleLightTheme()`、`ThemeMode` 持久化（跟随系统 / 浅色 / 深色）、桌面 `[data-theme="light"]`；完成后 T11 的选择器才可恢复 |
| **T14** 清理 | 确认后归档 `index_full.html`；把 `MoreServerData` 拆到 `models/`，保证 `app_entry_smoke_test` 通过后再评估 `more_page.dart` 的去留 |

---

## 10. 待产品确认（agent 不得自行决定）

1. **Play 页"断开连接"与"停止播放"并列**（D11）：是合并为一个主操作，还是保留并明确两者区别？
2. **桌面窗口宽度**：保持窄窗单栏（现状），还是在宽窗口下启用双栏？
3. **浅色主题**是否排期（项目设计上下文要求双主题，但代码与路线图尚未落地）。

---

## 11. 桌面 CSS Token 片段（T6 / T7）

为减少 diff，保留旧变量名作为别名：

```css
@font-face { font-family: 'DM Sans'; src: url('fonts/DMSans-Variable.ttf') format('truetype'); font-weight: 100 1000; font-display: swap; }
@font-face { font-family: 'IBM Plex Mono'; src: url('fonts/IBMPlexMono-Regular.ttf') format('truetype'); font-weight: 400; font-display: swap; }
@font-face { font-family: 'IBM Plex Mono'; src: url('fonts/IBMPlexMono-Medium.ttf') format('truetype'); font-weight: 500; font-display: swap; }

:root {
  --bg: #0C0F14;  --bg2: #131720;  --bg3: #1A1F2C;
  --surface: #1E2433;  --surface2: #252B3B;
  --border: rgba(255,255,255,0.07);  --border-strong: rgba(255,255,255,0.12);
  --text: #F0F2F7;  --text2: #8892A4;  --text3: #6B7789;
  --teal: #00D4AA;  --teal-dim: rgba(0,212,170,0.12);  --teal-glow: rgba(0,212,170,0.25);
  --amber: #F59E0B;  --error: #EF4444;  --error-text: #F87171;
  --danger-solid: #DC2626;  --info: #60A5FA;

  --sp-1: 4px; --sp-2: 8px; --sp-3: 12px; --sp-4: 16px; --sp-5: 20px; --sp-6: 24px;
  --r-chip: 6px; --r-button: 10px; --r-card: 14px; --r-pill: 20px;
  --font-ui: 'DM Sans', 'Segoe UI', 'Microsoft YaHei UI', 'Microsoft YaHei', sans-serif;
  --font-mono: 'IBM Plex Mono', Consolas, 'Courier New', monospace;
  --dur-fast: 150ms; --dur-state: 200ms; --dur-pulse: 2000ms;

  /* 旧名别名：避免一次性改动 1800 行 */
  --panel: var(--surface);  --line: var(--border);
  --accent: var(--teal);  --accent-dim: var(--teal-dim);  --accent-glow: var(--teal-glow);
  --warn: var(--amber);  --muted: var(--text2);  --mono: var(--font-mono);
}

body { font-family: var(--font-ui); font-variant-numeric: tabular-nums; }
:focus-visible { outline: 2px solid var(--teal); outline-offset: 2px; }
@media (prefers-reduced-motion: reduce) {
  *, *::before, *::after { animation: none !important; transition: none !important; }
}
```

Android 对应：在 `audio_console_theme.dart` 的 `AudioConsoleColors` 中新增 `errorText`、`dangerSolid`、`info`，把 `text3` 改为 `0xFF6B7789`；在 `AudioConsoleSpacing` 中新增 `xxl = 24`。

---

## 12. 验收清单（Definition of Done）

- [ ] 真机截图确认 Android 使用了 DM Sans / IBM Plex Mono，桌面离线也使用同款
- [ ] 全应用无低于 11 的文字，无用 `text3` 渲染的可读文字
- [ ] 无绕过 token 的颜色硬编码（`grep` 校验）
- [ ] 每屏最多一个实心强调色按钮；两端"停止"样式一致
- [ ] 设置页没有任何 `onTap` 为空的控件
- [ ] 所有状态都有颜色之外的第二通道
- [ ] 窄屏（360dp）与系统字体 1.3 倍下无溢出或截断
- [ ] 开启系统"减少动效"后，无呼吸与位移动画
- [ ] `flutter analyze`、`flutter test`（含 `app_entry_smoke_test`）通过；`check_version_sync.ps1` 通过
- [ ] `docs/desktop_ui.md` 与 `screenshots/` 已同步
- [ ] 主路径 `windows_loopback + v2_header + opus` 与回滚路径 `legacy_las1 + pcm16` 未受影响
