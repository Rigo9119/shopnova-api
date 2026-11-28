# Jenkins LTS con Docker CLI y Node 20 para ejecutar el Jenkinsfile de ShopNova.
FROM jenkins/jenkins:lts-jdk17

USER root

# Docker CLI: el daemon es el del host, accesible vía el socket montado en docker-compose.yml.
COPY --from=docker:27-cli /usr/local/bin/docker /usr/local/bin/docker

# Node 20 + npm copiados desde la imagen oficial (misma versión que usa la app).
COPY --from=node:20-bookworm-slim /usr/local/bin/node /usr/local/bin/node
COPY --from=node:20-bookworm-slim /usr/local/lib/node_modules /usr/local/lib/node_modules
RUN ln -s /usr/local/lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
    && node --version && npm --version && docker --version

RUN jenkins-plugin-cli --plugins \
    workflow-aggregator \
    git \
    credentials-binding \
    docker-workflow \
    timestamper
