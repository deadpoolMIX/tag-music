# 日常维护交接

R0～R9 开发计划已收尾。后续按日常使用反馈做定向修补。

- **当前候选** `0.9.1+119` 从提交 `0532db4` 构建，本批交付 Windows 离线安装 EXE。上一批 Android 正式 117 和原子随身听 118 位于归档。 [交付目录](../output/) · [R9 验证归档](../artifacts/R9/)
- **当前状态** 歌曲标签弹窗对无同名的搜索词提供「新建并选中」，确认后应用到所选歌曲。手机最近确认安装的是原子随身听 115。GitHub 最新公开版为 `v0.9.1+113`。 [最新 Release](https://github.com/deadpoolMIX/tag-music/releases/tag/v0.9.1%2B113)
- **验收** 13 项定向测试及静态检查通过，已核对 Windows 安装包的版本、原生音频组件、许可文本和副本校验值。待用户在 Windows 安装后体验。 [上一公开版 Windows 安装验证](https://github.com/deadpoolMIX/tag-music/actions/runs/46403403181) · [R9 历史验收记录](rounds/R9.md#用户验收与保留事项)
- **维护** 按反馈定位相关代码，集中验证，按规则交付三包。定位代码查[架构](ARCHITECTURE.md)，打包查[构建命令](VERIFICATION.md)，工具链或签名故障查[环境](TOOLCHAIN.md)，许可变更查[第三方许可](THIRD_PARTY.md)。
- **历史** 旧阶段安装包和解压副本已清理，验证记录与曲库转换备份仍可查阅。曲库迁移见 [R8 记录](rounds/R8.md)，其余阶段见[计划的历史入口](PLAN.md#历史查询)。
