#!/usr/bin/env bash
# Configura SonarQube para el pipeline de ShopNova:
#   1. Cambia la contraseña por defecto de admin por una aleatoria.
#   2. Crea el proyecto shopnova-api y un token de análisis limitado a ese proyecto.
# Los secretos quedan en jenkins/.secrets/ (no se versiona).
set -euo pipefail

SONAR_URL="${SONAR_URL:-http://localhost:9000}"
PROJECT_KEY=shopnova-api
SECRETS_DIR="$(dirname "$0")/.secrets"
PASS_FILE="$SECRETS_DIR/sonarqube-admin-password"
TOKEN_FILE="$SECRETS_DIR/sonarqube-token"

mkdir -p "$SECRETS_DIR" && chmod 700 "$SECRETS_DIR"
umask 077

echo "Esperando a SonarQube en $SONAR_URL..."
until curl -s "$SONAR_URL/api/system/status" | grep -q '"status":"UP"'; do sleep 3; done

if [ ! -f "$PASS_FILE" ]; then
  # El sufijo garantiza mayúscula, minúscula, dígito y símbolo (política de contraseñas de SonarQube).
  NEW_PASS="$(openssl rand -base64 18 | tr -d '/+=')Aa1!"
  curl -sf -u admin:admin -X POST "$SONAR_URL/api/users/change_password" \
    --data-urlencode login=admin --data-urlencode previousPassword=admin \
    --data-urlencode "password=$NEW_PASS"
  printf '%s' "$NEW_PASS" > "$PASS_FILE"
  echo "Contraseña de admin cambiada (guardada en $PASS_FILE)."
fi
AUTH="admin:$(cat "$PASS_FILE")"

if ! curl -sf -u "$AUTH" "$SONAR_URL/api/projects/search?projects=$PROJECT_KEY" | grep -q "\"key\":\"$PROJECT_KEY\""; then
  curl -sf -u "$AUTH" -X POST "$SONAR_URL/api/projects/create" \
    --data-urlencode "project=$PROJECT_KEY" --data-urlencode "name=ShopNova API" >/dev/null
  echo "Proyecto $PROJECT_KEY creado."
fi

if [ ! -f "$TOKEN_FILE" ]; then
  curl -sf -u "$AUTH" -X POST "$SONAR_URL/api/user_tokens/generate" \
    --data-urlencode "name=jenkins-$PROJECT_KEY" --data-urlencode type=PROJECT_ANALYSIS_TOKEN \
    --data-urlencode "projectKey=$PROJECT_KEY" \
    | sed -nE 's/.*"token":"([^"]+)".*/\1/p' > "$TOKEN_FILE.tmp" || true
  # Solo se guarda si se obtuvo un token, para no dejar un archivo vacío que bloquee las siguientes ejecuciones.
  [ -s "$TOKEN_FILE.tmp" ] && mv "$TOKEN_FILE.tmp" "$TOKEN_FILE" || { rm -f "$TOKEN_FILE.tmp"; echo "No se pudo generar el token." >&2; exit 1; }
  echo "Token de análisis generado (guardado en $TOKEN_FILE)."
fi

echo "SonarQube listo. Siguiente paso: cargar el token en Jenkins (ver jenkins/README.md)."
