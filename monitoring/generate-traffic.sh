#!/usr/bin/env bash
# Genera tráfico contra ShopNova API para poblar el dashboard de Grafana.
# Uso: ./generate-traffic.sh [segundos]   (por defecto 300)
set -euo pipefail

DURATION="${1:-300}"
PORT=18080

kubectl -n shopnova port-forward svc/shopnova-api "$PORT":80 >/dev/null 2>&1 &
PF_PID=$!
trap 'kill $PF_PID 2>/dev/null' EXIT
until curl -s -o /dev/null "localhost:$PORT/health"; do sleep 1; done

echo "Generando tráfico durante ${DURATION}s..."
END=$((SECONDS + DURATION))
while [ "$SECONDS" -lt "$END" ]; do
  curl -s -o /dev/null "localhost:$PORT/api/products"
  curl -s -o /dev/null "localhost:$PORT/api/products/$((RANDOM % 5 + 1))"
  # Una de cada cinco iteraciones pide un id inexistente para generar respuestas 404.
  [ $((RANDOM % 5)) -eq 0 ] && curl -s -o /dev/null "localhost:$PORT/api/products/999"
  curl -s -o /dev/null "localhost:$PORT/health"
  sleep 0.2
done
echo "Listo."
