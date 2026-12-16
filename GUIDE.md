# Complete Architecture, Operations & Advanced Reference (`GUIDE.md`)

> **First time here?** Start with [START_HERE.md](START_HERE.md) (or run `powershell -ExecutionPolicy Bypass -File .\setup-win11.ps1` / open [docs/Agent_Sandbox_Guide_Win11.html](docs/Agent_Sandbox_Guide_Win11.html)).  
> **GUIDE.md** is the single consolidated technical reference covering architecture, security modes (`Levels 1–3`), file transfers, parallel projects, installing Desktop Apps vs. CLIs, how built-in `bwrap` harnesses relate to Desktop Apps & sciCORE HPC, the optional Podman Desktop alternative (`sandbox.ps1`), and 2026 GPU alternatives.

> [!WARNING]
> **NOT AN APPROVED SYSTEM (Public & Non-Sensitive Experimentation Only):** This sandbox and proxy guide has **not** undergone a University of Basel [Data Protection Review](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Data-protection-review.html) (DPO + CISO protection needs analysis / DPIA) and carries **no Commissioned Data Processing Contract / Data Processing Agreement (CDPC / DPA)** for external cloud LLMs—it is **not approved, reviewed, or certified in any way** as an institutional service. It exists solely to make local testing, coding, and experimentation with non-personal / public data safer for your workstation. **Never** use it with Confidential (Class II: e.g., personal, HR/student, or unpublished sensitive research data) or Secret (Class III: e.g., medical/patient/genetic/HRA data, confidential contracts, or keys/credentials)—note that **pseudonymized data is still personal data** under [Basel-Stadt IDG-BS / Swiss FADP / EU-GDPR](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Legal-grounds.html) and that any sensitive file in a mixed folder raises the **protection class of the whole folder**—because external LLMs still receive accessed context, and university members bear joint responsibility under the mandatory data & information classification directive (effective Oct 1, 2025). Official resources: [UniBas Data Protection Portal](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection.html) | [Approval of New IT Services & Review](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Data-protection-review.html) | [Teaching & Research (CDPC / Consent)](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Data-protection-in-teaching-and-research.html) | [Glossary & FAQ](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Data-protection-Glossary-and-FAQ.html) | [Trainings & Data Classification](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/E-learning-Tool-and-training.html) — questions: `datenschutz@unibas.ch` (Tel. `+41 61 207 31 22`).

---

## 1. Architecture: How Podman Layers, Volumes & Storage Work

An isolated Podman sandbox cleanly separates three concerns:

```text
  (OS + global tools     ──► Containerfile / Image)      [disposable]
+ (persistent user data  ──► Podman Named Volumes)       [preserved across resets]
+ (ports, GPU, network   ──► podman run flags)           [changeable via mode/reset]
```

### Recipe → Template → Live Container
1. **`Containerfile`:** Plain-text recipe (Ubuntu `26.04`, `openssh-server`, `sudo`, `build-essential`, `gfortran`, `rustc`/`cargo`, `cmake`, `ninja-build`, Python + pinned `uv`/`uvx` & `pixi`, `nodejs`/`npm`/`tsx`, media tools, non-root `agent` UID/GID `1000`, and an interactive `/etc/profile.d/99-sandbox-status.sh` banner showing active isolation boundaries on SSH login).
2. **Image (`localhost/agent-sandbox:latest`):** Read-only OverlayFS template shared cleanly across any number of parallel project containers (`0` duplicated OS GBs).
3. **Named Volume (`wsl2-podman-home` → `/home/agent`):** Stores all your code, virtualenvs, dotfiles, caches (`HF_HOME`, `UV_CACHE_DIR`, `PIXI_HOME`), and Desktop IDE remote servers cleanly outside the container's throwaway layer. Deleting files inside a named volume immediately frees disk space, and recreating containers to change GPU, ports, RAM, or security level keeps `/home/agent` untouched.

### Files in This Folder

| File | Role |
| :--- | :--- |
| `START_HERE.md` | 4-Stage Ladder quickstart + visual 4-stage roadmap (`WSL2 -> GPU -> Podman -> Squid`) |
| `setup-win11.ps1` | Guided interactive Win11 PowerShell installer (`-DryRun`, explains each boundary) |
| `AGENT_SETUP_GUIDE.md` | Machine-readable runbook with safety red lines for AI-guided setup |
| `GUIDE.md` | Consolidated architecture, modes, file transfer, Desktop/CLI setup, `bwrap`/sciCORE comparison, Path B & GPU reference |
| `.gitignore` / `.containerignore` / `.gitattributes` | Never commit keys/data; never bake secrets into images; force LF line endings |
| `Containerfile` / `entrypoint.sh` | Ubuntu 26.04 image + dual-mode SSH entrypoint (Level 1 `:22` & Level 2 `:2222`) |
| `sandbox.sh` / `sandbox.ps1` | Lifecycle helpers (`start`, `stop`, `mode`, `check`, `audit`, `export`, `reload-proxy`) |
| `proxy/*` & `proxy-config/profiles/*.txt` | Optional Squid allowlist + `socat` SSH relay (`core`, `bio`, `ml`, `agents`, `rust`) |
| `docs/` | Simple Quick Start (`docs/index.html`), 5-slide Quick-Start (`Agent_Sandbox_QuickStart.pptx`), Interactive Wizard (`docs/wizard.html`), full HTML handbook (`9` SVGs), `.docx`, and `20`-slide illustrated `.pptx` |

---

## 2. Security Levels 1–3, Modular Squid Proxy & Zero-Trust API Keys

Use **`./sandbox.sh mode <preset>`** to switch cleanly between security postures while preserving `wsl2-podman-home`:

| Preset / Level | Command | What It Enforces | Trade-Off |
| :--- | :--- | :--- | :--- |
| **Standard (Level 1)** | `./sandbox.sh mode standard` | Hyper-V WSL2 VM (`C:\` & interop off), rootless UID mapping, `mask=/proc/{kallsyms,modules}`, `--dns-search=.`, `--tz=local`, `ForwardAgent no`, `USE_GPU=auto` | Full convenience (`sudo apt` works inside box) |
| **Hardened (Level 2)** | `./sandbox.sh mode hardened` | Non-root `sshd` (:2222, **no `sudo`**), `--cap-drop=ALL`, `no-new-privileges`, `--read-only` rootfs + `tmpfs`, masked SUID tools, `16g` RAM / `4` CPU / `1000` PID caps, `pasta:--no-map-gw`, immutable `/run/secrets/authorized_keys`, RAM-only `/run/sshd/ssh_host_ed25519_key` | `uv`/`pixi`/`npm`/`cargo` in `/home/agent` keep working; OS `apt` installs blocked until you return to `standard` |
| **Squid Allowlist (`proxy`)** | `./sandbox.sh mode proxy` *(or `hardened-proxy`)* | Attaches sandbox to `--internal` network (`wsl2-podman-net`, no default gateway); Squid rejects unlisted domains *before DNS* and blocks LAN/CGNAT IPs | Allows `core,bio,ml,agents` by default (`PyPI`, `GitHub`, `PyTorch`, `pixi`, `HuggingFace`, `Anthropic/OpenAI/npm`); reload live with `PROXY_PROFILES=... ./sandbox.sh reload-proxy` |
| **Air-Gapped (Level 3)** | `./sandbox.sh mode offline` | Level 2 kernel hardening + `--network none` (zero internet or LAN) | SSH disabled; attach via `podman exec -it -u agent WSL2-Podman-Box bash` |

- **Custom `PROXY_PROFILES` persist across reboots:** Running `./sandbox.sh start` after a Windows reboot keeps the active allowlist inside `WSL2-Podman-Proxy` without needing to re-specify `PROXY_PROFILES`. Pass `PROXY_PROFILES=core,bio,ml,agents ./sandbox.sh reload-proxy` whenever you want to update domains live.
- **Verify anytime:** Run `./sandbox.sh check` on the host and `./sandbox.sh audit` inside a running container (`CapEff: 0000000000000000`, `NoNewPrivs: 1`, `ro` rootfs in Level 2).
- **Zero-Trust CLI API Keys (Desktop vs. CLI):** Desktop IDE Remote-SSH keeps API keys on Windows naturally. For **CLI agents inside containers** (`claude`, `opencode`, `codex`), avoid storing real billing keys inside the box: run a lightweight **LiteLLM proxy** on the WSL2 host (`chmod 600 ~/.llm.env`) and pass a dummy key (`sk-sandbox-fake-key`) into the sandbox.
- **Nuances:** Squid filters domain/SNI (not URL paths, so `.github.com` permits HTTPS pushes); depending on host `aardvark-dns`, use `mode offline` when running fully offline local experiments or testing untrusted repositories. Pass `PERSIST_HOST_KEY=1` only if you intentionally want a persistent Level 2 host key stored under `~/.ssh/host_ed25519_key`. Note: manual Windows PowerShell pipes append `\r\n`, in which case Level 2 automatically falls back to a stripped `/run/sshd/authorized_keys` copy (whereas `setup-win11.ps1` writes pure LF bytes via `base64 -di` so Level 2 uses immutable `/run/secrets/authorized_keys` directly).

> [!WARNING]
> **EVEN MAXIMUM PROTECTION IS NOT AN APPROVED SYSTEM FOR CONFIDENTIAL OR SECRET DATA:** Even at Stage 4 / Level 3 (`--read-only`, Squid domain allowlists, or `--network none`), this setup has **not** passed a DPO + CISO [Data Protection Review](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Data-protection-review.html) / protection needs analysis and has **no [CDPC / DPA](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Data-protection-in-teaching-and-research.html)**—it is **not approved, reviewed, or certified in any way** for Confidential (Class II) or Secret (Class III) data (including personal, **pseudonymized**, HR/student, unpublished sensitive research, patient/medical/genetic, or contract-bound data; mixed folders inherit the highest class). Local controls only limit workstation risk during experimentation while external LLMs still receive accessed context. Consult the [UniBas Data Protection Portal](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection.html), [Glossary & FAQ](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Data-protection-Glossary-and-FAQ.html), [Trainings & Data Classification](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/E-learning-Tool-and-training.html), and [Legal Grounds](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Legal-grounds.html), or contact `datenschutz@unibas.ch` (`+41 61 207 31 22`).

<details>
<summary>Advanced: Raw manual podman run & proxy commands (under the hood)</summary>

```bash
# Manual Core launch (Path A):
podman volume create wsl2-podman-home
podman run -d --name WSL2-Podman-Box --hostname WSL2-Podman-Box \
  --init --tz=local --dns-search=. \
  --security-opt=mask=/proc/kallsyms --security-opt=mask=/proc/modules \
  --pids-limit=1024 --shm-size=2g \
  --device nvidia.com/gpu=all --security-opt=label=disable \
  -p 127.0.0.1:2222:22 \
  --secret wsl2_podman_box_pubkey,target=authorized_keys,mode=0444 \
  -v wsl2-podman-home:/home/agent localhost/agent-sandbox:latest

# Optional pinned base build & nvcc devel build:
# podman build --build-arg BASE_IMAGE=docker.io/library/ubuntu:26.04@sha256:<digest> -t agent-sandbox:latest .
# podman build --build-arg BASE_IMAGE=docker.io/nvidia/cuda:12.8.1-devel-ubuntu24.04 -t agent-sandbox:latest .
```

</details>

---

## 3. Moving Files Safely (Zero `C:\` Mounts)

1. **Strictest (Zero Bind Mounts):** Drag-and-drop into **Antigravity / VS Code Remote-SSH Explorer** (automatic SFTP), **WinSCP / FileZilla** (`sftp://agent@127.0.0.1:2222`), or PowerShell `scp`.
2. **Scoped `IO_DIR` Staging Dropbox (Fastest for Multi-GB Datasets):** Mounts only `~/sandbox-io/input` (`:ro,z,nosuid,nodev`) and `~/sandbox-io/output` (`:rw,z,nosuid,nodev`), browsable in Windows Explorer at `\\wsl.localhost\Ubuntu\home\<user>\sandbox-io` (Pin to Quick Access, or map the share root non-persistently with `net use Z: "\\wsl.localhost\Ubuntu"` then browse `home\<user>\sandbox-io` inside `Z:` — Windows rejects `net use` on subdirectories with System error 67).
   ```bash
   IO_DIR=~/sandbox-io ./sandbox.sh reset
   # Export finished regular files safely (O_NOFOLLOW skips symlinks):
   IO_DIR=~/sandbox-io ./sandbox.sh export ~/safe-results
   ```
   When the `acl` package (`setfacl`) is installed, `sandbox.sh` sets POSIX default ACLs (`setfacl -d`) so Windows Explorer can rename and delete files inside agent-created subfolders cleanly. **Always inspect scripts/macros/SVGs in `output/` before opening on Windows.**

---

## 4. Parallel Projects, Multiple Volumes & Backups

- **Second completely isolated project (`proj-vision`, reusing 0 extra OS GBs):**
  1. Generate `~/.ssh/proj_vision_ed25519` on Windows, register secret `proj_vision_pubkey`, and add `Host proj-vision` (`Port 2224`, `ForwardAgent no`, `UserKnownHostsFile ~/.ssh/known_hosts_proj_vision`) to `~/.ssh/config`.
  2. Launch in Ubuntu WSL2:
     ```bash
     BOX_NAME=proj-vision HOME_VOL=vol-vision SSH_PORT=2224 SECRET_NAME=proj_vision_pubkey IO_DIR=~/sandbox-io-vision ./sandbox.sh start
     ```
- **Multiple named volumes (datasets / caches):** Attach extra volumes with `-v ml-datasets:/data:ro -v hf-cache:/home/agent/.cache/huggingface`.
- **Back up or move a volume:**
  ```bash
  podman volume export wsl2-podman-home -o ~/wsl2-podman-home-backup.tar
  podman volume create wsl2-podman-home
  podman volume import wsl2-podman-home ~/wsl2-podman-home-backup.tar
  # Restore rootless ownership after import:
  ssh WSL2-Podman-Box "sudo chown -Rh agent:agent /home/agent"
  ```

<details>
<summary>Advanced: Migrate an older container without a Named Volume + reclaim WSL2 disk space</summary>

```bash
# Migrate writable-layer /home/agent safely into wsl2-podman-home:
podman stop WSL2-Podman-Box
podman rename WSL2-Podman-Box WSL2-Podman-Box-backup
podman cp WSL2-Podman-Box-backup:/home/agent/. - > ~/wsl2-home-backup.tar
podman volume create wsl2-podman-home
podman volume import wsl2-podman-home ~/wsl2-home-backup.tar
./sandbox.sh start
# Clear Windows known_hosts, run: ssh WSL2-Podman-Box "sudo chown -Rh agent:agent /home/agent"
# Verify ~/workspace, then delete backup container: podman rm WSL2-Podman-Box-backup

# Reclaim WSL2 virtual disk space on Windows PowerShell (Admin):
wsl --shutdown
wsl --manage Ubuntu --set-sparse true
```

</details>

---

## 5. How Built-In CLI Sandboxes (`bwrap`) Relate to Desktop Apps & sciCORE HPC

Many users ask why this repository focuses on **Rootless Podman + Desktop Remote-SSH** rather than shipping a standalone Bubblewrap (`bwrap`) shell script. On Linux and WSL2, modern CLI agent harnesses (such as Claude Code `/sandbox` and Codex) already use Linux namespaces / `bwrap` under the hood to isolate spawned shell commands, and shared HPC clusters like **sciCORE** (`docs.scicore.unibas.ch/HPC%20Cluster/usingagents/`) deploy Bubblewrap centrally on login nodes where container daemons or `sudo` are unavailable.

- **Where built-in `bwrap` shines (and on sciCORE):** Quick CLI-only runs on an already-configured Linux host or shared HPC node with direct access to multi-TB cluster storage and centrally managed profiles.
- **Why local Windows 11 workstations step up to Rootless Podman:**
  1. **Desktop Apps over SSH:** **Antigravity Desktop**, **Claude Desktop (Code tab → SSH)**, and **OpenCode Desktop** connect natively to Podman's hardened OpenSSH endpoint (`127.0.0.1:2222`) while keeping GUI rendering and API keys on Windows — avoiding `\\wsl.localhost\` path glitches and keeping secrets outside the box.
  2. **Clean OS & `sudo` boundary:** Level 1 gives full `sudo apt install` + compilers without touching WSL2 or Windows; Level 2 freezes the rootfs `--read-only` with `--cap-drop=ALL`.
  3. **2-second reset & per-project isolation:** Replace the container shell without touching `/home/agent`, and enforce pre-DNS domain filtering via Squid or `--network none`.

### Installing & Connecting AI Agents (Desktop Apps on Windows 11 vs. CLIs Inside Sandbox)

| Agent | Desktop App (Windows 11 → Remote-SSH into `WSL2-Podman-Box`) | CLI Equivalent (Run inside `ssh WSL2-Podman-Box` + `tmux`) |
| :--- | :--- | :--- |
| **Antigravity** | Install from **https://antigravity.google** → `Ctrl+Shift+P` → **Connect to SSH Host...** → `WSL2-Podman-Box` → `/home/agent/workspace` | `curl -fsSL https://antigravity.google/cli/install.sh \| bash`<br>then `tmux new -s agy` → `cd ~/workspace && agy` |
| **Claude Code** | Install **Claude Desktop** from **https://claude.ai/download** → **Code** tab → **SSH** → `WSL2-Podman-Box` | `curl -fsSL https://claude.ai/install.sh \| bash`<br>then `tmux new -s claude` → `cd ~/workspace && claude` |
| **OpenCode** | Install **OpenCode Desktop** from **https://opencode.ai/download** → **Add SSH server** → `WSL2-Podman-Box` | `curl -fsSL https://opencode.ai/v2/install \| bash` *(or `npm install -g @opencode/cli@latest`)*<br>then `tmux new -s opencode` → `cd ~/workspace && opencode` |

*(Optional Windows-native CLI installers for host-side testing only: `irm https://antigravity.google/cli/install.ps1 | iex` and `irm https://claude.ai/install.ps1 | iex`. Inside Squid proxy mode, enable `agents` in `PROXY_PROFILES` so `.antigravity.google`, `.claude.ai`, `.anthropic.com`, `.openai.com`, and `.opencode.ai` stay reachable.)*

---

## 6. Secondary Alternative: Windows 11 Podman Desktop (`sandbox.ps1`)

Prefer managing containers from Windows PowerShell & **Podman Desktop UI** (`Win11-Podman-Box`, localhost port **`2223`**, Named Volume `win11-podman-home`) instead of Ubuntu WSL2?

1. **Verify rootless Podman VM & disable `C:\` automount inside the VM:**
   ```powershell
   podman machine inspect --format "{{.Rootful}}"   # Must print: false
   podman machine init --now agent-vm               # Optional dedicated VM
   podman system connection default agent-vm
   podman machine ssh agent-vm
   # Inside Podman VM: append only [automount]\nenabled = false to /etc/wsl.conf (do NOT disable [interop] inside Podman Desktop's managed VM), then:
   podman machine stop agent-vm
   podman machine start agent-vm
   podman machine ssh agent-vm "mountpoint /mnt/c; ls -A /mnt/c"   # Expect 'not a mountpoint' & empty output
   ```
2. **Optional GPU CDI inside Podman VM (Fedora-based):** Install `nvidia-container-toolkit` (`dnf install -y nvidia-container-toolkit`) and run `sudo mkdir -p /etc/cdi && sudo nvidia-ctk cdi generate --output=/etc/cdi/nvidia.yaml && sudo chmod 644 /etc/cdi/nvidia.yaml`.
3. **Allow local script once & build:**
   ```powershell
   Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
   .\sandbox.ps1 check
   .\sandbox.ps1 build
   ```
4. **Windows SSH key + secret (`entrypoint.sh` strips `\r` safely inside Linux, omit `-N '""'`):**
   ```powershell
   ssh-keygen -t ed25519 -f "$HOME\.ssh\win11_podman_box_ed25519" -C "Win11-Podman-Box"
   podman secret ls   # Run 'podman secret rm win11_podman_box_pubkey' first only if replacing an existing key
   Get-Content "$HOME\.ssh\win11_podman_box_ed25519.pub" -Raw | podman secret create win11_podman_box_pubkey -
   # Add Host Win11-Podman-Box (HostName 127.0.0.1, Port 2223, User agent, ForwardAgent no, UserKnownHostsFile ~/.ssh/known_hosts_win11_podman_box) to $HOME\.ssh\config
   ```
5. **Launch, switch modes, audit & export safely:**
   ```powershell
   .\sandbox.ps1 start
   .\sandbox.ps1 audit
   .\sandbox.ps1 mode hardened-proxy     # standard | hardened | proxy | hardened-proxy | offline
   .\sandbox.ps1 export -ExportDest "$HOME\safe-results" -IoDir /home/user/sandbox-io
   ```

---

## 7. 2026 GPU-Capable Alternatives on Windows 11 & Troubleshooting

Because Linux CUDA on Windows 11 flows through WSL2 `/dev/dxg` (GPU-PV), almost all other microVM and user-space kernel sandboxes either fail on Windows 11 RTX GPUs, charge institutional license fees, or weaken tool isolation:

| Option | Win11 RTX GPU? | Isolation vs. This Guide | License & Practical Caveats |
| :--- | :--- | :--- | :--- |
| **WSL2 (`C:\` off) + Rootless Podman (L1–L3)** | **Yes (Full CDI)** | Hyper-V VM + userns + L2 (`--cap-drop=ALL`, `--read-only`, non-root `sshd`, RAM host key) + L3 `--network none` | **Apache 2.0 Free.** Full Desktop Remote-SSH, L1 `sudo`, 2s reset. Shares 1 WSL2 kernel across containers. |
| **NVIDIA OpenShell (CNCF)** | **Experimental on WSL2** | Strong control plane (Supervisor + Cedar policy + L7 proxy + opaque secret brokering) | **Apache 2.0 Free.** Known WSL2 K3s/GPU onboarding stalls; heavier control plane; not built for simple IDE Remote-SSH. |
| **CLI Harnesses (`claude /sandbox`, `srt`, `bwrap`)** | **Yes** (inherits WSL2) | **Weaker:** default `/sandbox` wraps spawned bash commands (file tools/MCP/hooks run outside jail) | Free/tool-dependent. Built into CLI tools & sciCORE HPC; **no `sudo`**, **no OS reset**, **no Desktop SSH**. |
| **Dev Containers (Podman vs. Docker)** | **Yes** (via WSL2) | Equivalent **only** in Named-Volume clone mode (defaults mount `C:\`) | Podman: **Apache 2.0 Free**. Docker Desktop SSA requires **paid seats** for many non-student university staff & orgs ≥250 staff / ≥$10M revenue. |
| **Docker `sbx` / gVisor `nvproxy` / Win Sandbox `.wsb` / Hyper-V DDA** | **No Linux CUDA on Win11** | Hardware microVM (`sbx`, `.wsb`) or Go Sentry kernel (`runsc`) | `sbx` VFIO GPU is bare-metal Linux only; `nvproxy` rejects `/dev/dxg`; `.wsb` lacks Linux CUDA; DDA detaches entire RTX card from Windows. |

### Native Linux Hosts & Quick Troubleshooting
- **Native Linux host:** Skip all WSL2 steps (`wsl.conf`, `wsl --shutdown`, key piping across VMs); run `./sandbox.sh` directly against your native NVIDIA Linux driver + CDI (note there is no outer Hyper-V VM on Native Linux, so containers share the Linux host kernel).
- **Web UI preview (Jupyter / Streamlit / OpenCode Web):** `ssh -N -L 127.0.0.1:8080:127.0.0.1:8080 WSL2-Podman-Box`
- **`REMOTE HOST IDENTIFICATION HAS CHANGED`:** Clear `Remove-Item "$HOME\.ssh\known_hosts_wsl2_podman_box" -ErrorAction SilentlyContinue` in PowerShell after recreating containers in Level 1 or switching modes.
- **`UNPROTECTED PRIVATE KEY FILE`:** `icacls "$HOME\.ssh\wsl2_podman_box_ed25519" /inheritance:r /grant:r "$($env:USERNAME):(R)"`
- **Container stops 8s after closing WSL2:** Keep one Ubuntu WSL2 terminal open or run `sudo loginctl enable-linger $USER` once in WSL2.
