#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
env_file=.local/ngrok.env
if [ ! -f "$env_file" ]; then
  echo "Primero ejecuta ./tools/ngrok-up.sh para crear y configurar $env_file." >&2
  exit 2
fi

domain=$(awk -F= '$1 == "NGROK_DOMAIN" { sub(/^[^=]*=/, ""); value = $0 } END { print value }' "$env_file")
if [[ ! "$domain" =~ ^[a-z0-9]+([.-][a-z0-9]+)*$ ]] \
  || [[ "$domain" != *.* ]]; then
  echo "Configura NGROK_DOMAIN en $env_file antes de compilar." >&2
  exit 2
fi

(
  cd mobile
  flutter pub get
  flutter build apk --release \
    --dart-define="API_BASE_URL=https://${domain}" \
    --dart-define=WS_PORT=443
)

echo "APK: mobile/build/app/outputs/flutter-apk/app-release.apk"
