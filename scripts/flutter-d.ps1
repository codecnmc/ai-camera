$ErrorActionPreference = 'Stop'
$FlutterArguments = if ($args.Count -eq 0) { @('run') } else { $args }
$projectRoot = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '..')).FullName
$driveRoot = [System.IO.Path]::GetPathRoot($projectRoot)
$flutter = Join-Path $driveRoot 'Flutter/flutter/bin/flutter.bat'
$env:ANDROID_HOME = Join-Path $driveRoot 'Android/Sdk'
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
$env:ANDROID_USER_HOME = Join-Path $driveRoot 'GradleHome/android'
$env:GRADLE_USER_HOME = Join-Path $driveRoot 'GradleHome'
$env:PUB_CACHE = Join-Path $driveRoot 'PubCache'
$env:TEMP = Join-Path $driveRoot 'Flutter/tmp'
$env:TMP = $env:TEMP
$env:PUB_HOSTED_URL = 'https://pub.flutter-io.cn'
$env:FLUTTER_STORAGE_BASE_URL = 'https://storage.flutter-io.cn'
$env:FLUTTER_SUPPRESS_ANALYTICS = 'true'

foreach ($directory in @($env:ANDROID_USER_HOME, $env:GRADLE_USER_HOME, $env:PUB_CACHE, $env:TEMP)) {
    New-Item -ItemType Directory -Path $directory -Force | Out-Null
}
if (!(Test-Path -LiteralPath $flutter) -or !(Test-Path -LiteralPath $env:ANDROID_HOME)) {
    throw '在项目所在盘找不到 Flutter/flutter 或 Android/Sdk。'
}

# 部分 Windows Android 构建工具无法处理项目绝对路径中的中文。
$junctionParent = Join-Path $driveRoot 'codex_ascii_workspaces'
$junction = Join-Path $junctionParent 'smart_photo_camera'
New-Item -ItemType Directory -Path $junctionParent -Force | Out-Null
if (!(Test-Path -LiteralPath $junction)) {
    New-Item -ItemType Junction -Path $junction -Target $projectRoot | Out-Null
}
if ((Get-Item -LiteralPath $junction).Target -notcontains $projectRoot) {
    throw "目录连接已指向其他工程：$junction"
}

Push-Location -LiteralPath $junction
try {
    & $flutter --no-version-check @FlutterArguments
    $code = $LASTEXITCODE
} finally {
    Pop-Location
}
exit $code
