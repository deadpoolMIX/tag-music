#Requires -Version 7.0
param(
    [ValidateSet('all','android','windows')][string]$Target = 'all',
    [ValidateRange(1,2100000000)][int]$BuildNumber = 9,
    [ValidatePattern('^R[0-9]+$')][string]$Round = 'R1',
    [switch]$OriginPlayerTrial
)
if ($OriginPlayerTrial -and $Target -ne 'android') { throw '随身听试用包须指定 -Target android。' }
. "$PSScriptRoot/env.ps1"
Set-Location $ProjectRoot
$report = Join-Path $ProjectRoot "artifacts/$Round"
$versionMatch = [regex]::Match((Get-Content pubspec.yaml -Raw), '(?m)^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+')
if (!$versionMatch.Success) { throw '无法读取 pubspec 版本。' }
$version = $versionMatch.Groups[1].Value
$standardApk = "tag-music-$version+$BuildNumber.apk"
$originPlayerApk = "tag-music-origin-player-$version+$BuildNumber.apk"
$androidApk = if ($OriginPlayerTrial) { $originPlayerApk } else { $standardApk }
foreach ($package in @($standardApk, $originPlayerApk, "tag-music-windows-$version+$BuildNumber.zip")) {
    if (Test-Path -LiteralPath (Join-Path $report $package)) { throw "候选包已存在，必须使用新构建号：$package" }
}
New-Item -ItemType Directory -Force $report | Out-Null
& "$PSScriptRoot/restore.ps1" -Round $Round
$lockedDependencies = (Get-FileHash pubspec.lock -Algorithm SHA256).Hash
$revision = (& git rev-parse --short HEAD 2>$null)
if (!$revision) { $revision = 'uncommitted' }
if (& git status --porcelain --untracked-files=normal) { $revision = "$revision-dirty" }
if ($Target -in 'all','android') {
    & "$PSScriptRoot/signing.ps1"
    $previousOriginPlayerTrial = $env:TAG_MUSIC_ORIGIN_PLAYER_TRIAL
    try {
        $env:TAG_MUSIC_ORIGIN_PLAYER_TRIAL = if ($OriginPlayerTrial) { '1' }
        Invoke-Checked $Flutter @('build','apk','--release',"--build-number=$BuildNumber","--dart-define=GIT_REVISION=$revision") "$report/build-android-$BuildNumber.log"
        Copy-Item build/app/outputs/flutter-apk/app-release.apk "$report/$androidApk"
    } finally {
        $env:TAG_MUSIC_ORIGIN_PLAYER_TRIAL = $previousOriginPlayerTrial
    }
}
if ($Target -in 'all','windows') {
    & "$PSScriptRoot/prepare-windows.ps1"
    Invoke-Checked $Flutter @('build','windows','--release',"--build-number=$BuildNumber","--dart-define=GIT_REVISION=$revision") "$report/build-windows-$BuildNumber.log"
    $release = Join-Path $ProjectRoot 'build/windows/x64/runner/Release'
    Copy-Item LICENSE "$release/LICENSE.txt"
    Copy-Item docs/THIRD_PARTY.md "$release/THIRD_PARTY.md"
    $runtimeLicenses = Join-Path $release 'licenses'
    New-Item -ItemType Directory -Force $runtimeLicenses | Out-Null
    $sdkRoot = Split-Path (Split-Path $Flutter)
    Copy-Item "$sdkRoot/LICENSE" "$runtimeLicenses/FLUTTER.txt"
    Copy-Item "$sdkRoot/bin/cache/LICENSE*" $runtimeLicenses
    Copy-Item "$sdkRoot/bin/cache/artifacts/engine/windows-x64/license*.md" $runtimeLicenses
    New-Item -ItemType Directory -Force "$runtimeLicenses/native" | Out-Null
    Copy-Item assets/licenses/native/* "$runtimeLicenses/native" -Force
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
    $visualStudio = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if (!$visualStudio) { throw '找不到包含 Visual C++ x64 工具的 Visual Studio。' }
    $redist = Get-ChildItem -LiteralPath (Join-Path $visualStudio 'VC/Redist/MSVC') -Directory |
        Where-Object Name -Match '^\d+\.\d+\.\d+$' | Sort-Object { [version] $_.Name } -Descending |
        ForEach-Object { Join-Path $_.FullName 'x64/Microsoft.VC143.CRT' } |
        Where-Object { Test-Path -LiteralPath $_ -PathType Container } | Select-Object -First 1
    if (!$redist) { throw 'Visual Studio 缺少可随应用部署的 x64 Visual C++ 运行库。' }
    foreach ($dll in @('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll')) {
        Copy-Item -LiteralPath (Join-Path $redist $dll) -Destination $release
    }
    Compress-Archive -Path "$release/*" -DestinationPath "$report/tag-music-windows-$version+$BuildNumber.zip" -Force
}
if ((Get-FileHash pubspec.lock -Algorithm SHA256).Hash -ne $lockedDependencies) { throw '构建期间锁文件发生变化，拒绝将产物标为已验证。' }
Get-ChildItem $report -File | Where-Object Extension -in '.apk','.zip' | Get-FileHash -Algorithm SHA256 | ForEach-Object { "$($_.Hash.ToLowerInvariant())  $(Split-Path $_.Path -Leaf)" } | Set-Content "$report/SHA256SUMS.txt"
@{target=$Target; version=$version; build=$BuildNumber; revision=$revision; builtAt=[DateTimeOffset]::Now.ToString('o')} | ConvertTo-Json | Set-Content "$report/build-$Target-$BuildNumber.json"
