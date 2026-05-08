# Stop the stack. Pass -KeepData to preserve volumes (default: keep).
# Pass -Wipe to drop the volumes — deletes all data and re-runs init/ on next up.
# Usage:
#   .\scripts\down.ps1            # stop, keep data
#   .\scripts\down.ps1 -Wipe      # stop and drop all volumes
param([switch]$Wipe)
$ErrorActionPreference = "Stop"
Set-Location -Path (Split-Path -Parent $PSScriptRoot)

if ($Wipe) {
    Write-Host "Dropping containers AND volumes — all data will be lost." -ForegroundColor Yellow
    docker compose down -v
} else {
    docker compose down
}
