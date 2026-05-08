# Tail logs for the stack. Pass a service name to scope (db | pgadmin).
# Usage:
#   .\scripts\logs.ps1
#   .\scripts\logs.ps1 db
param([string]$Service = "")
$ErrorActionPreference = "Stop"
Set-Location -Path (Split-Path -Parent $PSScriptRoot)
if ($Service) {
    docker compose logs -f --tail=100 $Service
} else {
    docker compose logs -f --tail=50
}
