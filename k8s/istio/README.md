# Istio sobre ms-prestamos

Malla de servicios opcional, aplicada despues del despliegue base. No forma parte de
`kustomization.yaml` porque necesita los CRD de Istio, que el clúster temporal del CD no tiene.

Requisitos: Istio instalado (`istioctl install --set profile=demo -y`, probado con 1.32.1).

```bash
scripts/activar-istio.sh
```

Que hace:
- Etiqueta el namespace con `istio-injection=enabled`: cada pod recibe un sidecar Envoy.
- `peer-authentication.yaml`: mTLS en modo STRICT. Un pod fuera de la malla no puede
  llamar al servicio (la conexion se corta).
- `gateway.yaml`: Gateway y VirtualService por el ingress gateway, con timeout de 10 s y
  2 reintentos ante fallos de conexion o 503.

Verificar:
```bash
kubectl get pods -n ms-prestamos            # 2/2 contenedores por pod
kubectl exec -n istio-system deploy/istio-ingressgateway -- \
  env TMPDIR=/dev/shm bash -s -- http://localhost:8080 < scripts/pruebas-aceptacion.sh
```

Desactivar: `kubectl label namespace ms-prestamos istio-injection-` y reiniciar los Deployments.
