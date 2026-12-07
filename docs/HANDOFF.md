# 日常维护交接

R0～R9 开发计划已收尾。后续按日常使用反馈做定向修补。

- **当前版本** `0.9.1` 从提交 `72abf19` 构建。本地交付 Windows 125 离线安装 EXE 和便携 ZIP、Android 正式 126、原子随身听 127。GitHub 最新发布 `v0.9.1+125` 提供 Windows 125 联网安装版及公开便携版、Android 正式 126。 [交付目录](../output/) · [本批 SHA-256](../artifacts/R9/maintenance-125-127-output-SHA256SUMS.txt) · [最新 Release](https://github.com/deadpoolMIX/tag-music/releases/tag/v0.9.1%2B125)
- **当前状态** 双端播放页提供「添加到歌单」及播放顺序长按滑选。手机播放页的「我喜欢」在「更多」左侧，播放顺序在底部最右。Windows 任务栏缩略图随当前歌曲显示曲名和封面，提供上一首、播放或暂停、下一首。vivo 手机已从原子随身听 121 无线覆盖升级至 127，系统记录的应用 ID 和首次安装时间一致。 [安装记录](../artifacts/R9/install-origin-127-wireless.log)
- **下一步** 用户自行安装 Windows 版并验证双端体验。按要求跳过功能测试，已核对构建信息、Android 签名及本地和公开附件校验值。GitHub 的 Windows 安装、启动、加载音频组件和卸载检查通过。 [Windows 安装检查](https://github.com/deadpoolMIX/tag-music/actions/runs/47757801367) · [R9 历史验收记录](rounds/R9.md#用户验收与保留事项)
- **维护** 按反馈定位相关代码，集中验证，按规则交付三包。定位代码查[架构](ARCHITECTURE.md)，打包查[构建命令](VERIFICATION.md)，工具链或签名故障查[环境](TOOLCHAIN.md)，许可变更查[第三方许可](THIRD_PARTY.md)。
- **历史** 旧阶段安装包和解压副本已清理，验证记录与曲库转换备份仍可查阅。曲库迁移见 [R8 记录](rounds/R8.md)，其余阶段见[计划的历史入口](PLAN.md#历史查询)。
