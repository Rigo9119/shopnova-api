# Jenkins local para ShopNova

Imagen basada en `jenkins/jenkins:lts-jdk17` con Docker CLI, Node 20 y los plugins del pipeline ya instalados (`jenkins/Dockerfile`).
El contenedor usa el daemon Docker del host a través del socket montado.

## 1. Levantar Jenkins

```bash
cd jenkins
docker compose up -d --build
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

## 3. Credencial de Docker Hub

1. En Docker Hub: *Account Settings → Personal access tokens → Generate new token* (permiso Read & Write).
2. En Jenkins: *Manage Jenkins → Credentials → System → Global credentials → Add Credentials*.
3. Tipo **Username with password**:
   - Username: tu usuario de Docker Hub
   - Password: el token generado
   - ID: `dockerhub-credentials`

## 4. Crear el job

1. *New Item* → nombre `shopnova-api` → tipo **Pipeline**.
2. En *Pipeline*: Definition **Pipeline script from SCM**.
3. SCM **Git**, Repository URL `https://github.com/<TU_USUARIO_GITHUB>/shopnova-api.git`, rama `*/main`.
4. Script Path: `Jenkinsfile`.
5. Guarda y ejecuta **Build Now**.

Antes del primer build, reemplaza `<TU_USUARIO_DOCKERHUB>` en el `Jenkinsfile` (variable `DOCKERHUB_USER`).

## Detener

```bash
docker compose down        # conserva la configuración (volumen jenkins_home)
docker compose down -v     # borra todo
```

> El contenedor corre como `root` solo para simplificar el acceso al socket de Docker en un laboratorio local.
> No uses esta configuración en un servidor compartido.
