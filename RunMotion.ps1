param([string[]] $Versions = @('hot_pixel_full_mod','hot_pixel_minify_review'))
$ErrorActionPreference = 'Stop'
$artifacts = Split-Path -Parent $PSScriptRoot
$root = Join-Path $env:TEMP 'codex-hot-global-light/pixel-motion-perf'
$source = Join-Path $PSScriptRoot 'MotionPerf.gd'
$exe = 'D:/.artifacts/hot_vector_preview/combat-review/HallsOfTorment.exe'
$game = 'D:/Games/Halls of Torment'
$pack = Join-Path $game 'HallsOfTorment.pck'
$runner = Join-Path $artifacts 'hot_render_mod/RunOffscreenReview.py'
foreach ($tag in $Versions) {
    $build = Join-Path $artifacts $tag
    $script = Join-Path $build 'MotionPerf.gd'
    if ($script -ne $source) { Copy-Item -LiteralPath $source -Destination $script -Force }
    $work = Join-Path $root $tag
    $env:APPDATA = Join-Path $work 'profile'
    $env:LOCALAPPDATA = Join-Path $work 'cache'
    $settings = Join-Path $env:APPDATA 'HallsOfTorment'
    New-Item -ItemType Directory -Force -Path $settings,$env:LOCALAPPDATA | Out-Null
    [IO.File]::WriteAllText((Join-Path $settings 'settings.json'), '{"low_res":false,"fullscreen":false,"vsync":true,"fps_limit":60}')
    $log = Join-Path $work 'motion.log'
    $manifest = Get-Content -LiteralPath (Join-Path $build 'compatibility.json') -Raw | ConvertFrom-Json
    & python $runner $work $exe --windowed --resolution 1600x900 --path $game --main-pack $pack --script $script --log-file $log -- $work '--verify-entry' "--hot-lighting-pack-sha256=$($manifest.pack_sha256)"
    $status = $LASTEXITCODE
    $report = Get-Content -LiteralPath $log -Raw
    if($status -ne 0 -or $report -notmatch 'HOT_MOTION_PERF' -or $report -match 'SHADER ERROR|SCRIPT ERROR'){
        Get-Content -LiteralPath $log -Tail 70
        throw "Motion review failed: $tag"
    }
    $tag
    (Select-String -LiteralPath $log -Pattern '^HOT_MOTION_').Line
}
