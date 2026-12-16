#!/usr/bin/env bash
set -euo pipefail

SRC="/etc/squid/custom/allowed-domains.txt"
DST="/run/squid/allowed-domains.txt"

if [ ! -f "${SRC}" ]; then
    echo "ERROR: Missing ${SRC}. Copy it with 'podman cp ./proxy-config/allowed-domains.txt <proxy>:/etc/squid/custom/allowed-domains.txt' or mount /etc/squid/custom:ro." >&2
    exit 1
fi

mkdir -p /run/squid /var/log/squid
rm -f /run/squid/squid.pid
tr -d '\r' < "${SRC}" > "${DST}"
chmod 644 "${DST}"
touch /var/log/squid/access.log /var/log/squid/cache.log
chown -R proxy:proxy /run/squid /var/log/squid

# Forward SSH from host (published port 2222 on proxy) to isolated agent-box:22
SSH_TARGET_HOST="${SSH_TARGET_HOST:-agent-box}"
SSH_TARGET_PORT="${SSH_TARGET_PORT:-22}"
socat TCP-LISTEN:2222,fork,reuseaddr "TCP:${SSH_TARGET_HOST}:${SSH_TARGET_PORT}" &

# Stream Squid logs to container stdout/stderr for `podman logs agent-proxy`
tail -n 0 -F /var/log/squid/access.log /var/log/squid/cache.log &

exec squid -N -f /etc/squid/squid.conf
