# Dump the live database to backups/<timestamp>.sql via pg_dump inside the container.
# Usage: .\scripts\backup.ps1
$ErrorActionPreference = "Stop"
Set-Location -Path (Split-Path -Parent $PSScriptRoot)

if (-not (Test-Path backups)) { New-Item -ItemType Directory -Path backups | Out-Null }

$ts = Get-Date -Format "yyyyMMdd-HHmmss"
$file = "backups/ecommercedb-$ts.sql"

Write-Host "Dumping to $file..."
docker compose exec -T db pg_dump -U postgres -d ecommercedb --no-owner --no-privileges |
    Out-File -FilePath $file -Encoding utf8

if ((Get-Item $file).Length -lt 1024) {
    Write-Host "Backup file is suspiciously small. Check 'docker compose logs db'." -ForegroundColor Red
    exit 1
}
Write-Host "Backup written: $file ($([math]::Round((Get-Item $file).Length / 1KB, 1)) KB)" -ForegroundColor Green
