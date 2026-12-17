# macOS sender (experimental) / macOS 发送端（实验版）

Future GitHub release drafts may include separate experimental Apple Silicon (arm64)
and Intel (x86_64) ZIPs from the exact release commit. Missing or failed Mac
builds do not block Windows, Linux or Android. Include only validated ZIPs with a
SHA-256 digest and their corresponding baseline reports. Do not add files
after publication to any immutable release.

后续可在 GitHub 发布草稿中提供同一发布提交构建的 Apple Silicon (arm64)
和 Intel (x86_64) 实验版 ZIP。Mac 构建未通过不阻塞 Windows、Linux 或 Android。
只附路径验证通过的 ZIP、SHA-256 与对应的基线报告。已公开的不可变发布不追加附件。

GitHub's macOS runners inspect the packaged app and native capture helper before
and after unzipping. This does not exercise the GUI, system-audio permission,
streaming or playback on a physical Mac. The per-architecture baseline report
records whether the app is ad hoc signed or has a verified Developer ID, and
whether a stapled notarization ticket was verified. Without positive evidence,
don't describe the file as notarized. It may be unstable, may not open, or
may not capture audio. Keep system protections enabled.

GitHub 的 macOS 运行器会在解压前后检查应用包及原生音频辅助程序。这不代表在真实
Mac 上验收界面、系统录音权限、推流或播放。每架构报告区分临时签名和已验证的
Developer ID 签名，并注明是否验证了随包附带的公证票据。没有正面证据时，不宣称
已公证。软件可能不稳定、打不开或无法捕获音频。请勿关闭系统安全保护。

[Report an issue / 反馈问题](https://github.com/MengBad/lan-audio/issues/new?title=%5BmacOS%20experimental%5D%20)
opens a public GitHub form without uploading anything. Please include the app
version, macOS version and architecture, but leave out logs, addresses and secrets.
此链接只打开公开表单，不上传内容。请填写应用版本、macOS 版本和处理器架构；
不要提交日志、网络地址或秘密。
