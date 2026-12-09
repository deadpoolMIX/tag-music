# 日常维护交接

R0～R9 开发计划已收尾。后续按日常使用反馈做定向修补。

- **当前版本** `0.9.1` 从提交 `d38ae8f` 构建。本地交付 Windows 131 离线安装 EXE 和便携 ZIP、Android 正式 132 和原子随身听 133。GitHub 最新正式版 `v0.9.1+131` 提供 Windows 131 联网安装版和公开便携版、Android 正式 132。 [交付目录](../output/) · [本批 SHA-256](../artifacts/R9/maintenance-131-133-output-SHA256SUMS.txt) · [GitHub Release](https://github.com/deadpoolMIX/tag-music/releases/tag/v0.9.1%2B131)
- **当前状态** 「文件夹」标题按「歌曲」页的高度留白。每行的眼睛按钮可切换该目录歌曲在首页的可见性，状态保存在本机。首页复用已排序的列表按目录索引过滤，文件夹内仍能播放。700 首歌曲的定向检查通过，四包版本、两款 APK 签名和交付副本已核对。五个公开附件的 SHA-256 已核对，GitHub 的 Windows 安装、启动、加载音频组件和卸载检查通过。 [定向检查](../artifacts/R9/maintenance-131-133-folder-verification-final.log) · [包核对](../artifacts/R9/maintenance-131-133-package-verification.log) · [Windows 安装检查](https://github.com/deadpoolMIX/tag-music/actions/runs/48300912201)
- **下一步** 用户自行安装对应版本。文件夹标题与眼睛按钮的实际显示和操作体验待验收。 [R9 历史验收记录](rounds/R9.md#用户验收与保留事项)
- **维护** 按反馈定位相关代码，集中验证，按项目规则交付。定位代码查[架构](ARCHITECTURE.md)，打包查[构建命令](VERIFICATION.md)，工具链或签名故障查[环境](TOOLCHAIN.md)，许可变更查[第三方许可](THIRD_PARTY.md)。
- **历史** 旧阶段安装包和解压副本已清理，验证记录与曲库转换备份仍可查阅。曲库迁移见 [R8 记录](rounds/R8.md)，其余阶段见[计划的历史入口](PLAN.md#历史查询)。
