#!/usr/bin/env bash
# Genera el kubeconfig del ServiceAccount jenkins-deployer para cargarlo en Jenkins
# como credencial "Secret file" con ID "kubeconfig".
# Uso: ./kubeconfig.sh [servidor]   (por defecto https://k8s.orb.local:26443, el API de OrbStack visto desde contenedores)
set -euo pipefail

SERVER="${1:-https://k8s.orb.local:26443}"
OUT="$(dirname "$0")/jenkins.kubeconfig"
NS=shopnova
SECRET=jenkins-deployer-token

kubectl apply -f "$(dirname "$0")/../k8s/namespace.yaml" -f "$(dirname "$0")/../k8s/rbac-jenkins.yaml" >/dev/null

until [ -n "$(kubectl -n "$NS" get secret "$SECRET" -o jsonpath='{.data.token}' 2>/dev/null)" ]; do sleep 1; done
TOKEN="$(kubectl -n "$NS" get secret "$SECRET" -o jsonpath='{.data.token}' | base64 -d)"
CA="$(kubectl -n "$NS" get secret "$SECRET" -o jsonpath='{.data.ca\.crt}')"

umask 077
cat > "$OUT" <<EOF
apiVersion: v1
kind: Config
clusters:
  - name: shopnova
    cluster:
      server: ${SERVER}
      certificate-authority-data: ${CA}
users:
  - name: jenkins-deployer
    user:
      token: ${TOKEN}
contexts:
  - name: jenkins-deployer@shopnova
    context:
      cluster: shopnova
      user: jenkins-deployer
      namespace: ${NS}
current-context: jenkins-deployer@shopnova
EOF

echo "Kubeconfig generado en ${OUT} (no se versiona)."
echo "Súbelo en Jenkins como credencial 'Secret file' con ID 'kubeconfig'."
