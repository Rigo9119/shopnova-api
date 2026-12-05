pipeline {
    agent any

    environment {
        // Cambiar por el usuario real de Docker Hub (o definirlo como variable global en Jenkins).
        DOCKERHUB_USER = 'rinzler4791'
        IMAGE_NAME     = "${DOCKERHUB_USER}/shopnova-api"
        K8S_NAMESPACE  = 'shopnova'
        // Nombre del contenedor de SonarQube en la red de jenkins/docker-compose.yml.
        SONAR_HOST_URL = 'http://shopnova-sonarqube:9000'
    }

    options {
        timestamps()
        disableConcurrentBuilds()
        buildDiscarder(logRotator(numToKeepStr: '10'))
    }

    stages {
        stage('Clonar repositorio') {
            steps {
                checkout scm
                script {
                    env.GIT_SHORT = sh(script: 'git rev-parse --short HEAD', returnStdout: true).trim()
                    env.IMAGE_TAG = "${env.BUILD_NUMBER}-${env.GIT_SHORT}"
                }
                echo "Commit: ${env.GIT_SHORT} - Tag de imagen: ${env.IMAGE_TAG}"
            }
        }

        stage('Instalar dependencias y pruebas') {
            steps {
                // Node 24 viene instalado en la imagen de Jenkins (ver jenkins/Dockerfile).
                // La cobertura (coverage/lcov.info) la consume SonarQube en el siguiente stage.
                sh 'npm ci && npm test -- --coverage'
            }
        }

        stage('Análisis SonarQube') {
            steps {
                // sonar.qualitygate.wait hace que el scanner espere el Quality Gate y falle el build si no pasa.
                withCredentials([string(credentialsId: 'sonarqube-token', variable: 'SONAR_TOKEN')]) {
                    sh '''
                        sonar-scanner \
                            -Dsonar.host.url="$SONAR_HOST_URL" \
                            -Dsonar.qualitygate.wait=true \
                            -Dsonar.qualitygate.timeout=300
                    '''
                }
            }
        }

        stage('Construir imagen Docker') {
            steps {
                sh '''
                    docker build \
                        -t "$IMAGE_NAME:$IMAGE_TAG" \
                        -t "$IMAGE_NAME:latest" .
                '''
            }
        }

        stage('Publicar imagen en Docker Hub') {
            steps {
                withCredentials([usernamePassword(
                    credentialsId: 'dockerhub-credentials',
                    usernameVariable: 'DOCKERHUB_USERNAME',
                    passwordVariable: 'DOCKERHUB_TOKEN'
                )]) {
                    sh '''
                        echo "$DOCKERHUB_TOKEN" | docker login -u "$DOCKERHUB_USERNAME" --password-stdin
                        docker push "$IMAGE_NAME:$IMAGE_TAG"
                        docker push "$IMAGE_NAME:latest"
                        docker logout
                    '''
                }
            }
        }

        stage('Desplegar en Kubernetes') {
            steps {
                // kubeconfig de la ServiceAccount jenkins-deployer (k8s/rbac-jenkins.yaml), con permisos solo en el namespace shopnova.
                withCredentials([file(credentialsId: 'kubeconfig', variable: 'KUBECONFIG')]) {
                    sh '''
                        kubectl apply -f k8s/service.yaml
                        sed "s|image: .*/shopnova-api:.*|image: $IMAGE_NAME:$IMAGE_TAG|" k8s/deployment.yaml > deployment.rendered.yaml
                        grep -q "image: $IMAGE_NAME:$IMAGE_TAG" deployment.rendered.yaml || { echo "No se pudo fijar la imagen en el manifiesto"; exit 1; }
                        kubectl apply -f deployment.rendered.yaml
                        # Si el rollout no queda sano, vuelve a la versión anterior y falla el build.
                        kubectl -n "$K8S_NAMESPACE" rollout status deployment/shopnova-api --timeout=120s || {
                            kubectl -n "$K8S_NAMESPACE" rollout undo deployment/shopnova-api
                            exit 1
                        }
                        kubectl -n "$K8S_NAMESPACE" get pods -l app=shopnova-api -o wide
                    '''
                }
            }
        }
    }

    post {
        always {
            // Limpia las imágenes locales para no llenar el disco del agente.
            sh '''
                docker rmi "$IMAGE_NAME:$IMAGE_TAG" "$IMAGE_NAME:latest" || true
                docker image prune -f || true
            '''
        }
        success {
            echo "Pipeline OK: ${env.IMAGE_NAME}:${env.IMAGE_TAG} publicada y desplegada."
        }
        failure {
            echo 'Pipeline falló. Revisa el log del stage en rojo.'
        }
    }
}
