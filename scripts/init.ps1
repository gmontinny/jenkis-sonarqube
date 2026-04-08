$ErrorActionPreference = "Continue"

# ============================================
# Inicializacao Automatica - CI/CD Stack
# Usa curl.exe nativo do Windows 10+
# Valida cada etapa antes de prosseguir
# ============================================

$ROOT = Split-Path $PSScriptRoot -Parent
$envFile = Join-Path $ROOT ".env"
$WF = '%{http_code}'

# --- Carregar .env ---
$cfg = @{}
if (Test-Path $envFile) {
    Get-Content $envFile | ForEach-Object {
        if ($_ -match '^\s*([^#][^=]+)=(.*)$') {
            $cfg[$Matches[1].Trim()] = $Matches[2].Trim()
        }
    }
}

function Get-Cfg($key, $default) { if ($cfg[$key]) { $cfg[$key] } else { $default } }

$SonarPort      = Get-Cfg 'SONAR_HTTP_PORT'         '9000'
$SonarPass      = Get-Cfg 'SONAR_ADMIN_PASSWORD'     'sonar@cicd2024'
$JenkinsPort    = Get-Cfg 'JENKINS_HTTP_PORT'        '8080'
$JenkinsUser    = Get-Cfg 'JENKINS_ADMIN_USER'       'admin'
$JenkinsPass    = Get-Cfg 'JENKINS_ADMIN_PASSWORD'   'admin@cicd2024'
$PortainerPort  = Get-Cfg 'PORTAINER_HTTP_PORT'      '9443'
$PortainerPass  = Get-Cfg 'PORTAINER_ADMIN_PASSWORD' 'portainer@cicd2024'
$RegistryPort   = Get-Cfg 'REGISTRY_HTTP_PORT'       '5000'
$RegistryUiPort = Get-Cfg 'REGISTRY_UI_PORT'         '8082'

$SonarUrl     = "http://localhost:$SonarPort"
$JenkinsUrl   = "http://localhost:$JenkinsPort"
$PortainerUrl = "https://localhost:$PortainerPort"

$stepNum = 0
$totalSteps = 8
function Step($msg) {
    $script:stepNum++
    Write-Host "`n[$script:stepNum/$totalSteps] $msg" -ForegroundColor Yellow
}

function Ok($msg)   { Write-Host "   OK: $msg" -ForegroundColor Green }
function Skip($msg) { Write-Host "   SKIP: $msg" -ForegroundColor DarkGray }
function Fail($msg) { Write-Host "   FALHA: $msg" -ForegroundColor Red }

Write-Host ""
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  CI/CD Stack - Inicializacao Automatica"    -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan

# =====================================================
# ETAPA 1: Aguardar SonarQube
# =====================================================
Step "Aguardando SonarQube ficar operacional..."
$sonarReady = $false
for ($i = 1; $i -le 60; $i++) {
    $status = curl.exe -sf "$SonarUrl/api/system/status" 2>$null
    if ($status -match '"UP"') { $sonarReady = $true; break }
    Write-Host -NoNewline "."
    Start-Sleep -Seconds 5
}
if ($sonarReady) { Ok "SonarQube operacional" } else { Fail "SonarQube nao respondeu"; exit 1 }

# =====================================================
# ETAPA 2: Trocar senha padrao do SonarQube
# =====================================================
Step "Configurando senha do SonarQube..."
$httpCode = curl.exe -s -o NUL -w $WF -u "admin:admin" -X POST "$SonarUrl/api/users/change_password" -d "login=admin&previousPassword=admin&password=$SonarPass" 2>$null
if ($httpCode -eq "204") {
    Ok "Senha alterada para: $SonarPass"
} elseif ($httpCode -eq "401") {
    Skip "Senha ja foi alterada anteriormente"
} else {
    Fail "Resposta inesperada (HTTP $httpCode)"
}

# Validar que a senha funciona
$authCheck = curl.exe -sf -u "admin:$SonarPass" "$SonarUrl/api/authentication/validate" 2>$null
if ($authCheck -match '"valid":true') {
    Ok "Autenticacao SonarQube validada"
} else {
    Fail "Nao foi possivel autenticar no SonarQube com admin:$SonarPass"
    exit 1
}

# =====================================================
# ETAPA 3: Gerar token SonarQube para Jenkins
# =====================================================
Step "Gerando token SonarQube para Jenkins..."

curl.exe -sf -u "admin:$SonarPass" -X POST "$SonarUrl/api/user_tokens/revoke" -d "name=jenkins-cicd" 2>$null | Out-Null

$tokenJson = curl.exe -sf -u "admin:$SonarPass" -X POST "$SonarUrl/api/user_tokens/generate" -d "name=jenkins-cicd&type=GLOBAL_ANALYSIS_TOKEN" 2>$null
$NewToken = $null
if ($tokenJson -match '"token"\s*:\s*"([^"]+)"') {
    $NewToken = $Matches[1]
    Ok "Token gerado: $($NewToken.Substring(0,10))..."

    $envContent = Get-Content $envFile -Raw
    $envContent = $envContent -replace "SONAR_TOKEN=.*", "SONAR_TOKEN=$NewToken"
    [System.IO.File]::WriteAllText($envFile, $envContent)
    Ok ".env atualizado"
} else {
    Fail "Erro ao gerar token"
    exit 1
}

# =====================================================
# ETAPA 4: Criar webhook SonarQube -> Jenkins
# =====================================================
Step "Criando webhook SonarQube -> Jenkins..."
$whResult = curl.exe -sf -u "admin:$SonarPass" -X POST "$SonarUrl/api/webhooks/create" -d "name=Jenkins&url=http://jenkins:8080/sonarqube-webhook/" 2>$null
if ($whResult -match "webhook") { Ok "Webhook criado" } else { Skip "Webhook ja existe" }

# =====================================================
# ETAPA 5: Aguardar Jenkins e recarregar configuracao
# =====================================================
Step "Aguardando Jenkins e aplicando token..."

$jenkinsReady = $false
for ($i = 1; $i -le 40; $i++) {
    $jCode = curl.exe -s -u "${JenkinsUser}:${JenkinsPass}" "$JenkinsUrl/api/json" -o NUL -w $WF 2>$null
    if ($jCode -eq "200") { $jenkinsReady = $true; break }
    Write-Host -NoNewline "."
    Start-Sleep -Seconds 5
}
if ($jenkinsReady) { Ok "Jenkins operacional" } else { Fail "Jenkins nao respondeu"; exit 1 }

Write-Host "   Recriando Jenkins para aplicar token..." -ForegroundColor DarkGray
Set-Location $ROOT
docker compose up -d jenkins 2>$null | Out-Null

$jenkinsReady = $false
for ($i = 1; $i -le 40; $i++) {
    $jCode = curl.exe -s -u "${JenkinsUser}:${JenkinsPass}" "$JenkinsUrl/api/json" -o NUL -w $WF 2>$null
    if ($jCode -eq "200") { $jenkinsReady = $true; break }
    Write-Host -NoNewline "."
    Start-Sleep -Seconds 5
}
if ($jenkinsReady) { Ok "Jenkins reiniciado com token atualizado" } else { Fail "Jenkins nao voltou"; exit 1 }

# =====================================================
# ETAPA 6: Configurar Portainer
# =====================================================
Step "Configurando Portainer..."

$portainerReady = $false
for ($i = 1; $i -le 30; $i++) {
    $pCode = curl.exe -s -k "$PortainerUrl/api/status" -o NUL -w $WF 2>$null
    if ($pCode -eq "200") { $portainerReady = $true; break }
    Write-Host -NoNewline "."
    Start-Sleep -Seconds 3
}
if ($portainerReady) { Ok "Portainer operacional" } else { Fail "Portainer nao respondeu"; exit 1 }

# JSON com escaping correto para curl.exe no PowerShell
$jsonBody = '{\"username\":\"admin\",\"password\":\"' + $PortainerPass + '\"}'

# Tentar criar admin
$initCode = curl.exe -s -k -o NUL -w $WF -X POST "$PortainerUrl/api/users/admin/init" -H "Content-Type: application/json" -d $jsonBody 2>$null
if ($initCode -eq "200") {
    Ok "Admin criado"
} elseif ($initCode -eq "409") {
    Skip "Admin ja existe"
} else {
    Start-Sleep -Seconds 5
    $initCode = curl.exe -s -k -o NUL -w $WF -X POST "$PortainerUrl/api/users/admin/init" -H "Content-Type: application/json" -d $jsonBody 2>$null
    if ($initCode -eq "200") { Ok "Admin criado (retry)" } else { Skip "Admin init HTTP $initCode" }
}

# Login
$jwt = $null
for ($attempt = 1; $attempt -le 5; $attempt++) {
    $authResult = curl.exe -s -k -X POST "$PortainerUrl/api/auth" -H "Content-Type: application/json" -d $jsonBody 2>$null
    if ($authResult -match '"jwt"\s*:\s*"([^"]+)"') {
        $jwt = $Matches[1]
        break
    }
    Start-Sleep -Seconds 3
}

if ($jwt) {
    Ok "Login Portainer OK"

    # Endpoint local
    $epCode = curl.exe -s -k -o NUL -w $WF -X POST "$PortainerUrl/api/endpoints" -H "Authorization: Bearer $jwt" -F "Name=local" -F "EndpointCreationType=1" 2>$null
    if ($epCode -eq "200") { Ok "Endpoint local adicionado" } else { Skip "Endpoint ja existe" }

    # Registry privado
    $regBody = '{\"name\":\"CI/CD Registry\",\"type\":3,\"url\":\"registry:' + $RegistryPort + '\",\"authentication\":false}'
    $regCode = curl.exe -s -k -o NUL -w $WF -X POST "$PortainerUrl/api/registries" -H "Authorization: Bearer $jwt" -H "Content-Type: application/json" -d $regBody 2>$null
    if ($regCode -eq "200") { Ok "Registry adicionado" } else { Skip "Registry ja existe" }
} else {
    Fail "Login Portainer falhou"
}

# =====================================================
# ETAPA 7: Validar integracao Jenkins <-> SonarQube
# =====================================================
Step "Validando integracao Jenkins <-> SonarQube..."

$tokenTest = curl.exe -sf -u "${NewToken}:" "$SonarUrl/api/authentication/validate" 2>$null
if ($tokenTest -match '"valid":true') {
    Ok "Token SonarQube valido"
} else {
    Fail "Token SonarQube invalido!"
}

$jenkinsCredentials = curl.exe -sf -u "${JenkinsUser}:${JenkinsPass}" "$JenkinsUrl/credentials/store/system/domain/_/credential/sonar-token/api/json" 2>$null
if ($jenkinsCredentials -match "sonar-token") {
    Ok "Credencial 'sonar-token' presente no Jenkins"
} else {
    Fail "Credencial 'sonar-token' NAO encontrada no Jenkins"
}

$sonarConfig = curl.exe -sf -u "${JenkinsUser}:${JenkinsPass}" "$JenkinsUrl/manage/configure" 2>$null
if ($sonarConfig -match "SonarQube") {
    Ok "SonarQube configurado no Jenkins"
} else {
    Skip "Nao foi possivel verificar config SonarQube no Jenkins"
}

# =====================================================
# ETAPA 8: Validar todos os servicos
# =====================================================
Step "Validacao final de todos os servicos..."

$services = @(
    @{ Name = "PostgreSQL";   Check = { (docker inspect sonar-db --format '{{.State.Health.Status}}' 2>$null) -eq "healthy" } },
    @{ Name = "SonarQube";    Check = { (curl.exe -sf "$SonarUrl/api/system/status" 2>$null) -match '"UP"' } },
    @{ Name = "Jenkins";      Check = { (curl.exe -s -u "${JenkinsUser}:${JenkinsPass}" "$JenkinsUrl/api/json" -o NUL -w $WF 2>$null) -eq "200" } },
    @{ Name = "Registry";     Check = { (curl.exe -s "http://localhost:$RegistryPort/v2/" -o NUL -w $WF 2>$null) -eq "200" } },
    @{ Name = "Registry UI";  Check = { (curl.exe -s "http://localhost:$RegistryUiPort" -o NUL -w $WF 2>$null) -eq "200" } },
    @{ Name = "Portainer";    Check = { (curl.exe -s -k "$PortainerUrl/api/status" -o NUL -w $WF 2>$null) -eq "200" } }
)

$allOk = $true
foreach ($svc in $services) {
    if (& $svc.Check) {
        Ok "$($svc.Name)"
    } else {
        Fail "$($svc.Name) nao esta respondendo"
        $allOk = $false
    }
}

# =====================================================
# RESUMO
# =====================================================
Write-Host ""
Write-Host "============================================" -ForegroundColor Cyan
if ($allOk) {
    Write-Host "  TODOS OS SERVICOS OPERACIONAIS"           -ForegroundColor Green
} else {
    Write-Host "  ATENCAO: Alguns servicos falharam"         -ForegroundColor Red
}
Write-Host "============================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "  Jenkins:      http://localhost:$JenkinsPort"    -ForegroundColor White
Write-Host "    User: $JenkinsUser / Pass: $JenkinsPass"      -ForegroundColor DarkGray
Write-Host ""
Write-Host "  SonarQube:    http://localhost:$SonarPort"      -ForegroundColor White
Write-Host "    User: admin / Pass: $SonarPass"               -ForegroundColor DarkGray
Write-Host ""
Write-Host "  Registry UI:  http://localhost:$RegistryUiPort" -ForegroundColor White
Write-Host "  Portainer:    https://localhost:$PortainerPort"  -ForegroundColor White
Write-Host "    User: admin / Pass: $PortainerPass"            -ForegroundColor DarkGray
Write-Host ""
Write-Host "  Proximo passo: registrar um projeto" -ForegroundColor DarkGray
Write-Host "  .\scripts\register-project.ps1 <nome> <git-url> <backend|frontend>" -ForegroundColor DarkGray
Write-Host ""
Write-Host "============================================" -ForegroundColor Cyan
