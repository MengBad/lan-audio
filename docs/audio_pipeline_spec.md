# LAN Audio 音频链路设计规范

> 对应版本：v1.19｜整理日期：2026-12-12
> 事实来源：`docs/architecture.md`、`docs/audio_capture.md`、`docs/protocol.md`、`docs/RELEASE_POLICY.md`、`docs/MAINTENANCE_PLAN.md`、`docs/UPDATE_AND_MAINTENANCE_PLAN.md`、`CHANGELOG.md`、`crates/lan_audio_domain/src/lib.rs`
> 范围：从 Windows 采集到 Android 出声的整条链路。链路上的**稳定性与延迟**是项目第一、第二主线，本文所有规则都服务于这两点。

---

## 0. 给 agent 的使用说明

1. 音频链路改动**必须有证据**：本地测试 + 指标（underrun、silence fill、jitter、p95 延迟）。没有真机样本就写"未验证"。
2. 不得为了降低延迟牺牲回滚能力；不得改变默认主路径 `windows_loopback + v2_header + opus`。
3. 播放路径是最敏感区域：**MediaSession、更新检测、UI 更新都不得影响 AudioTrack / Oboe 路径**，也不得在音频线程里做阻塞、分配或日志。
4. 新增处理环节（EQ、增益、归一化等）只能放在"PCM 写入 sink 之前"的既有位置，不得新增缓冲，尤其不得给 `low_latency` / `ultra_low_latency` 加缓冲。
5. 具体数值（缓冲、阈值）的唯一来源是 `lan_audio_domain::mode_contract` 与 `lan_audio_server/src/config.rs`，不要在其他位置复制常量。

---

## 1. 链路总览

```
Windows                                                         Android
───────                                                         ───────
WASAPI Loopback ─► PcmFrameAccumulator ─► 重采样(48k) ─► 编码 ─► UDP/TCP ─►
                      (10ms/5ms 固定帧)        (sinc)    (Opus)     LasPacketParser
                                                                     │
   ◄── WebSocket: client_watermark / ping / retransmission_request ──┤
                                                                     ▼
                                       解码/PLC ─► jitter buffer ─► pacing ─► EQ ─► 响度+主增益 ─► Oboe / AudioTrack
```

---

## 2. 采集层（Windows）

| 项 | 规则 |
|---|---|
| 来源 | `windows_loopback`（默认）；`synthetic`（测试音，回归用）。采集失败时可回退到测试音，必须在 UI 明确提示 |
| 帧长 | `PcmFrameAccumulator` 把任意大小的 packet 累积成固定帧：默认 **10 ms**，`ultra_low_latency` 为 **5 ms** |
| 格式 | 主路径支持 mix format 的 float32 / i16 PCM；内部保持 f32 处理，发送前做最小转换 |
| 静音 | 必须区分"静音"与"无包"：静音发带 `silence` 标志的帧，无包不伪造数据 |
| 统计 | 峰值 / RMS、帧数、错误数，进入诊断 |
| 设备变化 | 默认渲染设备被移除（`AUDCLNT_E_DEVICE_INVALIDATED`）时上报 `DeviceRemoved`，**不得悄悄改变主路径**；当前用轮询实现（完整回调版本待在可编译环境实现） |
| 调试 | 可选导出 debug wav，用来证明采集有效 |

---

## 3. 编码与重采样

- 默认 codec：**Opus，48 kHz，VBR**；`pcm16` 仅用于回滚与 `ultra_low_latency` 的首选；`pcm24` 已归档（见《协议设计规范.md》附录）。
- 采集采样率不是 48 kHz 时，走 **rubato sinc 重采样**（Cubic + 64 lobes + Blackman-Harris2 窗），重采样器实例**跨帧复用**，不得每帧重建。
- 编码档位由 watchdog 动态下调（见第 6 节）；PCM24 路径下 Red 档直接回 Opus 48 kHz，不降码率。

---

## 4. 传输层

| 连接 | 数据面 | 规则 |
|---|---|---|
| Wi-Fi | UDP（LAV2） | 推荐同一 Wi-Fi、优先 5 GHz；最多 **4** 个客户端会话，会话相互隔离 |
| USB 网络共享 | UDP（走 USB 网络） | 产品层推荐的低延迟路径 |
| USB adb direct | TCP，`4 字节大端长度 + 帧` | 非默认；10 分钟真机样本**未验证** |

- **有界重传**（v1.17）：客户端发现序号缺口，经 WebSocket 请求最多 8 帧；服务端从 **64 帧**缓存里经原 UDP 路径重发。必须保持有界，不得演变成无限重传。
- **事件同步补包**（v1.17）：可选策略，**默认关闭**，在 Android 设置页开启。
- **网络恢复**：网络地址变化时发现层重新绑定并刷新 mDNS。

---

## 5. 播放端（Android）

### 5.1 处理链顺序（不得调换）

1. `LasPacketParser` 解析 v2 / v3 包（v3 需要 `LasPacketReassembler` 重组）。
2. 解码（Opus JNI）；丢包用 PLC。
3. **jitter buffer**（`PlaybackJitterBuffer` / `PlaybackJitterCoordinator`）。
4. **playout pacing**（`PlaybackPacingEngine`），按 `batch_frames` 合并写入。
5. **三段 EQ**：60 Hz / 1 kHz / 10 kHz（biquad）。
6. **响度归一化 + 主增益**（`PlaybackLoudnessNormalizer`）：有效增益 = 主增益线性值 × 自动增益；共用同一个软削波限幅器（阈值 28000、上限 0.92）；**主增益范围 0–30 dB，默认 0（关闭），持久化**。
7. 写入 sink：**Oboe callback**（维护方向）或 **AudioTrack**（回退）。

### 5.2 模式相关规则

- `low_latency`（及 `ultra_low_latency`）**旁路响度归一化**，不引入额外缓冲。
- 模式切换时按契约 `reset_buffer_on_switch` 重置 jitter buffer 与 sink（`high_quality` 不重置）。重置后必须收到数据面 `config_changed` / `discontinuity` 标志对齐。
- 历史风险：模式切换后曾出现 `audio_track_write_frames_per_sec = 0` 与大量 silence fill，**4 档切换重同步回归尚无当前版本的样本**。

### 5.3 保活与后台

- `PlaybackForegroundService` + MediaSession / MediaStyle 通知；`PARTIAL_WAKE_LOCK` + `WifiLock`。
- 省电策略引导页（`power_saving_guide_page`）是降低 underrun 的产品手段，不是播放逻辑。
- 蓝牙输出会增加额外延迟，UI 须提示（amber）。
- 手机端音量（`volume_pct`）作用于 `STREAM_MUSIC`；桌面可通过 `set_android_volume` 读取并设置。

### 5.4 反向麦克风通道（实验性）

手机 → PC，需要 VB-Cable。前台服务类型仅在通道实际开启时升级为 microphone；权限检查必须先于 `AudioRecord` 采集。不属于产品化主线。

---

## 6. 自适应运行时（服务端）

| 组件 | 职责 |
|---|---|
| `AudioSyncEngine`（Kalman + PID） | 以 `client_watermark`（`jitter_buf_ms`、`ring_buf_ms`、`silence_fill_delta`、`underrun_delta`、`jitter_p95_us`）为输入，估计客户端水位并校正 |
| CPU / queue watchdog | 产出 **Green / Yellow / Red** 三档，动态调整编码器档位 |
| auto-degradation | 客户端 jitter p95 > **10 ms** 时自动降级模式 |

规则：

- 自适应只能**降档以保稳定**，升档必须有恢复条件与冷却，避免抖动。
- 紧急关闭开关 `--no-adaptive-runtime` 必须长期保留。
- watchdog 的任何判定都要写入诊断，便于解释"为什么变差了"。

---

## 7. 四档模式（用户可见策略）

| 模式 | 目标 | 适用 |
|---|---|---|
| `ultra_low_latency` | 缓冲目标 5–20 ms，激进丢帧，快速重同步，优先 USB | 游戏、视频跟听；**≤ 30 ms 仅为设计目标，尚无真机 p95** |
| `low_latency` | 缓冲目标 30–50 ms，激进丢帧 | 延迟优先 |
| `balanced`（默认） | 缓冲目标 60–90 ms，有界丢帧，平滑重同步 | 日常 |
| `high_quality` | 缓冲目标 100–150 ms，连续性优先 | 音乐、长时间播放 |

具体 `start / max / batch / drop` 数值见《协议设计规范.md》第 6 节。

**已记录的延迟 p95（v1.7 周期，仅作参考基线）**：`low_latency` 64 ms、`balanced` 185 ms、`high_quality` 505 ms。新数据通过 `scripts/export_latency_probe.ps1` 生成 `artifacts/latency/latency_probe_latest.json`，**不得手写数字进文档**。

---

## 8. 稳定性与延迟的验收口径

| 指标 | 来源 | 通过口径（短探针） |
|---|---|---|
| `underrun_delta` | 客户端 / snapshot | 0 |
| `silence_fill_delta_max_per_5s` | 客户端 | < 5 |
| `jitter_buffer_*` | 客户端 | 不发散 |
| 延迟 p95 | `export_latency_probe.ps1` | 记录实测值，不设虚假目标 |
| 长稳 | 真机 | **30 分钟以上**，Wi-Fi 与 USB 分开记 |

- 真机样本写入 `artifacts/release/device_acceptance.json`：`transport`、`audio_source`、`mode`、`duration_sec`、`underrun_delta`、`silence_fill_delta_max_per_5s`、`jitter_buffer_*`、`device`、`tested_at`。
- 样本超过 **30 天**未更新，发布决策降级为"继续灰度"。

---

## 9. 禁止事项

- 不要在音频线程里做阻塞 I/O、锁竞争、内存分配或日志输出。
- 不要为了"听起来更好"在低延迟模式下加缓冲、加后处理。
- 不要用 EQ 频段去模拟总增益；不要去掉软削波限幅。
- 不要静默改变主路径；不要用静默回退替代显式回滚。
- 不要把本地验证写成真机验证，不要把"未验证"写成"已稳定"。

**未验证清单**：当前 UI 构建的 30+ 分钟长稳；USB direct 10 分钟；4 档切换重同步；`ultra_low_latency` 端到端 p95；重复 `client_key` 替换时旧 writer / UDP pipeline 的清理。
