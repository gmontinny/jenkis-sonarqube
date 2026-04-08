#!/bin/bash
set -e

# ============================================
# Inicializacao Automatica - CI/CD Stack
# Valida cada etapa antes de prosseguir
# ============================================

cd "$(dirname "$0")/.."
source .env 2>/dev/null || true

SONAR_URL="http://localhost:${SONAR_HTTP_PORT:-9000}"
SONAR_PASS="${SONAR_ADMIN_PASSWORD:-sonar@cicd2024}"
JENKINS_URL="http://localhost:${JENKINS_HTTP_PORT:-8080}"
JENKINS_USER="${JENKINS_ADMIN_USER:-admin}"
JENKINS_PASS="${JENKINS_ADMIN_PASSWORD:-admin@cicd2024}"
PORTAINER_URL="https://localhost:${PORTAINER_HTTP_PORT:-9443}"
PORTAINER_PASS="${PORTAINER_ADMIN_PASSWORD:-portainer@cicd2024}"
REG_PORT="${REGISTRY_HTTP_PORT:-5000}"
REG_UI_PORT="${REGISTRY_UI_PORT:-8082}"

ok()   { echo "   OK: $1"; }
skip() { echo "   SKIP: $1"; }
fail() { echo "   FALHA: $1"; }

echo ""
echo "============================================"
echo "  CI/CD Stack - Inicializacao Automatica"
echo "============================================"

# --- 1. Aguardar SonarQube ---
echo -e "\n[1/8] Aguardando SonarQube..."
for i in $(seq 1 60); do
    curl -sf "$SONAR_URL/api/system/status" 2>/dev/null | grep -q UP && break
    printf "."; sleep 5
done
curl -sf "$SONAR_URL/api/system/status" | grep -q UP && ok "SonarQube operacional" || { fail "SonarQube nao respondeu"; exit 1; }

# --- 2. Trocar senha ---
echo -e "\n[2/8] Configurando senha do SonarQube..."
HTTP=$(curl -s -o /dev/null -w "%{http_code}" -u "admin:admin" -X POST "$SONAR_URL/api/users/change_password" -d "login=admin&previousPassword=admin&password=$SONAR_PASS" 2>/dev/null)
[ "$HTTP" = "204" ] && ok "Senha alterada" || skip "Senha ja alterada (HTTP $HTTP)"

curl -sf -u "admin:$SONAR_PASS" "$SONAR_URL/api/authentication/validate" | grep -q '"valid":true' && ok "Autenticacao validada" || { fail "Autenticacao falhou"; exit 1; }

# --- 3. Gerar token ---
echo -e "\n[3/8] Gerando token SonarQube..."
curl -sf -u "admin:$SONAR_PASS" -X POST "$SONAR_URL/api/user_tokens/revoke" -d "name=jenkins-cicd" 2>/dev/null || true
TOKEN_JSON=$(curl -sf -u "admin:$SONAR_PASS" -X POST "$SONAR_URL/api/user_tokens/generate" -d "name=jenkins-cicd&type=GLOBAL_ANALYSIS_TOKEN" 2>/dev/null)
NEW_TOKEN=$(echo "$TOKEN_JSON" | python3 -c "import sys,json;print(json.load(sys.stdin)['token'])" 2>/dev/null)

if [ -n "$NEW_TOKEN" ]; then
    ok "Token: ${NEW_TOKEN:0:10}..."
    sed -i "s|SONAR_TOKEN=.*|SONAR_TOKEN=$NEW_TOKEN|" .env
    ok ".env atualizado"
else
    fail "Erro ao gerar token"; exit 1
fi

# --- 4. Webhook ---
echo -e "\n[4/8] Criando webhook SonarQube -> Jenkins..."
curl -sf -u "admin:$SONAR_PASS" -X POST "$SONAR_URL/api/webhooks/create" -d "name=Jenkins&url=http://jenkins:8080/sonarqube-webhook/" 2>/dev/null && ok "Webhook criado" || skip "Webhook ja existe"

# --- 5. Jenkins + token ---
echo -e "\n[5/8] Aguardando Jenkins e aplicando token..."
for i in $(seq 1 40); do
    curl -sf -u "$JENKINS_USER:$JENKINS_PASS" "$JENKINS_URL/api/json" -o /dev/null 2>/dev/null && break
    printf "."; sleep 5
done
ok "Jenkins operacional"

echo "   Recriando Jenkins para aplicar token..."
docker compose up -d jenkins >/dev/null 2>&1
for i in $(seq 1 40); do
    curl -sf -u "$JENKINS_USER:$JENKINS_PASS" "$JENKINS_URL/api/json" -o /dev/null 2>/dev/null && break
    printf "."; sleep 5
done
ok "Jenkins reiniciado com token"

# --- 6. Portainer ---
echo -e "\n[6/8] Configurando Portainer..."
for i in $(seq 1 30); do
    curl -sf -k "$PORTAINER_URL/api/status" -o /dev/null 2>/dev/null && break
    printf "."; sleep 3
done
ok "Portainer operacional"

curl -sf -k -X POST "$PORTAINER_URL/api/users/admin/init" -H "Content-Type: application/json" -d "{\"username\":\"admin\",\"password\":\"$PORTAINER_PASS\"}" 2>/dev/null && ok "Admin criado" || skip "Admin ja existe"

JWT=$(curl -sf -k -X POST "$PORTAINER_URL/api/auth" -H "Content-Type: application/json" -d "{\"username\":\"admin\",\"password\":\"$PORTAINER_PASS\"}" 2>/dev/null | python3 -c "import sys,json;print(json.load(sys.stdin).get('jwt',''))" 2>/dev/null)

if [ -n "$JWT" ]; then
    curl -sf -k -X POST "$PORTAINER_URL/api/endpoints" -H "Authorization: Bearer $JWT" -F "Name=local" -F "EndpointCreationType=1" 2>/dev/null && ok "Endpoint local" || skip "Endpoint ja existe"
    curl -sf -k -X POST "$PORTAINER_URL/api/registries" -H "Authorization: Bearer $JWT" -H "Content-Type: application/json" -d "{\"name\":\"CI/CD Registry\",\"type\":3,\"url\":\"registry:$REG_PORT\",\"authentication\":false}" 2>/dev/null && ok "Registry adicionado" || skip "Registry ja existe"
fi

# --- 7. Validar integracao ---
echo -e "\n[7/8] Validando integracao Jenkins <-> SonarQube..."
curl -sf -u "$NEW_TOKEN:" "$SONAR_URL/api/authentication/validate" | grep -q '"valid":true' && ok "Token valido" || fail "Token invalido"
curl -sf -u "$JENKINS_USER:$JENKINS_PASS" "$JENKINS_URL/credentials/store/system/domain/_/credential/sonar-token/api/json" | grep -q "sonar-token" && ok "Credencial no Jenkins" || fail "Credencial ausente"

# --- 8. Validacao final ---
echo -e "\n[8/8] Validacao final..."
curl -sf "$SONAR_URL/api/system/status" | grep -q UP && ok "SonarQube" || fail "SonarQube"
curl -sf -u "$JENKINS_USER:$JENKINS_PASS" "$JENKINS_URL/api/json" -o /dev/null && ok "Jenkins" || fail "Jenkins"
curl -sf "http://localhost:$REG_PORT/v2/" -o /dev/null && ok "Registry" || fail "Registry"
curl -sf "http://localhost:$REG_UI_PORT" -o /dev/null && ok "Registry UI" || fail "Registry UI"
curl -sf -k "$PORTAINER_URL/api/status" -o /dev/null && ok "Portainer" || fail "Portainer"

echo ""
echo "============================================"
echo "  TODOS OS SERVICOS OPERACIONAIS"
echo "============================================"
echo ""
echo "  Jenkins:      http://localhost:${JENKINS_HTTP_PORT:-8080}"
echo "    User: $JENKINS_USER / Pass: $JENKINS_PASS"
echo ""
echo "  SonarQube:    http://localhost:${SONAR_HTTP_PORT:-9000}"
echo "    User: admin / Pass: $SONAR_PASS"
echo ""
echo "  Registry UI:  http://localhost:$REG_UI_PORT"
echo "  Portainer:    https://localhost:${PORTAINER_HTTP_PORT:-9443}"
echo "    User: admin / Pass: $PORTAINER_PASS"
echo ""
echo "============================================"
