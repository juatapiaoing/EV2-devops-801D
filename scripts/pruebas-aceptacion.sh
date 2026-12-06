#!/usr/bin/env bash
# Pruebas de aceptacion sobre una instancia en ejecucion.
#   ./scripts/pruebas-aceptacion.sh http://localhost:9005
set -euo pipefail
BASE="${1:?Uso: pruebas-aceptacion.sh <url-base>}"
API="${BASE}/api/v1/prestamos"
CODIGO="ACEPT-$(date +%s)"
HOY="$(date +%F)"
VENCE="$(date -d '+7 days' +%F)"
CUERPO="{\"codigoLibro\":\"${CODIGO}\",\"rutUsuario\":\"12345678-9\",\"fechaPrestamo\":\"${HOY}\",\"fechaVencimiento\":\"${VENCE}\"}"
RESPUESTA="$(mktemp)"
trap 'rm -f "$RESPUESTA"' EXIT

verificar() { # <descripcion> <codigo esperado> <argumentos de curl...>
  local desc="$1" esperado="$2" obtenido
  shift 2
  obtenido="$(curl -sS --max-time 15 -o "$RESPUESTA" -w '%{http_code}' "$@")"
  if [ "$obtenido" != "$esperado" ]; then
    echo "FALLA: ${desc} (esperado ${esperado}, obtenido ${obtenido})"
    cat "$RESPUESTA"
    exit 1
  fi
  echo "OK: ${desc} (${obtenido})"
}

verificar "el servicio esta sano" 200 "${BASE}/actuator/health"
verificar "lista los prestamos" 200 "$API"
verificar "registra un prestamo" 201 -H 'Content-Type: application/json' -d "$CUERPO" "$API"
ID="$(grep -oE '"id":[0-9]+' "$RESPUESTA" | head -1 | cut -d: -f2)"
verificar "consulta el prestamo creado" 200 "${API}/${ID}"
verificar "rechaza datos invalidos" 400 -H 'Content-Type: application/json' -d '{}' "$API"
verificar "registra la devolucion" 200 -X PATCH "${API}/${ID}/devolucion"
verificar "elimina el prestamo devuelto" 204 -X DELETE "${API}/${ID}"
echo "Pruebas de aceptacion aprobadas."
