#!/usr/bin/env bash
set -euo pipefail

SRC="/etc/squid/custom/allowed-domains.txt"
DST="/run/squid/allowed-domains.txt"
BAK="/run/squid/allowed-domains.txt.bak"

if [ ! -f "${SRC}" ]; then
    echo "ERROR: Missing ${SRC}" >&2
    exit 1
fi

if [ -f "${DST}" ]; then
    cp "${DST}" "${BAK}"
fi

tr -d '\r' < "${SRC}" > "${DST}.tmp"
chown proxy:proxy "${DST}.tmp"
chmod 644 "${DST}.tmp"
mv "${DST}.tmp" "${DST}"

if ! squid -k parse -f /etc/squid/squid.conf >/dev/null 2>&1; then
    echo "ERROR: Invalid allowlist syntax in ${SRC}; restoring previous allowlist." >&2
    if [ -f "${BAK}" ]; then
        mv "${BAK}" "${DST}"
    fi
    exit 1
fi

rm -f "${BAK}"
squid -k reconfigure
echo "Validated and reloaded Squid allowlist from ${SRC}."
