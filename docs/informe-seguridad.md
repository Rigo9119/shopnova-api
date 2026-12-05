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
| Imagen Docker | Snyk Container | **38 vulnerabilidades** (2 críticas, 28 altas, 8 medias) en 144 dependencias | **0 vulnerabilidades** en 19 dependencias |
| Imagen de Jenkins (`jenkins/Dockerfile`) | Snyk (integración con GitHub) | 7 críticas, 55 altas, 42 medias, 326 bajas | Pendiente (ver 3.6) |
| Dependencias de desarrollo | `npm audit` | 1 crítica, 18 moderadas | 0 críticas, 18 moderadas (riesgo aceptado) |
| Runtime | Revisión manual | Node.js 20 en fin de vida (EOL) | Node.js 24 LTS |

Las vulnerabilidades corregibles se corrigieron en el mismo ciclo y el pipeline las verifica en cada cambio.
Lo pendiente es la imagen de Jenkins, que hereda vulnerabilidades de su imagen base, y riesgos de configuración del entorno de laboratorio, descritos en la sección 4 con su recomendación.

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
- **Hallazgo:** 38 vulnerabilidades: 2 críticas, 28 altas y 8 medias.

  | Paquete | Críticas | Altas | Medias | Ejemplos |
  | --- | --- | --- | --- | --- |
  | `undici` | 2 | 1 | 1 | Validación incorrecta de certificados ([SNYK-JS-UNDICI-23775839](https://security.snyk.io/vuln/SNYK-JS-UNDICI-23775839)), excepción no controlada |
  | `tar` | 0 | 26 | 1 | Directory traversal, ataque por symlink, consumo de recursos sin límite |
  | `postcss-selector-parser` | 0 | 1 | 0 | |
  | `glob` | 0 | 0 | 3 | Consumo de recursos sin límite ([SNYK-JS-GLOB-23184399](https://security.snyk.io/vuln/SNYK-JS-GLOB-23184399)) |
  | `minimatch` | 0 | 0 | 2 | Consumo asimétrico de recursos ([SNYK-JS-MINIMATCH-22111072](https://security.snyk.io/vuln/SNYK-JS-MINIMATCH-22111072)) |
  | `picomatch` | 0 | 0 | 1 | |

- **Causa:** esos paquetes no son de la aplicación.
  Vienen dentro de `npm`, que la imagen oficial `node:24-alpine` incluye por defecto.
- **Por qué el CI no falló:** el análisis de la imagen es informativo (`continue-on-error`); los hallazgos quedaron registrados en *Security → Code scanning* del pull request.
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

### 3.6 Vulnerabilidades en la imagen de Jenkins (pendiente)

- **Herramienta:** Snyk, al importar el repositorio desde GitHub, analizó todos los manifiestos, incluido `jenkins/Dockerfile`.
- **Hallazgo:** 7 vulnerabilidades críticas, 55 altas, 42 medias y 326 bajas.
- **Causa:** casi todas vienen de la imagen base `jenkins/jenkins:lts-jdk17` (paquetes de Debian y del JDK) y de las herramientas que se le agregan.
- **Impacto:** la imagen no se despliega a producción, pero Jenkins guarda las credenciales de Docker Hub, SonarQube y Kubernetes y tiene acceso al socket de Docker, así que comprometerlo da acceso a todo el pipeline.
- **Recomendación:** reconstruir la imagen de Jenkins con regularidad para recibir los parches de la imagen base, migrar a la variante `lts-jdk21`, y en un entorno real no exponer Jenkins fuera de la red interna.
  Los manifiestos de Kubernetes (`deployment.yaml`, `service.yaml`, `namespace.yaml`) y el `Dockerfile` de la app quedaron sin hallazgos críticos, altos ni medios.

### 3.7 Limitación de SonarQube Community

SonarQube Community no ejecuta el análisis de flujo de datos (taint analysis), que detecta inyecciones como SQL injection o XSS.
Para esta API el riesgo es bajo, porque no tiene base de datos ni genera HTML, pero en una aplicación con esas características haría falta una edición superior de SonarQube u otra herramienta SAST, por ejemplo CodeQL o Snyk Code.

## 4. Riesgos pendientes y recomendaciones

| # | Riesgo | Severidad | Recomendación |
| --- | --- | --- | --- |
| 1 | Imagen de Jenkins con 7 vulnerabilidades críticas y 55 altas heredadas de la imagen base (sección 3.6). | Alta | Reconstruir la imagen periódicamente, migrar a `lts-jdk21` y mantener Jenkins en la red interna. |
| 2 | 18 vulnerabilidades moderadas en dependencias de desarrollo (cadena de Jest: `glob`, `minimatch`, `babel-plugin-istanbul`). | Baja | Riesgo aceptado: solo se ejecutan en CI y en desarrollo, nunca en la imagen. Actualizar cuando Jest publique una versión que las resuelva sin cambios incompatibles. |
| 3 | La imagen de Jenkins descarga `kubectl` y SonarScanner sin verificar checksum ni firma. | Media | Verificar el SHA-256 publicado por cada proveedor en el `Dockerfile`, o usar imágenes oficiales fijadas por digest. |
| 4 | Jenkins corre como `root` y monta el socket de Docker del host. | Alta (en un servidor real) | Aceptable solo en laboratorio. En producción, usar agentes efímeros (por ejemplo, agentes de Kubernetes) y construir imágenes sin daemon, con Kaniko o BuildKit rootless. |
| 5 | SonarQube publica el puerto 9000 en todas las interfaces y arranca con `admin:admin` hasta que se ejecuta `jenkins/sonarqube-setup.sh`. | Media | Publicar solo en `127.0.0.1` y ejecutar el script inmediatamente después de levantar el servicio. |
| 6 | SonarQube usa la base de datos embebida (H2). | Baja | Solo para evaluación. En un entorno real, usar PostgreSQL con backups. |
| 7 | Las acciones de GitHub están fijadas por tag (`@v4`, `@v1.0.0`), no por SHA. | Media | Fijar por SHA de commit y actualizar con Dependabot, para que un tag movido no ejecute código distinto con acceso a `SNYK_TOKEN`. |
| 8 | El paso de Snyk falla en pull requests desde forks, porque GitHub no les entrega el secret `SNYK_TOKEN`. | Baja | Si el repositorio recibe contribuciones externas, ejecutar Snyk con `pull_request_target` de forma controlada, o solo en ramas internas. |
| 9 | El rol `jenkins-deployer` puede modificar Services y, con ello, cambiarlos a `NodePort` o `LoadBalancer`. | Baja | Restringir el tipo de Service con una política de admisión (por ejemplo, ValidatingAdmissionPolicy o Kyverno). |
| 10 | Algunas esperas en los scripts de soporte (`kubeconfig.sh`, `sonarqube-setup.sh`, `generate-traffic.sh`) no tienen límite de tiempo. | Baja | Agregar un timeout con un mensaje de error claro. |

## 5. Conclusión

Integrar el análisis en el pipeline cambió el momento en que se detectan los problemas.
Las 38 vulnerabilidades de la imagen, 2 de ellas críticas, aparecieron en el pull request, antes de llegar a `main`, y su corrección se verificó en el mismo flujo con un nuevo análisis.
El hallazgo más útil no estuvo en el código propio sino en lo que se hereda: la imagen base y las herramientas del runtime.
Por eso la medida más efectiva no fue parchear paquetes uno por uno, sino reducir la superficie de la imagen, quitando lo que no se necesita para ejecutar la aplicación.
