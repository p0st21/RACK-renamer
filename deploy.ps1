<#
.SYNOPSIS
  Copies the RackRenamer mod into the game's DCTMods folder. Restart the game afterwards: Lua mods load at game start.
.EXAMPLE
  .\deploy.ps1
  .\deploy.ps1 -GamePath "D:\SteamLibrary\steamapps\common\DataCenter Tycoon"
#>
param([string]$GamePath = 'C:\Program Files (x86)\Steam\steamapps\common\DataCenter Tycoon')
$ErrorActionPreference = 'Stop'

if (-not (Test-Path (Join-Path $GamePath 'AITycoon\Binaries\Win64\AITycoon-Win64-Shipping.exe'))) {
  throw "DataCenter Tycoon not found at '$GamePath'."
}
$src = Join-Path $PSScriptRoot 'RackRenamer'
$dst = Join-Path $GamePath 'DCTMods\RackRenamer'
New-Item -ItemType Directory -Force $dst | Out-Null
# config.json in the game folder holds the player's settings: never overwrite it.
Get-ChildItem -File $src | Where-Object Name -ne 'config.json' | Copy-Item -Destination $dst -Force
Write-Host "RackRenamer copied to $dst. Restart the game to load it."
