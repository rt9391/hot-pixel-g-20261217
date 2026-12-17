param([string] $Version = 'hot_pixel_stability_mod', [switch] $SavedLoadout)
$ErrorActionPreference = 'Stop'
$artifacts = Split-Path -Parent $PSScriptRoot
$build = Join-Path $artifacts $Version
$script = Join-Path $build 'ViaductReview.gd'
$source = Join-Path $PSScriptRoot 'ViaductReview.gd'
if ($script -ne $source) { Copy-Item -LiteralPath $source -Destination $script -Force }
$game = 'D:/Games/Halls of Torment'
$exe = 'D:/.artifacts/hot_vector_preview/combat-review/HallsOfTorment.exe'
if ($SavedLoadout) {
    $fixture = 'D:/.artifacts/hot_viaduct_save_probe'
    New-Item -ItemType Directory -Force -Path (Join-Path $fixture 'SteamData') | Out-Null
    foreach ($name in 'HallsOfTorment.exe','steam_api64.dll','steam_appid.txt','tenoke.ini') {
        $path = Join-Path $fixture $name
        if (-not (Test-Path -LiteralPath $path)) {
            New-Item -ItemType HardLink -Path $path -Target (Join-Path $game $name) | Out-Null
        }
    }
    Copy-Item -LiteralPath (Join-Path $game 'SteamData/HoT_profile.dat') -Destination (Join-Path $fixture 'SteamData/HoT_profile.dat') -Force
    $exe = Join-Path $fixture 'HallsOfTorment.exe'
}
$label = if ($SavedLoadout) { 'loadout' } else { 'plain' }
$out = Join-Path $env:TEMP "codex-hot-global-light/viaduct-sword/$Version-$label"
$env:APPDATA = Join-Path $out 'profile'
$env:LOCALAPPDATA = Join-Path $out 'cache'
$cfg = Join-Path $env:APPDATA 'HallsOfTorment'
New-Item -ItemType Directory -Force -Path $cfg,$env:LOCALAPPDATA | Out-Null
[IO.File]::WriteAllText((Join-Path $cfg 'settings.json'),'{"low_res":false,"fullscreen":false,"vsync":true,"fps_limit":60}')
$log = Join-Path $out 'sword.log'
$sha = (Get-Content -LiteralPath (Join-Path $build 'compatibility.json') -Raw | ConvertFrom-Json).pack_sha256
& python (Join-Path $artifacts 'hot_render_mod/RunOffscreenReview.py') $out $exe --windowed --resolution 1600x900 --path $game --main-pack (Join-Path $game 'HallsOfTorment.pck') --script $script --log-file $log -- $out '--verify-entry' "--hot-lighting-pack-sha256=$sha"
$status = $LASTEXITCODE
if ($status -ne 0 -or (Get-Content -LiteralPath $log -Raw) -match 'SCRIPT ERROR|SHADER ERROR') {
    Get-Content -LiteralPath $log -Tail 48
    exit 1
}
Select-String -LiteralPath $log -Pattern 'HOT_SWORD_|\[ITEM\] Equip'
