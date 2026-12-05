# Documentación técnica - Laboratorio U3: CI/CD, seguridad y monitoreo para ShopNova API

- **Autores:** Rigo Rosero Castillo, Jharvey Leonardo Valderrama Sepulveda
- **Materia:** Fundamentos de DevOps
- **Programa:** Maestría en Ingeniería de Software, Universidad de La Sabana
- **Repositorio:** https://github.com/Rigo9119/shopnova-api
- **Imagen:** https://hub.docker.com/r/rinzler4791/shopnova-api
- **Informe de seguridad:** [`informe-seguridad.md`](informe-seguridad.md)

## 1. Objetivo

Esta entrega completa el ciclo DevOps de la API de catálogo de ShopNova.
La U2 dejó la integración continua en GitHub Actions y la publicación de la imagen con Jenkins.
La U3 agrega tres capacidades sobre esa base:

- **Despliegue continuo** en Kubernetes desde Jenkins, con rollback automático.
- **Seguridad integrada** al pipeline: SonarQube como puerta de calidad en Jenkins y Snyk sobre dependencias e imagen en GitHub Actions.
- **Observabilidad** con Prometheus y Grafana: dashboard de la aplicación y alertas básicas.

## 2. Arquitectura

```mermaid
flowchart LR
    dev[Desarrollador] -->|pull request / push| gh[GitHub]

    subgraph CI [GitHub Actions]
        c1[Lint + pruebas + cobertura] --> c2[Build imagen]
        c2 --> c3[Snyk dependencias<br/>puerta: high]
        c3 --> c4[Snyk imagen]
        c4 --> c5[SARIF a GitHub Security]
    end

    subgraph CD [Jenkins]
        j1[Pruebas + cobertura] --> j2[SonarQube<br/>Quality Gate]
        j2 --> j3[Build imagen]
        j3 --> j4[Push Docker Hub]
        j4 --> j5[Deploy Kubernetes<br/>rollback si falla]
    end

    subgraph K8S [Kubernetes - namespace shopnova]
        app[shopnova-api<br/>2 réplicas]
    end

    subgraph MON [namespace monitoring]
        prom[Prometheus] --> graf[Grafana]
        prom --> am[Alertmanager]
    end

    gh --> CI
    gh --> CD
    j4 --> hub[(Docker Hub)]
    hub --> app
    j5 --> app
    prom -->|scrape /metrics cada 15 s| app
```

## 3. Flujo CI/CD

### 3.1 Integración continua (GitHub Actions)

`.github/workflows/ci.yml` corre en cada push y pull request a `main`:

1. Checkout, Node.js 24 con caché de npm y `npm ci`.
2. Lint con ESLint y pruebas con Jest, con reporte de cobertura como artifact.
3. Build de la imagen Docker, sin publicarla.
4. **Snyk - dependencias:** `snyk test --severity-threshold=high`.
   Es una puerta de calidad: una vulnerabilidad alta o crítica pone el CI en rojo.
5. **Snyk - imagen:** `snyk container test` sobre la imagen recién construida (informativo).
6. Publicación de ambos reportes SARIF en *Security → Code scanning*.
7. **Snyk monitor**, solo en `main`, para recibir alertas de vulnerabilidades nuevas sobre lo ya desplegado.

### 3.2 Entrega y despliegue continuo (Jenkins)

El `Jenkinsfile` declarativo ejecuta:

1. **Clonar repositorio** y calcular la etiqueta `<BUILD_NUMBER>-<sha corto>`.
2. **Instalar dependencias y pruebas:** `npm ci && npm test -- --coverage`.
3. **Análisis SonarQube:** `sonar-scanner` con `sonar.qualitygate.wait=true`.
   Si el Quality Gate no pasa, el build se detiene y no se publica ninguna imagen.
4. **Construir imagen Docker** con la etiqueta del build y `latest`.
5. **Publicar en Docker Hub** con la credencial `dockerhub-credentials`.
6. **Desplegar en Kubernetes** con la credencial `kubeconfig`:
   - aplica el Service y el Deployment, reemplazando la imagen por la etiqueta exacta del build;
   - verifica que el reemplazo ocurrió antes de aplicar;
   - espera el rollout (`kubectl rollout status`, 120 s);
   - si el rollout falla, ejecuta `kubectl rollout undo` y marca el build como fallido.
7. **post:** borra las imágenes locales del agente.

Desplegar la etiqueta `<BUILD_NUMBER>-<sha>` en lugar de `latest` hace que cada versión en el clúster se pueda rastrear hasta un build y un commit exactos, y que el rollback vuelva a una versión concreta.

## 4. Herramientas y justificación

| Herramienta | Uso | Justificación |
| --- | --- | --- |
| GitHub Actions | CI y análisis Snyk | Integrado al repositorio y a los pull requests; los hallazgos aparecen en la pestaña Security sin infraestructura propia. |
| Jenkins | CD: calidad, imagen y despliegue | Autoalojado, con acceso a la red local donde viven SonarQube y el clúster; centraliza las credenciales de publicación y despliegue. |
| SonarQube Community | Calidad y seguridad del código | Detecta bugs, vulnerabilidades, code smells y security hotspots, y su Quality Gate convierte el análisis en una decisión de pasa o no pasa. |
| Snyk | Vulnerabilidades en dependencias e imagen | Cubre lo que SonarQube no ve: paquetes de terceros y la imagen base. Gratuito para repositorios públicos, con monitoreo continuo. |
| Kubernetes (OrbStack) | Orquestación | Réplicas, probes de salud, límites de recursos y rollback nativo. OrbStack da un clúster local liviano en macOS. |
| kube-prometheus-stack (Helm) | Prometheus, Grafana y Alertmanager | Un solo chart instala el stack completo con los operadores, los exporters del clúster (CPU, memoria y estado de pods) y los CRDs `ServiceMonitor` y `PrometheusRule`. |
| prom-client | Métricas de la aplicación | Expone en `/metrics` métricas de Node.js, un contador de peticiones y un histograma de latencia por ruta y código. |

## 5. Seguridad

El detalle de hallazgos, correcciones y recomendaciones está en el [informe de seguridad](informe-seguridad.md).
Resumen de resultados:

- **SonarQube:** 0 bugs, 0 vulnerabilidades, 0 security hotspots, 0 code smells, 0 % de duplicación y Quality Gate aprobado.
- **Snyk dependencias:** 0 vulnerabilidades en 72 dependencias de producción.
- **Snyk imagen:** el primer análisis encontró 38 vulnerabilidades (2 críticas, 28 altas y 8 medias) heredadas de `npm` en la imagen base, principalmente en `tar` y `undici`.
  Se corrigieron quitando `npm` de la imagen final, y el siguiente análisis reportó 0.
- **Snyk sobre el repositorio:** la imagen de Jenkins (`jenkins/Dockerfile`) tiene 7 vulnerabilidades críticas y 55 altas heredadas de su imagen base; quedan documentadas como riesgo pendiente con su recomendación.
- **Runtime:** migración de Node.js 20 (en fin de vida) a Node.js 24 LTS.
- **Kubernetes:** despliegue con una ServiceAccount de mínimo privilegio y Pod Security Admission `restricted` en el namespace.

Ningún secreto está en el repositorio.
Los tokens de Docker Hub, SonarQube y el kubeconfig viven en el almacén de credenciales de Jenkins, y `SNYK_TOKEN` es un secret de GitHub.

## 6. Monitoreo

### 6.1 Instalación

`monitoring/install.sh` instala `kube-prometheus-stack` con `monitoring/values.yaml` y aplica:

- `monitoring/servicemonitor.yaml`: Prometheus lee `/metrics` de cada pod de `shopnova-api` cada 15 segundos.
- `monitoring/prometheus-rules.yaml`: las alertas de la aplicación.
- `monitoring/dashboards/shopnova-api.json`: el dashboard, cargado en Grafana como ConfigMap.

`monitoring/generate-traffic.sh` genera tráfico de prueba (consultas válidas, 404 y health checks) para poblar las gráficas.

**Problema encontrado:** al principio, los paneles de CPU y memoria solo mostraban la línea del límite.
El kubelet del Kubernetes de OrbStack no publica métricas de contenedores en `/metrics/cadvisor` (la ruta que el chart lee por defecto), pero sí en `/metrics/resource`, con los mismos nombres de métricas.
Se resolvió activando `kubelet.serviceMonitor.resource` en `monitoring/values.yaml`, después de confirmarlo consultando ambas rutas del kubelet y las series disponibles en Prometheus.

### 6.2 Dashboard "ShopNova API"

| Panel | Pregunta que responde |
| --- | --- |
| Pods disponibles | ¿Cuántas réplicas están sirviendo tráfico? |
| Pods por fase | ¿Hay pods en `Pending`, `Failed` o `Unknown`? |
| Reinicios de contenedores | ¿Algún contenedor se está reiniciando (crash loop, OOM)? |
| Uso de CPU por pod | ¿Cuánta CPU consume cada pod frente a su límite (500m)? |
| Uso de memoria por pod | ¿Cuánta memoria consume cada pod frente a su límite (256 Mi)? |
| Memoria heap de Node.js | ¿Hay señales de fuga de memoria dentro del proceso? |
| Peticiones por segundo | ¿Cuánta carga recibe la API? |
| Peticiones por ruta y código | ¿Qué endpoints se usan y con qué códigos responden? |
| Errores 5xx | ¿Qué porcentaje de peticiones falla del lado del servidor? |
| Latencia p50 / p95 / p99 | ¿Qué tan rápido responde la API para la mayoría y para los peores casos? |

### 6.3 Alertas

| Alerta | Condición | Duración | Severidad |
| --- | --- | --- | --- |
| `ShopNovaApiDown` | Ningún pod responde al scrape, o la métrica desaparece | 1 min | critical |
| `ShopNovaReplicasUnavailable` | Réplicas disponibles menores que las deseadas | 2 min | warning |
| `ShopNovaHighErrorRate` | Más del 5 % de respuestas 5xx | 5 min | warning |
| `ShopNovaHighLatency` | p95 de latencia mayor a 500 ms | 5 min | warning |

Las alertas combinan síntomas que ve el usuario (errores y latencia) con causas de infraestructura (pods caídos o réplicas incompletas).
La duración mínima evita alertas por picos de pocos segundos.

## 7. Evidencias

### 7.1 Jenkins: pipeline completo

Build #5 exitoso con todos los stages: pruebas, SonarQube, imagen, publicación y despliegue.

![Jenkins pipeline completo](evidencias/11-jenkins-pipeline-completo.png)

### 7.2 Jenkins: Quality Gate de SonarQube

Log del stage "Análisis SonarQube" con `QUALITY GATE STATUS: PASSED`.

![Quality Gate en Jenkins](evidencias/12-jenkins-quality-gate.png)

### 7.3 Jenkins: despliegue en Kubernetes

Log del stage "Desplegar en Kubernetes": rollout exitoso de la imagen `5-365e09e` y los dos pods en `Running`.

![Despliegue en Kubernetes](evidencias/13-jenkins-deploy-k8s.png)

### 7.4 SonarQube: resultados del análisis

![Dashboard de SonarQube](evidencias/14-sonarqube-dashboard.png)

### 7.5 GitHub Actions con Snyk

Run de `main` en verde con los steps de Snyk sobre dependencias e imagen.

![GitHub Actions con Snyk](evidencias/15-github-actions-snyk.png)

### 7.6 Hallazgos de Snyk en GitHub Security

Las 38 alertas que Snyk Container registró en el pull request #2, antes de quitar `npm` de la imagen.
En `main`, después de la corrección, hay 0 alertas abiertas.

![GitHub Code scanning](evidencias/16-github-code-scanning.png)

### 7.7 Proyecto en Snyk

![Proyecto en Snyk](evidencias/17-snyk-proyecto.png)

### 7.8 Dashboard de Grafana

Dashboard "ShopNova API" con tráfico generado: pods, peticiones, latencia, CPU y memoria.

![Dashboard de Grafana](evidencias/18-grafana-dashboard.png)

### 7.9 Alertas en Prometheus

![Alertas en Prometheus](evidencias/19-prometheus-alertas.png)

### 7.10 Targets de Prometheus

Los dos pods de `shopnova-api` en estado UP.

![Targets de Prometheus](evidencias/20-prometheus-targets.png)

## 8. Reflexión sobre la eficiencia operativa

**La automatización mueve los errores hacia la izquierda.**
Antes, una vulnerabilidad en la imagen o un problema de calidad se descubría después de publicar, o nunca.
Con Snyk en el pull request y el Quality Gate antes del build, el pipeline rechaza el cambio en minutos y en el punto donde corregirlo es más barato.
Las 38 vulnerabilidades de la imagen, 2 de ellas críticas, se detectaron, se corrigieron y se verificaron sin salir del flujo del pull request.

**Desplegar deja de ser un evento.**
Con el stage de despliegue, cada build exitoso termina en el clúster con una imagen trazable a su commit.
El rollback automático convierte un despliegue fallido en un build rojo, no en una caída: el clúster vuelve solo a la versión anterior.
Eso reduce el tiempo medio de recuperación (MTTR) sin intervención manual.

**Observar es lo que permite operar con confianza.**
Sin métricas, "la API funciona" es una suposición.
El dashboard responde en segundos si hay pods caídos, si la latencia subió o si los errores aumentaron después de un despliegue, y las alertas avisan sin que alguien tenga que estar mirando.
Las métricas por ruta y código permitieron ver, por ejemplo, el tráfico de 404 generado a propósito, separado de las respuestas exitosas.

**La seguridad también es configuración, no solo código.**
SonarQube no encontró problemas en el código propio, pero Snyk sí los encontró en la imagen base, y la revisión de la configuración encontró riesgos en cómo se despliega.
El mínimo privilegio en Kubernetes, Pod Security Admission y los secretos fuera del repositorio limitan el daño si una credencial se filtra.
Mantener el runtime al día también es seguridad: Node.js 20 ya no recibía parches y además bloqueaba el análisis de SonarQube.

**El costo es complejidad, y hay que asumirlo conscientemente.**
El laboratorio corre Jenkins, SonarQube, un clúster y el stack de monitoreo en una sola máquina, con atajos aceptables solo localmente: Jenkins como root con el socket de Docker y SonarQube con base de datos embebida.
Pasar esto a producción exige agentes efímeros, una base de datos real, acciones fijadas por SHA y verificación de las descargas.
El informe de seguridad deja esos puntos documentados como decisiones explícitas, no como olvidos.
