param(
    [string]$ProxyUrl,
    [string]$Serial,
    [switch]$Push,
    [switch]$SourceOnly,
    [string]$Sdk = 'D:\Android\SDK'
)
$ErrorActionPreference = 'Stop'
$project = Split-Path $PSScriptRoot -Parent
$destination = Join-Path $project 'work\models'
New-Item -ItemType Directory -Path $destination -Force | Out-Null
$sources = Get-Content (Join-Path $PSScriptRoot 'model_sources.json') -Raw | ConvertFrom-Json
$entries = [System.Collections.Generic.List[object]]::new()
foreach ($source in $sources) {
    $api = "https://huggingface.co/api/models/$($source.repo)/revision/$($source.revision)?blobs=true"
    $restArgs = @{ Uri = $api }
    if ($ProxyUrl) { $restArgs.Proxy = $ProxyUrl }
    $metadata = Invoke-RestMethod @restArgs
    foreach ($name in $source.files) {
        $remote = "$($source.prefix)$name"
        $entry = $metadata.siblings | Where-Object { $_.rfilename -eq $remote } | Select-Object -First 1
        if (-not $entry) { throw "Missing upstream file: $remote" }
        $relative = "$($source.destination)/$name"
        $target = Join-Path $destination $relative
        New-Item -ItemType Directory -Path (Split-Path $target -Parent) -Force | Out-Null
        $valid = (Test-Path -LiteralPath $target) -and (Get-Item -LiteralPath $target).Length -eq $entry.size
        if ($valid -and $entry.lfs) {
            $valid = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash.ToLowerInvariant() -eq $entry.lfs.sha256
        }
        if (-not $valid) {
            Write-Host "Downloading $relative ($([math]::Round($entry.size / 1MB, 1)) MiB)"
            $curlArgs = @('--fail', '--location', '--retry', '3', '--connect-timeout', '30', '--max-time', '1800', '--continue-at', '-', '--output', "$target.part")
            if ($ProxyUrl) { $curlArgs += @('--proxy', $ProxyUrl) }
            $curlArgs += "https://huggingface.co/$($source.repo)/resolve/$($source.revision)/$remote"
            & curl.exe @curlArgs
            if ($LASTEXITCODE -ne 0) { throw "Download failed: $relative. Rerun to resume." }
            if ((Get-Item -LiteralPath "$target.part").Length -ne $entry.size) { throw "Size mismatch: $relative" }
            if ($entry.lfs -and (Get-FileHash -LiteralPath "$target.part" -Algorithm SHA256).Hash.ToLowerInvariant() -ne $entry.lfs.sha256) { throw "SHA256 mismatch: $relative" }
            Move-Item -LiteralPath "$target.part" -Destination $target -Force
        }
        # Git blobs use SHA1(header + bytes); verify small non-LFS metadata too.
        if (-not $entry.lfs) {
            $bytes = [IO.File]::ReadAllBytes($target)
            $header = [Text.Encoding]::UTF8.GetBytes("blob $($bytes.Length)`0")
            $hasher = [Security.Cryptography.SHA1]::Create()
            try { $blob = [BitConverter]::ToString($hasher.ComputeHash($header + $bytes)).Replace('-', '').ToLowerInvariant() }
            finally { $hasher.Dispose() }
            if ($blob -ne $entry.blobId) { throw "Git blob checksum mismatch: $relative" }
        }
        $entries.Add(@{ path = $relative; size = $entry.size; sha256 = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash.ToLowerInvariant() })
    }
}
$hiyori = Join-Path $project 'work\cubism-sdk\CubismSdkForNative-5-r.5\Samples\Resources\Hiyori'
if (-not (Test-Path -LiteralPath "$hiyori\Hiyori.model3.json")) { throw 'Install official Cubism SDK in work/cubism-sdk first.' }
$avatar = Join-Path $destination 'live2d'
New-Item -ItemType Directory -Path $avatar -Force | Out-Null
Copy-Item -LiteralPath $hiyori -Destination $avatar -Recurse -Force
$shaders = Join-Path $project 'work\cubism-sdk\CubismSdkForNative-5-r.5\Framework\src\Rendering\OpenGL\Shaders\StandardES'
$shaderTarget = Join-Path $avatar 'FrameworkShaders'
New-Item -ItemType Directory -Path $shaderTarget -Force | Out-Null
Get-ChildItem -LiteralPath $shaders -File | ForEach-Object {
    Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $shaderTarget $_.Name) -Force
}
Get-ChildItem -LiteralPath $avatar -Recurse -File | ForEach-Object {
    $entries.Add(@{ path = $_.FullName.Substring($destination.Length + 1).Replace('\', '/'); size = $_.Length; sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant() })
}
if ($SourceOnly) {
    Write-Host 'Original sources verified. Run tools/convert_x_asr_fp16.py next.'
    return
}
$fp16 = Join-Path $project 'work/x_asr_mnn/fp16'
$validation = Join-Path $fp16 'validation.json'
if (-not (Test-Path -LiteralPath $validation)) { throw 'Run tools/convert_x_asr_fp16.py before FP16 provisioning; use -SourceOnly to fetch the originals first.' }
$report = Get-Content -LiteralPath $validation -Raw | ConvertFrom-Json
if ($report.runtime -ne '3.6.2' -or $report.models.Count -ne 3) { throw 'Unexpected FP16 validation report' }
$bundle = Join-Path $project 'work/models-fp16'
New-Item -ItemType Directory -Path $bundle -Force | Out-Null
$deployEntries = [System.Collections.Generic.List[object]]::new()
foreach ($entry in $entries) {
    if ($entry.path -match '^x_asr/.*\.onnx$') { continue }
    $target = Join-Path $bundle $entry.path
    New-Item -ItemType Directory -Path (Split-Path $target -Parent) -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $destination $entry.path) -Destination $target -Force
    $deployEntries.Add($entry)
}
foreach ($name in @('encoder', 'decoder', 'joiner')) {
    $model = $report.models | Where-Object { $_.name -eq $name }
    $file = Join-Path $fp16 "$name-160ms.mnn"
    if (-not $model -or $model.validation_steps -lt 8 -or
        (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant() -ne $model.sha256) {
        throw "Unverified FP16 model: $name"
    }
    Copy-Item -LiteralPath $file -Destination (Join-Path $bundle "x_asr/$name-160ms.mnn") -Force
    $deployEntries.Add(@{ path = "x_asr/$name-160ms.mnn"; size = (Get-Item -LiteralPath $file).Length; sha256 = $model.sha256 })
}
$destination = $bundle
$manifest = @{ version = 1; sources = $sources; asr = 'MNN FP16'; files = $deployEntries.ToArray() } | ConvertTo-Json -Depth 8
[IO.File]::WriteAllText((Join-Path $destination 'manifest.json'), $manifest, [Text.UTF8Encoding]::new($false))
Write-Host "Verified model bundle: $destination"
if ($Push) {
    $adb = Join-Path $Sdk 'platform-tools\adb.exe'
    $adbArgs = @(); if ($Serial) { $adbArgs = @('-s', $Serial) }
    $remoteRoot = '/sdcard/Android/data/com.example.onnx_mobile_demo/files/models'
    & $adb @adbArgs shell am force-stop com.example.onnx_mobile_demo
    & $adb @adbArgs shell mkdir -p $remoteRoot
    # Remove only the three superseded, named ONNX graphs from this app's model directory.
    foreach ($name in @('encoder', 'decoder', 'joiner')) {
        & $adb @adbArgs shell rm -f "$remoteRoot/x_asr/$name-160ms.onnx"
        if ($LASTEXITCODE -ne 0) { throw 'Could not remove superseded ASR graph' }
    }
    & $adb @adbArgs push --sync "$destination/." $remoteRoot
    if ($LASTEXITCODE -ne 0) { throw 'adb model provisioning failed' }
    Write-Host 'Models installed. Restart the app.'
}
