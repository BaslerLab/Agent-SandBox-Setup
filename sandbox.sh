#!/usr/bin/env bash
# Helper to build, start, stop, reset, update, inspect, check, audit, or export
# the isolated Podman sandbox on Ubuntu WSL2 or Native Linux.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

BOX_NAME="${BOX_NAME:-WSL2-Podman-Box}"
if [ "${BOX_NAME}" = "WSL2-Podman-Box" ]; then
    PROXY_NAME="${PROXY_NAME:-WSL2-Podman-Proxy}"
    NET_NAME="${NET_NAME:-wsl2-podman-net}"
else
    PROXY_NAME="${PROXY_NAME:-${BOX_NAME}-Proxy}"
    NET_NAME="${NET_NAME:-${BOX_NAME,,}-net}"
fi
HOME_VOL="${HOME_VOL:-wsl2-podman-home}"
SECRET_NAME="${SECRET_NAME:-wsl2_podman_box_pubkey}"
AGENT_USER="${AGENT_USER:-agent}"
AGENT_UID="${AGENT_UID:-1000}"
IMAGE_NAME="${IMAGE_NAME:-localhost/agent-sandbox:latest}"
PROXY_IMAGE="${PROXY_IMAGE:-localhost/agent-proxy:latest}"
PROXY_PROFILES="${PROXY_PROFILES:-}"  # Optional comma-separated profile names in proxy-config/profiles/ (e.g. core,bio,ml,agents or all)
SSH_PORT="${SSH_PORT:-2222}"
USE_GPU="${USE_GPU:-auto}"    # auto = attach GPU if CDI spec exists, 1 = require GPU, 0 = CPU-only
HARDENED="${HARDENED:-0}"     # 0 = Level 1 Standard (sudo in box), 1 = Level 2 Hardened (non-root sshd, cap-drop=ALL, read-only rootfs)
USE_PROXY="${USE_PROXY:-0}"   # 1 = --internal net + Squid allowlist proxy, 0 = direct net
OFFLINE="${OFFLINE:-0}"       # 1 = --network none (Level 3 Air-Gapped; disables SSH port, use podman exec)
IO_DIR="${IO_DIR:-}"          # Optional host dir with input/ (:ro) and output/ (:rw)
SHM_SIZE="${SHM_SIZE:-2g}"
PIDS_LIMIT="${PIDS_LIMIT:-1024}"
MEM_LIMIT="${MEM_LIMIT:-}"    # e.g. 16g (defaults to 16g when HARDENED=1)
CPU_LIMIT="${CPU_LIMIT:-}"    # e.g. 4   (defaults to 4 when HARDENED=1)

cmd="${1:-help}"

get_box_ssh_port() {
    if [ "${HARDENED}" = "1" ]; then
        echo "2222"
    else
        echo "22"
    fi
}

has_nvidia_cdi() {
    [ -f /etc/cdi/nvidia.yaml ] || [ -f "${HOME}/.config/cdi/nvidia.yaml" ]
}

should_use_gpu() {
    case "${USE_GPU}" in
        0|false|no|off)
            return 1
            ;;
        1|true|yes|on)
            if ! has_nvidia_cdi; then
                echo "ERROR: USE_GPU=${USE_GPU} requested, but no NVIDIA CDI spec found (/etc/cdi/nvidia.yaml)." >&2
                echo "Run Step 2 CDI setup or launch CPU-only with USE_GPU=0 ./sandbox.sh start" >&2
                exit 1
            fi
            return 0
            ;;
        auto|"")
            if has_nvidia_cdi; then
                echo "[INFO] NVIDIA CDI spec detected — GPU passthrough enabled."
                return 0
            else
                echo "[INFO] No NVIDIA CDI spec detected — launching CPU-only (set USE_GPU=1 after CDI setup)."
                return 1
            fi
            ;;
        *)
            echo "ERROR: Invalid USE_GPU='${USE_GPU}' (expected auto, 1, or 0)." >&2
            exit 1
            ;;
    esac
}

build_allowlist_file() {
    if [ -z "${PROXY_PROFILES}" ]; then
        printf '%s\n' "${SCRIPT_DIR}/proxy-config/allowed-domains.txt"
        return 0
    fi

    local profiles="${PROXY_PROFILES,,}"
    if [ "${profiles}" = "all" ]; then
        profiles="core,bio,ml,agents,rust"
    fi

    local tmp_file
    tmp_file="$(mktemp /tmp/sandbox-allowlist.XXXXXX)"
    local p pfile
    IFS=',' read -ra _plist <<< "${profiles}"
    for p in "${_plist[@]}"; do
        p="${p//[[:space:]]/}"
        [ -z "${p}" ] && continue
        pfile="${SCRIPT_DIR}/proxy-config/profiles/${p}.txt"
        if [ ! -f "${pfile}" ]; then
            rm -f "${tmp_file}"
            echo "ERROR: Unknown proxy profile '${p}' (expected file in ${SCRIPT_DIR}/proxy-config/profiles/; available: core, bio, ml, agents, rust, all)." >&2
            exit 1
        fi
        cat "${pfile}" >> "${tmp_file}"
        printf '\n' >> "${tmp_file}"
    done

    local dedup_file
    dedup_file="$(mktemp /tmp/sandbox-allowlist-dedup.XXXXXX)"
    awk '!/^[[:space:]]*(#|$)/ { gsub(/\r/, ""); gsub(/^[[:space:]]+|[[:space:]]+$/, ""); if (!seen[$0]++) print $0 }' "${tmp_file}" > "${dedup_file}"
    rm -f "${tmp_file}"
    printf '%s\n' "${dedup_file}"
}

reload_proxy() {
    if ! podman container exists "${PROXY_NAME}" >/dev/null 2>&1; then
        echo "ERROR: Proxy container '${PROXY_NAME}' does not exist. Start Proxy mode first with USE_PROXY=1 ./sandbox.sh start." >&2
        exit 1
    fi
    local allow_file is_temp=0
    allow_file="$(build_allowlist_file)"
    [ -n "${PROXY_PROFILES}" ] && is_temp=1
    podman cp "${allow_file}" "${PROXY_NAME}:/etc/squid/custom/allowed-domains.txt"
    [ "${is_temp}" -eq 1 ] && rm -f "${allow_file}"
    podman exec "${PROXY_NAME}" reload-allowlist.sh
    echo "Reloaded Squid allowlist in ${PROXY_NAME}${PROXY_PROFILES:+ (profiles: ${PROXY_PROFILES})}."
}

start_proxy() {
    local box_ssh_port
    box_ssh_port="$(get_box_ssh_port)"

    if ! podman network exists "${NET_NAME}" >/dev/null 2>&1; then
        podman network create --internal "${NET_NAME}"
    fi

    if podman container exists "${PROXY_NAME}"; then
        local current_target_port current_host_port
        current_target_port="$(podman inspect --format '{{range .Config.Env}}{{println .}}{{end}}' "${PROXY_NAME}" 2>/dev/null | sed -n 's/^SSH_TARGET_PORT=//p' | head -n 1 || true)"
        current_target_port="${current_target_port:-22}"
        current_host_port="$(podman inspect --format '{{range $k,$v := .HostConfig.PortBindings}}{{if eq $k "2222/tcp"}}{{(index $v 0).HostPort}}{{end}}{{end}}' "${PROXY_NAME}" 2>/dev/null || true)"
        if [ "${current_target_port}" != "${box_ssh_port}" ] || { [ -n "${current_host_port}" ] && [ "${current_host_port}" != "${SSH_PORT}" ]; }; then
            echo "Recreating ${PROXY_NAME} so SSH forwards 127.0.0.1:${SSH_PORT} -> target port ${box_ssh_port}..."
            podman rm -f "${PROXY_NAME}" >/dev/null 2>&1 || true
        fi
    fi

    local created_proxy=0
    if ! podman container exists "${PROXY_NAME}"; then
        podman create \
            --name "${PROXY_NAME}" \
            --hostname "${PROXY_NAME}" \
            --init \
            --label "sandbox.profiles=${PROXY_PROFILES}" \
            --network "podman" \
            --network "${NET_NAME}" \
            -p "127.0.0.1:${SSH_PORT}:2222" \
            -e "SSH_TARGET_HOST=${BOX_NAME}" \
            -e "SSH_TARGET_PORT=${box_ssh_port}" \
            "${PROXY_IMAGE}"
        created_proxy=1
    fi

    if [ "${created_proxy}" -eq 1 ] || [ -n "${PROXY_PROFILES}" ]; then
        local allow_file is_temp=0
        allow_file="$(build_allowlist_file)"
        [ -n "${PROXY_PROFILES}" ] && is_temp=1
        podman cp "${allow_file}" "${PROXY_NAME}:/etc/squid/custom/allowed-domains.txt"
        [ "${is_temp}" -eq 1 ] && rm -f "${allow_file}"
    fi
    local was_running=0
    if [ "$(podman inspect -f '{{.State.Running}}' "${PROXY_NAME}" 2>/dev/null || echo false)" = "true" ]; then
        was_running=1
    fi
    podman start "${PROXY_NAME}" >/dev/null
    if [ "${was_running}" -eq 1 ]; then
        podman exec "${PROXY_NAME}" reload-allowlist.sh || echo "WARNING: reload-allowlist.sh failed in ${PROXY_NAME}; check allowed-domains.txt syntax." >&2
    fi
}

cleanup_unused_proxy() {
    if podman container exists "${PROXY_NAME}" >/dev/null 2>&1; then
        podman rm -f "${PROXY_NAME}" >/dev/null 2>&1 || true
    fi
}

run_box() {
    if ! podman secret inspect "${SECRET_NAME}" >/dev/null 2>&1; then
        echo "ERROR: Podman secret '${SECRET_NAME}' not found. Create it with your .pub SSH key first." >&2
        exit 1
    fi
    podman volume exists "${HOME_VOL}" >/dev/null 2>&1 || podman volume create "${HOME_VOL}" >/dev/null

    local box_ssh_port pids_cap mem_cap cpu_cap
    box_ssh_port="$(get_box_ssh_port)"
    pids_cap="${PIDS_LIMIT}"
    mem_cap="${MEM_LIMIT}"
    cpu_cap="${CPU_LIMIT}"

    if [ "${HARDENED}" = "1" ]; then
        [ "${PIDS_LIMIT}" = "1024" ] && pids_cap="1000"
        mem_cap="${MEM_LIMIT:-16g}"
        cpu_cap="${CPU_LIMIT:-4}"
    fi

    local args=(
        -d
        --name "${BOX_NAME}"
        --hostname "${BOX_NAME}"
        --init
        --tz=local
        --dns-search=.
        --security-opt=mask=/proc/kallsyms
        --security-opt=mask=/proc/modules
        --pids-limit="${pids_cap}"
        --shm-size="${SHM_SIZE}"
        --secret "${SECRET_NAME},target=authorized_keys,mode=0444"
        -v "${HOME_VOL}:/home/${AGENT_USER}"
    )

    if [ "${HARDENED}" = "1" ]; then
        args+=(
            --user "${AGENT_UID}:${AGENT_UID}"
            --cap-drop=ALL
            --security-opt=no-new-privileges=true
            --read-only
            --tmpfs "/tmp:rw,nosuid,nodev,size=4g"
            --tmpfs "/run:rw,nosuid,nodev,uid=${AGENT_UID},gid=${AGENT_UID},mode=0755,size=64m"
            --tmpfs "/var/tmp:rw,nosuid,nodev,size=1g"
            --security-opt=mask=/usr/bin/sudo:/usr/bin/su:/usr/bin/mount:/usr/bin/umount:/usr/bin/unshare:/usr/bin/nsenter:/usr/bin/passwd:/usr/bin/gpasswd
        )
    fi

    if should_use_gpu; then
        args+=(--device nvidia.com/gpu=all --security-opt=label=disable)
    fi
    if [ -n "${mem_cap}" ]; then
        args+=(--memory="${mem_cap}")
    fi
    if [ -n "${cpu_cap}" ]; then
        args+=(--cpus="${cpu_cap}")
    fi
    if [ -n "${IO_DIR}" ]; then
        mkdir -p "${IO_DIR}" && chmod 700 "${IO_DIR}"
        mkdir -p "${IO_DIR}/input" "${IO_DIR}/output"
        podman unshare chown "${AGENT_UID}:${AGENT_UID}" "${IO_DIR}/output" || echo "WARNING: podman unshare chown failed on ${IO_DIR}/output" >&2
        podman unshare chmod 777 "${IO_DIR}/output" || echo "WARNING: podman unshare chmod failed on ${IO_DIR}/output" >&2
        if command -v setfacl >/dev/null 2>&1; then
            podman unshare setfacl -m "u:0:rwx,u:${AGENT_UID}:rwx,m::rwx" "${IO_DIR}/output" || echo "WARNING: setfacl failed on ${IO_DIR}/output" >&2
            podman unshare setfacl -d -m "u:0:rwx,u:${AGENT_UID}:rwx,m::rwx,o::rwx" "${IO_DIR}/output" || echo "WARNING: default setfacl failed on ${IO_DIR}/output" >&2
        fi
        args+=(
            -v "${IO_DIR}/input:/home/${AGENT_USER}/input:ro,z,nosuid,nodev"
            -v "${IO_DIR}/output:/home/${AGENT_USER}/output:rw,z,nosuid,nodev"
        )
    fi

    if [ "${OFFLINE}" = "1" ]; then
        cleanup_unused_proxy
        args+=(--network none)
    elif [ "${USE_PROXY}" = "1" ]; then
        start_proxy
        local proxy_url="http://${PROXY_NAME}:3128"
        local no_proxy_val="localhost,127.0.0.1,::1"
        args+=(
            --network "${NET_NAME}"
            -e "SANDBOX_PROXY=${proxy_url}"
            -e "http_proxy=${proxy_url}"
            -e "https_proxy=${proxy_url}"
            -e "HTTP_PROXY=${proxy_url}"
            -e "HTTPS_PROXY=${proxy_url}"
            -e "no_proxy=${no_proxy_val}"
            -e "NO_PROXY=${no_proxy_val}"
            -e "NODE_USE_ENV_PROXY=1"
        )
    else
        cleanup_unused_proxy
        if [ "${HARDENED}" = "1" ]; then
            if command -v pasta >/dev/null 2>&1; then
                args+=(--network="pasta:--no-map-gw")
            elif command -v slirp4netns >/dev/null 2>&1; then
                args+=(--network="slirp4netns:allow_host_loopback=false")
            fi
        fi
        args+=(-p "127.0.0.1:${SSH_PORT}:${box_ssh_port}")
    fi

    podman run "${args[@]}" "${IMAGE_NAME}"
}

check_host() {
    local pass=0 warn=0 fail=0
    _pass() { printf '  [PASS] %s\n' "$1"; pass=$((pass + 1)); }
    _warn() { printf '  [WARN] %s\n' "$1"; warn=$((warn + 1)); }
    _fail() { printf '  [FAIL] %s\n' "$1"; fail=$((fail + 1)); }

    echo "=== Host Preflight Check (${BOX_NAME}) ==="

    if grep -qi microsoft /proc/version 2>/dev/null; then
        _pass "Environment: WSL2 detected"
        if [ "$(ps -p 1 -o comm= 2>/dev/null || true)" = "systemd" ]; then
            _pass "PID 1 is systemd"
        else
            _fail "PID 1 is not systemd (add [boot] systemd=true to /etc/wsl.conf and run wsl --shutdown)"
        fi
        if [ -d /mnt/c ] && mountpoint -q /mnt/c 2>/dev/null; then
            _warn "/mnt/c is mounted — set [automount] enabled = false in /etc/wsl.conf"
        else
            _pass "Windows C:\\ drive (/mnt/c) is not mounted"
        fi
        if [ -f /etc/wsl.conf ] && awk '
            /^\[/ { sect=tolower($0); sub(/\r$/, "", sect) }
            tolower($0) ~ /^[[:space:]]*enabled[[:space:]]*=[[:space:]]*false/ {
                if (sect ~ /^\[automount\]/) am=1
                if (sect ~ /^\[interop\]/) io=1
            }
            END { exit !(am && io) }
        ' /etc/wsl.conf; then
            _pass "/etc/wsl.conf disables both [automount] and [interop]"
        else
            _warn "/etc/wsl.conf is missing [automount] or [interop] enabled = false"
        fi
    else
        _pass "Environment: Native Linux host"
    fi

    local cur_user
    cur_user="$(whoami)"
    if id -nG "${cur_user}" 2>/dev/null | grep -qwE 'sudo|wheel|admin'; then
        _warn "Host user '${cur_user}' has sudo privileges (Level 2 option: run as dedicated non-sudo WSL2 user)"
    else
        _pass "Host user '${cur_user}' has no sudo group membership"
    fi

    if command -v podman >/dev/null 2>&1; then
        local rootless_flag
        rootless_flag="$(podman info --format '{{.Host.Security.Rootless}}' 2>/dev/null || echo unknown)"
        if [ "${rootless_flag}" = "true" ]; then
            _pass "Rootless Podman active (rootless=true)"
        else
            _fail "Podman rootless mode not active (got '${rootless_flag}')"
        fi
    else
        _fail "podman binary not found"
    fi

    if command -v catatonit >/dev/null 2>&1 || [ -x /usr/libexec/podman/catatonit ] || [ -x /usr/lib/podman/catatonit ]; then
        _pass "catatonit init helper found"
    else
        _warn "catatonit not found (install package 'catatonit' for clean --init reaping)"
    fi

    if command -v pasta >/dev/null 2>&1 || command -v slirp4netns >/dev/null 2>&1; then
        _pass "Rootless network backend present ($(command -v pasta >/dev/null 2>&1 && echo pasta || echo slirp4netns))"
    else
        _fail "Neither pasta nor slirp4netns found"
    fi

    if grep -q "^${cur_user}:" /etc/subuid 2>/dev/null && grep -q "^${cur_user}:" /etc/subgid 2>/dev/null; then
        _pass "subuid/subgid configured for '${cur_user}'"
    else
        _fail "Missing /etc/subuid or /etc/subgid entry for '${cur_user}'"
    fi

    if has_nvidia_cdi; then
        _pass "NVIDIA CDI spec present"
    else
        _warn "No NVIDIA CDI spec found (/etc/cdi/nvidia.yaml); USE_GPU=auto will launch CPU-only cleanly (or run nvidia-ctk cdi generate)"
    fi

    if command -v setfacl >/dev/null 2>&1; then
        _pass "acl utility (setfacl) available for output/ default ACLs"
    else
        _warn "setfacl not installed (optional: sudo apt-get install -y acl for seamless Windows Explorer delete inside IO_DIR/output)"
    fi

    if command -v podman >/dev/null 2>&1; then
        if podman image exists "${IMAGE_NAME}" >/dev/null 2>&1; then
            _pass "Sandbox image exists: ${IMAGE_NAME}"
        else
            _warn "Sandbox image not built yet: run ./sandbox.sh build"
        fi
        if podman secret inspect "${SECRET_NAME}" >/dev/null 2>&1; then
            _pass "Podman SSH pubkey secret exists: ${SECRET_NAME}"
        else
            _warn "Podman secret '${SECRET_NAME}' not created yet"
        fi
        if podman volume exists "${HOME_VOL}" >/dev/null 2>&1; then
            _pass "Named Volume exists: ${HOME_VOL}"
        else
            _warn "Named Volume '${HOME_VOL}' not created yet (created automatically on first start)"
        fi
    fi

    if command -v ss >/dev/null 2>&1 && ss -tln 2>/dev/null | grep -q ":${SSH_PORT} "; then
        if podman ps --format '{{.Names}}' 2>/dev/null | grep -qxE "${BOX_NAME}|${PROXY_NAME}"; then
            _pass "SSH port 127.0.0.1:${SSH_PORT} is actively served by sandbox/proxy"
        else
            _warn "Port ${SSH_PORT} is already in use by another process"
        fi
    else
        _pass "SSH port 127.0.0.1:${SSH_PORT} is free"
    fi

    echo "Summary: ${pass} passed, ${warn} warnings, ${fail} failed."
    [ "${fail}" -eq 0 ]
}

audit_box() {
    if ! podman container exists "${BOX_NAME}" >/dev/null 2>&1; then
        echo "ERROR: Container '${BOX_NAME}' does not exist. Start it first with ./sandbox.sh start." >&2
        exit 1
    fi
    if [ "$(podman inspect -f '{{.State.Running}}' "${BOX_NAME}" 2>/dev/null || echo false)" != "true" ]; then
        echo "ERROR: Container '${BOX_NAME}' is not running." >&2
        exit 1
    fi

    echo "=== Live In-Container Security Audit (${BOX_NAME}) ==="
    podman inspect --format 'NetworkMode: {{.HostConfig.NetworkMode}} | ReadOnlyRootfs: {{.HostConfig.ReadonlyRootfs}} | CapDrop: {{.HostConfig.CapDrop}} | SecurityOpt: {{.HostConfig.SecurityOpt}}' "${BOX_NAME}" 2>/dev/null || true

    podman exec -e "SANDBOX_AGENT_USER=${AGENT_USER}" --user "${AGENT_UID}:${AGENT_UID}" "${BOX_NAME}" bash -lc '
set -euo pipefail
echo "--- Identity & Privileges (/proc/self/status) ---"
grep -E "^(Uid|Gid|NoNewPrivs|CapEff|CapBnd|Seccomp):" /proc/self/status || true

echo "--- Rootfs & Sensitive Mounts ---"
awk -v u="${SANDBOX_AGENT_USER:-agent}" '\''$2 == "/" || $2 == "/home/"u"/input" || $2 == "/home/"u"/output" || $2 ~ /\/proc\/(kallsyms|modules)/ {print $2 " -> " $3 " (" $4 ")"}'\'' /proc/mounts || true

echo "--- Masked Binaries & Kernel Probes ---"
for b in /usr/bin/sudo /usr/bin/su /usr/bin/mount /usr/bin/unshare /usr/bin/nsenter; do
    if [ -e "$b" ]; then
        sz=$(stat -Lc "%s" "$b" 2>/dev/null || echo "?")
        echo "$b: target_size=${sz}B"
    fi
done
if [ -r /proc/kallsyms ]; then
    echo "/proc/kallsyms bytes readable: $(head -c 64 /proc/kallsyms | wc -c)"
fi

echo "--- DNS & Host Leakage Checks ---"
cat /etc/resolv.conf 2>/dev/null | grep -E "^(nameserver|search)" || true
if [ -d /mnt/c ]; then
    echo "WARNING: /mnt/c exists inside container"
else
    echo "OK: /mnt/c not present inside container"
fi

echo "--- Cgroup Resource Quotas & /dev/shm ---"
for f in /sys/fs/cgroup/pids.max /sys/fs/cgroup/memory.max /sys/fs/cgroup/cpu.max; do
    if [ -r "$f" ]; then
        printf "%s: %s\n" "$f" "$(cat "$f")"
    fi
done
df -h /dev/shm | tail -n 1

echo "--- Sudo Check (UID 1000) ---"
if sudo -n true 2>/dev/null; then
    echo "sudo: ALLOWED (Level 1 Standard mode)"
else
    echo "sudo: BLOCKED / disabled (Level 2 Hardened mode)"
fi
'
}

export_outputs() {
    local dest_dir="${2:-}"
    local src_dir="${3:-}"
    if [ -z "${src_dir}" ]; then
        if [ -z "${IO_DIR}" ]; then
            echo "ERROR: Provide dest_dir and set IO_DIR (e.g. IO_DIR=~/sandbox-io ./sandbox.sh export ~/safe-results)." >&2
            exit 1
        fi
        src_dir="${IO_DIR}/output"
    fi
    if [ -z "${dest_dir}" ]; then
        echo "Usage: ./sandbox.sh export <dest_dir> [source_output_dir]" >&2
        exit 1
    fi
    if [ ! -d "${src_dir}" ]; then
        echo "ERROR: Source output directory not found: ${src_dir}" >&2
        exit 1
    fi

    python3 - "${src_dir}" "${dest_dir}" <<'PYEOF'
import os
import stat
import sys

src_root = os.path.realpath(sys.argv[1])
dst_root = os.path.abspath(sys.argv[2])
os.makedirs(dst_root, exist_ok=True)
rd_flags = os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_NONBLOCK", 0)
wr_flags = os.O_WRONLY | os.O_CREAT | os.O_TRUNC | getattr(os, "O_NOFOLLOW", 0)

copied = 0
skipped = 0

for root, dirs, files in os.walk(src_root, followlinks=False):
    clean_dirs = []
    for d in dirs:
        dp = os.path.join(root, d)
        if os.path.islink(dp):
            print(f"[SKIP symlink dir] {dp}", file=sys.stderr)
            skipped += 1
        else:
            clean_dirs.append(d)
    dirs[:] = clean_dirs

    rel_root = os.path.relpath(root, src_root)
    for fname in files:
        sp = os.path.join(root, fname)
        if os.path.islink(sp):
            print(f"[SKIP symlink] {sp}", file=sys.stderr)
            skipped += 1
            continue
        if os.path.commonpath([os.path.realpath(sp), src_root]) != src_root:
            print(f"[SKIP outside root] {sp}", file=sys.stderr)
            skipped += 1
            continue
        fd = -1
        wfd = -1
        try:
            fd = os.open(sp, rd_flags)
            st = os.fstat(fd)
            if not stat.S_ISREG(st.st_mode):
                print(f"[SKIP non-regular] {sp}", file=sys.stderr)
                skipped += 1
                continue
            target_dir = dst_root if rel_root == "." else os.path.join(dst_root, rel_root)
            os.makedirs(target_dir, exist_ok=True)
            dp = os.path.join(target_dir, fname)
            with os.fdopen(fd, "rb") as sf:
                fd = -1
                wfd = os.open(dp, wr_flags, 0o644)
                with os.fdopen(wfd, "wb") as df:
                    wfd = -1
                    while True:
                        chunk = sf.read(65536)
                        if not chunk:
                            break
                        df.write(chunk)
            copied += 1
        except OSError as exc:
            print(f"[SKIP error] {sp}: {exc}", file=sys.stderr)
            skipped += 1
        finally:
            if fd >= 0:
                os.close(fd)
            if wfd >= 0:
                os.close(wfd)

print(f"Exported {copied} regular file(s) to {dst_root} ({skipped} skipped).")
PYEOF
}

case "${cmd}" in
    build)
        podman build -t "${IMAGE_NAME}" "${SCRIPT_DIR}"
        if [ "${USE_PROXY}" = "1" ] || [ -d "${SCRIPT_DIR}/proxy" ]; then
            podman build -t "${PROXY_IMAGE}" "${SCRIPT_DIR}/proxy"
        fi
        ;;
    start)
        if podman container exists "${BOX_NAME}"; then
            existing_ro="$(podman inspect -f '{{.HostConfig.ReadonlyRootfs}}' "${BOX_NAME}" 2>/dev/null || echo false)"
            if [ "${HARDENED}" = "1" ] && [ "${existing_ro}" != "true" ]; then
                echo "WARNING: Existing '${BOX_NAME}' is Level 1; HARDENED=1 requires recreating the container shell: HARDENED=1 ./sandbox.sh reset" >&2
            elif [ "${HARDENED}" = "0" ] && [ "${existing_ro}" = "true" ]; then
                echo "WARNING: Existing '${BOX_NAME}' is Level 2 Hardened; switching back to Level 1 requires: ./sandbox.sh reset" >&2
            fi
            existing_netmode="$(podman inspect -f '{{.HostConfig.NetworkMode}}' "${BOX_NAME}" 2>/dev/null || true)"
            if [ "${OFFLINE}" = "1" ] && [ "${existing_netmode}" != "none" ]; then
                echo "WARNING: Existing '${BOX_NAME}' has networking enabled; OFFLINE=1 requires recreating: OFFLINE=1 HARDENED=1 ./sandbox.sh reset (or ./sandbox.sh mode offline)" >&2
            elif [ "${OFFLINE}" = "0" ] && [ "${existing_netmode}" = "none" ]; then
                echo "WARNING: Existing '${BOX_NAME}' is Level 3 Air-Gapped (--network none); re-enabling network requires: ./sandbox.sh reset (or ./sandbox.sh mode ...)" >&2
            fi
            existing_nets="$(podman inspect -f '{{range $k,$v := .NetworkSettings.Networks}}{{$k}} {{end}}' "${BOX_NAME}" 2>/dev/null || true)"
            if [[ " ${existing_nets} " == *" ${NET_NAME} "* ]]; then
                if [ "${existing_ro}" = "true" ]; then
                    HARDENED=1 start_proxy
                else
                    HARDENED=0 start_proxy
                fi
            elif [ "${USE_PROXY}" = "1" ]; then
                echo "WARNING: Existing '${BOX_NAME}' was created in Core/Offline mode; switching to USE_PROXY=1 requires: USE_PROXY=1 ./sandbox.sh reset" >&2
            fi
            podman start "${BOX_NAME}"
        else
            run_box
        fi
        ;;
    stop)
        podman stop "${BOX_NAME}" 2>/dev/null || true
        if podman container exists "${PROXY_NAME}" >/dev/null 2>&1; then
            podman stop "${PROXY_NAME}" 2>/dev/null || true
        fi
        ;;
    reset)
        podman rm -f "${BOX_NAME}" 2>/dev/null || true
        run_box
        echo "Recreated ${BOX_NAME} (kept ${HOME_VOL}; HARDENED=${HARDENED}; USE_PROXY=${USE_PROXY}; OFFLINE=${OFFLINE}). Clear stale host known_hosts if prompted."
        ;;
    update)
        podman build --pull=always --no-cache -t "${IMAGE_NAME}" "${SCRIPT_DIR}"
        if [ "${USE_PROXY}" = "1" ] || [ -d "${SCRIPT_DIR}/proxy" ]; then
            podman build --pull=always --no-cache -t "${PROXY_IMAGE}" "${SCRIPT_DIR}/proxy"
        fi
        podman rm -f "${BOX_NAME}" 2>/dev/null || true
        if [ "${USE_PROXY}" = "1" ]; then
            podman rm -f "${PROXY_NAME}" 2>/dev/null || true
        fi
        run_box
        podman image prune -f
        ;;
    status)
        podman ps -a --filter "name=${BOX_NAME}" --filter "name=${PROXY_NAME}"
        podman volume ls --filter "name=${HOME_VOL}"
        ;;
    logs)
        podman logs -f "${BOX_NAME}"
        ;;
    check)
        check_host
        ;;
    audit)
        audit_box
        ;;
    export)
        export_outputs "$@"
        ;;
    reload-proxy)
        reload_proxy
        ;;
    mode)
        target_mode="${2:-}"
        case "${target_mode}" in
            standard)
                HARDENED=0; USE_PROXY=0; OFFLINE=0
                ;;
            hardened)
                HARDENED=1; USE_PROXY=0; OFFLINE=0
                ;;
            proxy)
                HARDENED=0; USE_PROXY=1; OFFLINE=0
                PROXY_PROFILES="${PROXY_PROFILES:-core,bio,ml,agents}"
                ;;
            hardened-proxy)
                HARDENED=1; USE_PROXY=1; OFFLINE=0
                PROXY_PROFILES="${PROXY_PROFILES:-core,bio,ml,agents}"
                ;;
            offline)
                HARDENED=1; USE_PROXY=0; OFFLINE=1
                ;;
            *)
                echo "Usage: ./sandbox.sh mode <standard|hardened|proxy|hardened-proxy|offline>" >&2
                exit 1
                ;;
        esac
        podman rm -f "${BOX_NAME}" 2>/dev/null || true
        run_box
        echo "Switched ${BOX_NAME} to '${target_mode}' (kept ${HOME_VOL}; HARDENED=${HARDENED}; USE_PROXY=${USE_PROXY}; OFFLINE=${OFFLINE}${PROXY_PROFILES:+; PROFILES=${PROXY_PROFILES}}). Clear stale known_hosts if prompted."
        ;;
    *)
        cat <<EOF
Usage: ./sandbox.sh <command>

Daily Commands:
  build             Build sandbox (and proxy) container image(s)
  start             Start existing sandbox (preserves active proxy rules & L1/L2 mode)
  stop              Stop sandbox (and proxy if present)
  status            Show container and Named Volume status
  check             Run non-destructive host preflight diagnostics (WSL2, CDI, Podman)
  audit             Run read-only security scorecard inside running container
  mode <preset>     Switch cleanly keeping ${HOME_VOL}: standard | hardened | proxy | hardened-proxy | offline

Advanced Commands:
  reset             Recreate container shell keeping ${HOME_VOL} (e.g. when changing IO_DIR/CPU/RAM)
  update            Rebuild image(s) from scratch and recreate container
  logs              Stream container sshd/entrypoint logs
  export <dest>     Symlink-safe copy (O_NOFOLLOW) from \$IO_DIR/output to <dest>
  reload-proxy      Apply allowed-domains.txt (or PROXY_PROFILES=...) live to running proxy

Advanced Overrides:
  USE_GPU=auto|1|0 (default: auto)   HARDENED=0|1   USE_PROXY=0|1   OFFLINE=0|1
  PROXY_PROFILES=core,bio,ml,agents|all   IO_DIR=/path/to/io
  BOX_NAME=${BOX_NAME}  SSH_PORT=${SSH_PORT}  HOME_VOL=${HOME_VOL}  SECRET_NAME=${SECRET_NAME}
  AGENT_USER=${AGENT_USER}  AGENT_UID=${AGENT_UID}  SHM_SIZE=${SHM_SIZE}  PIDS_LIMIT=${PIDS_LIMIT}  MEM_LIMIT=${MEM_LIMIT:-default}  CPU_LIMIT=${CPU_LIMIT:-default}
EOF
        ;;
esac
