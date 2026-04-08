#!/bin/bash
# ============================================
# Registrar novo projeto no Jenkins
# Uso: ./scripts/register-project.sh <nome> <git-url> <tipo: backend|frontend>
# ============================================

set -e
source .env 2>/dev/null || true

PROJECT_NAME="${1:?Uso: $0 <nome> <git-url> <backend|frontend>}"
GIT_URL="${2:?Informe a URL do repositório Git}"
PROJECT_TYPE="${3:-backend}"

JENKINS_URL_LOCAL="http://localhost:${JENKINS_HTTP_PORT:-8080}"
FOLDER="${PROJECT_TYPE}"

CRUMB=$(curl -sf -u "${JENKINS_ADMIN_USER}:${JENKINS_ADMIN_PASSWORD}" \
  "${JENKINS_URL_LOCAL}/crumbIssuer/api/json" | python3 -c "import sys,json;d=json.load(sys.stdin);print(d['crumbRequestField']+':'+d['crumb'])")

PIPELINE_XML="<?xml version='1.1' encoding='UTF-8'?>
<flow-definition plugin='workflow-job'>
  <description>Projeto ${PROJECT_TYPE}: ${PROJECT_NAME}</description>
  <definition class='org.jenkinsci.plugins.workflow.cps.CpsScmFlowDefinition' plugin='workflow-cps'>
    <scm class='hudson.plugins.git.GitSCM' plugin='git'>
      <userRemoteConfigs>
        <hudson.plugins.git.UserRemoteConfig>
          <url>${GIT_URL}</url>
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
</flow-definition>"

curl -sf -X POST \
  -u "${JENKINS_ADMIN_USER}:${JENKINS_ADMIN_PASSWORD}" \
  -H "${CRUMB}" \
  -H "Content-Type: application/xml" \
  -d "${PIPELINE_XML}" \
  "${JENKINS_URL_LOCAL}/job/${FOLDER}/createItem?name=${PROJECT_NAME}"

echo "Projeto '${FOLDER}/${PROJECT_NAME}' criado no Jenkins!"
echo "URL: ${JENKINS_URL_LOCAL}/job/${FOLDER}/job/${PROJECT_NAME}/"
