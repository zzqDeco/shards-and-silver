# 开发与发版

## 主干

`main` 是唯一长期开发分支。首次导入后，每项工作使用独立的短分支，例如 `feat/lan-table`、`fix/touch-cancel` 或 `refactor/physics`。用 GitButler 管理分支和提交，提交信息使用 `type(scope): description`。不要提交 SDK、构建目录、证书、签名团队、设备标识或私人配置。

日常通过 PR 合入 `main`。先运行 `scripts/check.sh`，确认 Apple CI、代码审查和对应玩法验证通过，再 squash 合并。PR 中说明用户体验变化、运行平台和验证范围。改动显示或控制时，另附窗口测试或渲染读回。CI 构建成功不能代替实机验收。

## 版本归档

仅在决定正式发版时创建新的 `release/vMAJOR.MINOR.PATCH` 分支。起点必须是 Apple CI 已成功的远端 `main` 精确提交，不能在发布分支新增提交。用 GitButler 从该提交创建短期工作区分支，核对引用后推送同名归档分支。

发布工作流仅接受新建分支。首先检查版本号、分支与主干 SHA、该 SHA 最近一次主干 CI 结果、同名标签和 Release。再次测试并构建 Mac 应用与未签名 iPhone 目标，打包后在发布前复核引用。成功后由 GitHub CLI 为该 SHA 创建同版本标签和 Release，附校验文件、Mac 可执行程序和 iOS 源码工程。

Mac 包首次运行从 LunarG 校验并提取 Vulkan 运行库。它采用本地临时签名，未做 Developer ID 公证。iOS 包不含签名、描述文件或可直接安装的 IPA。工程中的演示版应用版本号不代表正式发布。

已发布的分支和标签永久保留。不得删除、强推、追加提交或复用版本号。修复经 PR 回到 `main`，再创建新版本。工作流负责拒绝不符合条件的发布操作。仓库管理员可另外用 GitHub 规则集限制归档引用的修改和删除。
