# LAN Audio 2.0 — 连接体验与音频运行时迁移

**发布目标：v2.0.0，尚未发布。** 起点为 `main@8e3ce28`（`VERSION=1.23`）。正式 v2 首发支持 Windows 和 Linux 发送系统音频，Android 继续接收。因 macOS 正式签名、公证配置未齐，保留其源码、CI 和已发布的 RC 实验包，不列入正式支持。候选分支与 CI 不更改现有稳定版；候选源码已同步为 2.0.0；只有系统音频真机和发布门控通过后，才创建正式 tag 和发布。

## 产品方向

首屏回答三个问题：电脑是否在发送、手机是否已经连接、现在该做什么。Windows、Linux、macOS 共用连接工作台，Android 是随身播放器。双端共享状态含义和排版层级，不强行复用组件。保留桌面窄窗单列、Android 现有导航、深浅色、手动地址和 USB、原来的安全模式入口。

- UI：一条清晰的主操作；配置和诊断是次级工具；没有数据不显示假曲线或数字。
- 动效：只表达连接和可操作性变化，不在音频状态不变时播放循环装饰；支持系统减少动态效果。
- 人机交互：区分启动、等待设备、协商、恢复、停止和错误；分别显示操作反馈，避免遮盖当前连接状态。完成须支持键盘、读屏、狭窄窗口和大号文字。
- 性能：区分 UI 刷新成本、系统采集到实际出声的时延、连接建立/重连耗时。不能用 RTT 或播放缓冲代替端到端延迟。

## 第一片：连接工作台（本地实现）

桌面的 `apps/desktop/web/dashboard-runtime.js` 是可单测的状态映射和单飞刷新边界；`dashboard-v2.css` 负责呈现与动效；现有 Tauri HTML 应用仍负责调用原命令并消费原 snapshot，未改 IPC 数据契约。状态和连接动作按快照呈现，不增设并行的服务状态源。

采样和后台工作分开：隐藏窗口不发起周期采样或重绘画布；恢复可见时立即取一次；后台窗口中已主动触发的命令仍可完成。图表只消费实际的新快照里的发送端采集缓冲值，不重复采样缓存值，不冒充端到端延迟。无证据时不显示基线、丢包或缓冲数字。USB 发现独立于快照，Wi-Fi/USB 自动刷新最多每 15/5 秒一次，手动刷新仍可用。收起的日志和诊断不构建内容，设备列表只有变化时才重建，以保留鼠标/键盘操作位置。

Android 首片在现有 Flutter 播放入口改进状态、主要动作和可滚动布局，保留 Kotlin/Oboe、后台播放和协议处理。参照现有真机基线复查连接、播放、重连及休眠恢复，而不是根据 UI 测试替代真机表现。

## 三套系统采集实现

`AudioCaptureSource` 是平台唯一新增的接缝：每个平台交付真实的系统输出，由同一收帧、编码、UDP/USB 数据面和 Android 接收逻辑消费。不会用麦克风或测试音假装系统输出。显式选择测试音仍可用；Windows 既有兼容回落保留，Linux/macOS 默认遇到权限、设备或会话问题会报错，而不是默默换到测试音。

| 发送端 | 系统采集 | 验证要求与已知边界 |
|---|---|---|
| Windows | 既有 WASAPI loopback | 保持既有默认、开机自启、VB-Cable 诊断与安全模式。真实 Windows 10/11 终端做 A/B。 |
| Linux | 默认输出设备的 PulseAudio monitor（包括 PipeWire Pulse 兼容层） | 运行时需 libpulse 和当前用户音频会话；无 monitor 时不能接麦克风。验证默认输出切换和 USB/Wi-Fi。 |
| macOS（RC 实验） | ScreenCaptureKit 捕获系统输出，Swift helper 与应用一同交付 | 先以 macOS 13+ 为支持底线；验证录屏/系统音频权限拒绝与开启、签名、可分发的 app 包与不同架构。 |

CLI 可以用 `--audio-source system_audio` 选择本机采集，平台标识是 `windows_loopback`、`linux_loopback`、`macos_loopback`。一段候选代码能在三种 runner 编译不等于该平台已经发出声音，也不等于可分发。ADB USB 需要本地 adb 与 Android 授权；自动连接失败时要保留手动地址和诊断。Windows 专用启动项、VB-Cable 反向麦克风和采集 WAV 调试开关不冒充成跨平台功能。

## 2.0 架构迁移顺序

| 里程碑 | 要改什么 | 放行条件 |
|---|---|---|
| M0 展现与基准 | 双端首屏；把 UI 状态从 IPC/Widget 的事件处理里拆出；统一对照样本格式 | 连接状态、按钮、防重复、i18n、缩放、减少动效；模拟基准拒绝缺失与不匹配样本 |
| M0.5 三端采集 | 接入 Linux monitor 和 macOS ScreenCaptureKit，使用既有 Windows 路径；保持应用和 CLI 入口一致 | 三种 runner 构建成功；没有会话或权限时可操作的错误；真机分别采到系统声音而非麦克风 |
| M1 运行时观测 | 在 Rust 采集、编码、分发边界记录真实队列深度、排队时长和分类发送失败；加 UI/原生线程对照数据 | 指标能在发送端与接收端分开取证；关闭观测仍走原路径；实时 Oboe 回调不增加阻塞工作 |
| M2 分配与背压 | 用有界交接替换无界编码队列；每个客户端独立拥有发送任务；普通音频帧和配置/重连标记有不同处理策略 | 受控慢客户端不拖累健康客户端；配置标记有序且不会在拥塞中被丢弃；断开后释放资源；可关闭新路径 |
| M3 兼容与发版 | Wi-Fi、ADB USB、原生 Oboe / AudioTrack、四档模式与多设备互测，完成正式 Windows/Linux 与 Android 打包 | 同硬件真机 A/B 有复现记录，CI 与发布门禁通过，执行回滚演练后再提 2.0 Release |

拆分保持既有依赖方向：桌面/Android 展现 → 各端状态与命令 → Rust 运行时 → 协议/域模型。新的有界队列、接收者所有权和错误策略先作为部署开关验证，不和首屏替换同批硬切。不自动启用 v3，不删除 `legacy_las1 + pcm16`、`synthetic + v2_header` 或 `--no-adaptive-runtime`；主路径保持 `v2_header + opus`，Windows 采集默认仍是 `windows_loopback`。Linux/macOS 使用各自平台采集。

## 性能证据与停止条件

v1.23 基线中的编码交接使用无界通道，一处 watchdog 队列输入为常数，按客户端进行的发送存在串行等待。候选引入有界编码交接与队列指标；还需分别验证队列年龄、峰值深度、丢弃原因、不同客户端和真实音频端到端表现。旧的历史样本不构成本次改动的回归证据。

- 桌面：用窄窗与隐藏状态反复比较快照 IPC 次数、重复画布提交数和控制动作响应；把渲染改善和音频数据面改善分开。
- 合成：同条件运行候选与基线，Wi-Fi/USB 分开，记录首次出声、重连出声与端到端样本的 p50/p95/p99；另压测慢客户端、队列满时的关键标记和重新附着。
- 真机：同一平台内的同一发送机、Android、网络、音频输出和采样协议，分别做至少 30 分钟的 Wi-Fi、USB 长稳。受控录制共用时间基准，测源信号到扬声器的实际时延。覆盖四档模式、原生/回退、断连恢复以及可控的多接收器负载。
- 候选版本在可比条件下新增欠载、出现连续补静音，或 p95 超过既定基线门槛，先停止上量而不是覆盖真实门控记录。Perf 比较脚本的阈值是合成预筛选，不是 2.0 发布批准。

## 可重跑检查

```sh
node --test apps/desktop/tests/dashboard-runtime.test.cjs

# 本地有 Playwright Chromium 时；也可用 LAN_AUDIO_CHROMIUM 指定本地可执行文件。
node apps/desktop/tests/dashboard-browser.cjs

python3 -m unittest discover -s scripts -p 'test_compare_audio_baseline.py' -v
python3 scripts/compare_audio_baseline.py baseline.json candidate.json
```

Chrome 冒烟使用合成 Tauri 快照，验证中英文、开始/停止/恢复、无伪数据、隐藏暂停与减少动效；不证明 WebView2 打包、Windows 服务、真实网络或音频能力。性能比较工具只接受明确标记为合成的数据，测试文件中的 `make_record()` 是样例，拒绝不匹配的条件和缺项，不能产生真机发布结论。

Android 用 Flutter widget 测试验证小屏、大字、状态和动作；Windows、Linux、macOS、Android 原生构建以及真机结果分别登记，检查条目遵循 [Release Policy](RELEASE_POLICY.md)。本地环境未运行的项目不得标记通过。

## 发布前的版本与产物核对

统一由根目录 `VERSION` 写入精确的 `2.0.0`，并同步 workspace Cargo、桌面 Cargo/Tauri、Android pubspec 和发布说明；Cargo.lock 需随对应依赖和包版本一起生成。Android versionCode 必须比 v1.23 构建高，应用 ID、签名接续，不做破坏性升级。Linux 提供明确的运行依赖与安装文件；macOS 可分发产物需将 helper 放在 App 内、完成签名和公证；Windows 保持现有安装及回滚入口。正式验收先跑 Windows/Linux 到 Android 的实际音频测试，各包含 Wi-Fi 和 USB，再走正式发布流程，不以强制覆盖替代这一步。

### 升级与保留设置

- 在首组实机验收前，先安装已发布的 v1.23 Android APK，保存一个非默认总增益值和连接配置；再原地升级到同架构的 v2 签名候选包，不卸载或清空数据，验证设置、连接与播放都保留。检查应用 ID、签名和版本号只能证明安装条件一致，不替代这一步。
- Windows 验收要分别切换「登录时启动」和「自动推流」并重启，确认两者不会互相修改，再验证保留的安全模式。

### 候选构建与生产发布分开

- `vnext-sender-ci.yml` 验证 Windows、Linux、macOS（Apple Silicon 与 Intel）编译和测试；Linux 可额外用虚拟 PulseAudio monitor 验证系统输出路径。虚拟 sink 是受控集成样本，不是实机扬声器回放。
- `vnext-sender-package.yml` 生成 Windows 安装程序、Linux x64 DEB 和两架构 macOS App 校验包。校验包原始产物在 Actions；已选定的校验包用于 v2.0.0-rc.1 预发布，不是正式版；macOS 临时签名不是 Developer ID 或公证，Android 正式签名沿用既有每 ABI 发布链。
- 老 `Release (v1 only)` 流程只发布 v1 的 Windows/Android。v2 不得借老 tag 流程发出残缺产物，不得复用 v1.23 的历史手动覆盖。生产发布必须与已验证的确切版本和源码对应，并按签名、校验和与 Windows/Linux 两端共四组真实测试门控。
