param([string]$ProxyUrl)
$ErrorActionPreference = 'Stop'
$project = Split-Path $PSScriptRoot -Parent
$work = Join-Path $project 'work'
New-Item -ItemType Directory -Path $work -Force | Out-Null
$gitArgs = @(); if ($ProxyUrl) { $gitArgs = @('-c', "http.proxy=$ProxyUrl") }
$pins = @(
    @{ name = 'MNN'; repo = 'https://github.com/alibaba/MNN.git'; revision = '65b14fd142563977f72bb140bede48f487a65877' },
    @{ name = 'sentencepiece'; repo = 'https://github.com/google/sentencepiece.git'; revision = '17d7580d6407802f85855d2cc9190634e2c95624' },
    @{ name = 'kaldi-native-fbank'; repo = 'https://github.com/csukuangfj/kaldi-native-fbank.git'; revision = 'c23abc7fedc2ab00802e5d8cc8e335b35cd6e526' }
)
foreach ($pin in $pins) {
    $path = Join-Path $work $pin.name
    if (-not (Test-Path -LiteralPath "$path/.git")) {
        & git @gitArgs clone --no-checkout --filter=blob:none $pin.repo $path
        if ($LASTEXITCODE -ne 0) { throw "Clone failed: $($pin.name)" }
    }
    $head = & git -C $path rev-parse HEAD 2>$null
    if ($head -ne $pin.revision) {
        $changes = & git -C $path status --porcelain
        if ($changes) { throw "Local edits in $path; preserve them before selecting the pinned revision." }
        & git @gitArgs -C $path fetch --depth 1 origin $pin.revision
        if ($LASTEXITCODE -ne 0) { throw "Fetch failed: $($pin.name)" }
        & git -C $path switch --detach $pin.revision
        if ($LASTEXITCODE -ne 0) { throw "Checkout failed: $($pin.name)" }
    }
}
function Fetch-Verified([string]$Url, [string]$Name, [string]$Hash) {
    $target = Join-Path $work $Name
    if ((Test-Path -LiteralPath $target) -and (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -eq $Hash) { return $target }
    $argsList = @('--fail', '--location', '--retry', '3', '--connect-timeout', '30', '--max-time', '900', '--output', "$target.part")
    if ($ProxyUrl) { $argsList += @('--proxy', $ProxyUrl) }
    & curl.exe @argsList $Url
    if ($LASTEXITCODE -ne 0) { throw "Download failed: $Name" }
    if ((Get-FileHash -LiteralPath "$target.part" -Algorithm SHA256).Hash -ne $Hash) { throw "Checksum mismatch: $Name" }
    Move-Item -LiteralPath "$target.part" -Destination $target -Force
    return $target
}
$kiss = Fetch-Verified 'https://codeload.github.com/mborgerding/kissfft/zip/febd4caeed32e33ad8b2e0bb5ea77542c40f18ec' 'kissfft.zip' '497103e664168ebe39580b757adbe616f6cf85a16572af581ca7bc42d0ab13fd'
if (-not (Test-Path -LiteralPath "$work/kissfft-src/kissfft-febd4caeed32e33ad8b2e0bb5ea77542c40f18ec/CMakeLists.txt")) {
    Expand-Archive -LiteralPath $kiss -DestinationPath (Join-Path $work 'kissfft-src')
}
$eigen = Fetch-Verified 'https://gitlab.com/libeigen/eigen/-/archive/5.0.1/eigen-5.0.1.tar.gz' 'eigen-5.0.1.tar.gz' 'e9c326dc8c05cd1e044c71f30f1b2e34a6161a3b6ecf445d56b53ff1669e3dec'
if (-not (Test-Path -LiteralPath "$work/eigen-5.0.1/CMakeLists.txt")) {
    & tar -xf $eigen -C $work
    if ($LASTEXITCODE -ne 0) { throw 'Eigen extraction failed' }
}
$archive = Fetch-Verified 'https://cubism.live2d.com/sdk-native/bin/CubismSdkForNative-5-r.5.zip' 'CubismSdkForNative-5-r.5.zip' '7FF3A4BBC19C0A8728965AA522AB77EB11B252916453E68A8A78D3B71188BB12'
if (-not (Test-Path -LiteralPath "$work/cubism-sdk/CubismSdkForNative-5-r.5/Framework/CMakeLists.txt")) {
    Expand-Archive -LiteralPath $archive -DestinationPath (Join-Path $work 'cubism-sdk')
}
Write-Host 'Native dependencies ready. Cubism SDK and Hiyori retain their upstream licenses; this project uses them for a technical demo.'
