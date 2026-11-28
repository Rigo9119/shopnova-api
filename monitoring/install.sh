#!/usr/bin/env bash
# Instala el stack de monitoreo (Prometheus + Grafana) y la configuración de ShopNova API.
# Requisitos: kubectl apuntando al clúster y helm 3.
set -euo pipefail

cd "$(dirname "$0")"

CHART_VERSION="94.2.0"

helm repo add prometheus-community https://prometheus-community.github.io/helm-charts >/dev/null
helm repo update prometheus-community >/dev/null

helm upgrade --install kube-prometheus-stack prometheus-community/kube-prometheus-stack \
  --version "$CHART_VERSION" \
  --namespace monitoring --create-namespace \
  --values values.yaml \
  --wait --timeout 10m

kubectl apply -f ../k8s/namespace.yaml
kubectl apply -f servicemonitor.yaml -f prometheus-rules.yaml

# El sidecar de Grafana carga automáticamente los ConfigMap con la etiqueta grafana_dashboard=1.
kubectl -n monitoring create configmap shopnova-api-dashboard \
  --from-file=shopnova-api.json=dashboards/shopnova-api.json \
  --dry-run=client -o yaml \
  | kubectl label --local -f - grafana_dashboard=1 -o yaml \
  | kubectl apply -f -

echo "Monitoreo instalado."
echo "Usuario de Grafana: admin"
echo "Contraseña: kubectl -n monitoring get secret kube-prometheus-stack-grafana -o jsonpath='{.data.admin-password}' | base64 -d"
echo "Grafana:    kubectl -n monitoring port-forward svc/kube-prometheus-stack-grafana 3001:80"
echo "Prometheus: kubectl -n monitoring port-forward svc/kube-prometheus-stack-prometheus 9090:9090"
