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

## Git Flow y convenciones

- `main`: rama de producción; recibe cambios mediante pull request desde `develop` o `hotfix/*`.
- `develop`: rama de integración; recibe pull requests desde `feature/*`.
- `feature/*`: ramas de trabajo creadas desde `develop`.
- `hotfix/*`: correcciones urgentes creadas desde `main`; se integran en `main` y se sincronizan con `develop`.

Usar Conventional Commits, por ejemplo `feat(product): add category field`, `fix(api): handle missing product`, `test: add controller coverage`, `docs: update deployment guide` y `ci: publish Docker image`.

### Protección recomendada para `main`

Configurar Branch Protection en GitHub para requerir pull request antes de integrar, al menos una aprobación, resolución de conversaciones y aprobación de todos los checks obligatorios de CI (tests, SonarCloud Quality Gate, Snyk y validaciones de Compose). Impedir force-push y borrado de la rama. Ajustar el número de aprobaciones según la política del repositorio.

## CI/CD

El workflow vigente es `.github/workflows/ci-cd.yml` y se ejecuta en `push` y `pull_request` a `develop` y `main`. Ejecuta Gitleaks, pruebas Gradle/JaCoCo y pruebas dentro del builder Docker, SonarCloud con Quality Gate y Snyk; construye y escanea la imagen; levanta Compose y verifica health, un flujo CRUD de aceptación y métricas. Publica cobertura JaCoCo y duración de tests/build en Pushgateway para mostrarlas en Grafana. En `push` a `develop` o `main` publica `DOCKERHUB_USERNAME/product-service` con tags `latest` y el SHA del commit. Solo en `push` a `main` copia los manifiestos y despliega por SSH al clúster Kubernetes de AWS usando el SHA de la imagen, y publica las métricas CI en el Pushgateway del clúster.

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
