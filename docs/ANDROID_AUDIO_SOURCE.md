# Android 音频库源码

Tag Music 正式 APK 使用 media_kit Android audio 1.3.8 的默认解码组件。Release 随 APK 提供 `Tag-Music-Android-Audio-Source.zip`，内含上下游对应源码、补丁、编译脚本及各组件许可。应用源码与 APK 对应的版本见同一个 Release 的源码归档。

| 归档 | 版本或提交 |
| --- | --- |
| `build-recipe.tar.gz` | [media-kit Android audio v1.1.8](https://github.com/media-kit/libmpv-android-audio-build/tree/87744be8b337c50ed54961249b7a97c5e8cc37c9) |
| `mpv.tar.gz` | [mpv 0.35.1](https://github.com/mpv-player/mpv/tree/140ec21c89d671d392877a7f3b91d67e7d7b9239) |
| `ffmpeg.tar.gz` | [FFmpeg 6.0](https://github.com/FFmpeg/FFmpeg/tree/ea3d24bbe3c58b171e55fe2151fc7ffaca3ab3d2) |
| `mbedtls.tar.gz` | [Mbed TLS 3.6.1](https://github.com/Mbed-TLS/mbedtls/tree/71c569d44bf3a8bd53d874c81ee8ac644dd6e9e3) |
| `mbedtls-framework.tar.gz` | [Mbed TLS framework 子模块](https://github.com/Mbed-TLS/mbedtls-framework/tree/94599c0e3b5036e086446a51a3f79640f70f22f6) |
| `libxml2.tar.gz` | [libxml2 2.10.3](https://github.com/GNOME/libxml2/tree/f507d167f1755b7eaea09fb1a44d29aab828b6d1) |
| `android-helper.tar.gz` | [media-kit Android helper](https://github.com/media-kit/media-kit-android-helper/tree/42054e5d479f39ccbb0ae604862e2bcaf59b74c2) |

原始二进制来自 [media-kit v1.1.8](https://github.com/media-kit/libmpv-android-audio-build/releases/tag/v1.1.8)。构建脚本当时按 `main` 获取 Android helper。这里固定为该 Release 的 JAR 上传前已提交、加入 16 KB ELF 对齐的版本，且在 APK 的 arm64 helper 库实测到 `0x4000` 对齐。音频库包含静态链接的 FFmpeg、Mbed TLS 和 libxml2，脚本中的补丁须与各自源码一并使用。[第三方许可](THIRD_PARTY.md)

## 重新构建与替换

在 Linux 准备 JDK 17、Android SDK、NDK `27.1.12297006`、CMake、Ninja、Meson、pkg-config、NASM、Autotools、GNU Patch 和常用 C/C++ 构建工具。解压本 Release 的源码包，在上述 `.tar.gz` 所在目录运行下列命令。它们将上游源码放到构建脚本预期的位置，然后按原始顺序应用补丁。

```bash
src=$(pwd)
mkdir -p audio-build
tar -xzf build-recipe.tar.gz -C audio-build --strip-components=1
cd audio-build/buildscripts
for dep in mpv ffmpeg mbedtls libxml2; do
  mkdir -p "deps/$dep"
  tar -xzf "$src/$dep.tar.gz" -C "deps/$dep" --strip-components=1
done
mkdir -p deps/mbedtls/framework deps/media-kit-android-helper sdk
tar -xzf "$src/mbedtls-framework.tar.gz" -C deps/mbedtls/framework --strip-components=1
tar -xzf "$src/android-helper.tar.gz" -C deps/media-kit-android-helper --strip-components=1
for dep in ffmpeg mpv; do
  for patch in patches/"$dep"/*.patch; do
    patch -p1 -d "deps/$dep" < "$patch"
  done
done
ln -s "${ANDROID_SDK_ROOT:-$ANDROID_HOME}" sdk/android-sdk-linux
bash ./build.sh
```

新库位于 `prefix/<ABI>/lib/libmpv.so`。可在 [media_kit Android 音频插件](https://pub.dev/packages/media_kit_libs_android_audio/versions/1.3.8) 的本地副本中替换对应 ABI 的 `libmpv.so`，然后在 Tag Music 的 `pubspec_overrides.yaml` 使用路径覆盖该插件并重新构建 APK。插件 `android/build.gradle` 逐 ABI 下载并验证 JAR，修改时可使用本地 JAR 或替换下载后的 JAR 与对应校验值。请使用自己的 Android 签名，或用备份把数据迁移到自建 APK。项目允许为调试 LGPL 组件修改而作的逆向分析。

提供的构建配方和源码按上游发布内容核对，本项目未声明重建结果可与原始 JAR 逐字节相同。
