# Optional: pin exact manifest digest for reproducible lab builds:
#   podman build --build-arg BASE_IMAGE=docker.io/library/ubuntu:26.04@sha256:<digest> -t agent-sandbox:latest .
# Optional: override with --build-arg BASE_IMAGE=docker.io/nvidia/cuda:12.8.1-devel-ubuntu24.04
# if custom CUDA C++ extensions need nvcc (note: Ubuntu 24.04 apt ships older Node 18.19).
# Never install nvidia-driver-* or touch /usr/lib/wsl/lib inside the image.
ARG BASE_IMAGE=docker.io/library/ubuntu:26.04
ARG UV_IMAGE=ghcr.io/astral-sh/uv:0.13.13
ARG PIXI_IMAGE=ghcr.io/prefix-dev/pixi:0.86.0

FROM ${UV_IMAGE} AS uv_bin
FROM ${PIXI_IMAGE} AS pixi_bin

FROM ${BASE_IMAGE}

ARG AGENT_USER=agent
ARG AGENT_UID=1000
ARG AGENT_GID=1000
ENV AGENT_USER=${AGENT_USER}

# Base SSH/container utilities, compilers & native build toolchain, Python, CLI tools, and Node.js LTS
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        # SSH & container runtime basics
        openssh-server \
        sudo \
        ca-certificates \
        curl \
        git \
        tar \
        gzip \
        xz-utils \
        unzip \
        procps \
        # Core compilers & native build toolchain (Triton, torch.compile, C/C++/Fortran/Rust, XML/HDF5, OpenCV/Pillow deps)
        build-essential \
        gfortran \
        cmake \
        ninja-build \
        pkg-config \
        patchelf \
        rustc \
        cargo \
        libssl-dev \
        libffi-dev \
        zlib1g-dev \
        libbz2-dev \
        liblzma-dev \
        libsqlite3-dev \
        libhdf5-dev \
        libxml2-dev \
        libxslt1-dev \
        libgl1 \
        libglib2.0-0t64 \
        # Python base toolchain (ML packages belong in per-project uv/pixi envs on /home/agent)
        python3 \
        python3-venv \
        python3-dev \
        python3-pip \
        # Search, VCS, networking, archives, monitoring, headless graphics, OCR, documents & media
        ripgrep \
        fd-find \
        jq \
        tree \
        file \
        less \
        fzf \
        git-lfs \
        openssh-client \
        wget \
        aria2 \
        rsync \
        gh \
        zip \
        zstd \
        pigz \
        bzip2 \
        sqlite3 \
        7zip \
        tmux \
        htop \
        vim \
        nano \
        psmisc \
        iputils-ping \
        bind9-dnsutils \
        netcat-openbsd \
        xvfb \
        poppler-utils \
        tesseract-ocr \
        imagemagick \
        pandoc \
        graphviz \
        ffmpeg \
        # Node.js LTS runtime & npm
        nodejs \
        npm \
    && rm -rf /var/lib/apt/lists/* \
    && ln -sf /usr/bin/fdfind /usr/local/bin/fd \
    && git lfs install --system \
    && npm install -g tsx \
    && npm cache clean --force \
    && rm -rf /root/.npm

# Global uv, uvx, and pixi binaries (outside /home/agent so they persist cleanly across volume mounts)
COPY --from=uv_bin /uv /uvx /usr/local/bin/
COPY --from=pixi_bin /usr/local/bin/pixi /usr/local/bin/pixi

# Remove any pre-existing user/group occupying AGENT_UID/AGENT_GID (e.g. 'ubuntu' in Ubuntu 24.04+)
RUN existing_user="$(getent passwd "${AGENT_UID}" | cut -d: -f1 || true)" \
    && if [ -n "${existing_user}" ]; then userdel -r "${existing_user}" 2>/dev/null || userdel "${existing_user}"; fi \
    && existing_group="$(getent group "${AGENT_GID}" | cut -d: -f1 || true)" \
    && if [ -n "${existing_group}" ]; then groupdel "${existing_group}"; fi \
    && groupadd --gid "${AGENT_GID}" "${AGENT_USER}" \
    && useradd --uid "${AGENT_UID}" --gid "${AGENT_GID}" --create-home --shell /bin/bash "${AGENT_USER}" \
    && usermod -p '*' "${AGENT_USER}" \
    && printf '%s ALL=(ALL) NOPASSWD:ALL\n' "${AGENT_USER}" > "/etc/sudoers.d/${AGENT_USER}" \
    && chmod 0440 "/etc/sudoers.d/${AGENT_USER}" \
    && mkdir -p "/home/${AGENT_USER}/workspace" \
        "/home/${AGENT_USER}/.npm-global/bin" \
        "/home/${AGENT_USER}/.cache/huggingface" \
        "/home/${AGENT_USER}/.cache/uv" \
        "/home/${AGENT_USER}/.cache/rattler" \
        "/home/${AGENT_USER}/.cache/triton" \
        "/home/${AGENT_USER}/.cache/torchinductor" \
    && chown -R "${AGENT_USER}:${AGENT_USER}" "/home/${AGENT_USER}"

# Persist PATH, npm global prefix, and cache dirs on /home/agent for both container ENV and SSH/Antigravity PAM sessions
ENV LANG="C.UTF-8" \
    PATH="/home/${AGENT_USER}/.local/bin:/home/${AGENT_USER}/.npm-global/bin:/home/${AGENT_USER}/.pixi/bin:/home/${AGENT_USER}/.cargo/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" \
    NPM_CONFIG_PREFIX="/home/${AGENT_USER}/.npm-global" \
    UV_LINK_MODE="copy" \
    UV_CACHE_DIR="/home/${AGENT_USER}/.cache/uv" \
    UV_PYTHON_INSTALL_DIR="/home/${AGENT_USER}/.local/share/uv/python" \
    PIXI_HOME="/home/${AGENT_USER}/.pixi" \
    RATTLER_CACHE_DIR="/home/${AGENT_USER}/.cache/rattler" \
    CARGO_HOME="/home/${AGENT_USER}/.cargo" \
    HF_HOME="/home/${AGENT_USER}/.cache/huggingface" \
    TRITON_CACHE_DIR="/home/${AGENT_USER}/.cache/triton" \
    TORCHINDUCTOR_CACHE_DIR="/home/${AGENT_USER}/.cache/torchinductor" \
    FASTMCP_SHOW_SERVER_BANNER="0"

RUN touch /etc/environment \
    && sed -i '/^\(LANG\|PATH\|NPM_CONFIG_PREFIX\|UV_LINK_MODE\|UV_CACHE_DIR\|UV_PYTHON_INSTALL_DIR\|PIXI_HOME\|RATTLER_CACHE_DIR\|CARGO_HOME\|HF_HOME\|TRITON_CACHE_DIR\|TORCHINDUCTOR_CACHE_DIR\|FASTMCP_SHOW_SERVER_BANNER\)=/d' /etc/environment \
    && printf '%s\n' \
        'LANG=C.UTF-8' \
        "PATH=/home/${AGENT_USER}/.local/bin:/home/${AGENT_USER}/.npm-global/bin:/home/${AGENT_USER}/.pixi/bin:/home/${AGENT_USER}/.cargo/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" \
        "NPM_CONFIG_PREFIX=/home/${AGENT_USER}/.npm-global" \
        'UV_LINK_MODE=copy' \
        "UV_CACHE_DIR=/home/${AGENT_USER}/.cache/uv" \
        "UV_PYTHON_INSTALL_DIR=/home/${AGENT_USER}/.local/share/uv/python" \
        "PIXI_HOME=/home/${AGENT_USER}/.pixi" \
        "RATTLER_CACHE_DIR=/home/${AGENT_USER}/.cache/rattler" \
        "CARGO_HOME=/home/${AGENT_USER}/.cargo" \
        "HF_HOME=/home/${AGENT_USER}/.cache/huggingface" \
        "TRITON_CACHE_DIR=/home/${AGENT_USER}/.cache/triton" \
        "TORCHINDUCTOR_CACHE_DIR=/home/${AGENT_USER}/.cache/torchinductor" \
        'FASTMCP_SHOW_SERVER_BANNER=0' \
        >> /etc/environment \
    && printf '%s\n' \
        'export LANG="C.UTF-8"' \
        "for _dir in \"/home/${AGENT_USER}/.cargo/bin\" \"/home/${AGENT_USER}/.pixi/bin\" \"/home/${AGENT_USER}/.npm-global/bin\" \"/home/${AGENT_USER}/.local/bin\"; do" \
        '    case ":${PATH}:" in' \
        '        *:"${_dir}":*) ;;' \
        '        *) export PATH="${_dir}:${PATH}" ;;' \
        '    esac' \
        'done' \
        'unset _dir' \
        "export NPM_CONFIG_PREFIX=\"/home/${AGENT_USER}/.npm-global\"" \
        'export UV_LINK_MODE="copy"' \
        "export UV_CACHE_DIR=\"/home/${AGENT_USER}/.cache/uv\"" \
        "export UV_PYTHON_INSTALL_DIR=\"/home/${AGENT_USER}/.local/share/uv/python\"" \
        "export PIXI_HOME=\"/home/${AGENT_USER}/.pixi\"" \
        "export RATTLER_CACHE_DIR=\"/home/${AGENT_USER}/.cache/rattler\"" \
        "export CARGO_HOME=\"/home/${AGENT_USER}/.cargo\"" \
        "export HF_HOME=\"/home/${AGENT_USER}/.cache/huggingface\"" \
        "export TRITON_CACHE_DIR=\"/home/${AGENT_USER}/.cache/triton\"" \
        "export TORCHINDUCTOR_CACHE_DIR=\"/home/${AGENT_USER}/.cache/torchinductor\"" \
        'export FASTMCP_SHOW_SERVER_BANNER="0"' \
        > /etc/profile.d/sandbox-env.sh \
    && chmod 644 /etc/profile.d/sandbox-env.sh

RUN install -m 0644 /dev/stdin /etc/profile.d/99-sandbox-status.sh <<'EOF'
case "$-" in
    *i*)
        _sbx_mode="Level 1 (sudo)"
        awk '$2 == "/" && $4 ~ /(^|,)ro(,|$)/ {found=1} END {exit !found}' /proc/mounts 2>/dev/null && _sbx_mode="Level 2 (Hardened / ro rootfs)"
        _sbx_gpu="CPU-only"
        if [ -e /dev/dxg ] || [ -e /dev/nvidiactl ]; then _sbx_gpu="NVIDIA GPU"; fi
        _sbx_win="C:\ hidden"
        [ -d /mnt/c ] && _sbx_win="WARNING: /mnt/c present"
        _sbx_net="direct"
        if ! awk 'NR>2 && $1 !~ /^lo:/ {found=1} END {exit !found}' /proc/net/dev 2>/dev/null; then
            _sbx_net="air-gapped (offline)"
        elif [ -n "${SANDBOX_PROXY:-${http_proxy:-}}" ]; then
            _sbx_net="Squid proxy"
        fi
        printf '[Sandbox] %s | %s | %s | Net: %s\n' "$_sbx_mode" "$_sbx_gpu" "$_sbx_win" "$_sbx_net"
        unset _sbx_mode _sbx_gpu _sbx_win _sbx_net
        ;;
esac
EOF

# Harden sshd: key-only auth, single allowed user, disable agent/X11 forwarding, local TCP forwarding enabled
RUN cat <<EOF > /etc/ssh/sshd_config.d/10-agent-sandbox.conf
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
EOF

# Remove baked-in host keys so each container instance generates its own on boot
RUN rm -f /etc/ssh/ssh_host_*

COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN sed -i 's/\r$//' /usr/local/bin/entrypoint.sh && chmod +x /usr/local/bin/entrypoint.sh

EXPOSE 22 2222

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
