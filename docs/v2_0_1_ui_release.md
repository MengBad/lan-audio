# v2.0.1 发布候选

范围：包含 [UI 改版 #26](https://github.com/MengBad/lan-audio/pull/26) 和主题回归修复，并继承已经合入 main 的 [mDNS 自动连接 #24](https://github.com/MengBad/lan-audio/pull/24) 与 [快速反馈 #25](https://github.com/MengBad/lan-audio/pull/25)。默认 v2/Opus 与 legacy/PCM16 回滚不变。既有 v2.0.0 不可变且继续为当前已发布正式版；本候选不是 Release。

- PR 的 Android、Windows/Linux 与 Chromium 检查须完成，构建和测试应指向精确源码。候选分支只做非生产检查，不能替代正式暂存构建。截图中的测试数据不能充当真机或播放验收证据。
- 由维护者合并全绿的发布 PR。对最终 main 提交重新验证；若合并、压缩或变基产生新 SHA，用新 SHA 重新关联审查、验收和正式构建，不借用不同 SHA 的证据。
- 沿用 `.github/workflows/vnext-release.yml`：仅 `v2.0.1` 的 Windows x64 延用无 Authenticode 的普通 NSIS 安装包，CI 实际检查主程序与安装包均为 `NotSigned`，并保留 SHA‑256 校验。Windows 或单位策略可能警告或阻止安装，不要求关闭系统安全防护。其他尚未发布的 v2 稳定版本仍要求受信、带时间戳的 Authenticode。Android APK 必须沿用已固定的受信签名，并验证实际安装升级路径；Linux 安装包须来自同一源码。仅本次 `v2.0.1` 经维护者批准，使用已通过的真实 CI 与 Android 模拟器结果作为验收，不声称做过实体 Wi‑Fi/USB 测试。其他版本的真机要求不变。正式流程核验这些测试来源、确切产品源码和同一次新暂存生成的五个资产 SHA‑256。
- 正式保护仍由 GitHub `v2-production` 执行；仓库设置只读的凭证和不可变保护不走 v2.0.0 的一次性例外。不创建占位 tag，不绕过审核。所有条件满足后草稿先验包再公开，并校验 latest、不可变状态、精确 tag SHA 和资产哈希。

## Android 升级连续性

本候选基础构建号为 `8001`。Flutter x86_64 分包加 `4000`，实际 APK 版本码为 `12001`，高于已公开同包名的 x86_64 APK：v1.23（7230）、v2.0.0-rc.1（8000）、正式 v2.0.0（8000）。代码计算不代替安装回归；仅当同次签名候选在隔离模拟器逐一通过 SHA-256、固定签名、包名、ABI、实际版本和 `adb install -r`（首次安装时间不变），才计为通过。此测试不会操作用户设备，不代表完成了实体 Wi‑Fi/USB 验收。

## 可选：macOS 实验包

Apple Silicon 与 Intel 各用对应的 GitHub macOS runner 打包并验包。只在通过后产出 ZIP、同一源码 SHA、架构/签名/公证状态报告与 SHA-256。失败或未产出的架构不列为已发包，不阻塞 Windows/Linux/Android。[实验包风险与反馈说明](macos-experimental-release.md)须和任何候选下载一起提供。现有正式发布流程不会自动把候选文件装入 Release；只在受保护的未来草稿使用可验证、同源码的可选资产，绝不补写已公开不可变版本。
