# Documentación técnica - Laboratorio U2: CI/CD para ShopNova API

**Materia:** Fundamentos de DevOps
**Programa:** Maestría en Ingeniería de Software, Universidad de La Sabana
**Repositorio:** https://github.com/<TU_USUARIO_GITHUB>/shopnova-api
**Imagen:** https://hub.docker.com/r/<TU_USUARIO_DOCKERHUB>/shopnova-api

## 1. Contexto

ShopNova es un e-commerce mediano ficticio.
Su API de catálogo es una aplicación Node.js/Express que expone un health check, la consulta de productos y métricas Prometheus.
El objetivo de esta entrega es automatizar la integración continua (CI) con GitHub Actions y definir la entrega continua (CD) con Jenkins.

## 2. Arquitectura de la aplicación

- `src/app.js` define la app Express y la exporta; `src/server.js` solo hace `listen`.
  Esta separación permite probar las rutas con Supertest sin abrir un puerto.
- `src/metrics.js` registra métricas por defecto de Node, un contador `http_requests_total` y un histograma `http_request_duration_seconds`, etiquetados por método, ruta plantilla y código.
  Usar la ruta plantilla (`/api/products/:id`) evita la explosión de cardinalidad en Prometheus.
- Los datos están en memoria (`src/data/products.js`); no hay base de datos en esta fase.

## 3. Flujo CI/CD

```mermaid
sequenceDiagram
    participant Dev as Desarrollador
    participant GH as GitHub
    participant GA as GitHub Actions
    participant J as Jenkins
    participant DH as Docker Hub

    Dev->>GH: push / pull request a main
    GH->>GA: dispara ci.yml
    GA->>GA: checkout, npm ci, lint, pruebas + cobertura
    GA->>GA: build de imagen (validación)
    GA-->>GH: estado del check (verde/rojo)
    J->>GH: checkout scm
    J->>J: npm ci && npm test
    J->>J: docker build (BUILD_NUMBER-sha y latest)
    J->>DH: docker push
    J->>J: Desplegar en Kubernetes (Entrega 2)
    J->>J: post: limpiar imágenes locales
```

### 3.1 Integración continua (GitHub Actions)

El workflow `.github/workflows/ci.yml` se ejecuta en cada `push` y `pull_request` a `main`.
Valida que cada cambio compila, pasa lint y pruebas, y que el `Dockerfile` construye.
El reporte de cobertura queda disponible como artifact `coverage-report` durante 7 días.
El permiso del token se limita a `contents: read` (principio de mínimo privilegio).

### 3.2 Entrega continua (Jenkins)

El `Jenkinsfile` declarativo define los stages: clonar, instalar y probar, construir imagen, publicar en Docker Hub y desplegar en Kubernetes (deshabilitado hasta la Entrega 2).
La imagen se etiqueta con `BUILD_NUMBER-<sha corto>` para trazabilidad (cada imagen apunta a un build y a un commit exactos) y con `latest` como referencia móvil.
Las credenciales de Docker Hub se inyectan con `withCredentials` desde el almacén de Jenkins y se pasan con `--password-stdin`, así no aparecen en el código ni en el historial del proceso.
El bloque `post { always }` elimina las imágenes locales para no llenar el disco del agente.

## 4. Herramientas y justificación

| Herramienta | Uso | Justificación |
| --- | --- | --- |
| Node.js 20 + Express | Runtime y framework web | Versión LTS; Express es mínimo y ampliamente conocido. |
| Jest + Supertest | Pruebas y cobertura | Jest trae cobertura integrada; Supertest prueba HTTP sin levantar el servidor. |
| ESLint 9 | Análisis estático | Detecta errores comunes antes de las pruebas; configuración flat estándar. |
| prom-client | Métricas | Cliente oficial de facto de Prometheus para Node; prepara la Entrega 2. |
| Docker (multi-stage, alpine) | Empaquetado | Imagen pequeña con solo dependencias de producción; usuario no root y `HEALTHCHECK`. |
| GitHub Actions | CI | Integrado al repositorio, sin infraestructura propia, feedback directo en los PR. |
| Jenkins | CD | Orquestador extensible y autoalojado; separa la publicación de la validación del código. |
| Docker Hub | Registro de imágenes | Registro público gratuito, integrado con Docker CLI. |
| Kubernetes (Entrega 2) | Orquestación | Manifiestos listos con réplicas, probes y límites de recursos. |

## 5. Decisiones de seguridad y calidad

- Ninguna contraseña en el código: Docker Hub usa la credencial `dockerhub-credentials` de Jenkins y un token de acceso, no la contraseña de la cuenta.
- La imagen corre con el usuario `node` (UID 1000); el `Deployment` refuerza `runAsNonRoot`, `readOnlyRootFilesystem` y `allowPrivilegeEscalation: false`.
- `npm ci` en CI y CD garantiza builds reproducibles a partir de `package-lock.json`.
- `.dockerignore` excluye pruebas, documentación y `node_modules` del contexto de build.

## 6. Preparación para la Entrega 2

- **SonarQube y Snyk:** steps comentados en `ci.yml`, con los secrets requeridos documentados.
- **Kubernetes:** `k8s/namespace.yaml`, `k8s/deployment.yaml` y `k8s/service.yaml`; el stage de despliegue del `Jenkinsfile` tiene los comandos `kubectl` comentados.
- **Prometheus y Grafana:** el endpoint `/metrics` ya existe y los pods tienen las anotaciones `prometheus.io/scrape`, `prometheus.io/port` y `prometheus.io/path`.

## 7. Evidencias

> Reemplaza cada marcador por la captura correspondiente (guárdalas en `docs/evidencias/`).

### 7.1 Ejecución local de pruebas y lint

`[CAPTURA: terminal con npm run lint y npm test -- --coverage en verde]`

### 7.2 Workflow de GitHub Actions en verde

`[CAPTURA: pestaña Actions con el run de CI exitoso y todos los steps en verde]`

### 7.3 Artifact de cobertura

`[CAPTURA: resumen del run mostrando el artifact coverage-report]`

### 7.4 Check en un pull request

`[CAPTURA: PR hacia main con el check de CI aprobado]`

### 7.5 Jenkins: credencial configurada

`[CAPTURA: Credentials con el ID dockerhub-credentials (sin mostrar el token)]`

### 7.6 Jenkins: pipeline con todos los stages

`[CAPTURA: Stage View o Pipeline Overview con los 5 stages en verde]`

### 7.7 Jenkins: log de publicación

`[CAPTURA: consola del stage "Publicar imagen en Docker Hub" con el push exitoso]`

### 7.8 Imagen en Docker Hub

`[CAPTURA: repositorio shopnova-api en Docker Hub con las etiquetas latest y BUILD_NUMBER-sha]`

## 8. Conclusiones

`[Completar: aprendizajes del laboratorio, dificultades encontradas y cómo se resolvieron]`
