# Bring up Postgres + pgAdmin and wait for the DB to be healthy.
# Usage: .\scripts\up.ps1
$ErrorActionPreference = "Stop"
Set-Location -Path (Split-Path -Parent $PSScriptRoot)

if (-not (Test-Path .env)) {
    Copy-Item .env.example .env
    Write-Host ".env did not exist — created from .env.example." -ForegroundColor Yellow
}

docker compose up -d
if ($LASTEXITCODE -ne 0) { throw "docker compose up failed" }

Write-Host "Waiting for Postgres to be healthy..."
$tries = 0
while ($tries -lt 30) {
    $health = (docker inspect --format='{{.State.Health.Status}}' ecommerce_postgres 2>$null)
    if ($health -eq 'healthy') { break }
    Start-Sleep -Seconds 2
    $tries++
}
if ($health -ne 'healthy') {
    Write-Host "Postgres did not reach healthy state in 60s; check 'docker compose logs db'." -ForegroundColor Red
    exit 1
}

Write-Host "Postgres : localhost:5432  (user=postgres, db=ecommercedb)" -ForegroundColor Green
Write-Host "pgAdmin  : http://localhost:5050  (login: admin@dhati.local / admin)" -ForegroundColor Green
