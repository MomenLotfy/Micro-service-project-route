# Build context must be the repository root so the shared secret-file
# entrypoint and, for the gateway, the frontend can be copied explicitly.

FROM node:22-alpine@sha256:83d923b3c7447fd998cbada9d918d67f64efc7375a104f4ce681f0e8cd496400 AS deps
WORKDIR /app
COPY services/notification-service/package.json services/notification-service/package-lock.json ./
RUN npm ci --omit=dev --ignore-scripts --no-audit --no-fund \
    && npm cache clean --force

FROM node:22-alpine@sha256:83d923b3c7447fd998cbada9d918d67f64efc7375a104f4ce681f0e8cd496400 AS runtime
ARG VCS_REF=unknown
LABEL org.opencontainers.image.title="Microshop notification-service" \
      org.opencontainers.image.description="Microshop notification-service service" \
      org.opencontainers.image.source="https://github.com/MomenLotfy/Micro-service-project-route" \
      org.opencontainers.image.revision="${VCS_REF}"

ENV NODE_ENV=production \
    PORT=3004 \
    NPM_CONFIG_UPDATE_NOTIFIER=false
WORKDIR /app

# Patch Alpine packages, then remove package managers; runtime needs Node only.
RUN apk upgrade --no-cache \
    && rm -rf /usr/local/lib/node_modules/npm \
           /usr/local/lib/node_modules/corepack \
    && rm -f /usr/local/bin/npm /usr/local/bin/npx /usr/local/bin/corepack \
             /usr/local/bin/yarn /usr/local/bin/yarnpkg

COPY --from=deps --chown=node:node /app/node_modules ./node_modules
COPY --chown=node:node services/notification-service/package.json ./package.json
COPY --chown=node:node services/notification-service/src ./src
COPY --chown=node:node docker/entrypoint.js docker/healthcheck.js /usr/local/lib/microshop/

USER node
EXPOSE 3004
HEALTHCHECK --interval=15s --timeout=3s --start-period=20s --retries=3 \
  CMD ["node", "/usr/local/lib/microshop/healthcheck.js"]
ENTRYPOINT ["node", "/usr/local/lib/microshop/entrypoint.js"]
CMD ["/app/src/index.js"]
