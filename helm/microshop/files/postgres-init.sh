#!/bin/sh
# Runs only when Postgres initializes an empty data volume.
# Each service receives its own login role and owns only its own database.
set -eu

create_service_database() {
  role="$1"
  database="$2"
  secret_file="$3"
  password="$(cat "$secret_file")"

  SERVICE_DB_PASSWORD="$password" psql -v ON_ERROR_STOP=1 \
    --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" \
    -v role="$role" -v database="$database" <<'SQL'
\getenv password SERVICE_DB_PASSWORD
SELECT format('CREATE ROLE %I LOGIN PASSWORD %L', :'role', :'password')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = :'role') \gexec
SELECT format('ALTER ROLE %I WITH LOGIN PASSWORD %L', :'role', :'password') \gexec
SELECT format('CREATE DATABASE %I OWNER %I', :'database', :'role')
WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = :'database') \gexec
SELECT format('ALTER DATABASE %I OWNER TO %I', :'database', :'role') \gexec
SELECT format('REVOKE ALL ON DATABASE %I FROM PUBLIC', :'database') \gexec
SELECT format('GRANT CONNECT, TEMPORARY ON DATABASE %I TO %I', :'database', :'role') \gexec
SQL
}

create_service_database user_service users_db /run/secrets/user_db_password
create_service_database product_service products_db /run/secrets/product_db_password
create_service_database order_service orders_db /run/secrets/order_db_password
create_service_database notification_service notifications_db /run/secrets/notification_db_password
