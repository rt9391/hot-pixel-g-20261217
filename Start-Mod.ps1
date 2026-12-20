[CmdletBinding()]
param(
    [string] $GameDirectory,
    [string] $GameExecutable,
    [switch] $CheckOnly,
    [switch] $Snapshot
)

$ErrorActionPreference = 'Stop'
$gameName = 'Halls of Torment'
$exeName = 'HallsOfTorment.exe'
$packName = 'HallsOfTorment.pck'

function Test-GameDirectory([string] $Path) {
    (Test-Path -LiteralPath ([IO.Path]::Combine($Path, $exeName)) -PathType Leaf) -and
        (Test-Path -LiteralPath ([IO.Path]::Combine($Path, $packName)) -PathType Leaf)
}

function Find-SteamGame {
    $registries = @(
        'HKCU:\Software\Valve\Steam',
        'HKLM:\Software\WOW6432Node\Valve\Steam',
        'HKLM:\Software\Valve\Steam'
    )
    $steamRoots = foreach ($registry in $registries) {
        $entry = Get-ItemProperty -LiteralPath $registry -ErrorAction SilentlyContinue
        if ($entry) { $entry.SteamPath; $entry.InstallPath }
    }
    $libraries = foreach ($steamRoot in ($steamRoots | Where-Object { $_ } | Select-Object -Unique)) {
        $steamRoot
        $index = [IO.Path]::Combine($steamRoot, 'steamapps', 'libraryfolders.vdf')
        if (Test-Path -LiteralPath $index -PathType Leaf) {
            $lines = Get-Content -LiteralPath $index -Raw -Encoding UTF8
            foreach ($match in [regex]::Matches($lines, '(?m)^\s*"(?:path|\d+)"\s+"([^"\r\n]+)"\s*$')) {
                $library = $match.Groups[1].Value.Replace('\\', '\')
                if ($library -match '^(?:[A-Za-z]:[/\\]|\\\\)') { $library }
            }
        }
    }
    foreach ($library in ($libraries | Select-Object -Unique)) {
        $candidate = [IO.Path]::Combine($library, 'steamapps', 'common', $gameName)
        if (Test-GameDirectory $candidate) { return $candidate }
    }
}

if (-not $GameDirectory) { $GameDirectory = Find-SteamGame }
if (-not $GameDirectory -and (Test-GameDirectory 'D:\Games\Halls of Torment')) {
    $GameDirectory = 'D:\Games\Halls of Torment'
}
if (-not $GameDirectory -or -not (Test-GameDirectory $GameDirectory)) {
    throw 'Halls of Torment was not found. Pass the game installation directory with -GameDirectory.'
}
$game = (Resolve-Path -LiteralPath $GameDirectory).ProviderPath
$pack = Get-Item -LiteralPath ([IO.Path]::Combine($game, $packName))
$originalExe = [IO.Path]::Combine($game, $exeName)
$launchExe = $originalExe
if ($GameExecutable) {
    $alternate = Get-Item -LiteralPath $GameExecutable
    if ($alternate.Name -ne $exeName -or $alternate.PSIsContainer -or
            (Get-FileHash -LiteralPath $alternate.FullName).Hash -ne (Get-FileHash -LiteralPath $originalExe).Hash) {
        throw 'The configured launch executable must match the original Halls of Torment executable.'
    }
    $launchExe = $alternate.FullName
}
$manifest = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'compatibility.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$expected = ([string] $manifest.pack_sha256).ToLowerInvariant()
if ($expected -notmatch '^[0-9a-f]{64}$' -or $pack.Length -ne $manifest.pack_size) {
    throw "This mod build does not match the game package at $($pack.FullName)."
}

$runtime = Join-Path $PSScriptRoot 'runtime'
$required = @('GlobalPlay.gd', 'Trace.gdshaderinc', 'RadianceCascades.comp', 'FloorAlbedo.gd', 'ElementalFrames.gd', 'baked\elemental\catalog.json',
    'baked\library\catalog.json', 'PixelGrid.gdshaderinc', 'PixelViewport.gd', 'FireWallFrames.gd', 'actor_strides\catalog.json')
$required += @('BrazierFlame.gd','baked\elemental\brazier.png')
$required += @('GroundReflections.gd','GroundMirror.gdshader','ReflectionCover.gdshaderinc','GroundWetness.gdshaderinc')
$required += @('CampHulls.gd','CampHulls.bin','CampHulls.json','CampHulls.glslinc','BattleHulls.bin','BattleHulls.json')
foreach ($direction in 'E','N','NE','NEE','NNE','S','SE','SEE','SSE') {
    $required += "baked\library\exterminator\bolt_$direction.png"
}
if ($Snapshot -and -not (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'runtime_snapshot\GiSnapshot.gd') -PathType Leaf)) {
    throw 'Missing snapshot tool: runtime_snapshot\GiSnapshot.gd'
}
$required += @('WorldLights.gd','RadianceCascades.gd','RadianceMasks.gd','RadianceHitBatch.gd','ShotLight.gd','GroundStamp.gdshader','LightMoment.gdshader','WorldResolve.gdshader','GroundSurface.gdshaderinc','AirField.gd','AirStamp.gdshader','AirResolve.gdshader','LightningCore.gdshaderinc')
foreach ($name in 'purple','basilisk','frost') {
    $required += "baked\elemental\$name-color.png","baked\elemental\$name-emission.png"
}
foreach ($atlas in @('firewall', 'firewall_purple')) {
    foreach ($phase in 0,2) { $required += "pixel_assets\$atlas-$phase.png" }
}
$required += @('FlowAtlases.gd','flow/torch.png','flow/jet.png','flow/burn.png')
foreach ($file in $required) {
    if (-not (Test-Path -LiteralPath (Join-Path $runtime $file) -PathType Leaf)) {
        throw "The mod package is missing $file. Re-extract the mod package."
    }
}
foreach ($directory in @('pbr_masks', 'scenery_normals')) {
    $catalog = Get-Content -LiteralPath ([IO.Path]::Combine($runtime, $directory, 'catalog.json')) -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($catalog.pack_sha256 -ne $expected -or $catalog.pack_size -ne $manifest.pack_size) {
        throw "The $directory catalog does not match this mod build. Re-extract the mod package."
    }
}

$fingerprint = (Get-FileHash -LiteralPath $pack.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
if ($fingerprint -ne $expected) {
    throw "This mod build does not match the contents of $($pack.FullName)."
}
Write-Output "Compatible Halls of Torment package: $($pack.FullName)"
if ($CheckOnly) { return }

$entryScript = (Resolve-Path -LiteralPath (Join-Path $runtime 'GlobalPlay.gd')).ProviderPath
$localData = if ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } else { [Environment]::GetFolderPath('LocalApplicationData') }
$logDirectory = Join-Path $localData 'HoTPixelFullMod'
New-Item -Path $logDirectory -ItemType Directory -Force | Out-Null
$logFile = Join-Path $logDirectory 'game.log'
$start = New-Object System.Diagnostics.ProcessStartInfo
$start.FileName = $launchExe
$start.WorkingDirectory = $game
$start.UseShellExecute = $false
$start.Arguments = '--path "{0}" --main-pack "{1}" --script "{2}" --log-file "{3}" -- --hot-lighting-pack-sha256={4}' -f $game, $pack.FullName, $entryScript, $logFile, $fingerprint
if ($Snapshot) {
    $start.Arguments += ' --hot-snapshot-dir="{0}"' -f (Join-Path $game 'gi_snapshots')
}
try {
    $process = [System.Diagnostics.Process]::Start($start)
} catch {
    $failure = $_.Exception.GetBaseException()
    if ($failure -isnot [System.ComponentModel.Win32Exception] -or $failure.NativeErrorCode -ne 740) { throw }
    $start.UseShellExecute = $true
    $start.Verb = 'runas'
    try {
        $process = [System.Diagnostics.Process]::Start($start)
    } catch {
        $failure = $_.Exception.GetBaseException()
        if ($failure -is [System.ComponentModel.Win32Exception] -and $failure.NativeErrorCode -eq 1223) {
            throw 'The game is configured to run as administrator. Windows elevation was cancelled.'
        }
        throw
    }
}
Write-Output ("Started Halls of Torment (PID {0})." -f $process.Id)
$process.Dispose()
