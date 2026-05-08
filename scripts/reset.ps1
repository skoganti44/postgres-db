# Drop all data and re-seed from init/*.sql.
# Combines down -v + up. Asks for confirmation unless -Force is passed.
# Usage:
#   .\scripts\reset.ps1
#   .\scripts\reset.ps1 -Force
param([switch]$Force)
$ErrorActionPreference = "Stop"
Set-Location -Path (Split-Path -Parent $PSScriptRoot)

if (-not $Force) {
    $confirm = Read-Host "This will DELETE all data in the Postgres volume and re-run init/*.sql. Type 'yes' to continue"
    if ($confirm -ne 'yes') {
        Write-Host "Aborted." -ForegroundColor Yellow
        exit 0
    }
}

docker compose down -v
& "$PSScriptRoot\up.ps1"
