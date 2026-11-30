# 日常维护交接

R0～R9 开发计划已收尾。后续按日常使用反馈做定向修补。

- **当前版本** `0.9.1` 从提交 `a3863d5` 构建。Windows 110 便携 ZIP 和离线安装 EXE、Android 正式 111、原子随身听 112 位于 [output](../output/)。版本、原图标、APK 签名、原生文件和哈希已核对。原包及报告见 [R9 验证归档](../artifacts/R9/)。
- **当前状态** GitHub 已公开 [最新 Release v0.9.1](https://github.com/deadpoolMIX/tag-music/releases/tag/v0.9.1)，五个附件的哈希和下载入口已核对。README 加入安装说明、四张使用演示曲库渲染的界面截图和反馈入口。公开 Windows 安装版联网获取音频组件，公开便携版按说明手动获取。正式 APK 配套 [Android 音频源码](ANDROID_AUDIO_SOURCE.md)，定制 APK 用于本地交付。
- **验收** 播放与备份的 20 项定向测试和四张截图渲染通过，公开 Windows 安装包在 GitHub 运行器完成下载、安装、启动、加载音频库和卸载。扩展检查的 12 个失败用例在上一源码检查点复现，另有一个现有播放语义测试的模拟控制器缺少属性。Android 实机安装及通知音、桌面滚动和备份体验待用户验收。 [Windows 安装验证](https://github.com/deadpoolMIX/tag-music/actions/runs/46362177660) · [R9 历史验收记录](rounds/R9.md#用户验收与保留事项)
- **维护** 按反馈定位相关代码，集中验证，按规则交付三包。定位代码查[架构](ARCHITECTURE.md)，打包查[构建命令](VERIFICATION.md)，工具链或签名故障查[环境](TOOLCHAIN.md)，许可变更查[第三方许可](THIRD_PARTY.md)。
- **历史** 旧阶段安装包和解压副本已清理，验证记录与曲库转换备份仍可查阅。曲库迁移见 [R8 记录](rounds/R8.md)，其余阶段见[计划的历史入口](PLAN.md#历史查询)。
