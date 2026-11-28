# Documentación técnica - Laboratorio U2: CI/CD para ShopNova API

- **Autores:** Rigo Rosero Castillo, Jharvey Leonardo Valderrama Sepulveda
- **Materia:** Fundamentos de DevOps
- **Programa:** Maestría en Ingeniería de Software, Universidad de La Sabana
- **Repositorio:** https://github.com/Rigo9119/shopnova-api
- **Imagen:** https://hub.docker.com/r/rinzler4791/shopnova-api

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

### 7.1 Ejecución local de lint y pruebas

`npm run lint` sin errores y `npm test -- --coverage` con 7 pruebas en verde y 100% de cobertura.

![Lint y cobertura](evidencias/01-lint-coverage.png)

### 7.2 Workflow de GitHub Actions en verde

Cada push a `main` ejecuta el workflow CI completo (checkout, Node 20, `npm ci`, lint, pruebas, artifact de cobertura y build de la imagen).

![GitHub Actions](evidencias/02-github-actions.png)

### 7.3 Reporte de cobertura (artifact de CI)

Reporte HTML de Jest descargado del artifact `coverage-report` del run de CI: 100% de statements, branches, functions y lines.

![Reporte de cobertura](evidencias/10-coverage-report.png)

### 7.4 Check de CI en un pull request

El workflow también se ejecuta en cada pull request hacia `main`, de modo que el código se valida antes del merge.

![Pull request a main](evidencias/03-pr-main.png)

### 7.5 Jenkins: pipeline con todos los stages

Build #4 exitoso: clonar repositorio, instalar dependencias y pruebas, construir imagen, publicar en Docker Hub, despliegue en Kubernetes (deshabilitado) y post actions.

![Jenkins stages](evidencias/07-jenkins-build4-stages.png)

### 7.6 Jenkins: publicación de la imagen

Log del stage "Publicar imagen en Docker Hub": login con la credencial de Jenkins (token enmascarado) y push de las etiquetas `4-d8c6829` y `latest`.

![Digest publicado](evidencias/08-jenkins-publicar-digest.png)

### 7.7 Imagen en Docker Hub

Repositorio `rinzler4791/shopnova-api` con las etiquetas `latest` y `<BUILD_NUMBER>-<sha>`.

![Docker Hub](evidencias/09-dockerhub-tags.png)

### 7.8 Problemas encontrados y solución

Los builds #1 a #3 fallaron; se conservan como evidencia del proceso de depuración.

| Build | Error | Causa | Solución |
| --- | --- | --- | --- |
| #1 | `couldn't find remote ref refs/heads/master` | El job usaba la rama por defecto `*/master` y el repositorio usa `main`. | Cambiar el Branch Specifier del job a `*/main`. |
| #2 y #3 | `unauthorized: incorrect username or password` en `docker login` | La credencial `dockerhub-credentials` no tenía un token válido de Docker Hub. | Generar un Personal Access Token con permiso Read & Write, validarlo con `docker login` y recrear la credencial en Jenkins. |

![Build 1: rama master](evidencias/04-jenkins-build1-rama-master.png)

![Build 2: login Docker Hub](evidencias/05-jenkins-build2-login-dockerhub.png)

![Build 3: login Docker Hub](evidencias/06-jenkins-build3-login-dockerhub.png)

## 8. Conclusiones

- **Separar CI y CD aclara responsabilidades.**
  GitHub Actions valida cada cambio (lint, pruebas, cobertura y build de la imagen) antes y después del merge, mientras Jenkins se encarga de producir y publicar el artefacto desplegable.
  Así, un cambio que no pasa CI nunca llega a convertirse en una imagen publicada.
- **El pull request convierte la CI en una puerta de calidad.**
  Al ejecutarse también en `pull_request`, el workflow da retroalimentación antes de integrar el código a `main`, no solo después.
- **La trazabilidad depende del etiquetado.**
  Etiquetar cada imagen con `BUILD_NUMBER` y el hash corto del commit permite saber exactamente qué build y qué versión del código están en Docker Hub; `latest` sirve solo como referencia móvil.
- **Los secretos se gestionan fuera del código.**
  El token de Docker Hub vive únicamente en el almacén de credenciales de Jenkins, se inyecta con `withCredentials`, aparece enmascarado en los logs y se pasa con `--password-stdin`.
- **Diseñar para pruebas desde el inicio reduce fricción.**
  Separar `app.js` de `server.js` permitió probar todas las rutas con Supertest sin levantar el servidor y alcanzar 100% de cobertura.
- **Los fallos del pipeline son información, no solo errores.**
  Los builds fallidos tuvieron causas de configuración y no de código: la rama por defecto `master` del job frente a `main` en el repositorio, y un token de Docker Hub inválido.
  Ambos se diagnosticaron leyendo el log del stage en rojo y reproduciendo el paso fuera del pipeline (por ejemplo, `docker login` en la terminal), lo que permitió aislar la causa antes de corregirla.
- **La base para la Entrega 2 ya está lista.**
  El endpoint `/metrics`, las anotaciones de Prometheus, los manifiestos de Kubernetes y los puntos de extensión comentados para SonarQube, Snyk y el despliegue permiten crecer el pipeline sin rediseñarlo.
