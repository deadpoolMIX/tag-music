# 日常检查与打包

仅在需要验证或打包时读取。本项目用 PowerShell 7，Flutter 命令串行执行。[环境与持久签名](TOOLCHAIN.md)

## 检查

- 按改动选现有 `test/` 用例，优先做定向检查。`. ./scripts/env.ps1` 加载当前进程环境，`& ./scripts/restore.ps1 -Round R9` 按锁文件恢复依赖。需要完整主机入口时使用 `& ./scripts/check.ps1 -Round R9`。
- 数据库迁移用 `library_test.dart`、`tag_test.dart` 和 `playlist_test.dart` 的现有旧库、回滚及 schema 基线。真实覆盖安装与设备集成另行授权。
- 旧规模基准与设备专测命令按需查 `git show b17c284:docs/VERIFICATION.md`。历史报告仍在原来的 `artifacts/Rxx/`。

## 交付包构建

先确认产品版本、源码检查点和已用构建号。以下数字只作参数示例，每次交付使用尚未用过的三个构建号。

```powershell
& ./scripts/build.ps1 -Target windows -BuildNumber 74 -Round R9
& ./scripts/build.ps1 -Target android -BuildNumber 75 -Round R9
& ./scripts/build.ps1 -Target android -BuildNumber 76 -Round R9 -OriginPlayerTrial
```

- 在 `artifacts/R9/` 核对构建元数据、EXE 版本及包哈希。两个 APK 用 Android Build Tools 的 `aapt2 dump badging` 和 `apksigner verify --print-certs` 核对包名、版本、最低 API 及各自的旧签名。现有 `verify-apk.ps1` 仅针对正式包，随身听包须单独核对。
- 原生音频和许可审计用 `scripts/verify-packages.py`，显式传实际 `--round R9 --version … --build … --native-reference-round R1`，APK 与 ZIP 用 `--android-archive`、`--windows-archive` 指定，两个变体用不同报告路径。
- 核对 Windows ZIP 后，按[安装版命令](#windows-安装版与公开发行)生成同构建号的离线安装 EXE。核对安装程序版本，并将 EXE 纳入本批 SHA-256 清单。
- 四包都核对后复制到 `output/`，按文件名核对副本哈希，然后移除与归档原包哈希相同的旧包副本。原包和报告保留于 `artifacts/R9/`。重复运行会追加或覆盖固定日志时，先保留原证据。
- `install-android.ps1` 会安装、启动并读日志，执行前须有覆盖这些操作的本批授权。

## Windows 安装版与公开发行

用 [Inno Setup 6.7.3](https://github.com/jrsoftware/issrc/releases/tag/is-6_7_3) 的 `ISCC.exe` 从已核对的 Windows ZIP 生成安装版。下例使用 Windows 构建 110，编译器路径按本机环境填写。

```powershell
$zip = 'artifacts/R9/tag-music-windows-0.9.1+110.zip'
$compiler = 'C:/path/to/ISCC.exe'
& ./scripts/build-windows-installer.ps1 -Archive $zip -Compiler $compiler
& ./scripts/build-windows-installer.ps1 -Archive $zip -Compiler $compiler -DownloadAudioEngine
```

两个 EXE 与输入 ZIP 位于同一目录。第一个是本地离线安装版。带 `-online` 的安装版在安装过程中直接从 media_kit 下载音频组件，并核对归档和 DLL 的 SHA-256。公开版使用此 EXE。公开便携版从同一 ZIP 移除 `libmpv-2.dll`、附上 [便携版说明](windows-portable.txt)，用户从上游获取组件。正式 APK、Android 音频源码包和所有公开下载的 `SHA256SUMS.txt` 随 Release 提供。原子随身听定制包用于本地交付。 [原生组件说明](THIRD_PARTY.md)

公开 Windows 安装程序走 [GitHub Windows 安装验证](https://github.com/deadpoolMIX/tag-music/actions/workflows/windows-installer.yml)。将候选先发布为预发行版，使运行器能下载并验证、安装、启动和卸载，复核后再标为最新发行。

用演示曲库重新渲染 README 截图时，先按锁文件恢复依赖，运行 `flutter test scripts/capture-readme_test.dart`，并以 `--dart-define` 指定 `TAG_MUSIC_CAPTURE_FONT` 为本地中文字体文件、`TAG_MUSIC_CAPTURE_ICONS` 为 Flutter SDK 缓存中 `artifacts/material_fonts/materialicons-regular.otf`。截图写入 `docs/screenshots/`。
