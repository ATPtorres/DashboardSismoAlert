#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
env_file=.local/ngrok.env

if [ ! -f "$env_file" ]; then
  umask 077
  mkdir -p .local
  cp deploy/ngrok.env.example "$env_file"
  chmod 600 "$env_file"
  echo "Se creó $env_file. Configura tu authtoken y dominio de ngrok y vuelve a ejecutar este script."
  exit 2
fi

read_env() {
  awk -F= -v key="$1" '$1 == key { sub(/^[^=]*=/, ""); value = $0 } END { print value }' "$env_file"
}

token=$(read_env NGROK_AUTHTOKEN)
domain=$(read_env NGROK_DOMAIN)
if [ -z "$token" ] || [[ "$token" == replace-* ]]; then
  echo "Configura NGROK_AUTHTOKEN en $env_file." >&2
  exit 2
fi
if [[ ! "$domain" =~ ^[a-z0-9]+([.-][a-z0-9]+)*$ ]] \
  || [[ "$domain" != *.* ]]; then
  echo "NGROK_DOMAIN debe ser el hostname asignado por ngrok, sin esquema ni ruta." >&2
  exit 2
fi

./tools/setup.sh

compose=(
  docker compose
  --env-file "$env_file"
  -f compose.yaml
  -f compose.ngrok.yaml
  --profile ngrok
)
"${compose[@]}" config --quiet
"${compose[@]}" up -d --build --wait

url="https://${domain}/api/public/status"
response=
for attempt in $(seq 1 30); do
  if response=$(curl --fail --silent --show-error --connect-timeout 3 --max-time 6 "$url" 2>/dev/null); then
    break
  fi
  response=
  sleep 2
done
if [ -z "$response" ]; then
  echo "El túnel no respondió en $url. Revisa: docker compose logs ngrok ngrok-proxy app ws" >&2
  exit 1
fi
if ! printf '%s' "$response" | python3 -c 'import json,sys; v=json.load(sys.stdin); assert isinstance(v,dict) and isinstance(v.get("estado"),str)'; then
  echo "El endpoint público respondió, pero no con el JSON de estado esperado." >&2
  exit 1
fi

wss_ok=false
for attempt in $(seq 1 15); do
  if python3 - "$domain" 2>/dev/null <<'PY'
import base64
import hashlib
import os
import socket
import ssl
import sys

host = sys.argv[1]
key = base64.b64encode(os.urandom(16)).decode()
request = (
    f"GET /ws HTTP/1.1\r\nHost: {host}\r\nOrigin: https://{host}\r\n"
    "Connection: Upgrade\r\nUpgrade: websocket\r\nSec-WebSocket-Version: 13\r\n"
    f"Sec-WebSocket-Key: {key}\r\n\r\n"
).encode()
with socket.create_connection((host, 443), timeout=8) as connection:
    with ssl.create_default_context().wrap_socket(connection, server_hostname=host) as tls:
        tls.settimeout(8)
        tls.sendall(request)
        response = b""
        while b"\r\n\r\n" not in response and len(response) < 16384:
            chunk = tls.recv(4096)
            if not chunk:
                break
            response += chunk
headers = response.split(b"\r\n\r\n", 1)[0].decode("latin1").split("\r\n")
fields = {
    name.lower(): value.strip()
    for line in headers[1:]
    if ":" in line
    for name, value in [line.split(":", 1)]
}
expected = base64.b64encode(
    hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()
).decode()
if not headers[0].startswith("HTTP/1.1 101 ") or fields.get("sec-websocket-accept") != expected:
    raise SystemExit(1)
PY
  then
    wss_ok=true
    break
  fi
  sleep 2
done
if [ "$wss_ok" != true ]; then
  echo "El API responde, pero no se pudo validar el handshake WSS en https://${domain}/ws." >&2
  echo "Revisa: docker compose logs ngrok ngrok-proxy ws" >&2
  exit 1
fi

echo "Dashboard: https://${domain}"
echo "API y WSS verificados. Estado actual:"
printf '%s\n' "$response"
