# ShopNova API

API de catálogo de **ShopNova**, un e-commerce mediano ficticio.
Proyecto del laboratorio técnico U2 de Fundamentos de DevOps (Maestría en Ingeniería de Software, Universidad de La Sabana).

**Autores:** Rigo Rosero Castillo, Jharvey Leonardo Valderrama Sepulveda

- **Entrega 1 (actual):** CI con GitHub Actions y CD con Jenkins.
- **Entrega 2 (pendiente):** despliegue en Kubernetes, SonarQube, Snyk, Prometheus y Grafana.
  La estructura ya está lista: manifiestos en `k8s/`, endpoint `/metrics` y puntos de extensión comentados en `ci.yml` y `Jenkinsfile`.

## Stack

- Node.js 20 + Express
- Jest + Supertest (pruebas y cobertura)
- ESLint 9 (lint)
- prom-client (métricas Prometheus)
- Docker (imagen multi-stage `node:20-alpine`, usuario no root)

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
├── k8s/                       # Manifiestos para la Entrega 2
├── jenkins/                   # Jenkins local con Docker (compose + README)
└── docs/documentacion-tecnica.md
```

## Ejecutar localmente

Requisitos: Node.js 20+ y Docker.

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
        c1[Checkout] --> c2[Setup Node 20 + caché npm]
        c2 --> c3[npm ci]
        c3 --> c4[Lint]
        c4 --> c5[Pruebas + cobertura]
        c5 --> c6[Artifact de cobertura]
        c6 --> c7[Build imagen Docker]
    end

    subgraph CD [Jenkins - Jenkinsfile]
        j1[Clonar repositorio] --> j2[Dependencias y pruebas]
        j2 --> j3[Construir imagen<br/>BUILD_NUMBER-sha + latest]
        j3 --> j4[Publicar en Docker Hub]
        j4 --> j5[Desplegar en Kubernetes<br/>Entrega 2]
    end

    gh --> CI
    gh --> CD
    j4 --> hub[(Docker Hub)]
    j5 -.-> k8s[(Kubernetes)]
```

## CI: `.github/workflows/ci.yml`

Se dispara en cada `push` y `pull_request` a `main`.
Un único job (`build-and-test`) en `ubuntu-latest`:

1. **Checkout del código:** descarga el repositorio con `actions/checkout`.
2. **Setup de Node 20 con caché de npm:** `actions/setup-node` instala Node 20 y cachea `~/.npm` usando `package-lock.json` como llave.
3. **Instalar dependencias:** `npm ci` instala exactamente lo que dice el lockfile, de forma reproducible.
4. **Lint:** `npm run lint` falla el pipeline si hay errores de estilo o código sospechoso.
5. **Pruebas con cobertura:** `npm test -- --coverage` ejecuta Jest y genera `coverage/`.
6. **Subir reporte de cobertura:** publica `coverage/` como artifact `coverage-report` (se sube aunque fallen las pruebas, para poder analizarlo).
7. **Build de la imagen Docker:** valida que el `Dockerfile` construye, sin publicar la imagen.

Los steps de **SonarQube** y **Snyk** están comentados entre las pruebas y el build, con los secrets que requerirán en la Entrega 2.

## CD: `Jenkinsfile`

Pipeline declarativo; las credenciales vienen de Jenkins (`credentialsId: 'dockerhub-credentials'`), nunca del código.

1. **Clonar repositorio:** `checkout scm` y cálculo del hash corto del commit.
2. **Instalar dependencias y pruebas:** `npm ci && npm test`.
3. **Construir imagen Docker:** etiquetas `<usuario>/shopnova-api:<BUILD_NUMBER>-<sha>` y `latest`.
4. **Publicar imagen en Docker Hub:** `docker login --password-stdin` con la credencial de Jenkins y `docker push` de ambas etiquetas.
5. **Desplegar en Kubernetes:** presente pero deshabilitado (solo `echo`); el bloque `kubectl` está comentado para la Entrega 2.
6. **post / always:** elimina las imágenes locales y hace `docker image prune` para no llenar el disco del agente.

Configuración de Jenkins local: ver [`jenkins/README.md`](jenkins/README.md).

## Kubernetes (Entrega 2)

`k8s/` contiene `namespace.yaml`, `deployment.yaml` (2 réplicas, probes en `/health`, requests/limits y anotaciones `prometheus.io/*`) y `service.yaml`.
La imagen apunta a `rinzler4791/shopnova-api`.

```bash
kubectl apply --dry-run=client -f k8s/
```

## Evidencias

Capturas completas y su explicación en [`docs/documentacion-tecnica.md`](docs/documentacion-tecnica.md#7-evidencias).

### Lint y pruebas con cobertura (local)

![Lint y cobertura](docs/evidencias/01-lint-coverage.png)

### GitHub Actions en verde

![CI en verde](docs/evidencias/02-github-actions.png)

### Reporte de cobertura (artifact de CI)

![Reporte de cobertura](docs/evidencias/10-coverage-report.png)

### Pull request con el check de CI aprobado

![PR a main](docs/evidencias/03-pr-main.png)

### Jenkins con todos los stages

![Jenkins stages](docs/evidencias/07-jenkins-build4-stages.png)

### Publicación en Docker Hub (log del stage)

![Digest publicado](docs/evidencias/08-jenkins-publicar-digest.png)

### Imagen en Docker Hub

![Docker Hub](docs/evidencias/09-dockerhub-tags.png)
