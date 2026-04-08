param(
    [Parameter(Mandatory=$true, Position=0)]
    [string]$ProjectName,

    [Parameter(Mandatory=$true, Position=1)]
    [string]$GitUrl,

    [Parameter(Position=2)]
    [ValidateSet("backend", "frontend")]
    [string]$ProjectType = "backend"
)

$ErrorActionPreference = "Stop"

# Carregar .env
$envFile = Join-Path $PSScriptRoot "..\\.env"
if (Test-Path $envFile) {
    Get-Content $envFile | ForEach-Object {
        if ($_ -match '^\s*([^#][^=]+)=(.*)$') {
            [Environment]::SetEnvironmentVariable($Matches[1].Trim(), $Matches[2].Trim(), "Process")
        }
    }
}

$JenkinsPort = if ($env:JENKINS_HTTP_PORT) { $env:JENKINS_HTTP_PORT } else { "8080" }
$JenkinsUser = if ($env:JENKINS_ADMIN_USER) { $env:JENKINS_ADMIN_USER } else { "admin" }
$JenkinsPass = if ($env:JENKINS_ADMIN_PASSWORD) { $env:JENKINS_ADMIN_PASSWORD } else { "admin@cicd2024" }
$JenkinsUrl  = "http://localhost:$JenkinsPort"
$Folder      = $ProjectType

$auth = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("${JenkinsUser}:${JenkinsPass}"))
$headers = @{ Authorization = "Basic $auth" }

# Obter crumb CSRF com sessão (Jenkins exige cookie + crumb juntos)
$session = New-Object Microsoft.PowerShell.Commands.WebRequestSession
$crumb = Invoke-RestMethod -Uri "$JenkinsUrl/crumbIssuer/api/json" -Headers $headers -WebSession $session
$headers[$crumb.crumbRequestField] = $crumb.crumb

# XML do pipeline com SCM Polling (verifica GitHub a cada 2 min)
$pipelineXml = @"
<?xml version='1.1' encoding='UTF-8'?>
<flow-definition plugin='workflow-job'>
  <description>Projeto ${ProjectType}: ${ProjectName}</description>
  <definition class='org.jenkinsci.plugins.workflow.cps.CpsScmFlowDefinition' plugin='workflow-cps'>
    <scm class='hudson.plugins.git.GitSCM' plugin='git'>
      <userRemoteConfigs>
        <hudson.plugins.git.UserRemoteConfig>
          <url>${GitUrl}</url>
        </hudson.plugins.git.UserRemoteConfig>
      </userRemoteConfigs>
      <branches>
        <hudson.plugins.git.BranchSpec>
          <name>*/main</name>
        </hudson.plugins.git.BranchSpec>
        <hudson.plugins.git.BranchSpec>
          <name>*/master</name>
        </hudson.plugins.git.BranchSpec>
        <hudson.plugins.git.BranchSpec>
          <name>*/develop</name>
        </hudson.plugins.git.BranchSpec>
      </branches>
    </scm>
    <scriptPath>Jenkinsfile</scriptPath>
    <lightweight>true</lightweight>
  </definition>
  <triggers/>
</flow-definition>
"@

# Verificar se o job já existe
$jobExists = $false
try {
    Invoke-RestMethod -Uri "$JenkinsUrl/job/$Folder/job/$ProjectName/api/json" -Headers $headers -WebSession $session -ErrorAction Stop | Out-Null
    $jobExists = $true
} catch { }

if ($jobExists) {
    # Atualizar job existente
    Invoke-RestMethod -Uri "$JenkinsUrl/job/$Folder/job/$ProjectName/config.xml" `
        -Method Post -Headers $headers -ContentType "application/xml" -Body $pipelineXml -WebSession $session
    Write-Host ""
    Write-Host "Projeto '$Folder/$ProjectName' atualizado no Jenkins!" -ForegroundColor Yellow
} else {
    # Criar novo job
    Invoke-RestMethod -Uri "$JenkinsUrl/job/$Folder/createItem?name=$ProjectName" `
        -Method Post -Headers $headers -ContentType "application/xml" -Body $pipelineXml -WebSession $session
    Write-Host ""
    Write-Host "Projeto '$Folder/$ProjectName' criado no Jenkins!" -ForegroundColor Green
}
Write-Host "URL: $JenkinsUrl/job/$Folder/job/$ProjectName/" -ForegroundColor Cyan
