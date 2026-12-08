#!/usr/bin/env bash
set -euo pipefail

AGENT_USER="${AGENT_USER:-agent}"
AGENT_HOME="$(getent passwd "${AGENT_USER}" | cut -d: -f6)"

ensure_agent_dirs() {
    mkdir -p \
        "${AGENT_HOME}/workspace" \
        "${AGENT_HOME}/.ssh" \
        "${AGENT_HOME}/.npm-global/bin" \
        "${AGENT_HOME}/.cache/huggingface" \
        "${AGENT_HOME}/.cache/uv" \
        "${AGENT_HOME}/.cache/rattler" \
        "${AGENT_HOME}/.cache/triton" \
        "${AGENT_HOME}/.cache/torchinductor"
}

install_authorized_keys() {
    local dst="${AGENT_HOME}/.ssh/authorized_keys"
    if [ -f /run/authorized_keys ]; then
        tr -d '\r' < /run/authorized_keys > "${dst}"
    elif [ -f /run/secrets/authorized_keys ]; then
        tr -d '\r' < /run/secrets/authorized_keys > "${dst}"
    elif [ -n "${AUTHORIZED_KEY:-}" ]; then
        printf '%s\n' "${AUTHORIZED_KEY}" | tr -d '\r' > "${dst}"
    elif [ ! -f "${dst}" ]; then
        echo "ERROR: No SSH public key provided. Pass --secret <name>,target=authorized_keys, mount /run/authorized_keys, or set AUTHORIZED_KEY." >&2
        exit 1
    fi
}

if [ "$(id -u)" -ne 0 ]; then
    # =========================================================================
    # Level 2 Hardened Mode: container runs directly as non-root AGENT_USER,
    # --cap-drop=ALL, --security-opt=no-new-privileges=true, --read-only rootfs.
    # Start an unprivileged sshd on port 2222 using writable --tmpfs /run/sshd,
    # an ephemeral RAM-only Ed25519 host key (unless PERSIST_HOST_KEY=1), and
    # immutable /run/secrets/authorized_keys whenever available.
    # =========================================================================
    if ! ensure_agent_dirs 2>/dev/null; then
        echo "ERROR: Cannot initialize ${AGENT_HOME} directories as UID $(id -u)." >&2
        echo "If this Named Volume was imported from a backup or previously used with different ownership, fix it once:" >&2
        echo "  podman run --rm --entrypoint \"\" --user 0 -v <volume>:/home/${AGENT_USER} localhost/agent-sandbox:latest chown -R ${AGENT_USER}:${AGENT_USER} /home/${AGENT_USER}" >&2
        exit 1
    fi

    mkdir -p /run/sshd
    chmod 700 /run/sshd

    AUTH_KEYS_FILE=""
    if [ -n "$(find /run -maxdepth 0 -perm /022 2>/dev/null || true)" ]; then
        # Fallback if container was started manually with world-writable /run (mode 1777), which OpenSSH StrictModes rejects
        install_authorized_keys
        chmod 700 "${AGENT_HOME}/.ssh"
        chmod 600 "${AGENT_HOME}/.ssh/authorized_keys"
        AUTH_KEYS_FILE="${AGENT_HOME}/.ssh/authorized_keys"
    elif [ -f /run/secrets/authorized_keys ] && ! grep -q $'\r' /run/secrets/authorized_keys; then
        # Read-only Podman secret owned by root (0444): satisfies sshd StrictModes and cannot be modified by agent
        AUTH_KEYS_FILE="/run/secrets/authorized_keys"
    elif [ -f /run/secrets/authorized_keys ]; then
        tr -d '\r' < /run/secrets/authorized_keys > /run/sshd/authorized_keys
        chmod 400 /run/sshd/authorized_keys
        AUTH_KEYS_FILE="/run/sshd/authorized_keys"
    elif [ -f /run/authorized_keys ]; then
        tr -d '\r' < /run/authorized_keys > /run/sshd/authorized_keys
        chmod 400 /run/sshd/authorized_keys
        AUTH_KEYS_FILE="/run/sshd/authorized_keys"
    elif [ -n "${AUTHORIZED_KEY:-}" ]; then
        printf '%s\n' "${AUTHORIZED_KEY}" | tr -d '\r' > /run/sshd/authorized_keys
        chmod 400 /run/sshd/authorized_keys
        AUTH_KEYS_FILE="/run/sshd/authorized_keys"
    elif [ -f "${AGENT_HOME}/.ssh/authorized_keys" ]; then
        chmod 700 "${AGENT_HOME}/.ssh"
        chmod 600 "${AGENT_HOME}/.ssh/authorized_keys"
        AUTH_KEYS_FILE="${AGENT_HOME}/.ssh/authorized_keys"
    else
        echo "ERROR: No SSH public key provided. Pass --secret <name>,target=authorized_keys,mode=0444, mount /run/authorized_keys, or set AUTHORIZED_KEY." >&2
        exit 1
    fi

    if [ "${PERSIST_HOST_KEY:-0}" = "1" ]; then
        mkdir -p "${AGENT_HOME}/.ssh"
        chmod 700 "${AGENT_HOME}/.ssh"
        HOST_KEY_FILE="${AGENT_HOME}/.ssh/host_ed25519_key"
        if [ ! -f "${HOST_KEY_FILE}" ]; then
            ssh-keygen -q -t ed25519 -N "" -f "${HOST_KEY_FILE}"
        fi
        chmod 600 "${HOST_KEY_FILE}"
    else
        HOST_KEY_FILE="/run/sshd/ssh_host_ed25519_key"
        rm -f "${HOST_KEY_FILE}" "${HOST_KEY_FILE}.pub"
        ssh-keygen -q -t ed25519 -N "" -f "${HOST_KEY_FILE}"
        chmod 600 "${HOST_KEY_FILE}"
    fi

    SETENV_LINE="LANG=C.UTF-8 PATH=/home/${AGENT_USER}/.local/bin:/home/${AGENT_USER}/.npm-global/bin:/home/${AGENT_USER}/.pixi/bin:/home/${AGENT_USER}/.cargo/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin NPM_CONFIG_PREFIX=/home/${AGENT_USER}/.npm-global UV_LINK_MODE=copy UV_CACHE_DIR=/home/${AGENT_USER}/.cache/uv UV_PYTHON_INSTALL_DIR=/home/${AGENT_USER}/.local/share/uv/python PIXI_HOME=/home/${AGENT_USER}/.pixi RATTLER_CACHE_DIR=/home/${AGENT_USER}/.cache/rattler CARGO_HOME=/home/${AGENT_USER}/.cargo HF_HOME=/home/${AGENT_USER}/.cache/huggingface TRITON_CACHE_DIR=/home/${AGENT_USER}/.cache/triton TORCHINDUCTOR_CACHE_DIR=/home/${AGENT_USER}/.cache/torchinductor FASTMCP_SHOW_SERVER_BANNER=0"
    if [ -n "${SANDBOX_PROXY:-}" ]; then
        NO_PROXY_VAL="${SANDBOX_NO_PROXY:-localhost,127.0.0.1,::1}"
        SETENV_LINE="${SETENV_LINE} http_proxy=${SANDBOX_PROXY} https_proxy=${SANDBOX_PROXY} HTTP_PROXY=${SANDBOX_PROXY} HTTPS_PROXY=${SANDBOX_PROXY} no_proxy=${NO_PROXY_VAL} NO_PROXY=${NO_PROXY_VAL} NODE_USE_ENV_PROXY=1"
    fi

    cat <<EOF > /run/sshd/sshd_config
Port 2222
ListenAddress 0.0.0.0
HostKey ${HOST_KEY_FILE}
PidFile /run/sshd/sshd.pid
UsePAM no
PrintLastLog no
PrintMotd no
PasswordAuthentication no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
PermitRootLogin no
AllowUsers ${AGENT_USER}
AllowAgentForwarding no
AllowTcpForwarding yes
AllowStreamLocalForwarding yes
GatewayPorts no
X11Forwarding no
StrictModes yes
AuthorizedKeysFile ${AUTH_KEYS_FILE}
PermitUserEnvironment no
SetEnv ${SETENV_LINE}
Subsystem sftp internal-sftp
EOF
    chmod 600 /run/sshd/sshd_config

    exec /usr/sbin/sshd -f /run/sshd/sshd_config -D -e
fi

# =============================================================================
# Level 1 Standard Mode: root-launched sshd on port 22 (with in-container sudo)
# =============================================================================
ensure_agent_dirs

if ! ls /etc/ssh/ssh_host_*_key >/dev/null 2>&1; then
    ssh-keygen -A
fi

chown "${AGENT_USER}:${AGENT_USER}" \
    "${AGENT_HOME}" \
    "${AGENT_HOME}/workspace" \
    "${AGENT_HOME}/.npm-global" \
    "${AGENT_HOME}/.npm-global/bin" \
    "${AGENT_HOME}/.cache" \
    "${AGENT_HOME}/.cache/huggingface" \
    "${AGENT_HOME}/.cache/uv" \
    "${AGENT_HOME}/.cache/rattler" \
    "${AGENT_HOME}/.cache/triton" \
    "${AGENT_HOME}/.cache/torchinductor"
chmod 755 "${AGENT_HOME}"

install_authorized_keys
chown -R "${AGENT_USER}:${AGENT_USER}" "${AGENT_HOME}/.ssh"
chmod 700 "${AGENT_HOME}/.ssh"
chmod 600 "${AGENT_HOME}/.ssh/authorized_keys"

mkdir -p /run/sshd
chmod 0755 /run/sshd

# Configure or clear egress proxy for SSH shells, Node.js, sudo, and apt (preserve existing /etc/environment entries)
touch /etc/environment
sed -i '/^\(http_proxy\|https_proxy\|HTTP_PROXY\|HTTPS_PROXY\|no_proxy\|NO_PROXY\|NODE_USE_ENV_PROXY\)=/d' /etc/environment
if [ -n "${SANDBOX_PROXY:-}" ]; then
    NO_PROXY_VAL="${SANDBOX_NO_PROXY:-localhost,127.0.0.1,::1}"
    cat <<EOF >> /etc/environment
http_proxy=${SANDBOX_PROXY}
https_proxy=${SANDBOX_PROXY}
HTTP_PROXY=${SANDBOX_PROXY}
HTTPS_PROXY=${SANDBOX_PROXY}
no_proxy=${NO_PROXY_VAL}
NO_PROXY=${NO_PROXY_VAL}
NODE_USE_ENV_PROXY=1
EOF
    cat <<EOF > /etc/profile.d/sandbox-proxy.sh
export http_proxy="${SANDBOX_PROXY}"
export https_proxy="${SANDBOX_PROXY}"
export HTTP_PROXY="${SANDBOX_PROXY}"
export HTTPS_PROXY="${SANDBOX_PROXY}"
export no_proxy="${NO_PROXY_VAL}"
export NO_PROXY="${NO_PROXY_VAL}"
export NODE_USE_ENV_PROXY="1"
EOF
    chmod 644 /etc/profile.d/sandbox-proxy.sh
    cat <<EOF > /etc/apt/apt.conf.d/99sandbox-proxy
Acquire::http::Proxy "${SANDBOX_PROXY}";
Acquire::https::Proxy "${SANDBOX_PROXY}";
EOF
    cat <<'EOF' > /etc/sudoers.d/99-proxy-env
Defaults env_keep += "http_proxy https_proxy HTTP_PROXY HTTPS_PROXY no_proxy NO_PROXY NODE_USE_ENV_PROXY"
EOF
    chmod 0440 /etc/sudoers.d/99-proxy-env
else
    rm -f /etc/profile.d/sandbox-proxy.sh /etc/apt/apt.conf.d/99sandbox-proxy /etc/sudoers.d/99-proxy-env
fi

exec /usr/sbin/sshd -D -e
