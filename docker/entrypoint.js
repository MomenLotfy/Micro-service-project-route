'use strict';

const fs = require('node:fs');
const path = require('node:path');

function readSecretFile(file, label) {
  let value;
  try {
    value = fs.readFileSync(file, 'utf8');
  } catch (error) {
    throw new Error(`Cannot read ${label} secret file: ${error.message}`);
  }
  value = value.replace(/\r?\n$/, '');
  if (!value) throw new Error(`${label} secret file is empty`);
  return value;
}

function loadNamedSecret(name) {
  const file = process.env[`${name}_FILE`];
  if (!file) return;
  if (process.env[name]) {
    throw new Error(`${name} and ${name}_FILE are both set; choose one source`);
  }
  process.env[name] = readSecretFile(file, name);
  delete process.env[`${name}_FILE`];
}

for (const name of ['JWT_SECRET', 'INTERNAL_TOKEN', 'ADMIN_PASSWORD']) {
  loadNamedSecret(name);
}

if (!process.env.DATABASE_URL && process.env.DB_PASSWORD_FILE) {
  const required = ['DB_HOST', 'DB_NAME', 'DB_USER'];
  for (const name of required) {
    if (!process.env[name]) throw new Error(`${name} is required with DB_PASSWORD_FILE`);
  }
  const password = readSecretFile(process.env.DB_PASSWORD_FILE, 'DB_PASSWORD');
  const port = process.env.DB_PORT || '5432';
  process.env.DATABASE_URL =
    `postgres://${encodeURIComponent(process.env.DB_USER)}:` +
    `${encodeURIComponent(password)}@${process.env.DB_HOST}:${port}/` +
    `${encodeURIComponent(process.env.DB_NAME)}`;
}
delete process.env.DB_PASSWORD_FILE;

if (!process.env.REDIS_URL && process.env.REDIS_PASSWORD_FILE) {
  if (!process.env.REDIS_HOST) {
    throw new Error('REDIS_HOST is required with REDIS_PASSWORD_FILE');
  }
  const password = readSecretFile(process.env.REDIS_PASSWORD_FILE, 'REDIS_PASSWORD');
  const port = process.env.REDIS_PORT || '6379';
  process.env.REDIS_URL =
    `redis://:${encodeURIComponent(password)}@${process.env.REDIS_HOST}:${port}/0`;
}
delete process.env.REDIS_PASSWORD_FILE;

const requiredWhenFlagged = [
  ['REQUIRE_DATABASE_URL', 'DATABASE_URL'],
  ['REQUIRE_REDIS_URL', 'REDIS_URL'],
  ['REQUIRE_JWT_SECRET', 'JWT_SECRET'],
  ['REQUIRE_INTERNAL_TOKEN', 'INTERNAL_TOKEN'],
];
for (const [flag, name] of requiredWhenFlagged) {
  if (process.env[flag] === 'true' && !process.env[name]) {
    throw new Error(`${name} is required but was not supplied directly or by secret file`);
  }
  delete process.env[flag];
}

const target = process.argv[2] || '/app/src/index.js';
require(path.resolve(target));
