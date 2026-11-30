# 日常维护交接

R0～R9 开发计划已收尾。后续按日常使用反馈做定向修补。

- **当前版本** `0.9.1` 从提交 `0532db4` 构建。本地交付 Windows 119 离线安装 EXE 和便携 ZIP、Android 正式 120、原子随身听 121。GitHub 最新发布 `v0.9.1+119` 提供 Windows 119 联网安装版及公开便携版、Android 正式 120。 [交付目录](../output/) · [R9 验证归档](../artifacts/R9/) · [最新 Release](https://github.com/deadpoolMIX/tag-music/releases/tag/v0.9.1%2B119)
- **当前状态** 歌曲标签弹窗对无同名的搜索词提供「新建并选中」，确认后应用到所选歌曲。手动暂停时音量约 1 秒淡到无声。vivo 手机已通过无线调试将原子随身听从 115 覆盖升级至 121，系统的应用 ID 和首次安装时间一致。
- **验收** 13 项定向测试及静态检查通过。已核对构建信息、Android 升级签名、原生音频组件及交付包和公开附件的校验值。GitHub 的 Windows 安装、启动、加载音频组件和卸载验证通过。 [Windows 安装验证](https://github.com/deadpoolMIX/tag-music/actions/runs/46444169780) · [R9 历史验收记录](rounds/R9.md#用户验收与保留事项)
- **维护** 按反馈定位相关代码，集中验证，按规则交付三包。定位代码查[架构](ARCHITECTURE.md)，打包查[构建命令](VERIFICATION.md)，工具链或签名故障查[环境](TOOLCHAIN.md)，许可变更查[第三方许可](THIRD_PARTY.md)。
- **历史** 旧阶段安装包和解压副本已清理，验证记录与曲库转换备份仍可查阅。曲库迁移见 [R8 记录](rounds/R8.md)，其余阶段见[计划的历史入口](PLAN.md#历史查询)。
