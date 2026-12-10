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
    $packages = Get-Content .dart_tool/package_config.json -Raw | ConvertFrom-Json
    $package = $packages.packages | Where-Object { $_.name -eq 'llamadart' }
    $packagePath = ([Uri]$package.rootUri).LocalPath
    $tag = 'v1.1.1-2'
    $archiveName = "llamadart-native-android-arm64-$tag.tar.gz"
    $expectedHash = '383d5f0db131441dc33985fa445b895a7b043eba7591710a4a65f769b76afc29'
    $cache = Join-Path $packagePath ".dart_tool\llamadart\native_bundles_v2\$tag\android-arm64"
    New-Item -ItemType Directory -Path $cache -Force | Out-Null
    $archive = Join-Path $cache $archiveName
    if (-not (Test-Path -LiteralPath $archive) -or (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $expectedHash) {
        $downloadArgs = @('--fail', '--location', '--retry', '2', '--connect-timeout', '20', '--max-time', '300')
        if ($ProxyUrl) { $downloadArgs += @('--proxy', $ProxyUrl) }
        $downloadArgs += @('--output', "$archive.part", "https://github.com/leehack/llamadart-native/releases/download/$tag/$archiveName")
        & curl.exe @downloadArgs
        if ($LASTEXITCODE -ne 0) { throw 'Native runtime download failed; run again to retry' }
        if ((Get-FileHash -LiteralPath "$archive.part" -Algorithm SHA256).Hash -ne $expectedHash) { throw 'Native runtime SHA-256 mismatch' }
        Move-Item -LiteralPath "$archive.part" -Destination $archive -Force
    }
    Write-Host 'Verified ARM64 llama.cpp native cache.'
    $mode = if ($Release) { '--release' } else { '--debug' }
    & $flutter build apk $mode --target-platform android-arm64
    if ($LASTEXITCODE -ne 0) { throw 'Android build failed' }
} finally {
    $env:HTTP_PROXY = $previousHttp
    $env:HTTPS_PROXY = $previousHttps
    $env:GRADLE_USER_HOME = $previousGradle
    Pop-Location
}
