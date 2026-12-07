#!/usr/bin/env bash
# Entorno local desechable de ms-prestamos sobre el Kubernetes de Docker Desktop.
# Todo se construye o descarga cuando se necesita y se puede borrar despues.
#
#   scripts/entorno-local.sh levantar   app + MySQL + metrics-server + Istio + metricas
#   scripts/entorno-local.sh estado     pods, imagenes y uso de disco
#   scripts/entorno-local.sh bajar      borra lo que creo "levantar"
#
# Solo borra recursos e imagenes de este proyecto: no usa "docker system prune".
set -euo pipefail
export MSYS_NO_PATHCONV=1

cd "$(dirname "$0")/.."

ISTIO_VERSION=1.32.1
METRICS_VERSION=v0.9.1
APP_IMAGEN=ms-prestamos:local
NODOS="desktop-control-plane desktop-worker"
# Ruta en formato C:/... porque curl y kubectl son programas de Windows.
CACHE="$(cygpath -m "$HOME")/.cache/ms-prestamos-entorno"
ISTIOCTL="${CACHE}/istioctl.exe"
ADDONS="prometheus grafana kiali"

paso() { printf '\n== %s\n' "$*"; }

comprobar_cluster() {
  local contexto
  contexto="$(kubectl config current-context)"
  # Protege de borrar algo en un cluster que no sea el local.
  if [ "$contexto" != "docker-desktop" ]; then
    echo "El contexto actual es '$contexto'; este script solo opera sobre 'docker-desktop'." >&2
    exit 1
  fi
  kubectl get nodes >/dev/null
}

descargar_herramientas() {
  mkdir -p "$CACHE"
  if [ ! -x "$ISTIOCTL" ]; then
    paso "Descargando istioctl ${ISTIO_VERSION}"
    local url="https://github.com/istio/istio/releases/download/${ISTIO_VERSION}/istioctl-${ISTIO_VERSION}-win-amd64.zip"
    curl -fsSL "$url" -o "${CACHE}/istioctl.zip"
    local esperado obtenido
    esperado="$(curl -fsSL "${url}.sha256" | cut -d' ' -f1 | tr -d '\r\n')"
    obtenido="$(sha256sum "${CACHE}/istioctl.zip" | cut -d' ' -f1 | tr -d '\\')"
    [ "$esperado" = "$obtenido" ] || { echo "El checksum de istioctl no coincide." >&2; exit 1; }
    unzip -oq "${CACHE}/istioctl.zip" istioctl.exe -d "$CACHE"
    rm "${CACHE}/istioctl.zip"
  fi
  for a in $ADDONS; do
    [ -f "${CACHE}/${a}.yaml" ] || curl -fsSL \
      "https://raw.githubusercontent.com/istio/istio/${ISTIO_VERSION}/samples/addons/${a}.yaml" \
      -o "${CACHE}/${a}.yaml"
  done
  [ -f "${CACHE}/metrics-server.yaml" ] || curl -fsSL \
    "https://github.com/kubernetes-sigs/metrics-server/releases/download/${METRICS_VERSION}/components.yaml" \
    -o "${CACHE}/metrics-server.yaml"
}

imagenes_externas() {
  # Se leen de los manifiestos para que no queden desactualizadas.
  grep -hE '^[[:space:]]*(- )?image:' k8s/mysql.yaml "${CACHE}"/*.yaml 2>/dev/null |
    sed -E 's/.*image:[[:space:]]*//; s/"//g' | tr -d '\r' | sort -u
  echo "istio/pilot:${ISTIO_VERSION}"
  echo "istio/proxyv2:${ISTIO_VERSION}"
}

# Descarga con Docker e importa en los nodos. Si falla, el nodo la baja por su cuenta.
cargar_en_nodos() {
  local imagen="$1" n
  for n in $NODOS; do
    docker save "$imagen" | docker exec -i "$n" ctr -n k8s.io images import - >/dev/null 2>&1 ||
      echo "  aviso: no se pudo importar $imagen en $n"
  done
}

levantar() {
  comprobar_cluster
  descargar_herramientas

  paso "Construyendo ${APP_IMAGEN} desde el Dockerfile"
  docker build -q -t "$APP_IMAGEN" .
  cargar_en_nodos "$APP_IMAGEN"

  paso "Cargando imagenes externas"
  local img
  for img in $(imagenes_externas); do
    echo "  $img"
    docker pull -q "$img" >/dev/null && cargar_en_nodos "$img"
  done

  paso "metrics-server (necesario para el autoescalado)"
  # El certificado del kubelet local es autofirmado: solo valido en este cluster.
  sed 's/- --metric-resolution=15s/- --metric-resolution=15s\n        - --kubelet-insecure-tls/' \
    "${CACHE}/metrics-server.yaml" | kubectl apply -f - >/dev/null

  paso "Istio ${ISTIO_VERSION}"
  "$ISTIOCTL" install --set profile=demo -y

  paso "ms-prestamos y MySQL"
  bash scripts/desplegar-k8s.sh "$APP_IMAGEN"
  bash scripts/activar-istio.sh

  paso "Prometheus, Grafana y Kiali"
  for a in $ADDONS; do kubectl apply -f "${CACHE}/${a}.yaml" >/dev/null; done
  for a in $ADDONS; do kubectl -n istio-system rollout status "deployment/${a}" --timeout=420s; done

  paso "Listo"
  echo "API:     kubectl -n istio-system port-forward svc/istio-ingressgateway 8080:80"
  echo "Grafana: kubectl -n istio-system port-forward svc/grafana 3000:3000"
  echo "Kiali:   kubectl -n istio-system port-forward svc/kiali 20001:20001"
}

bajar() {
  comprobar_cluster
  paso "Borrando recursos del cluster (los datos de prueba de MySQL se pierden)"
  local a
  for a in $ADDONS; do
    [ -f "${CACHE}/${a}.yaml" ] && kubectl delete -f "${CACHE}/${a}.yaml" --ignore-not-found >/dev/null
  done
  kubectl delete namespace ms-prestamos --ignore-not-found
  [ -x "$ISTIOCTL" ] && "$ISTIOCTL" uninstall --purge -y
  kubectl delete namespace istio-system --ignore-not-found
  [ -f "${CACHE}/metrics-server.yaml" ] &&
    kubectl delete -f "${CACHE}/metrics-server.yaml" --ignore-not-found >/dev/null

  paso "Borrando las imagenes del proyecto (nodos y Docker)"
  local img n
  for img in "$APP_IMAGEN" $(imagenes_externas) ms-prestamos:test; do
    for n in $NODOS; do docker exec "$n" crictl rmi "$img" >/dev/null 2>&1 || true; done
    docker rmi "$img" >/dev/null 2>&1 || true
  done
  # Kiali se descarga siempre (imagePullPolicy: Always) y deja copias sin etiqueta.
  for img in $(docker images -q quay.io/kiali/kiali); do
    docker rmi "$img" >/dev/null 2>&1 || true
  done

  paso "Borrando descargas (${CACHE})"
  rm -rf "$CACHE"
  echo "Listo. La cache de compilacion se conserva; para borrarla: docker builder prune"
}

estado() {
  comprobar_cluster
  kubectl get pods -n ms-prestamos 2>/dev/null || true
  kubectl get pods -n istio-system 2>/dev/null || true
  paso "Disco usado por Docker"
  docker system df
}

case "${1:-}" in
  levantar) levantar ;;
  bajar) bajar ;;
  estado) estado ;;
  *) echo "Uso: scripts/entorno-local.sh levantar|estado|bajar" >&2; exit 1 ;;
esac
