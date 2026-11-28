pipeline {
    agent any

    environment {
        // Cambiar por el usuario real de Docker Hub (o definirlo como variable global en Jenkins).
        DOCKERHUB_USER = '<TU_USUARIO_DOCKERHUB>'
        IMAGE_NAME     = "${DOCKERHUB_USER}/shopnova-api"
        K8S_NAMESPACE  = 'shopnova'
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
                // Node 20 viene instalado en la imagen de Jenkins (ver jenkins/Dockerfile).
                sh 'npm ci && npm test'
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
                // ENTREGA 2: reemplazar el echo por el despliegue real, por ejemplo:
                // withKubeConfig([credentialsId: 'kubeconfig']) {
                //     sh 'kubectl apply -f k8s/namespace.yaml'
                //     sh 'kubectl apply -n $K8S_NAMESPACE -f k8s/'
                //     sh 'kubectl set image deployment/shopnova-api shopnova-api=$IMAGE_NAME:$IMAGE_TAG -n $K8S_NAMESPACE'
                //     sh 'kubectl rollout status deployment/shopnova-api -n $K8S_NAMESPACE'
                // }
                echo 'Despliegue en Kubernetes deshabilitado: se activa en la Entrega 2.'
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
            echo "Pipeline OK: ${env.IMAGE_NAME}:${env.IMAGE_TAG} publicada."
        }
        failure {
            echo 'Pipeline falló. Revisa el log del stage en rojo.'
        }
    }
}
