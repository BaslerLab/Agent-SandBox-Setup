# Start Here — 4-Stage Onboarding Ladder (WSL2 -> GPU -> Podman -> Squid)

```mermaid
flowchart LR
    S1["Stage 1 (~5 min, Default)
    Isolated WSL2 Only
    No C: mount, Z: drive, Desktop App / CLI"]
    S2["Stage 2 (0–2 min, Opt.)
    NVIDIA RTX GPU
    WSL2 auto / Podman CDI"]
    S3["Stage 3 (+10 min, Opt.)
    Rootless Podman
    2s reset, Desktop SSH, L1–L2"]
    S4["Stage 4 (+5 min, Opt.)
    Network Lockdown
    Squid allowlist or Air-Gap"]
    S1 --> S2 --> S3 --> S4
```
*(Start at **Stage 1 (~5 min)** for an isolated Linux workspace + mapped `Z:` drive + direct Desktop app connection with zero Podman or GPU setup, and add **Stages 2–4** later without redoing WSL2. Grab the visual **5-slide beginner deck** ([`docs/Agent_Sandbox_QuickStart.pptx`](docs/Agent_Sandbox_QuickStart.pptx)), or read the full HTML, Word, and 20-slide illustrated PowerPoint guides in `docs/`.)*

> **Recommended Default Start:** **Stage 1 (Ubuntu WSL2 Only — `[automount] enabled = false`, `[interop] enabled = false`)**. Whenever you want more isolation later, add **Stage 2** (GPU), **Stage 3** (Rootless Podman containers + Remote-SSH for 2-second OS resets & Level 2 Read-Only hardening), or **Stage 4** (Squid allowlist proxy / air-gap).

> [!WARNING]
> **NOT AN APPROVED SYSTEM (Public & Non-Sensitive Experimentation Only):** This sandbox and proxy guide has **not** undergone a University of Basel [Data Protection Review](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Data-protection-review.html) (DPO + CISO protection needs analysis / DPIA) and carries **no Commissioned Data Processing Contract / Data Processing Agreement (CDPC / DPA)** for external cloud LLMs—it is **not approved, reviewed, or certified in any way** as an institutional service. It exists solely to make local testing, coding, and experimentation with non-personal / public data safer for your workstation. **Never** use it with Confidential (Class II: e.g., personal, HR/student, or unpublished sensitive research data) or Secret (Class III: e.g., medical/patient/genetic/HRA data, confidential contracts, or keys/credentials)—note that **pseudonymized data is still personal data** under [Basel-Stadt IDG-BS / Swiss FADP / EU-GDPR](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Legal-grounds.html) and that any sensitive file in a mixed folder raises the **protection class of the whole folder**—because external LLMs still receive accessed context, and university members bear joint responsibility under the mandatory data & information classification directive (effective Oct 1, 2025). Official resources: [UniBas Data Protection Portal](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection.html) | [Approval of New IT Services & Review](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Data-protection-review.html) | [Teaching & Research (CDPC / Consent)](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Data-protection-in-teaching-and-research.html) | [Glossary & FAQ](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Data-protection-Glossary-and-FAQ.html) | [Trainings & Data Classification](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/E-learning-Tool-and-training.html) — questions: `datenschutz@unibas.ch` (Tel. `+41 61 207 31 22`).

### Choose How You Want to Set Up

- **Simple Quick-Start Page (Recommended Beginner UI):** Open [`docs/index.html`](docs/index.html) (or live at **https://baslerlab.github.io/Agent-SandBox-Setup/**) — one simple command per step with plain-English "What Is What?" explanations, and a button to jump to the full **[`docs/wizard.html`](docs/wizard.html)** Interactive Setup Wizard for GPU, Podman, Level 2/3, or Squid Proxy options.
- **Option A — Guided Interactive Script *(PowerShell, installs Stage 1 + Stage 3 Path A)*:** Prints *why* each boundary matters, asks `[Y/n]`, and automates staging, SSH keys, and launch cleanly (supports `-DryRun`):
  ```powershell
  powershell -ExecutionPolicy Bypass -File .\setup-win11.ps1
  ```
- **Option B — AI-Assisted Onboarding:** Open this folder in **Antigravity, Claude Code, OpenCode, or Codex** on Windows 11 and paste:
  > *"Read AGENT_SETUP_GUIDE.md and START_HERE.md (and GUIDE.md) completely, check my PC read-only first, ask me what stage I want (Stage 1 WSL2-only or Stage 3 Rootless Podman), and guide me one step at a time—never mounting C:\ or copying private SSH keys."*
- **Option C — Manual 4-Stage Ladder Below** (stop at Stage 1 in ~5 minutes, or continue straight through Stage 3).

### Why This Setup? (Honest Trade-Off vs. Easier Options)
- **Honest downside:** ~15-minute one-time setup across Windows PowerShell + Ubuntu WSL2, and containers share one WSL2 Linux kernel (plus manual start or `loginctl enable-linger` after reboots).
- **Why easier Windows 11 options hit major walls with RTX GPUs:** CLI harnesses (`claude /sandbox`, `bwrap`) are CLI-only with weaker MCP/tool isolation and no `sudo`/OS reset; Docker Desktop requires paid seats for many university staff/orgs and Docker `sbx` microVMs **cannot pass local Windows 11 GPUs**; Windows Sandbox lacks Linux CUDA and wipes on close; gVisor `nvproxy` fails on WSL2 `/dev/dxg`; NVIDIA OpenShell is still experimental on WSL2.
- **What this setup uniquely delivers:** Full local RTX CUDA (`/dev/dxg`), 100% Apache 2.0 free, Desktop IDE Remote-SSH (billing API keys stay on Windows), zero `C:\` mounts, Level 1 `sudo` or Level 2/3 lockdown, and 2-second OS resets.

---

## Manual 4-Stage Ladder (Start at Stage 1, Upgrade Anytime)

### Stage 1 (Default Start, ~5 min): Activate & Isolate Ubuntu WSL2, Map Drive `Z:` & Connect Desktop App *(No Podman, No GPU)*

> **University of Basel PC — WSL2 not activated yet?** Write to **`support-its@unibas.ch`** (**Support ITS of the University of Basel**), send them your **Computer ID** (usually printed on a sticker on the machine), and ask them to activate **WSL2** (and *Virtual Machine Platform*). Once ITS activates it, everything below runs without Windows Admin rights.

<details>
<summary>Checking WSL2 status &amp; personal Admin PC enablement (if not on a managed University PC)</summary>

1. **Check status first (PowerShell):** Run `wsl --status`.
2. **Standard install (Admin PowerShell):** Run `wsl --install -d Ubuntu` (if the Microsoft Store is blocked on a managed PC after ITS enables WSL2, run `wsl --install --web-download -d Ubuntu`), reboot if asked, and create your Linux username/password.
3. **If `wsl --install` fails because Windows features are disabled:** Run both in **Admin PowerShell**, reboot Windows, then finish setup:
   ```powershell
   dism.exe /online /enable-feature /featurename:Microsoft-Windows-Subsystem-Linux /all /norestart
   dism.exe /online /enable-feature /featurename:VirtualMachinePlatform /all /norestart
   # Reboot Windows, then in Admin PowerShell:
   wsl --set-default-version 2
   wsl --update
   wsl --install -d Ubuntu
   ```
4. **Common blockers:** Error `0x80370102` -> enable **Intel VT-x / AMD-V (SVM)** in BIOS; `wsl -l -v` shows **VERSION 1** -> run `wsl --update` then `wsl --set-version Ubuntu 2`.

</details>

Run these individual steps in order:

1. **Inside Ubuntu WSL2 — inspect & write `/etc/wsl.conf` (keeps your Linux `default` user while hiding `C:\`):**
```bash
cat /etc/wsl.conf
sudo tee /etc/wsl.conf <<EOF
[user]
default=$(whoami)

[boot]
systemd=true

[automount]
enabled=false

[interop]
enabled=false
appendWindowsPath=false
EOF
```
2. **In Windows PowerShell (never inside Ubuntu!) — restart WSL2 and confirm `C:\` is unmounted (`not a mountpoint` or `No such file or directory`):**
```powershell
wsl --shutdown
wsl -d Ubuntu -- mountpoint /mnt/c
```
3. **Open WSL2 in Windows 11 & create `~/workspace` (Start Menu -> *Ubuntu*, Windows Terminal dropdown, or PowerShell `wsl -d Ubuntu`):**
```bash
mkdir -p ~/workspace
sudo apt-get update && sudo apt-get install -y git curl tmux python3
whoami
```
4. **In Windows 11 — open Ubuntu files in Explorer (right-click -> Pin to Quick Access) or map the Ubuntu root share as Drive `Z:` for File Explorer drag-and-drop only:**
```powershell
explorer.exe "\\wsl.localhost\Ubuntu\home\<YOUR_LINUX_USER>\workspace"
# Optional drive letter (must use the share root — subdirectories fail with System error 67; omit /persistent:yes):
net use Z: "\\wsl.localhost\Ubuntu"
```
*(In `Z:\`, open `Z:\home\<YOUR_LINUX_USER>\workspace`. Never double-click untrusted agent-generated scripts or HTML files in Explorer.)*

**Connect your Desktop AI app directly to WSL2 (you can stop right here!):** Connect **Antigravity Desktop** (`Ctrl+Shift+P` → **Connect to WSL**) or **Claude Desktop** (**Code** tab → **Environment: WSL** → `Ubuntu`) directly to `~/workspace`, or run **OpenCode** / CLI agents (`opencode`, `opencode serve`, `claude`, `agy`) inside Ubuntu. *(Drive `Z:` / Explorer is strictly for one-way File Explorer drag-and-drop — never open `Z:\` inside a Windows-host AI app. Stage 1 keeps Windows `C:\` hidden; outbound internet and WSL2-stored credentials remain accessible until Stages 3–4.)*

**How to Make This More Advanced Later:** Keep this isolated WSL2 workspace and open [`docs/wizard.html`](docs/wizard.html) whenever you want **Stage 2** (NVIDIA RTX GPU passthrough), **Stage 3** (Rootless Podman containers with 2-second OS resets, Read-Only OS hardening, and encrypted Remote-SSH `:2222` / `:2223` while keeping private keys on Windows), **Stage 4** (Squid domain allowlist proxy or offline `--network none` air-gap), or optional direct SSH into WSL2.

---

### Stage 2 (Optional, 0–2 min): NVIDIA RTX GPU Support *(Skip if CPU-Only)*
- **Stopping at Stage 1 (WSL2 Only)?** **0 extra steps** — keep your standard Windows NVIDIA driver (never install a Linux GPU driver inside WSL2) and run `nvidia-smi` inside Ubuntu to verify GPU access immediately.
- **Upgrading to Stage 3 (Rootless Podman)?** Register NVIDIA's CDI toolkit once inside **Ubuntu WSL2** (`USE_GPU=auto` falls back to CPU-only automatically if skipped):
```bash
curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey | sudo gpg --dearmor --yes -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg
curl -fsSL https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list | sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' | sudo tee /etc/apt/sources.list.d/nvidia-container-toolkit.list
sudo apt-get update && sudo apt-get install -y nvidia-container-toolkit
sudo mkdir -p /etc/cdi && sudo nvidia-ctk cdi generate --output=/etc/cdi/nvidia.yaml && sudo chmod 644 /etc/cdi/nvidia.yaml
```

---

### Stage 3 (Optional, +10 min): Add Rootless Podman *(2s OS Reset, Desktop Remote-SSH & Multi-Project)*
Install Podman inside your already-isolated **Ubuntu WSL2** distro and verify rootless mode:
```bash
sudo apt-get update && sudo apt-get install -y podman openssh-client acl
podman info --format 'rootless={{.Host.Security.Rootless}}'
```
#### Stage 3a — Stage Recipe Files & Build Image (`3–8 min`)
From **Windows PowerShell** (inside this downloaded folder; `cmd /c` prevents PowerShell 5.1 from altering binary `.tar` stdout):
```powershell
wsl -d Ubuntu -- mkdir -p ~/agent-sandbox
cmd /c "tar --exclude=keys --exclude=docs --exclude=.git -cf - . | wsl -d Ubuntu -- tar -xf - -C ~/agent-sandbox"
```
Inside **Ubuntu WSL2**:
```bash
cd ~/agent-sandbox
sed -i 's/\r$//' *.sh proxy/*.sh
chmod +x entrypoint.sh sandbox.sh proxy/*.sh
./sandbox.sh check
./sandbox.sh build
```

#### Stage 3b — Generate Dedicated SSH Key (Private Key Stays on Windows!)
From **Windows PowerShell**:
```powershell
mkdir "$HOME\.ssh" -Force | Out-Null
ssh-keygen -t ed25519 -f "$HOME\.ssh\wsl2_podman_box_ed25519" -C "WSL2-Podman-Box"
wsl.exe -d Ubuntu -- podman secret ls
# If replacing an old secret, run first: wsl.exe -d Ubuntu -- podman secret rm wsl2_podman_box_pubkey
Get-Content "$HOME\.ssh\wsl2_podman_box_ed25519.pub" -Raw | wsl.exe -d Ubuntu -- podman secret create wsl2_podman_box_pubkey -

@"

Host WSL2-Podman-Box
    HostName 127.0.0.1
    Port 2222
    User agent
    IdentityFile ~/.ssh/wsl2_podman_box_ed25519
    IdentitiesOnly yes
    ForwardAgent no
    UserKnownHostsFile ~/.ssh/known_hosts_wsl2_podman_box
    StrictHostKeyChecking accept-new
"@ | Add-Content -Path "$HOME\.ssh\config" -Encoding ascii
```

#### Stage 3c — Launch, Audit & Connect Your AI App
Inside **Ubuntu WSL2**: `./sandbox.sh start && ./sandbox.sh audit`  
From **Windows PowerShell**: `ssh WSL2-Podman-Box "id && hostname && (nvidia-smi || echo CPU-only)"`  
*(Tip: keep one Ubuntu WSL2 window open or run `sudo loginctl enable-linger $USER` so Windows doesn't idle-stop WSL2 after 8s.)*

Choose either a **Desktop App on Windows 11** *(recommended — API keys stay on Windows)* or its **CLI equivalent inside the sandbox + `tmux`**:

| Tool | Desktop App (Install on Windows 11 → Connect via SSH) | CLI Equivalent (Run inside `ssh WSL2-Podman-Box` + `tmux`) |
| :--- | :--- | :--- |
| **Antigravity** | Install from **https://antigravity.google** → `Ctrl+Shift+P` → **Connect to SSH Host...** → `WSL2-Podman-Box` → `/home/agent/workspace` | `curl -fsSL https://antigravity.google/cli/install.sh \| bash` then `tmux new -s agy` and `cd ~/workspace && agy` |
| **Claude Code** | Install **Claude Desktop** from **https://claude.ai/download** → **Code** tab → **SSH** → `WSL2-Podman-Box` | `curl -fsSL https://claude.ai/install.sh \| bash` then `tmux new -s claude` and `cd ~/workspace && claude` |
| **OpenCode** | Install **OpenCode Desktop** from **https://opencode.ai/download** → **Add SSH server** → `WSL2-Podman-Box` | `curl -fsSL https://opencode.ai/v2/install \| bash` *(or `npm install -g @opencode/cli@latest`)* then `tmux new -s opencode` and `cd ~/workspace && opencode` |

Ask the new chat inside the sandbox to run `id && hostname && mountpoint /mnt/c` to confirm isolation (never work in a `Local Windows` session).

---

### Stage 4 (Optional, +5 min) & Advanced Options

| When You Want... | Where to Go |
| :--- | :--- |
| **Switch security modes (`standard`, `hardened`, `proxy`, `hardened-proxy`, `offline`)** | `./sandbox.sh mode hardened` or `./sandbox.sh mode hardened-proxy` ([GUIDE.md](GUIDE.md#2-security-levels-13-modular-squid-proxy--zero-trust-api-keys)) |
| **Domain allowlist proxy profiles (`core,bio,ml,agents,rust`)** | `PROXY_PROFILES=core,bio,ml,agents ./sandbox.sh reload-proxy` ([allowed-domains.txt](proxy-config/allowed-domains.txt)) |
| **How built-in CLI `bwrap` sandboxes relate to Desktop Apps & sciCORE HPC** | [GUIDE.md](GUIDE.md#5-how-built-in-cli-sandboxes-bwrap-relate-to-desktop-apps--scicore-hpc) |
| **Optional alternative: Windows 11 Podman Desktop GUI (`sandbox.ps1`, port `2223`)** | [GUIDE.md](GUIDE.md#6-secondary-alternative-windows-11-podman-desktop-sandboxps1) |
| **5-slide Quick-Start deck & full handbook (9 SVGs, wizard, Word, 20-slide deck)** | [Quick-Start Slides](docs/Agent_Sandbox_QuickStart.pptx), [Full Handbook](docs/Agent_Sandbox_Guide_Win11.html), [Word](docs/Agent_Sandbox_Guide_Win11.docx), [Full Slides](docs/Agent_Sandbox_Presentation.pptx) |

> [!WARNING]
> **EVEN MAXIMUM PROTECTION IS NOT AN APPROVED SYSTEM FOR CONFIDENTIAL OR SECRET DATA:** Even at Stage 4 / Level 3 (`--read-only`, Squid domain allowlists, or `--network none`), this setup has **not** passed a DPO + CISO [Data Protection Review](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Data-protection-review.html) / protection needs analysis and has **no [CDPC / DPA](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Data-protection-in-teaching-and-research.html)**—it is **not approved, reviewed, or certified in any way** for Confidential (Class II) or Secret (Class III) data (including personal, **pseudonymized**, HR/student, unpublished sensitive research, patient/medical/genetic, or contract-bound data; mixed folders inherit the highest class). Local controls only limit workstation risk during experimentation while external LLMs still receive accessed context. Consult the [UniBas Data Protection Portal](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection.html), [Glossary & FAQ](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Data-protection-Glossary-and-FAQ.html), [Trainings & Data Classification](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/E-learning-Tool-and-training.html), and [Legal Grounds](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Legal-grounds.html), or contact `datenschutz@unibas.ch` (`+41 61 207 31 22`).
