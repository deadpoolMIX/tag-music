# 日常维护交接

R0～R9 开发计划已收尾。后续按日常使用反馈做定向修补。

- **当前候选** `0.9.1` 从提交 `e3f7f0b` 构建。Windows 便携 113、Android 正式 114、原子随身听 115 已核对构建信息、APK 签名、原生组件和校验值。 [交付目录](../output/) · [R9 验证归档](../artifacts/R9/)
- **当前状态** 歌词当前行加底色和侧边标记，手动暂停时音量淡出，筛选页可搜索匹配结果。源码已推送 GitHub，vivo 手机通过无线调试从原子随身听 106 覆盖升级到 115，系统的应用 ID 和首次安装时间一致。 [源码提交](https://github.com/deadpoolMIX/tag-music/commit/e3f7f0bdde044a26b6e7473d9588490f45d41937) · [公开 Release v0.9.1](https://github.com/deadpoolMIX/tag-music/releases/tag/v0.9.1)
- **验收** 56 项定向测试及本批静态检查通过。扩展检查的 7 项失败与上一源码检查点一致。真机画面和淡出听感待体验。 [R9 历史验收记录](rounds/R9.md#用户验收与保留事项)
- **维护** 按反馈定位相关代码，集中验证，按规则交付三包。定位代码查[架构](ARCHITECTURE.md)，打包查[构建命令](VERIFICATION.md)，工具链或签名故障查[环境](TOOLCHAIN.md)，许可变更查[第三方许可](THIRD_PARTY.md)。
- **历史** 旧阶段安装包和解压副本已清理，验证记录与曲库转换备份仍可查阅。曲库迁移见 [R8 记录](rounds/R8.md)，其余阶段见[计划的历史入口](PLAN.md#历史查询)。
