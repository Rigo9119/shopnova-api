# Jenkins local para ShopNova

Imagen basada en `jenkins/jenkins:lts-jdk17` con Docker CLI, Node 24, kubectl, SonarScanner CLI y los plugins del pipeline ya instalados (`jenkins/Dockerfile`).
El contenedor usa el daemon Docker del host a través del socket montado.
`docker-compose.yml` también levanta SonarQube Community en http://localhost:9000.

## 1. Levantar Jenkins

```bash
cd jenkins
docker compose up -d --build   # Jenkins + SonarQube
docker exec shopnova-jenkins cat /var/jenkins_home/secrets/initialAdminPassword
```

Abre http://localhost:8080, pega la contraseña inicial, elige **Install suggested plugins** y crea el usuario administrador.

## 2. Plugins necesarios

Ya vienen preinstalados en la imagen; si usas otro Jenkins, instálalos en *Manage Jenkins → Plugins*:

- Pipeline (`workflow-aggregator`)
- Git
- Credentials Binding
- Docker Pipeline
- Timestamper

kubectl y SonarScanner CLI van como binarios en la imagen; no requieren plugins.

## 3. Credencial de Docker Hub

1. En Docker Hub: *Account Settings → Personal access tokens → Generate new token* (permiso Read & Write).
2. En Jenkins: *Manage Jenkins → Credentials → System → Global credentials → Add Credentials*.
3. Tipo **Username with password**:
   - Username: tu usuario de Docker Hub
   - Password: el token generado
   - ID: `dockerhub-credentials`

## 4. SonarQube

```bash
./sonarqube-setup.sh
```

El script cambia la contraseña por defecto de `admin`, crea el proyecto `shopnova-api` y genera un token de análisis limitado a ese proyecto.
Los secretos quedan en `jenkins/.secrets/` (ignorado por git).

En Jenkins, crea una credencial **Secret text** con ID `sonarqube-token` y el contenido de `jenkins/.secrets/sonarqube-token`.
El stage "Análisis SonarQube" ejecuta `sonar-scanner` con `sonar.qualitygate.wait=true`, así que el build falla si no pasa el Quality Gate.

## 5. Acceso a Kubernetes

```bash
./kubeconfig.sh
```

Crea la ServiceAccount `jenkins-deployer` (`k8s/rbac-jenkins.yaml`), con permisos solo sobre Deployments, Services y Pods del namespace `shopnova`, y escribe `jenkins/jenkins.kubeconfig` (ignorado por git).

En Jenkins, crea una credencial **Secret file** con ID `kubeconfig` y sube ese archivo.

## 6. Crear el job

1. *New Item* → nombre `shopnova-api` → tipo **Pipeline**.
2. En *Pipeline*: Definition **Pipeline script from SCM**.
3. SCM **Git**, Repository URL `https://github.com/Rigo9119/shopnova-api.git`, rama `*/main`.
4. Script Path: `Jenkinsfile`.
5. Guarda y ejecuta **Build Now**.

## Detener

```bash
docker compose down        # conserva la configuración (volumen jenkins_home)
docker compose down -v     # borra todo
```

> El contenedor corre como `root` solo para simplificar el acceso al socket de Docker en un laboratorio local.
> No uses esta configuración en un servidor compartido.
