#!/usr/bin/env bash
# Despliega ms-prestamos en el cluster del contexto actual de kubectl.
#   ./scripts/desplegar-k8s.sh <imagen:etiqueta>
set -euo pipefail
IMAGEN="${1:?Uso: desplegar-k8s.sh <imagen:etiqueta>}"
NS=ms-prestamos

kubectl apply -f k8s/namespace.yaml
# Las claves se generan la primera vez y quedan solo dentro del cluster.
if ! kubectl -n "$NS" get secret ms-prestamos-db >/dev/null 2>&1; then
  kubectl -n "$NS" create secret generic ms-prestamos-db \
    --from-literal=DB_USER=prestamos_app \
    --from-literal=DB_PASSWORD="$(openssl rand -hex 16)" \
    --from-literal=MYSQL_ROOT_PASSWORD="$(openssl rand -hex 16)"
fi

kubectl kustomize k8s | sed "s|image: ms-prestamos:local|image: ${IMAGEN}|" | kubectl apply -f -
kubectl -n "$NS" rollout status deployment/mysql --timeout=300s
if ! kubectl -n "$NS" rollout status deployment/ms-prestamos --timeout=420s; then
  echo "El despliegue no quedo estable; volviendo a la version anterior."
  kubectl -n "$NS" rollout undo deployment/ms-prestamos || true
  exit 1
fi
kubectl -n "$NS" get deployment,pod,service,hpa
