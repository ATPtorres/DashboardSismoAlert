#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
env_file=.local/ngrok.env
if [ ! -f "$env_file" ]; then
  echo "No existe $env_file; no hay una configuración ngrok local que detener." >&2
  exit 2
fi

docker compose \
  --env-file "$env_file" \
  -f compose.yaml \
  -f compose.ngrok.yaml \
  --profile ngrok \
  stop ngrok ngrok-proxy
docker compose up -d app ws
echo "Túnel detenido; Dashboard y WebSocket restaurados a la configuración local."
