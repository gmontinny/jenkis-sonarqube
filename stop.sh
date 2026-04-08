#!/bin/bash
echo ">> Parando stack CI/CD..."
cd "$(dirname "$0")"

docker compose down "$@"

echo ">> Stack parada."
echo "   Para remover volumes: ./stop.sh -v"
