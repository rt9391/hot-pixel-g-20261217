param([string] $Version = 'hot_pixel_flow_g', [switch] $Blast,[switch] $Crowd,[switch] $Ripple,[switch] $Transport, [switch] $Floor, [switch] $Scroll, [switch] $Scan, [switch] $Elements, [switch] $Raven,[switch] $Batch,[switch] $Second,[switch] $Hitch,[switch] $Ground,[switch] $Impact,[switch] $One)
$ErrorActionPreference = 'Stop'
$artifacts = Split-Path -Parent $PSScriptRoot
$build = Join-Path $artifacts $Version
$review = if ($Scroll) { 'ScrollReview.gd' } elseif ($Floor) { 'FloorReview.gd' } elseif ($Transport) { 'TransportReview.gd' } else { 'FireReview.gd' }
if ($Scan) { $review = 'ScanAnimations.gd' }
if ($Elements) { $review = 'ElementReview.gd' }
if ($Raven) { $review = 'RavenReview.gd' }
if ($Batch) { $review = 'FlowReview.gd' }
if ($Second) { $review = 'SecondReview.gd' }
if ($Hitch) { $review = 'HitchReview.gd' }
if ($Ground) { $review = if ($One) { 'GroundOne.gd' } else { 'GroundReview.gd' } }
if ($Impact) { $review = 'ImpactReview.gd' }
if ($Blast) { $review = 'BlastReview.gd' }
if ($Crowd) { $review = 'CrowdReview.gd' }
if ($Ripple) { $review = 'RippleReview.gd' }
$probe = Join-Path $build $review
$source = Join-Path $PSScriptRoot $review
if ($source -ne $probe) { Copy-Item -LiteralPath $source -Destination $probe -Force }
$fixture = 'D:/.artifacts/hot_vector_preview/combat-review/HallsOfTorment.exe'
$game = 'D:/Games/Halls of Torment'
$scratch = Join-Path $env:TEMP "codex-hot-global-light/fire-review/$Version"
$env:APPDATA = Join-Path $scratch 'profile'
$env:LOCALAPPDATA = Join-Path $scratch 'cache'
$cfg = Join-Path $env:APPDATA 'HallsOfTorment'
New-Item -ItemType Directory -Force -Path $cfg,$env:LOCALAPPDATA | Out-Null
[IO.File]::WriteAllText((Join-Path $cfg 'settings.json'), '{"low_res":false,"fullscreen":false,"vsync":true,"fps_limit":60}')
$sha = (Get-Content -LiteralPath (Join-Path $build 'compatibility.json') -Raw | ConvertFrom-Json).pack_sha256
$log = Join-Path $scratch ($review + '.log')
$extra = @()
if ($Transport -and $Version -eq 'hot_pixel_fire_detail') { $extra += '--bounce-only' }
& python (Join-Path $artifacts 'hot_render_mod/RunOffscreenReview.py') $scratch $fixture --windowed --resolution 1600x900 --path $game --main-pack (Join-Path $game 'HallsOfTorment.pck') --script $probe --log-file $log -- $scratch '--verify-entry' "--hot-lighting-pack-sha256=$sha" @extra
$status = $LASTEXITCODE
$body = Get-Content -LiteralPath $log -Raw
$success = if ($Scroll) { 'HOT_FIRE_SCROLL_PASS' } elseif ($Floor) { 'HOT_FIRE_FLOOR_PASS' } elseif ($Transport) { 'HOT_FIRE_TRANSPORT_PASS' } else { 'HOT_FIRE_BURN' }
if ($Scan) { $success = 'HOT_FIRE_SCAN_PASS' }
if ($Elements) { $success = 'HOT_FIRE_ELEMENTS_PASS' }
if ($Raven) { $success = 'HOT_FIRE_RAVEN_PASS' }
if ($Batch) { $success = 'HOT_FIRE_FLOW_PASS' }
if ($Second) { $success = 'HOT_FIRE_SECOND_PASS' }
if ($Hitch) { $success = 'HOT_FIRE_HITCH_PASS' }
if ($Ground) { $success = 'HOT_FIRE_GROUND_PASS' }
if ($Impact) { $success = 'HOT_FIRE_IMPACT_PASS' }
if ($Blast) { $success = 'HOT_FIRE_BLAST_PASS' }
if ($Crowd) { $success = 'HOT_FIRE_CROWD_PASS' }
if ($Ripple) { $success = 'HOT_FIRE_RIPPLE_PASS' }
if ($status -ne 0 -or $body -match 'SCRIPT ERROR|SHADER ERROR|Shader compilation failed' -or $body -notmatch $success) {
    Get-Content -LiteralPath $log -Tail 45
    exit 1
}
(Select-String -LiteralPath $log -Pattern '^HOT_FIRE_').Line
