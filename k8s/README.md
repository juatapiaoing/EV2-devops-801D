# ms-prestamos en Kubernetes

| Archivo | Contenido |
|---|---|
| `namespace.yaml` | Namespace `ms-prestamos` |
| `mysql.yaml` | MySQL con volumen persistente, accesible solo dentro del cluster |
| `app.yaml` | Deployment y Service de la API, con probes y limites de recursos |
| `hpa.yaml` | Autoescalado de 2 a 5 replicas por CPU (requiere metrics-server) |

## Despliegue local

Desde la raiz del repositorio, en Git Bash y con Kubernetes activo:

```bash
docker build -t ms-prestamos:local .
./scripts/desplegar-k8s.sh ms-prestamos:local
kubectl -n ms-prestamos port-forward service/ms-prestamos 9005:80
```

En otra terminal:

```bash
./scripts/pruebas-aceptacion.sh http://localhost:9005
```

El script de despliegue crea el Secret `ms-prestamos-db` con claves aleatorias
la primera vez. No se guarda ninguna clave en el repositorio.

## Pipeline

`.github/workflows/cd-deploy.yml` lo llama el CI en cada push a `main`, despues de
publicar la imagen:

1. `aceptacion`: despliega la imagen del commit en un cluster temporal (kind) y
   corre las pruebas de aceptacion.
2. `produccion`: usa el environment `produccion` y un runner propio. Solo corre
   si la variable del repositorio `PRODUCCION_LOCAL` vale `true`.

## Autoescalado en local

El HPA necesita `metrics-server` (manifiesto oficial en
`github.com/kubernetes-sigs/metrics-server`). En Docker Desktop hay que agregar al
contenedor la opcion `--kubelet-insecure-tls`, valida solo para la demo local.

```bash
kubectl -n ms-prestamos get hpa ms-prestamos --watch
```

Para generar carga desde dentro del cluster (se detiene sola a los 7 minutos):

```bash
kubectl -n ms-prestamos run carga --image=ms-prestamos:local --restart=Never --command -- \
  sh -c 'for i in $(seq 1 20); do (while true; do wget -q -O /dev/null http://ms-prestamos/api/v1/prestamos; done) & done; sleep 420'
kubectl -n ms-prestamos delete pod carga
```

## Entorno local desechable (ahorro de disco)

`scripts/entorno-local.sh` construye todo cuando se necesita y lo borra despues. Requiere
Docker Desktop con Kubernetes activado (contexto `docker-desktop`). Desde PowerShell:

```powershell
& "C:\Program Files\Git\bin\bash.exe" scripts/entorno-local.sh levantar
& "C:\Program Files\Git\bin\bash.exe" scripts/entorno-local.sh estado
& "C:\Program Files\Git\bin\bash.exe" scripts/entorno-local.sh bajar
```

- `levantar`: compila la imagen desde el Dockerfile y despliega MySQL, la API, metrics-server,
  Istio, Prometheus, Grafana y Kiali. Las descargas quedan en `~/.cache/ms-prestamos-entorno`.
- `bajar`: elimina esos recursos, sus imagenes (tambien `mysql:8.4` si nadie la usa) y las
  descargas. Los datos de MySQL se pierden. No borra otros proyectos.

Grafana y Kiali usan los ejemplos de Istio, con acceso anonimo: sirven solo para uso local.

El archivo de disco de Docker no se reduce solo despues de borrar. Para recuperar el espacio en
Windows: cerrar Docker Desktop y ejecutar `scripts/compactar-disco-docker.ps1` como administrador.
