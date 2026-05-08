# Restore a backups/*.sql dump into the running database.
# Drops all data first, then pipes the dump into psql.
# Usage:
#   .\scripts\restore.ps1 -File backups\ecommercedb-20260507-210000.sql
#   .\scripts\restore.ps1                                    # picks the newest file
param([string]$File, [switch]$Force)
$ErrorActionPreference = "Stop"
Set-Location -Path (Split-Path -Parent $PSScriptRoot)

if (-not $File) {
    $latest = Get-ChildItem -Path backups -Filter *.sql -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $latest) { Write-Host "No .sql files in backups/." -ForegroundColor Red; exit 1 }
    $File = $latest.FullName
    Write-Host "Using newest backup: $File"
}
if (-not (Test-Path $File)) { Write-Host "File not found: $File" -ForegroundColor Red; exit 1 }

if (-not $Force) {
    $confirm = Read-Host "This will WIPE the current database before restoring. Type 'yes' to continue"
    if ($confirm -ne 'yes') { Write-Host "Aborted." -ForegroundColor Yellow; exit 0 }
}

# Recreate the database to start from a clean slate.
docker compose exec -T db psql -U postgres -d postgres -c "DROP DATABASE IF EXISTS ecommercedb;"
docker compose exec -T db psql -U postgres -d postgres -c "CREATE DATABASE ecommercedb;"

Get-Content $File -Raw | docker compose exec -T db psql -U postgres -d ecommercedb
Write-Host "Restore complete." -ForegroundColor Green
