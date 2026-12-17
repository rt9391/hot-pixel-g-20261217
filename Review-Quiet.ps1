param([switch] $CheckOnly, [switch] $FullActors)
$ErrorActionPreference = 'Stop'
$scratch = Join-Path $env:TEMP 'codex-hot-global-light/pixel-stability-review'
$env:APPDATA = Join-Path $scratch 'profile'
$env:LOCALAPPDATA = Join-Path $scratch 'cache'
New-Item -ItemType Directory -Force -Path $env:APPDATA,$env:LOCALAPPDATA | Out-Null
$profile = Join-Path $env:APPDATA 'HallsOfTorment'
$settings = Join-Path $profile 'settings.json'
$config = if (Test-Path -LiteralPath $settings -PathType Leaf) {
    Get-Content -LiteralPath $settings -Raw -Encoding UTF8 | ConvertFrom-Json
} else {
    New-Item -ItemType Directory -Path $profile -Force | Out-Null
    [pscustomobject]@{low_res=$false; fullscreen=$false}
}
$config.low_res = $false
$config.fullscreen = $false
[IO.File]::WriteAllText($settings, ($config | ConvertTo-Json -Depth 12), [Text.UTF8Encoding]::new($false))
$runner = Join-Path (Split-Path $PSScriptRoot) 'hot_render_mod/RunOffscreenReview.py'
$game = 'D:/Games/Halls of Torment'
$exe = 'D:/.artifacts/hot_vector_preview/combat-review/HallsOfTorment.exe'
$pack = Join-Path $game 'HallsOfTorment.pck'
$manifest = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'compatibility.json') -Raw | ConvertFrom-Json
$probe = Join-Path $PSScriptRoot 'PixelReview.gd'
$log = Join-Path $scratch 'review.log'
$flags = if ($CheckOnly) { @('--headless','--check-only') } else { @('--windowed','--resolution','1600x900','--max-fps','60') }
$userArgs = @($scratch,'--verify-entry',"--hot-lighting-pack-sha256=$($manifest.pack_sha256)")
if ($FullActors) { $userArgs += '--full-actors' }
& python $runner $scratch $exe @flags --path $game --main-pack $pack --script $probe --log-file $log -- @userArgs
$status = $LASTEXITCODE
$logText = Get-Content -LiteralPath $log -Raw -Encoding UTF8
if ($status -ne 0 -or $logText -match 'SCRIPT ERROR|SHADER ERROR|Shader compilation failed|Image::blit_rect' -or
    (-not $CheckOnly -and $logText -notmatch 'HOT_PIXEL_PLAY_PASS')) {
    Get-Content -LiteralPath $log -Tail 80 -Encoding UTF8
    throw "Pixel render review failed. See $log"
}
Select-String -LiteralPath $log -Pattern 'HOT_PIXEL_|HOT_ACTOR_STRIDE_PASS' -Encoding UTF8
