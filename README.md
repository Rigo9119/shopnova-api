# ShopNova API

API de catálogo de **ShopNova**, un e-commerce mediano ficticio.
Proyecto de los laboratorios técnicos U2 y U3 de Fundamentos de DevOps (Maestría en Ingeniería de Software, Universidad de La Sabana).

**Autores:** Rigo Rosero Castillo, Jharvey Leonardo Valderrama Sepulveda

- **Laboratorio U2:** CI con GitHub Actions y publicación de la imagen con Jenkins ([documentación](docs/documentacion-tecnica.md)).
- **Laboratorio U3:** despliegue en Kubernetes, SonarQube, Snyk, Prometheus y Grafana ([documentación](docs/documentacion-tecnica-u3.md) e [informe de seguridad](docs/informe-seguridad.md)).

## Stack

- Node.js 24 LTS + Express
- Jest + Supertest (pruebas y cobertura)
- ESLint 9 (lint)
- prom-client (métricas Prometheus)
- Docker (imagen multi-stage `node:24-alpine`, usuario no root, sin npm en la imagen final)
- Kubernetes, SonarQube, Snyk, Prometheus y Grafana

## Endpoints

| Método | Ruta                | Respuesta                                          |
| ------ | ------------------- | -------------------------------------------------- |
| GET    | `/health`           | `{ "status": "ok" }`                               |
| GET    | `/api/products`     | Lista fija de 5 productos (en memoria)             |
| GET    | `/api/products/:id` | Un producto, o `404` si no existe                  |
| GET    | `/metrics`          | Métricas Prometheus (default + HTTP por ruta/código + latencia) |

## Estructura

```text
shopnova-api/
├── .github/workflows/ci.yml   # Pipeline de CI (GitHub Actions)
├── Jenkinsfile                # Pipeline de CD (Jenkins)
├── Dockerfile                 # Imagen multi-stage de la app
├── src/
│   ├── app.js                 # Define y exporta la app Express (testeable)
│   ├── server.js              # Hace listen en PORT (por defecto 3000)
│   ├── metrics.js             # Registro y middleware de prom-client
│   └── data/products.js       # Catálogo en memoria
├── tests/app.test.js          # Pruebas de todas las rutas
├── sonar-project.properties   # Configuración del análisis de SonarQube
├── k8s/                       # Namespace, Deployment, Service y RBAC de Jenkins
├── monitoring/                # Prometheus + Grafana: values, ServiceMonitor, alertas, dashboard
├── jenkins/                   # Jenkins y SonarQube locales con Docker (compose + scripts + README)
└── docs/                      # Documentación técnica U2 y U3, informe de seguridad y evidencias
```

## Ejecutar localmente

Requisitos: Node.js 24+ y Docker.

```bash
npm install
npm run dev          # modo desarrollo con recarga (node --watch)
npm start            # modo normal, http://localhost:3000
npm run lint
npm test             # pruebas
npm test -- --coverage
```

Con Docker:

```bash
docker build -t shopnova-api:local .
docker run --rm -p 3000:3000 shopnova-api:local
curl http://localhost:3000/health
```

## Flujo CI/CD

```mermaid
flowchart LR
    dev[Desarrollador] -->|push / PR a main| gh[GitHub]

    subgraph CI [GitHub Actions - ci.yml]
        c1[Lint + pruebas + cobertura] --> c2[Build imagen]
        c2 --> c3[Snyk dependencias + imagen]
        c3 --> c4[SARIF a GitHub Security]
    end

    subgraph CD [Jenkins - Jenkinsfile]
        j1[Pruebas + cobertura] --> j2[SonarQube Quality Gate]
        j2 --> j3[Build imagen<br/>BUILD_NUMBER-sha + latest]
        j3 --> j4[Push Docker Hub]
        j4 --> j5[Deploy Kubernetes<br/>rollback si falla]
    end

    gh --> CI
    gh --> CD
    j4 --> hub[(Docker Hub)]
    j5 --> k8s[(Kubernetes)]
    k8s -->|/metrics| prom[Prometheus + Grafana]
```

## CI: `.github/workflows/ci.yml`

Se dispara en cada `push` y `pull_request` a `main`.
Un único job (`build-and-test`) en `ubuntu-latest`:

1. **Checkout del código:** descarga el repositorio con `actions/checkout`.
2. **Setup de Node 24 con caché de npm:** `actions/setup-node` instala Node 24 y cachea `~/.npm` usando `package-lock.json` como llave.
3. **Instalar dependencias:** `npm ci` instala exactamente lo que dice el lockfile, de forma reproducible.
4. **Lint:** `npm run lint` falla el pipeline si hay errores de estilo o código sospechoso.
5. **Pruebas con cobertura:** `npm test -- --coverage` ejecuta Jest y genera `coverage/`.
6. **Subir reporte de cobertura:** publica `coverage/` como artifact `coverage-report` (se sube aunque fallen las pruebas, para poder analizarlo).
7. **Build de la imagen Docker:** valida que el `Dockerfile` construye, sin publicar la imagen.

8. **Snyk - dependencias:** `snyk test --severity-threshold=high`; falla el CI si hay vulnerabilidades altas o críticas.
9. **Snyk - imagen:** `snyk container test` sobre la imagen construida (informativo).
10. **Publicar en GitHub Security:** sube ambos reportes SARIF a *Security → Code scanning*.
11. **Snyk monitor:** solo en `main`, registra el proyecto en snyk.io para alertas futuras.

## CD: `Jenkinsfile`

Pipeline declarativo; las credenciales vienen de Jenkins (`dockerhub-credentials`, `sonarqube-token` y `kubeconfig`), nunca del código.

1. **Clonar repositorio:** `checkout scm` y cálculo del hash corto del commit.
2. **Instalar dependencias y pruebas:** `npm ci && npm test -- --coverage`.
3. **Análisis SonarQube:** `sonar-scanner` con `sonar.qualitygate.wait=true`; si el Quality Gate no pasa, el build se detiene.
4. **Construir imagen Docker:** etiquetas `<usuario>/shopnova-api:<BUILD_NUMBER>-<sha>` y `latest`.
5. **Publicar imagen en Docker Hub:** `docker login --password-stdin` con la credencial de Jenkins y `docker push` de ambas etiquetas.
6. **Desplegar en Kubernetes:** aplica el Service y el Deployment con la etiqueta exacta del build, espera el rollout y, si falla, hace `kubectl rollout undo`.
7. **post / always:** elimina las imágenes locales y hace `docker image prune` para no llenar el disco del agente.

Configuración de Jenkins local: ver [`jenkins/README.md`](jenkins/README.md).

## Kubernetes

`k8s/` contiene:

- `namespace.yaml`: namespace `shopnova` con Pod Security Admission `restricted`.
- `deployment.yaml`: 2 réplicas, probes en `/health`, requests/limits, usuario no root y sistema de archivos de solo lectura.
- `service.yaml`: Service ClusterIP en el puerto 80.
- `rbac-jenkins.yaml`: ServiceAccount `jenkins-deployer` con permisos solo sobre el namespace `shopnova`.

```bash
kubectl apply -f k8s/namespace.yaml -f k8s/deployment.yaml -f k8s/service.yaml
kubectl -n shopnova get pods
```

## Monitoreo

```bash
./monitoring/install.sh             # kube-prometheus-stack + ServiceMonitor + alertas + dashboard
./monitoring/generate-traffic.sh 300
kubectl -n monitoring port-forward svc/kube-prometheus-stack-grafana 3001:80
```

Grafana queda en http://localhost:3001 con el dashboard **ShopNova API** (pods, CPU, memoria, peticiones, errores y latencia).
Las alertas `ShopNovaApiDown`, `ShopNovaReplicasUnavailable`, `ShopNovaHighErrorRate` y `ShopNovaHighLatency` están en `monitoring/prometheus-rules.yaml`.

## Seguridad

- SonarQube en Jenkins como puerta de calidad.
- Snyk en GitHub Actions sobre dependencias e imagen, con resultados en la pestaña *Security*.
- Hallazgos, correcciones y recomendaciones: [`docs/informe-seguridad.md`](docs/informe-seguridad.md).

## Evidencias

Capturas completas y su explicación en [`docs/documentacion-tecnica.md`](docs/documentacion-tecnica.md#7-evidencias) (U2) y [`docs/documentacion-tecnica-u3.md`](docs/documentacion-tecnica-u3.md#7-evidencias) (U3).

### U2

#### Lint y pruebas con cobertura (local)

![Lint y cobertura](docs/evidencias/01-lint-coverage.png)

#### GitHub Actions en verde

![CI en verde](docs/evidencias/02-github-actions.png)

#### Reporte de cobertura (artifact de CI)

![Reporte de cobertura](docs/evidencias/10-coverage-report.png)

#### Pull request con el check de CI aprobado

![PR a main](docs/evidencias/03-pr-main.png)

#### Jenkins con todos los stages

![Jenkins stages](docs/evidencias/07-jenkins-build4-stages.png)

#### Publicación en Docker Hub (log del stage)

![Digest publicado](docs/evidencias/08-jenkins-publicar-digest.png)

#### Imagen en Docker Hub

![Docker Hub](docs/evidencias/09-dockerhub-tags.png)

### U3

![Jenkins pipeline completo](docs/evidencias/11-jenkins-pipeline-completo.png)

![Dashboard de SonarQube](docs/evidencias/14-sonarqube-dashboard.png)

![GitHub Actions con Snyk](docs/evidencias/15-github-actions-snyk.png)

![Dashboard de Grafana](docs/evidencias/18-grafana-dashboard.png)
