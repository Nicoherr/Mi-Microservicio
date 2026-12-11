# Product Service Microservice

Microservicio REST de catálogo desarrollado con Kotlin, Spring Boot y Gradle. El repositorio incluye CI/CD con GitHub Actions, imagen Docker, despliegue Kubernetes, Istio y observabilidad con Prometheus, Grafana y AWS CloudWatch.

## Estructura principal

```text
.
├── .github/workflows/ci-cd.yml
├── grafana/
│   ├── dashboards/
│   └── provisioning/
├── k8s/
│   ├── cloudwatch-observability.yaml
│   ├── deployment.yaml
│   ├── istio.yaml
│   ├── observability.yaml
│   └── service.yaml
├── src/
│   ├── main/kotlin/com/example/productservice/
│   ├── main/resources/
│   └── test/kotlin/com/example/productservice/
├── .dockerignore
├── Dockerfile
├── docker-compose.yml
├── build.gradle.kts
└── prometheus.yml
```

## Aplicación y puertos

| Componente | Puerto en el contenedor/clúster | Puerto publicado |
|---|---:|---:|
| `product-service` REST API | 8080 | Compose: 8080; Kubernetes NodePort: 30080 |
| Prometheus | 9090 | Compose: 9090; Kubernetes NodePort: 30090 |
| Grafana | 3000 | Compose: 3000; Kubernetes NodePort: 30300 |
| Pushgateway | 9091 | Compose: localhost 9091; Kubernetes: interno |

La API de productos está disponible en `/api/v1/products`; Actuator expone health en `/actuator/health` y métricas Prometheus en `/actuator/prometheus`.

## Construcción y pruebas

Requiere JDK 17 y Gradle 8.14 (o utiliza el wrapper incluido):

```bash
./gradlew clean bootJar
./gradlew test
./gradlew clean test jacocoTestReport
```

La imagen runtime usa Java 17 y escucha en el puerto 8080. Para ejecutar el conjunto de pruebas en el stage builder:

```bash
docker build --target builder -t product-service-test .
docker run --rm product-service-test gradle test --no-daemon
```

## Estrategia de branching

### Modelos evaluados

| Modelo | Cómo funciona | Ventajas en equipos cloud | Desventajas | Cuándo conviene |
|---|---|---|---|---|
| **Git Flow** | Ramas permanentes `main` y `develop`; ramas temporales `feature/*`, `release/*` y `hotfix/*`. | Separa con claridad producción e integración; los hotfix no arrastran trabajo sin terminar; cada rama tiene un pipeline distinto (integración vs. despliegue). | Más ramas y merges que mantener; ciclos de integración más largos; riesgo de que `develop` y `main` diverjan. | Releases versionados, ambientes separados (staging/producción) y equipos que aprenden un flujo controlado. |
| **GitHub Flow** | Una sola rama permanente (`main`); cada cambio en una rama corta que se integra vía PR y se despliega. | Simple; feedback rápido; encaja con despliegue continuo. | No hay ambiente de integración previo a producción; exige una suite de pruebas y monitoreo muy confiables. | Equipos con CD maduro que despliegan varias veces al día. |
| **Trunk-Based Development** | Todos integran en `trunk`/`main` al menos una vez al día, con ramas de horas o feature flags. | Mínimos conflictos de merge; máxima velocidad de integración continua. | Requiere feature flags, alta cobertura de pruebas y disciplina; un error llega rápido a producción. | Equipos experimentados con pipelines muy rápidos y alta madurez DevOps. |

### Modelo elegido: Git Flow (sin ramas `release/*`)

Se eligió **Git Flow** por las siguientes razones técnicas:

1. **Dos ambientes con pipelines distintos.** Un `push` a `develop` ejecuta pruebas, análisis (SonarCloud, Snyk, Gitleaks) y publica la imagen en Docker Hub; solo un `push` a `main` despliega al clúster Kubernetes en AWS. `develop` actúa como ambiente de integración y `main` como producción, algo que GitHub Flow y Trunk-Based no separan.
2. **Hotfix aislados.** Una corrección urgente (por ejemplo `hotfix/fix-status-404`) sale desde `main` y llega a producción sin incluir features aún no validadas en `develop`.
3. **Trazabilidad para la evaluación y auditoría.** Cada cambio queda asociado a una rama con nombre descriptivo, un PR y una ejecución del pipeline, por lo que se puede rastrear desde el commit hasta la imagen `product-service:<SHA>` desplegada.
4. **Tamaño del equipo.** Con un equipo pequeño y un ciclo de entregas por evaluación, el costo extra de Git Flow es bajo; Trunk-Based exigiría feature flags y una madurez de pruebas que no aportan valor en este contexto.

No se usan ramas `release/*`: el proyecto no mantiene varias versiones en paralelo, así que el PR `develop → main` cumple ese rol.

### Propósito y uso de cada rama

| Rama | Se crea desde | Se integra en | Propósito | Pipeline |
|---|---|---|---|---|
| `main` | — (permanente) | — | Código en producción. Solo recibe PR. | CI completo + push a Docker Hub + despliegue a Kubernetes (AWS). |
| `develop` | `main` (permanente) | `main` vía PR | Integración de features ya revisadas. | CI completo + push a Docker Hub (`latest` y SHA). |
| `feature/<descripcion>` | `develop` | `develop` vía PR | Desarrollo de una funcionalidad o cambio no urgente. | CI en el PR (tests, SonarCloud, Snyk, Compose). |
| `hotfix/<descripcion>` | `main` | `main` vía PR y luego `develop` | Corrección urgente de producción. | CI en el PR; despliegue al integrar en `main`. |

Nombres en minúsculas y separados por guiones, describiendo el cambio: `feature/filtro-busqueda`, `feature/validacion-datos`, `hotfix/fix-status-404`.

### Flujo de trabajo

```bash
# Nueva funcionalidad
git switch develop && git pull
git switch -c feature/filtro-busqueda
git commit -m "feat(product): agregar endpoint de búsqueda por nombre"
git push -u origin feature/filtro-busqueda
# Abrir PR feature/filtro-busqueda -> develop; integrar cuando el CI esté en verde y haya aprobación

# Release a producción
# Abrir PR develop -> main; el merge dispara el despliegue a Kubernetes

# Hotfix
git switch main && git pull
git switch -c hotfix/fix-status-404
git commit -m "fix(exception): retornar 404 cuando el producto no existe"
git push -u origin hotfix/fix-status-404
# PR hotfix/fix-status-404 -> main; después sincronizar main -> develop
```

### Convenciones de commits

Se usa [Conventional Commits](https://www.conventionalcommits.org/): `<tipo>(<alcance>): <descripción en imperativo>`.

| Tipo | Uso | Ejemplo |
|---|---|---|
| `feat` | Nueva funcionalidad | `feat(product): agregar campo categoría` |
| `fix` | Corrección de error | `fix(api): manejar producto inexistente` |
| `test` | Pruebas | `test: agregar cobertura al controlador` |
| `docs` | Documentación | `docs: actualizar guía de despliegue` |
| `ci` | Pipeline / GitHub Actions | `ci: publicar imagen en Docker Hub` |
| `security` / `chore(deps)` | Dependencias y seguridad | `security(deps): actualizar Spring Boot` |

El cuerpo del commit explica el *porqué* del cambio y las decisiones de configuración cuando no son evidentes.

### Reglas de pull requests

- Todo cambio a `develop` o `main` entra mediante PR; no se hace push directo.
- El PR debe tener el pipeline en verde (tests, SonarCloud Quality Gate, Snyk, pruebas de aceptación en Compose) y al menos una aprobación de otra persona del equipo.
- Título en formato Conventional Commits y descripción con qué cambia, por qué y cómo se probó.
- Después de integrar un `hotfix/*` en `main`, abrir un PR `main → develop` para que `develop` no pierda la corrección.
- Las ramas temporales se eliminan después del merge.

### Protección de ramas

Configurar Branch Protection en GitHub para requerir pull request antes de integrar, al menos una aprobación, resolución de conversaciones y aprobación de todos los checks obligatorios de CI (tests, SonarCloud Quality Gate, Snyk y validaciones de Compose). Impedir force-push y borrado de la rama. Ajustar el número de aprobaciones según la política del repositorio.

## CI/CD

El workflow vigente es `.github/workflows/ci-cd.yml` y se ejecuta en `push` y `pull_request` a `develop` y `main`. Ejecuta Gitleaks, pruebas Gradle/JaCoCo y pruebas dentro del builder Docker, SonarCloud con Quality Gate y Snyk (dependencias e imagen; ambos escaneos bloquean el pipeline ante vulnerabilidades high/critical con parche disponible); construye y escanea la imagen; levanta Compose y verifica health, un flujo CRUD de aceptación y métricas. Publica cobertura JaCoCo y duración de tests/build en Pushgateway para mostrarlas en Grafana. En `push` a `develop` o `main` publica `DOCKERHUB_USERNAME/product-service` con tags `latest` y el SHA del commit. Solo en `push` a `main` copia los manifiestos y despliega por SSH al clúster Kubernetes de AWS usando el SHA de la imagen, y publica las métricas CI en el Pushgateway del clúster.

Configurar en GitHub Actions Secrets los valores `SONAR_TOKEN`, `SNYK_TOKEN`, `DOCKERHUB_USERNAME`, `DOCKERHUB_TOKEN`, `EC2_HOST`, `EC2_USER`, `EC2_SSH_KEY` y `GF_SECURITY_ADMIN_PASSWORD`. Si el repositorio pertenece a una organización, configurar también `GITLEAKS_LICENSE`. Configurar además la Actions Variable `EC2_KNOWN_HOSTS` con la clave pública del host SSH, obtenida y verificada por un canal confiable. El manifiesto de Deployment usa `nicoherr/product-service:latest` como valor base; el workflow lo sustituye por el nombre configurado y el SHA del commit. En el despliegue a AWS, el workflow crea/actualiza el Secret de Kubernetes de Grafana con `GF_SECURITY_ADMIN_PASSWORD`, sin incluirlo en los manifiestos.

## Docker Compose local

Iniciar servicios:

```bash
docker compose up -d --build
```

Compose configura `GF_SECURITY_ADMIN_PASSWORD` desde el entorno. Para desarrollo local tiene el fallback `local-dev-only-change-me`; configura un valor propio en el entorno antes de exponer Grafana o utilizarlo fuera de desarrollo. Detener y limpiar:

```bash
docker compose down -v
```

## Kubernetes e Istio

Los manifiestos se encuentran en `k8s/`. `deployment.yaml` contiene el Deployment y el HPA (2–5 réplicas, CPU objetivo 70%); `service.yaml` expone el servicio en NodePort 30080. `observability.yaml` despliega Prometheus y Grafana en 30090 y 30300. `istio.yaml` configura Gateway, VirtualService, DestinationRule y mTLS permisivo en `default`.

El clúster debe tener Istio y sus CRDs instalados, un ingress gateway con selector `istio: ingressgateway`, y Metrics Server para que el HPA obtenga métricas. Para despliegues manuales, crear el Secret de Grafana en el namespace `default` sin incluir la contraseña en el repositorio (el workflow lo provisiona automáticamente):

```bash
kubectl create secret generic grafana-admin-secret \
  --namespace default \
  --from-literal=admin-password="$GF_SECURITY_ADMIN_PASSWORD"
```

## Observabilidad

- **Prometheus** scrapea `product-service:8080/actuator/prometheus`.
- **Grafana** consulta Prometheus y carga dashboards/provisioning desde `grafana/`.
- **Istio** configura entrada HTTP en puerto 80, rutas a la API y health, timeouts/reintentos, balanceo y políticas de conexión/expulsión de instancias.
- **AWS CloudWatch**: `cloudwatch-observability.yaml` despliega Fluent Bit como DaemonSet y envía los logs JSON de los contenedores `product-service` al grupo `/aws/k8s/product-service/application` en `us-east-1`. Este manifiesto envía logs, no publica métricas de infraestructura a CloudWatch; para eso falta instalar/configurar CloudWatch Agent o Container Insights según el tipo de clúster.

Para CloudWatch, los nodos Kubernetes necesitan un rol/perfil de instancia con permisos de CloudWatch Logs para crear grupos/streams y publicar eventos (`CreateLogGroup`, `CreateLogStream`, `DescribeLogStreams`, `PutLogEvents`). El collector usa esas credenciales del nodo; no se guardan claves AWS en el manifiesto.

<!-- Final deployment verified -->
