param(
    [string]$ProxyUrl,
    [string]$GradleCache = 'F:\AndroidCache\.gradle',
    [switch]$Release
)
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path $PSScriptRoot -Parent
$previousHttp = $env:HTTP_PROXY
$previousHttps = $env:HTTPS_PROXY
$previousGradle = $env:GRADLE_USER_HOME
Push-Location $projectRoot
try {
    if (-not $ProxyUrl) {
        $systemProxy = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
        if ($systemProxy.ProxyEnable -eq 1 -and $systemProxy.ProxyServer -match '^([^=;]+:\d+)$') {
            $ProxyUrl = 'http://' + $Matches[1]
        }
    }
    if ($ProxyUrl) {
        $env:HTTP_PROXY = $ProxyUrl
        $env:HTTPS_PROXY = $ProxyUrl
    }
    $env:GRADLE_USER_HOME = $GradleCache
    $properties = Get-Content android/local.properties
    $sdkLine = $properties | Where-Object { $_ -like 'flutter.sdk=*' } | Select-Object -First 1
    if (-not $sdkLine) { throw 'flutter.sdk is missing from android/local.properties' }
    $flutterSdk = $sdkLine.Substring('flutter.sdk='.Length).Replace('\\', '\')
    $flutter = Join-Path $flutterSdk 'bin\flutter.bat'
    & $flutter pub get
    if ($LASTEXITCODE -ne 0) { throw 'flutter pub get failed' }
    if (-not (Test-Path 'work/MNN/CMakeLists.txt')) {
        throw 'Run tools/setup_native.ps1 before building.'
    }
    $mode = if ($Release) { '--release' } else { '--debug' }
    & $flutter build apk $mode --target-platform android-arm64
    if ($LASTEXITCODE -ne 0) { throw 'Android build failed' }
} finally {
    $env:HTTP_PROXY = $previousHttp
    $env:HTTPS_PROXY = $previousHttps
    $env:GRADLE_USER_HOME = $previousGradle
    Pop-Location
}
