# Jenkins LTS con Docker CLI, Node 20, kubectl y SonarScanner para ejecutar el Jenkinsfile de ShopNova.
FROM jenkins/jenkins:lts-jdk17

ARG TARGETARCH
ARG KUBECTL_VERSION=v1.36.5
ARG SONAR_SCANNER_VERSION=8.5.0.16571

USER root

# Docker CLI: el daemon es el del host, accesible vía el socket montado en docker-compose.yml.
COPY --from=docker:27-cli /usr/local/bin/docker /usr/local/bin/docker
COPY --from=docker/buildx-bin:0.38.2 /buildx /usr/libexec/docker/cli-plugins/docker-buildx

# Node 20 + npm copiados desde la imagen oficial (misma versión que usa la app).
COPY --from=node:20-bookworm-slim /usr/local/bin/node /usr/local/bin/node
COPY --from=node:20-bookworm-slim /usr/local/lib/node_modules /usr/local/lib/node_modules
RUN ln -s /usr/local/lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm

# kubectl (misma versión menor que el clúster) y SonarScanner CLI (usa el Java 17 de la imagen).
RUN apt-get update && apt-get install -y --no-install-recommends unzip && rm -rf /var/lib/apt/lists/* \
    && curl -fsSLo /usr/local/bin/kubectl "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/${TARGETARCH}/kubectl" \
    && chmod +x /usr/local/bin/kubectl \
    && curl -fsSLo /tmp/sonar-scanner.zip "https://binaries.sonarsource.com/Distribution/sonar-scanner-cli/sonar-scanner-cli-${SONAR_SCANNER_VERSION}.zip" \
    && unzip -q /tmp/sonar-scanner.zip -d /opt \
    && mv "/opt/sonar-scanner-${SONAR_SCANNER_VERSION}" /opt/sonar-scanner \
    && ln -s /opt/sonar-scanner/bin/sonar-scanner /usr/local/bin/sonar-scanner \
    && rm /tmp/sonar-scanner.zip

RUN node --version && npm --version && docker --version && docker buildx version \
    && kubectl version --client && sonar-scanner --version

RUN jenkins-plugin-cli --plugins \
    workflow-aggregator \
    git \
    credentials-binding \
    docker-workflow \
    timestamper \
    sonar
