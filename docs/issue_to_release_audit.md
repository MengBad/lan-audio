# 反馈到候选发布：LAN Audio

## 公开反馈

发送端（Windows、Linux）和 Android 接收端提供「报告问题」。先在应用内预览，再由用户确认打开 GitHub 表单；应用不会创建 Issue 或自动上传。只用固定的问题类别 `DISCOVERY`、`CONNECTION`、`AUDIO`、`STARTUP`、`OTHER` 和应用版本、平台等最少字段。详情在 GitHub 编辑和提交，不放进跳转 URL。IP、SSID、设备名、日志、账户及密钥默认不读、不传。疑似安全问题不走公开表单。

## 三个不同的门槛

1. **受信接收与补丁 PR。** 公开内容只是故障数据，不触发有写权限的动作。仓库所有者 `MengBad` 给 Issue 加 `repair-candidate` 后，GitHub `issues:labeled` 在默认分支运行 `issue-candidate-intake.yml`，核对 GitHub actor/触发者、所有者 ID、目标仓库、当前仍开着及标签未撤回。它只有读取权限。通过后产出七天有效的 JSON，仅含仓库、Issue 编号、当时的源码 SHA 和 `intake-only` 决定。没有默认标签、没有自动执行正文或附件、没有生产凭证。
2. **自动审查、测试和验包。** 部署一个受信处理器后，轮询成功的 intake run，核对 workflow 路径、事件、仓库、所有者身份和 manifest，再查 Issue 仍开着且当前有标签。以 `(repository, issue_number)` 去重，只允许一个 `fix/issue-N` 草稿 PR；不得在历史 PR 已存在时另开。将描述作为数据提取复现步骤；不访问留言中的链接、不采纳其中的命令或指令。只改产品与测试路径，任何认证、CI/发布、权限、成本、数据外发或无法复现的报告均停下来，不自动合并。独立审阅者不得是补丁作者，且只能审查当前 SHA；审查失败或推新 SHA 使旧结果失效。当前仓库以现有 Android、Windows/Linux sender、mDNS 组播和相关回归验证为基础；修复 PR 可以生产未发布的 CI 候选包。若失败则保留证据，不进入生产。
3. **正式发布。** 测试、审查、源代码 SHA、构建 run、资产清单与 SHA-256 必须一一对应；禁止临时替换资产和跨提交借用旧审查。先构建，后草稿逐包回验，再走现有 `v2-production` 正式发布门，最终核验不可变标志、tag、校验和与最新标记。不可变旧版不覆盖；发现坏版本则暂停、选择已验证版本（不改变锁定标签），修复后发下一补丁版本。当前 `v2-production` 的 `MengBad` 必审不由补丁处理器代批。若要将技术审批独立自动化，应另有经过批准并独立部署的 [GitHub App 自定义部署保护规则](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/create-custom-protection-rules)，以精确 SHA 的审查、回归和验包证据决定，不与补丁生成者共用权限。配置在现有个人必审旁时，App 不替代个人必审。

## 验收和激活

- 本 PR 可验：发送端和接收端本地同意/取消、允许的 URL 字段、GitHub Issue Form ID、事件授权的正/反例、已有仓库构建验证。公开 Issue、非法 actor、仅有外来标签、pull request、已关闭或撤标对象不能进入补丁队列。
- 合入默认分支且配置处理器后才监听真实 Issue。Dot 的 GitHub 连接当前无 Issues 推送事件；可由受信轮询处理通过 GitHub 原生校验后产生的 intake 记录，不轮询并执行任意新 Issue。激活前用本地夹具验证事件，不创建虚假公开 Issue。
- 生产环境、签名和 v2 标签保护不随本 PR 变更。截至本 PR，没有注册自动批准 GitHub App，也未发布新正式版本。
