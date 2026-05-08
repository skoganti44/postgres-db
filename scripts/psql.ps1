# Open an interactive psql shell inside the running Postgres container.
# Usage: .\scripts\psql.ps1
$ErrorActionPreference = "Stop"
Set-Location -Path (Split-Path -Parent $PSScriptRoot)
docker compose exec db psql -U postgres -d ecommercedb
