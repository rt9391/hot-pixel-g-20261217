[CmdletBinding()]
param(
    [string] $GameDirectory,
    [string] $GameExecutable,
    [switch] $CheckOnly
)

& (Join-Path $PSScriptRoot 'Start-Mod.ps1') @PSBoundParameters -Snapshot
