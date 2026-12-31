#!/bin/sh
# Build the Redis configuration in tmpfs so the password is not present in
# the image, Compose environment, or Redis process arguments.
set -eu

password="$(cat /run/secrets/redis_password)"
umask 077
cat > /tmp/redis.conf <<EOF
bind 0.0.0.0
protected-mode yes
port 6379
daemonize no
supervised no
dir /data
dbfilename dump.rdb
appendonly yes
appendfilename "appendonly.aof"
appendfsync everysec
save 60 1
maxmemory 192mb
maxmemory-policy noeviction
requirepass $password
rename-command FLUSHALL ""
rename-command FLUSHDB ""
rename-command CONFIG ""
rename-command DEBUG ""
rename-command SHUTDOWN ""
EOF
chmod 600 /tmp/redis.conf

if [ "$(id -u)" = "0" ]; then
  chown redis:redis /data /tmp/redis.conf
  exec su-exec redis redis-server /tmp/redis.conf
fi

exec redis-server /tmp/redis.conf
