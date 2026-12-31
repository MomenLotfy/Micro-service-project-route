'use strict';

const port = Number(process.env.PORT || 8080);
const path = process.env.HEALTHCHECK_PATH || '/health';

fetch(`http://127.0.0.1:${port}${path}`, {
  signal: AbortSignal.timeout(2000),
})
  .then((response) => {
    process.exit(response.ok ? 0 : 1);
  })
  .catch(() => process.exit(1));
