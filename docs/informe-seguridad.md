# Informe de seguridad - ShopNova API

- **Autores:** Rigo Rosero Castillo, Jharvey Leonardo Valderrama Sepulveda
- **Fecha del análisis:** 5 de diciembre de 2026
- **Alcance:** código de la API (`src/`), dependencias npm, imagen Docker, pipelines (GitHub Actions y Jenkins) y manifiestos de Kubernetes.
- **Herramientas:** SonarQube Community 26.11 (calidad y seguridad del código), Snyk (dependencias e imagen), `npm audit` y revisión manual de la configuración.

## 1. Resumen ejecutivo

| Área | Herramienta | Resultado inicial | Resultado final |
| --- | --- | --- | --- |
| Código fuente | SonarQube | 0 bugs, 0 vulnerabilidades, 0 security hotspots, 0 code smells | Quality Gate **PASSED** |
| Dependencias de producción | Snyk Open Source | 0 vulnerabilidades en 72 dependencias | 0 vulnerabilidades |
| Imagen Docker | Snyk Container | **38 vulnerabilidades medias** en 144 dependencias | **0 vulnerabilidades** en 19 dependencias |
| Dependencias de desarrollo | `npm audit` | 1 crítica, 18 moderadas | 0 críticas, 18 moderadas (riesgo aceptado) |
| Runtime | Revisión manual | Node.js 20 en fin de vida (EOL) | Node.js 24 LTS |

Las vulnerabilidades corregibles se corrigieron en el mismo ciclo y el pipeline las verifica en cada cambio.
Lo pendiente son riesgos de configuración del entorno de laboratorio, descritos en la sección 4 con su recomendación.

## 2. Cómo se integra la seguridad en el pipeline

- **GitHub Actions (`ci.yml`):** en cada push y pull request a `main` corre `snyk test` sobre las dependencias con `--severity-threshold=high`.
  Si aparece una vulnerabilidad alta o crítica, el CI falla y el pull request no se puede integrar en verde.
- **Imagen Docker:** `snyk container test` analiza la imagen construida en el CI.
  Es informativo (no bloquea), porque las vulnerabilidades de la imagen base dependen de la publicación de una nueva versión de `node:24-alpine`.
- **GitHub Security:** ambos análisis se publican en formato SARIF en la pestaña *Security → Code scanning* del repositorio.
- **Monitoreo continuo:** en cada push a `main`, `snyk monitor` registra un snapshot en snyk.io, que avisa si se publica una vulnerabilidad nueva en una dependencia ya desplegada.
- **Jenkins:** el stage "Análisis SonarQube" ejecuta `sonar-scanner` con `sonar.qualitygate.wait=true`.
  Si el código no pasa el Quality Gate, el build se detiene antes de construir y publicar la imagen.

## 3. Hallazgos y correcciones

### 3.1 Vulnerabilidades en la imagen Docker (corregido)

- **Herramienta:** Snyk Container, primer análisis del pull request #2.
- **Hallazgo:** 38 vulnerabilidades de severidad media en `glob@13.0.6` y `minimatch@10.2.5`, por ejemplo [SNYK-JS-GLOB-23184399](https://security.snyk.io/vuln/SNYK-JS-GLOB-23184399) (consumo de recursos sin límite) y [SNYK-JS-MINIMATCH-22111072](https://security.snyk.io/vuln/SNYK-JS-MINIMATCH-22111072) (consumo asimétrico de recursos).
- **Causa:** esos paquetes no son de la aplicación.
  Vienen dentro de `npm`, que la imagen oficial `node:24-alpine` incluye por defecto.
- **Corrección:** la etapa final del `Dockerfile` elimina `npm`, `npx`, `corepack` y `yarn`, que no se usan en tiempo de ejecución (el contenedor arranca con `node src/server.js`).
- **Verificación:** el siguiente análisis reportó 0 vulnerabilidades y la superficie bajó de 144 a 19 dependencias.
  El health check `/health` sigue respondiendo.

### 3.2 Vulnerabilidad crítica en dependencias de desarrollo (corregido)

- **Herramienta:** `npm audit`.
- **Hallazgo:** `cross-spawn` con severidad crítica (inyección de comandos y argumentos al lanzar archivos batch en Windows).
- **Alcance:** dependencia transitiva de desarrollo; no llega a la imagen de producción.
- **Corrección:** `npm audit fix` actualizó la versión en `package-lock.json`, sin cambios mayores.

### 3.3 Runtime Node.js 20 en fin de vida (corregido)

- **Hallazgo:** Node.js 20 llegó a su fin de vida el 30 de abril de 2026 y ya no recibe parches de seguridad.
  Además, el analizador JavaScript de SonarQube 26 rechaza esa versión (`Unsupported Node.JS version detected 20.20.2`).
- **Corrección:** migración a Node.js 24 LTS en el `Dockerfile` de la app, la imagen de Jenkins, `ci.yml` y `engines` de `package.json`.

### 3.4 Despliegue con permisos excesivos (mitigado por diseño)

- **Riesgo:** un pipeline que despliega con un kubeconfig de administrador puede comprometer todo el clúster si la credencial se filtra.
- **Controles aplicados:**
  - Jenkins usa la ServiceAccount `jenkins-deployer` (`k8s/rbac-jenkins.yaml`), con un `Role` limitado al namespace `shopnova` y solo a Deployments, ReplicaSets, Services y Pods.
    Se verificó que no puede leer Secrets, borrar namespaces ni ver otros namespaces.
  - El namespace aplica Pod Security Admission en nivel `restricted`: el clúster rechaza pods privilegiados, con `hostPath`, sin `seccompProfile` o que corran como root, aunque se use la credencial de Jenkins.
  - El Deployment corre como usuario no root (UID 1000), con sistema de archivos de solo lectura, sin escalamiento de privilegios y sin capabilities de Linux.
  - El kubeconfig vive solo en el almacén de credenciales de Jenkins (Secret file) y en un archivo local ignorado por git.

### 3.5 Webhook de SonarQube con la protección SSRF desactivada (corregido)

- **Hallazgo:** la primera integración usaba un webhook de SonarQube hacia Jenkins, y para que SonarQube aceptara una URL interna hubo que desactivar `sonar.validateWebhooks`, su protección contra SSRF.
- **Corrección:** el scanner ahora espera el resultado del Quality Gate por sí mismo (`sonar.qualitygate.wait=true`), así que el webhook se eliminó y la protección volvió a su valor por defecto.

## 4. Riesgos pendientes y recomendaciones

| # | Riesgo | Severidad | Recomendación |
| --- | --- | --- | --- |
| 1 | 18 vulnerabilidades moderadas en dependencias de desarrollo (cadena de Jest: `glob`, `minimatch`, `babel-plugin-istanbul`). | Baja | Riesgo aceptado: solo se ejecutan en CI y en desarrollo, nunca en la imagen. Actualizar cuando Jest publique una versión que las resuelva sin cambios incompatibles. |
| 2 | La imagen de Jenkins descarga `kubectl` y SonarScanner sin verificar checksum ni firma. | Media | Verificar el SHA-256 publicado por cada proveedor en el `Dockerfile`, o usar imágenes oficiales fijadas por digest. |
| 3 | Jenkins corre como `root` y monta el socket de Docker del host. | Alta (en un servidor real) | Aceptable solo en laboratorio. En producción, usar agentes efímeros (por ejemplo, agentes de Kubernetes) y construir imágenes sin daemon, con Kaniko o BuildKit rootless. |
| 4 | SonarQube publica el puerto 9000 en todas las interfaces y arranca con `admin:admin` hasta que se ejecuta `jenkins/sonarqube-setup.sh`. | Media | Publicar solo en `127.0.0.1` y ejecutar el script inmediatamente después de levantar el servicio. |
| 5 | SonarQube usa la base de datos embebida (H2). | Baja | Solo para evaluación. En un entorno real, usar PostgreSQL con backups. |
| 6 | Las acciones de GitHub están fijadas por tag (`@v4`, `@v1.0.0`), no por SHA. | Media | Fijar por SHA de commit y actualizar con Dependabot, para que un tag movido no ejecute código distinto con acceso a `SNYK_TOKEN`. |
| 7 | El paso de Snyk falla en pull requests desde forks, porque GitHub no les entrega el secret `SNYK_TOKEN`. | Baja | Si el repositorio recibe contribuciones externas, ejecutar Snyk con `pull_request_target` de forma controlada, o solo en ramas internas. |
| 8 | El rol `jenkins-deployer` puede modificar Services y, con ello, cambiarlos a `NodePort` o `LoadBalancer`. | Baja | Restringir el tipo de Service con una política de admisión (por ejemplo, ValidatingAdmissionPolicy o Kyverno). |
| 9 | Algunas esperas en los scripts de soporte (`kubeconfig.sh`, `sonarqube-setup.sh`, `generate-traffic.sh`) no tienen límite de tiempo. | Baja | Agregar un timeout con un mensaje de error claro. |

## 5. Conclusión

Integrar el análisis en el pipeline cambió el momento en que se detectan los problemas.
Las 38 vulnerabilidades de la imagen aparecieron en el pull request, antes de llegar a `main`, y su corrección se verificó en el mismo flujo con un nuevo análisis.
El hallazgo más útil no estuvo en el código propio sino en lo que se hereda: la imagen base y las herramientas del runtime.
Por eso la medida más efectiva no fue parchear paquetes uno por uno, sino reducir la superficie de la imagen, quitando lo que no se necesita para ejecutar la aplicación.
