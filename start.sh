#!/bin/bash
set -e
cd "$(dirname "$0")"

echo ""
echo "============================================"
echo "  CI/CD Stack - Deploy Automatizado"
echo "============================================"

# Pré-requisitos
echo -e "\n[1/4] Verificando pre-requisitos..."
docker version --format '{{.Server.Version}}' > /dev/null 2>&1 || { echo "   ERRO: Docker nao esta rodando."; exit 1; }
echo "   Docker: $(docker version --format '{{.Server.Version}}')"

# vm.max_map_count
echo -e "\n[2/4] Ajustando vm.max_map_count..."
sudo sysctl -w vm.max_map_count=524288 2>/dev/null || echo "   AVISO: Execute 'sudo sysctl -w vm.max_map_count=524288'"

# Subir stack
echo -e "\n[3/4] Subindo containers..."
docker compose up -d --build

# Inicializar
echo -e "\n[4/4] Inicializando integracoes..."
bash scripts/init.sh
