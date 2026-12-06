#!/usr/bin/env bash
# Lightweight Bubblewrap (bwrap) folder-jail wrapper for Ubuntu WSL2 or Native Linux.
#
# Stepping-stone between "Pure WSL2" (no project isolation) and "Rootless Podman"
# (full OS container + Desktop Remote-SSH + instant reset). Uses unprivileged Linux
# namespaces cleanly without needing a container image.
#
# What it isolates:
#   - Hides your host $HOME (~/.ssh, ~/.aws, ~/.config, ~/.bashrc, other projects).
#   - Sets HOME=/home/sandbox (a disposable tmpfs, or optional --state-dir) so CLI
#     agents never pollute <project_dir> with .claude.json / .cache / .bash_history.
#   - Allows writes ONLY inside the chosen <project_dir> (seen as /workspace) and /tmp.
#   - Optionally mounts an input dataset strictly read-only at /input (--input <dir>).
#   - Strips all host environment variables (--clearenv) unless forwarded via --env VAR.
#   - Runs inside fresh PID, IPC, UTS, and user namespaces with --die-with-parent.
set -euo pipefail

usage() {
    cat <<'EOF'
Usage: ./bwrap-sandbox.sh [OPTIONS] <project_dir> [-- COMMAND [ARGS...]]

Options:
  --input <dir>       Mount host <dir> strictly read-only at /input inside the jail
  --state-dir <dir>   Optional persistent home dir mounted at /home/sandbox (default: tmpfs)
  --offline           Disable network inside jail (--unshare-net)
  --gpu               Pass WSL2 /dev/dxg + /usr/lib/wsl (on PATH) and Linux /dev/nvidia*
  --allow-host-bin    Read-only bind global npm/cargo/local user bins into /host-bin (plus
                      ~/.local/share/claude if present); note uv-tool/pixi host shims need
                      their full env trees or installation directly inside /workspace
  --env <VAR>         Forward host environment variable name <VAR> into jail (repeatable)
  --check             Check bwrap installation, /mnt/c status, and run a realistic smoke test
  -h, --help          Show this help message and exit

Examples:
  # Open an interactive jailed bash shell in ~/projects/rna-seq
  ./bwrap-sandbox.sh ~/projects/rna-seq

  # Run npm-installed Claude Code CLI inside a jail with read-only data & API key
  ./bwrap-sandbox.sh --allow-host-bin --input ~/datasets/exp1 --env ANTHROPIC_API_KEY \
      ~/projects/rna-seq -- claude

  # Completely offline GPU script
  ./bwrap-sandbox.sh --offline --gpu ~/projects/folding -- python3 run_fold.py
EOF
}

supports_disable_userns() {
    bwrap --help 2>&1 | grep -q -- '--disable-userns'
}

run_check() {
    echo "=== WSL2 / Linux Bubblewrap (bwrap) Preflight Check ==="
    if ! command -v bwrap >/dev/null 2>&1; then
        echo "  [FAIL] bwrap not found. Install it with: sudo apt update && sudo apt install -y bubblewrap"
        exit 1
    fi
    echo "  [PASS] bwrap found: $(command -v bwrap) ($(bwrap --version 2>/dev/null || echo unknown))"

    if grep -qi microsoft /proc/version 2>/dev/null; then
        echo "  [PASS] WSL2 kernel detected"
        if [ -d /mnt/c ] && mountpoint -q /mnt/c 2>/dev/null; then
            echo "  [WARN] /mnt/c is currently mounted on host (bwrap will hide it, or set [automount] enabled=false in /etc/wsl.conf)"
        else
            echo "  [PASS] Windows C:\\ (/mnt/c) is not mounted"
        fi
    else
        echo "  [PASS] Native Linux host detected"
    fi

    local check_args=(--ro-bind / / --dev /dev --proc /proc --unshare-pid --unshare-user)
    if supports_disable_userns; then
        check_args+=(--disable-userns)
    fi

    local test_out=""
    if test_out="$(bwrap "${check_args[@]}" -- /bin/true 2>&1)"; then
        echo "  [PASS] Smoke check passed (bwrap user + PID namespaces operational)"
        exit 0
    else
        echo "  [FAIL] bwrap smoke check failed:"
        printf '         %s\n' "${test_out}"
        if echo "${test_out}" | grep -qiE "uid|user|permission|setting up uid map|apparmor|loopback"; then
            echo "  [HINT] On Ubuntu 24.04+, AppArmor may restrict unprivileged user namespaces for bwrap."
            echo "         Check: sysctl kernel.apparmor_restrict_unprivileged_userns"
            echo "         Or configure an AppArmor profile for /usr/bin/bwrap, or use Rootless Podman (./sandbox.sh)."
        elif echo "${test_out}" | grep -qi "Function not implemented"; then
            echo "  [HINT] Nested namespaces are blocked when running inside an already-sandboxed container/shell."
            echo "         Run './bwrap-sandbox.sh --check' directly in a normal WSL2 terminal."
        fi
        exit 1
    fi
}

INPUT_DIR=""
STATE_DIR=""
OFFLINE=0
USE_GPU=0
ALLOW_HOST_BIN=0
FORWARD_ENVS=()

while [ "$#" -gt 0 ]; do
    case "$1" in
        --input)
            [ "$#" -lt 2 ] && { echo "ERROR: --input requires a directory path" >&2; exit 1; }
            INPUT_DIR="$2"
            shift 2
            ;;
        --state-dir)
            [ "$#" -lt 2 ] && { echo "ERROR: --state-dir requires a directory path" >&2; exit 1; }
            STATE_DIR="$2"
            shift 2
            ;;
        --offline)
            OFFLINE=1
            shift
            ;;
        --gpu)
            USE_GPU=1
            shift
            ;;
        --allow-host-bin)
            ALLOW_HOST_BIN=1
            shift
            ;;
        --env)
            [ "$#" -lt 2 ] && { echo "ERROR: --env requires a variable name (not KEY=VALUE)" >&2; exit 1; }
            if ! [[ "$2" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
                echo "ERROR: Invalid --env variable name '$2'. Pass variable name only (e.g. '--env ANTHROPIC_API_KEY'), with its value exported on the host." >&2
                exit 1
            fi
            FORWARD_ENVS+=("$2")
            shift 2
            ;;
        --check)
            run_check
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        --)
            shift
            break
            ;;
        -*)
            echo "ERROR: Unknown option: $1" >&2
            usage >&2
            exit 1
            ;;
        *)
            break
            ;;
    esac
done

if [ "$#" -lt 1 ]; then
    usage >&2
    exit 1
fi

if ! command -v bwrap >/dev/null 2>&1; then
    echo "ERROR: 'bwrap' is not installed. Run: sudo apt update && sudo apt install -y bubblewrap" >&2
    exit 1
fi

PROJECT_DIR="$1"
shift
mkdir -p "${PROJECT_DIR}"
PROJECT_DIR="$(cd "${PROJECT_DIR}" && pwd)"

CMD=("/bin/bash" "-i")
if [ "$#" -gt 0 ]; then
    if [ "$1" = "--" ]; then
        shift
    fi
    if [ "$#" -gt 0 ]; then
        CMD=("$@")
    fi
fi

# Build safe PATH inside jail: project-local tools first, system binaries, plus optional host bins / GPU WSL libs
SANDBOX_PATH="/workspace/.local/bin:/workspace/.venv/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
if [ "${ALLOW_HOST_BIN}" = "1" ]; then
    SANDBOX_PATH="/host-bin/.local/bin:/host-bin/.npm-global/bin:/host-bin/.pixi/bin:/host-bin/.cargo/bin:${SANDBOX_PATH}"
fi
if [ "${USE_GPU}" = "1" ]; then
    SANDBOX_PATH="${SANDBOX_PATH}:/usr/lib/wsl/lib"
fi

args=(
    --unshare-user-try
    --unshare-pid
    --unshare-ipc
    --unshare-uts
    --unshare-cgroup-try
    --die-with-parent
    --new-session
    --hostname bwrap-sandbox
    --proc /proc
    --dev /dev
    --tmpfs /tmp
    --tmpfs /run
    --tmpfs /var/tmp
)

if supports_disable_userns; then
    args+=(--unshare-user --disable-userns)
fi

args+=(
    --ro-bind-try /usr /usr
    --ro-bind-try /bin /bin
    --ro-bind-try /sbin /sbin
    --ro-bind-try /lib /lib
    --ro-bind-try /lib64 /lib64
    --ro-bind-try /etc/alternatives /etc/alternatives
    --ro-bind-try /etc/ssl /etc/ssl
    --ro-bind-try /etc/ca-certificates /etc/ca-certificates
    --ro-bind-try /etc/resolv.conf /etc/resolv.conf
    --ro-bind-try /etc/hosts /etc/hosts
    --ro-bind-try /etc/nsswitch.conf /etc/nsswitch.conf
    --ro-bind-try /etc/passwd /etc/passwd
    --ro-bind-try /etc/group /etc/group
    --ro-bind-try /etc/ld.so.cache /etc/ld.so.cache
    --ro-bind-try /etc/ld.so.conf /etc/ld.so.conf
    --ro-bind-try /etc/ld.so.conf.d /etc/ld.so.conf.d
    --ro-bind-try /etc/profile /etc/profile
    --ro-bind-try /etc/bash.bashrc /etc/bash.bashrc
    --bind "${PROJECT_DIR}" /workspace
    --chdir /workspace
)

# Keep HOME isolated from /workspace so CLI agents never drop .claude.json/.cache into Git repos
if [ -n "${STATE_DIR}" ]; then
    mkdir -p "${STATE_DIR}"
    STATE_DIR="$(cd "${STATE_DIR}" && pwd)"
    args+=(--bind "${STATE_DIR}" /home/sandbox)
else
    args+=(--tmpfs /home/sandbox)
fi

args+=(
    --clearenv
    --setenv HOME /home/sandbox
    --setenv USER "${USER:-agent}"
    --setenv LANG C.UTF-8
    --setenv TERM "${TERM:-xterm-256color}"
    --setenv PATH "${SANDBOX_PATH}"
)

if [ "${OFFLINE}" = "1" ]; then
    args+=(--unshare-net)
fi

if [ -n "${INPUT_DIR}" ]; then
    if [ ! -d "${INPUT_DIR}" ]; then
        echo "ERROR: --input directory not found: ${INPUT_DIR}" >&2
        exit 1
    fi
    INPUT_DIR="$(cd "${INPUT_DIR}" && pwd)"
    args+=(--ro-bind "${INPUT_DIR}" /input)
fi

if [ "${USE_GPU}" = "1" ]; then
    args+=(
        --dev-bind-try /dev/dxg /dev/dxg
        --ro-bind-try /usr/lib/wsl /usr/lib/wsl
        --dev-bind-try /dev/nvidiactl /dev/nvidiactl
        --dev-bind-try /dev/nvidia-uvm /dev/nvidia-uvm
        --dev-bind-try /dev/nvidia-uvm-tools /dev/nvidia-uvm-tools
        --dev-bind-try /dev/nvidia-modeset /dev/nvidia-modeset
    )
    for nvdev in /dev/nvidia[0-9]*; do
        if [ -e "${nvdev}" ]; then
            args+=(--dev-bind "${nvdev}" "${nvdev}")
        fi
    done
fi

if [ "${ALLOW_HOST_BIN}" = "1" ]; then
    for rel in .local/bin .npm-global .pixi/bin .cargo/bin; do
        if [ -d "${HOME}/${rel}" ]; then
            args+=(--ro-bind "${HOME}/${rel}" "/host-bin/${rel}")
        fi
    done
    # Preserve native Claude binary symlink target (~/.local/bin/claude -> ~/.local/share/claude/...)
    if [ -d "${HOME}/.local/share/claude" ]; then
        args+=(--ro-bind "${HOME}/.local/share/claude" "${HOME}/.local/share/claude")
    fi
    if [ -d "${HOME}/.npm-global" ]; then
        args+=(--setenv NODE_PATH "/host-bin/.npm-global/lib/node_modules")
    fi
fi

for var_name in "${FORWARD_ENVS[@]}"; do
    if [ -n "${!var_name+x}" ]; then
        args+=(--setenv "${var_name}" "${!var_name}")
    fi
done

exec bwrap "${args[@]}" "${CMD[@]}"
