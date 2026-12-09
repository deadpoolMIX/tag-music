# 日常维护交接

R0～R9 开发计划已收尾。后续按日常使用反馈做定向修补。

- **当前版本** `0.9.1` 从提交 `e02a4d0` 构建。本地交付 Windows 128 离线安装 EXE 和便携 ZIP、Android 正式 129 和原子随身听 130。 [交付目录](../output/) · [本批 SHA-256](../artifacts/R9/maintenance-128-130-output-SHA256SUMS.txt)
- **当前状态** 停止翻阅歌词 3 秒后回到当前行并居中。两端都有「文件夹」页，点进已添加的目录后可用常规歌曲列表浏览和播放。局域网同步以同名且唯一对应的音乐目录和可配对歌曲为范围，单端歌曲的标签、收藏和歌单关系保留在本机。歌词及同步的 15 项定向检查通过，四包版本、两款 APK 签名和交付副本已核对。 [定向检查](../artifacts/R9/maintenance-128-130-tests-final.log) · [包核对](../artifacts/R9/maintenance-128-130-package-verification.log) · [安装包核对](../artifacts/R9/maintenance-128-130-windows-installer-verification.log)
- **下一步** 用户自行启动 Windows 128 和覆盖安装对应的 Android 包，两端更新后再使用局域网同步。文件夹交互和双端实机同步待用户验收。 [R9 历史验收记录](rounds/R9.md#用户验收与保留事项)
- **维护** 按反馈定位相关代码，集中验证，按项目规则交付。定位代码查[架构](ARCHITECTURE.md)，打包查[构建命令](VERIFICATION.md)，工具链或签名故障查[环境](TOOLCHAIN.md)，许可变更查[第三方许可](THIRD_PARTY.md)。
- **历史** 旧阶段安装包和解压副本已清理，验证记录与曲库转换备份仍可查阅。曲库迁移见 [R8 记录](rounds/R8.md)，其余阶段见[计划的历史入口](PLAN.md#历史查询)。
