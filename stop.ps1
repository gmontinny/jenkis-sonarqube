param(
    [switch]$v  # -v para remover volumes
)

Write-Host ">> Parando stack CI/CD..." -ForegroundColor Yellow
Set-Location $PSScriptRoot

if ($v) {
    docker compose down -v --remove-orphans
    # Garantir que volumes nomeados foram removidos
    docker volume rm jenkis_sonar_portainer_data 2>$null
    docker volume rm jenkis_sonar_jenkins_home 2>$null
    docker volume rm jenkis_sonar_sonarqube_data 2>$null
    docker volume rm jenkis_sonar_sonarqube_extensions 2>$null
    docker volume rm jenkis_sonar_sonarqube_logs 2>$null
    docker volume rm jenkis_sonar_sonar_db_data 2>$null
    docker volume rm jenkis_sonar_registry_data 2>$null
    Write-Host ">> Volumes removidos." -ForegroundColor Green
} else {
    docker compose down
}

Write-Host ">> Stack parada." -ForegroundColor Green
Write-Host "   Para remover volumes: .\stop.ps1 -v" -ForegroundColor DarkGray
