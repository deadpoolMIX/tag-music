<p align="center"><img src="assets/windows_app_icon.png" alt="Tag Music 图标" width="96"></p>

<h1 align="center">Tag Music</h1>

<p align="center">给本地音乐打上标签，按自己的方式听歌。</p>

<p align="center">
  <a href="https://github.com/deadpoolMIX/tag-music/releases/latest"><strong>下载安装</strong></a> ·
  <a href="#界面预览">界面预览</a> ·
  <a href="https://github.com/deadpoolMIX/tag-music/issues">问题反馈</a>
</p>

Tag Music 是一款面向 Windows 和 Android 的本地音乐播放器。可以给同一首歌加多个标签，比如「夜间」「轻音乐」和「通勤」，再用标签组合找歌或生成智能歌单。导入自己的音乐文件即可开始，无需注册账号。

## 下载安装

| 平台 | 下载 | 使用方法 |
| --- | --- | --- |
| Windows 10 / 11 x64 | [安装版 EXE](https://github.com/deadpoolMIX/tag-music/releases/latest/download/Tag-Music-Windows-x64-Setup.exe) | 双击安装。安装时联网获取并校验音频组件，完成后可从开始菜单打开。 |
| Windows 10 / 11 x64 | [便携版 ZIP](https://github.com/deadpoolMIX/tag-music/releases/latest/download/Tag-Music-Windows-x64-Portable.zip) | 解压整个目录，按 [便携版说明](docs/windows-portable.txt) 放入音频组件，再运行 `tag_music.exe`。 |
| Android 10 或更新版本 | [正式版 APK](https://github.com/deadpoolMIX/tag-music/releases/latest/download/Tag-Music-Android.apk) | 打开 APK 按系统提示安装。已有 GitHub 正式版的用户可直接覆盖升级。 |

Windows 安装版使用当前账户权限，在 Windows 的应用列表中可以卸载。EXE 尚未做 Windows 代码签名，系统可能显示发布者提示。[全部版本与更新说明](https://github.com/deadpoolMIX/tag-music/releases) · [下载校验值 SHA-256](https://github.com/deadpoolMIX/tag-music/releases/latest/download/SHA256SUMS.txt)

## 界面预览

**Windows · 曲库**

<img src="docs/screenshots/windows-library.png" alt="Windows 曲库界面，左侧是功能导航，中央显示歌曲列表，底部是播放控制条">

**Windows · 多标签筛选**

<img src="docs/screenshots/windows-filter.png" alt="Windows 筛选界面，可组合必须包含、任一包含和排除标签">

**Android · 正在播放与同步歌词**

<p>
  <img src="docs/screenshots/android-player.png" alt="Android 正在播放界面，显示歌曲封面、进度和播放控制" width="245">
  <img src="docs/screenshots/android-lyrics.png" alt="Android 歌词界面，当前歌词随播放进度高亮" width="245">
</p>

截图使用应用界面和演示曲库渲染，歌曲、封面和歌词均为示例。

## 主要功能

- **整理曲库** · 添加本地音乐文件夹，按歌曲、专辑、歌手或播放次数浏览，支持批量加标签。
- **按标签找歌** · 组合「全部具备」「任一具备」「排除标签」规则，结果可以保存为会随曲库更新的智能歌单，也可以手动建立普通歌单。
- **本地播放** · 支持 MP3、FLAC、M4A、AAC、WAV、OGG 和 Opus，以及播放队列、睡眠定时、同目录同名 LRC 歌词。
- **备份与双端同步** · 可手动或定期备份曲库数据。同一 Wi-Fi 下可手动同步标签、歌单、筛选规则和主题设置，音乐文件留在各自设备上。

## 第一次使用

1. 打开「设置」，选择「添加文件夹」，授权应用访问存放音乐的目录。
2. 回到「歌曲」开始播放，或选中多首歌曲批量加标签。
3. 到「筛选」组合标签，把常用组合存成智能歌单。

## 源码、反馈与许可

项目使用 Flutter 和 Dart。欢迎提交可复现的问题和功能建议。反馈时请附上系统版本、Tag Music 版本和操作步骤，截图请先遮盖私人路径和曲库内容。[提交反馈](https://github.com/deadpoolMIX/tag-music/issues) · [构建与检查](docs/VERIFICATION.md) · [项目架构](docs/ARCHITECTURE.md)

原创代码采用 [0BSD](LICENSE)。原生组件和其他依赖适用各自的许可，应用内可在「设置 → 开源许可」查看相关说明。[第三方许可](docs/THIRD_PARTY.md) · [Android 音频组件源码](docs/ANDROID_AUDIO_SOURCE.md)
