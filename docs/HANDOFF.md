# 日常维护交接

R0～R9 开发计划已收尾。后续按日常使用反馈做定向修补。

- **当前候选** `0.9.1` 从提交 `0c7162d` 构建。本地交付含 Windows 116 便携 ZIP 和离线安装 EXE、Android 正式 117 和原子随身听 118。 [交付目录](../output/) · [R9 验证归档](../artifacts/R9/)
- **当前状态** 手动暂停时音量在约 1 秒内淡到无声。手机最近确认安装的是原子随身听 115。GitHub 最新公开版 `v0.9.1+113` 提供 Windows 113 联网安装版、公开便携版和 Android 正式 114。 [最新 Release](https://github.com/deadpoolMIX/tag-music/releases/tag/v0.9.1%2B113)
- **验收** 56 项定向测试及静态检查通过，已核对各包版本、APK 签名、原生组件和校验值。1 秒淡出的实机听感待体验。 [上一公开版 Windows 安装验证](https://github.com/deadpoolMIX/tag-music/actions/runs/46403403181) · [R9 历史验收记录](rounds/R9.md#用户验收与保留事项)
- **维护** 按反馈定位相关代码，集中验证，按规则交付三包。定位代码查[架构](ARCHITECTURE.md)，打包查[构建命令](VERIFICATION.md)，工具链或签名故障查[环境](TOOLCHAIN.md)，许可变更查[第三方许可](THIRD_PARTY.md)。
- **历史** 旧阶段安装包和解压副本已清理，验证记录与曲库转换备份仍可查阅。曲库迁移见 [R8 记录](rounds/R8.md)，其余阶段见[计划的历史入口](PLAN.md#历史查询)。
