# Build context must be the repository root.

FROM node:22-alpine@sha256:83d923b3c7447fd998cbada9d918d67f64efc7375a104f4ce681f0e8cd496400 AS deps
WORKDIR /app/tests
COPY tests/package.json tests/package-lock.json ./
RUN npm ci --ignore-scripts --no-audit --no-fund \
    && npm cache clean --force

FROM node:22-alpine@sha256:83d923b3c7447fd998cbada9d918d67f64efc7375a104f4ce681f0e8cd496400 AS runtime
ARG VCS_REF=unknown
LABEL org.opencontainers.image.title="Microshop test runner" \
      org.opencontainers.image.description="Internal Microshop integration test runner" \
      org.opencontainers.image.source="https://github.com/MomenLotfy/Micro-service-project-route" \
      org.opencontainers.image.revision="${VCS_REF}"

ENV NODE_ENV=test \
    NPM_CONFIG_UPDATE_NOTIFIER=false
WORKDIR /app

# Patch Alpine packages, then remove package managers; runtime needs Node only.
RUN apk upgrade --no-cache \
    && rm -rf /usr/local/lib/node_modules/npm \
           /usr/local/lib/node_modules/corepack \
    && rm -f /usr/local/bin/npm /usr/local/bin/npx /usr/local/bin/corepack \
             /usr/local/bin/yarn /usr/local/bin/yarnpkg

COPY --from=deps --chown=node:node /app/tests/node_modules ./tests/node_modules
COPY --chown=node:node tests/package.json ./tests/package.json
COPY --chown=node:node tests/e2e.test.js tests/ui.test.js ./tests/
COPY --chown=node:node scripts/test.sh ./scripts/test.sh

USER node
ENTRYPOINT ["/bin/sh", "./scripts/test.sh"]
