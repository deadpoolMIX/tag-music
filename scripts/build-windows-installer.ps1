#Requires -Version 7.0
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Archive,
    [Parameter(Mandatory)][string]$Compiler,
    [switch]$DownloadAudioEngine
)
$ErrorActionPreference = 'Stop'
$archiveFile = Get-Item -LiteralPath $Archive
$compilerFile = Get-Item -LiteralPath $Compiler
$projectRoot = Split-Path $PSScriptRoot -Parent
$package = [regex]::Match($archiveFile.Name, '^tag-music-windows-(\d+\.\d+\.\d+)\+(\d+)\.zip$')
if (!$package.Success) { throw '请输入 scripts/build.ps1 生成的 Windows ZIP。' }
$version = $package.Groups[1].Value
$build = [int] $package.Groups[2].Value
if ($build -gt 65535) { throw 'Windows 安装包的构建号不能大于 65535。' }
$suffix = if ($DownloadAudioEngine) { '-online' } else { '' }
$installerName = "tag-music-windows-$version+$build-setup$suffix"
$installer = Join-Path $archiveFile.DirectoryName "$installerName.exe"
if (Test-Path -LiteralPath $installer) { throw "安装包已存在。 $installer" }

$stage = Join-Path $archiveFile.DirectoryName "$installerName-staging"
New-Item -ItemType Directory -Path $stage | Out-Null
$stage = (Resolve-Path -LiteralPath $stage).Path
$log = Join-Path $archiveFile.DirectoryName "$installerName.log"
try {
    Expand-Archive -LiteralPath $archiveFile.FullName -DestinationPath $stage
    $app = Get-Item -LiteralPath (Join-Path $stage 'tag_music.exe')
    if ($app.VersionInfo.FileVersion -ne "$version+$build") {
        throw "EXE 版本 $($app.VersionInfo.FileVersion) 与 ZIP 文件名不一致。"
    }
    $expectedFiles = @(
        'flutter_windows.dll', 'sqlite3.dll', 'data/app.so', 'data/icudtl.dat',
        'data/flutter_assets/NOTICES.Z', 'LICENSE.txt', 'THIRD_PARTY.md',
        'licenses/native/NOTICE.md', 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll'
    )
    foreach ($file in $expectedFiles) {
        if (!(Test-Path -LiteralPath (Join-Path $stage $file) -PathType Leaf)) {
            throw "Windows ZIP 缺少 $file。"
        }
    }
    $audio = Join-Path $stage 'libmpv-2.dll'
    $sourceHash = (Get-FileHash -LiteralPath $audio -Algorithm SHA256).Hash
    $options = @()
    if ($DownloadAudioEngine) {
        if ($sourceHash -ne '0a5a0b476866c91a639a4e511e8153968f8fa23564461b0aa09acdba816164a4') {
            throw '构建所用 libmpv 已变更。请先核对上游下载地址、实际文件和 SHA-256。'
        }
        Remove-Item -LiteralPath $audio
        $options += '/DDownloadAudioEngine'
    }
    $definition = Join-Path $projectRoot 'windows/installer/tag-music.iss'
    & $compilerFile.FullName '/Qp' "/DProductVersion=$version" "/DBuildVersion=$version.$build" `
        "/DBundleDir=$stage" "/O$($archiveFile.DirectoryName)" "/F$installerName" @options $definition 2>&1 |
        Tee-Object -LiteralPath $log
    if ($LASTEXITCODE -ne 0) { throw "Inno Setup 编译失败，退出码 $LASTEXITCODE。 $log" }
    $setup = Get-Item -LiteralPath $installer
    if ($setup.VersionInfo.FileVersion.Trim() -ne "$version.$build") {
        throw "安装包版本 $($setup.VersionInfo.FileVersion) 与产品版本不一致。"
    }
    Get-FileHash -LiteralPath $setup.FullName -Algorithm SHA256
} finally {
    $archiveBase = [IO.Path]::TrimEndingDirectorySeparator($archiveFile.DirectoryName)
    if ((Split-Path -Parent $stage) -eq $archiveBase -and (Split-Path -Leaf $stage) -eq "$installerName-staging") {
        Remove-Item -LiteralPath $stage -Recurse -Force
    }
}
