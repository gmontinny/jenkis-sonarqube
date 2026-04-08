$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

Write-Host ""
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  CI/CD Stack - Deploy Automatizado"         -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan

# --- Pré-requisitos ---
Write-Host "`n[1/4] Verificando pre-requisitos..." -ForegroundColor Yellow

$dockerVersion = docker version --format '{{.Server.Version}}' 2>$null
if (-not $dockerVersion) {
    Write-Host "   ERRO: Docker nao esta rodando. Inicie o Docker Desktop." -ForegroundColor Red
    exit 1
}
Write-Host "   Docker: $dockerVersion" -ForegroundColor Green

$curlVersion = curl.exe --version 2>$null | Select-Object -First 1
if (-not $curlVersion) {
    Write-Host "   ERRO: curl.exe nao encontrado." -ForegroundColor Red
    exit 1
}
Write-Host "   curl: OK" -ForegroundColor Green

# --- WSL vm.max_map_count (SonarQube/ElasticSearch) ---
Write-Host "`n[2/4] Ajustando vm.max_map_count via WSL..." -ForegroundColor Yellow
try {
    wsl -d docker-desktop sh -c "sysctl -w vm.max_map_count=524288" 2>$null | Out-Null
    Write-Host "   OK" -ForegroundColor Green
} catch {
    Write-Host "   AVISO: Ajuste manual pode ser necessario." -ForegroundColor DarkYellow
}

# --- Subir stack ---
Write-Host "`n[3/4] Subindo containers..." -ForegroundColor Yellow
$env:ErrorActionPreference = "Continue"
docker compose up -d --build
$env:ErrorActionPreference = "Stop"

# --- Inicializar ---
Write-Host "`n[4/4] Inicializando integracoes..." -ForegroundColor Yellow
& "$PSScriptRoot\scripts\init.ps1"
