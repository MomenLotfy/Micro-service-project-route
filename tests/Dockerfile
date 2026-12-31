# Build context must be the repository root.

FROM node:22-alpine@sha256:1314fb30ec37592d5845e5a160d522c0e680972aa534549940b8d73bde88481a AS deps
WORKDIR /app/tests
COPY tests/package.json tests/package-lock.json ./
RUN npm ci --ignore-scripts --no-audit --no-fund \
    && npm cache clean --force

FROM node:22-alpine@sha256:1314fb30ec37592d5845e5a160d522c0e680972aa534549940b8d73bde88481a AS runtime
ARG VCS_REF=unknown
LABEL org.opencontainers.image.title="Microshop test runner" \
      org.opencontainers.image.description="Internal Microshop integration test runner" \
      org.opencontainers.image.source="https://github.com/MomenLotfy/Micro-service-project-route" \
      org.opencontainers.image.revision="${VCS_REF}"

ENV NODE_ENV=test \
    NPM_CONFIG_UPDATE_NOTIFIER=false
WORKDIR /app

RUN rm -rf /usr/local/lib/node_modules/npm \
           /usr/local/lib/node_modules/corepack \
    && rm -f /usr/local/bin/npm /usr/local/bin/npx /usr/local/bin/corepack \
             /usr/local/bin/yarn /usr/local/bin/yarnpkg

COPY --from=deps --chown=node:node /app/tests/node_modules ./tests/node_modules
COPY --chown=node:node tests/package.json ./tests/package.json
COPY --chown=node:node tests/e2e.test.js tests/ui.test.js ./tests/
COPY --chown=node:node scripts/test.sh ./scripts/test.sh

USER node
ENTRYPOINT ["/bin/sh", "./scripts/test.sh"]
