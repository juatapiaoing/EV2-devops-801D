#!/usr/bin/env bash
# Activa la malla de servicios Istio sobre ms-prestamos (requiere Istio instalado).
# Uso: scripts/activar-istio.sh
set -euo pipefail

kubectl label namespace ms-prestamos istio-injection=enabled --overwrite
kubectl apply -f k8s/istio/
# Reinicia los pods para que reciban el sidecar de Envoy.
kubectl rollout restart deployment/mysql deployment/ms-prestamos -n ms-prestamos
kubectl rollout status deployment/mysql -n ms-prestamos --timeout=300s
kubectl rollout status deployment/ms-prestamos -n ms-prestamos --timeout=300s
kubectl get pods -n ms-prestamos
