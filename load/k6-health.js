import http from 'k6/http';
import { check, sleep } from 'k6';

const baseUrl = __ENV.BASE_URL || 'https://127.0.0.1:18443';
const hostHeader = __ENV.HOST_HEADER || 'microshop.local';

export const options = {
  insecureSkipTLSVerify: true,
  stages: [
    { duration: '30s', target: 5 },
    { duration: '60s', target: 15 },
    { duration: '30s', target: 0 },
  ],
  thresholds: {
    http_req_failed: ['rate<0.01'],
    http_req_duration: ['p(95)<1000', 'p(99)<2000'],
    checks: ['rate>0.99'],
  },
};

export default function () {
  const response = http.get(`${baseUrl}/api/health`, {
    headers: { Host: hostHeader },
    tags: { endpoint: 'health' },
  });

  check(response, {
    'status is 200': (r) => r.status === 200,
    'health status is ok': (r) => {
      try {
        return r.json('status') === 'ok';
      } catch (_) {
        return false;
      }
    },
  });

  sleep(1);
}
