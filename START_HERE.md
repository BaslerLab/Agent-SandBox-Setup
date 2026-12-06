# Start Here — Quick Onboarding (Windows 11 + Auto-GPU Sandbox)

```mermaid
flowchart LR
    S1["1. Isolate WSL2 (WSL2 + Win11)
    Hide C: drive, install podman + acl"]
    S2["2. Attach GPU (Optional)
    Generate CDI spec / USE_GPU=auto"]
    S3["3. Build Template (WSL2)
    Stage files, check + build (3-8 min)"]
    S4["4. Lock SSH Door (Win11)
    Private key on Win11, .pub secret"]
    S5["5. Launch & Connect (IDE)
    sandbox.sh start + Desktop Remote-SSH"]
    S1 --> S2 --> S3 --> S4 --> S5
```
*(One-time ~15 min setup → daily routine is just `./sandbox.sh start` + Desktop Remote-SSH. The HTML, Word, and PowerPoint guides in `docs/` embed the full graphical version internally with no external image files.)*

> **Golden Path:** **Path A (Ubuntu WSL2)** + **Podman Level 1** + **`USE_GPU=auto`** + **Direct Network (`USE_PROXY=0`)** + **Desktop App Remote-SSH (`WSL2-Podman-Box`)**

### Choose How You Want to Set Up

- **Option A — Guided Interactive Script *(Easiest)*:** Prints *why* each security boundary matters, asks `[Y/n]`, and automates staging, SSH keys, and launch cleanly (supports `-DryRun`):
  ```powershell
  powershell -ExecutionPolicy Bypass -File .\setup-win11.ps1
  ```
- **Option B — AI-Assisted Onboarding:** Open this folder in **Antigravity, Claude Code, OpenCode, or Codex** on Windows 11 and paste:
  > *"Read AGENT_SETUP_GUIDE.md and START_HERE.md (and GUIDE.md) completely, check my PC read-only first, ask me the 3 setup questions, and guide me one step at a time—never mounting C:\ or copying private SSH keys."*
- **Option C — Manual 5 Steps Below** (~15 minutes one-time setup, then 5-second daily startup).

### Why This Setup? (Honest Trade-Off vs. Easier Options)
- **Honest downside:** ~15-minute one-time setup across Windows PowerShell + Ubuntu WSL2, and containers share one WSL2 Linux kernel (plus manual start or `loginctl enable-linger` after reboots).
- **Why easier Windows 11 options hit major walls with RTX GPUs:** CLI harnesses (`claude /sandbox`, `bwrap`) are CLI-only with weaker MCP/tool isolation and no `sudo`/OS reset; Docker Desktop requires paid seats for many university staff/orgs and Docker `sbx` microVMs **cannot pass local Windows 11 GPUs**; Windows Sandbox lacks Linux CUDA and wipes on close; gVisor `nvproxy` fails on WSL2 `/dev/dxg`; NVIDIA OpenShell is still experimental on WSL2.
- **What this setup uniquely delivers:** Full local RTX CUDA (`/dev/dxg`), 100% Apache 2.0 free, Desktop IDE Remote-SSH (billing API keys stay on Windows), zero `C:\` mounts, Level 1 `sudo` or Level 2/3 lockdown, and 2-second OS resets.

---

## Manual 5 Steps to a Working Sandbox (~15 min)

### 1. Disable `C:\` Mounts & Install Podman in Ubuntu WSL2
Inside **Ubuntu WSL2** (install once in Admin PowerShell via `wsl --install -d Ubuntu` if missing; check `cat /etc/wsl.conf 2>/dev/null` first so you edit rather than duplicate an existing `[boot]` header):
```bash
cat /etc/wsl.conf 2>/dev/null || true
sudo tee -a /etc/wsl.conf <<'EOF'

[boot]
systemd = true

[automount]
enabled = false

[interop]
enabled = false
appendWindowsPath = false
EOF
sudo apt-get update && sudo apt-get install -y podman openssh-client acl
```
Restart WSL2 once from **Windows PowerShell**, then verify `/mnt/c` is gone and rootless Podman is active:
```powershell
wsl --shutdown
wsl -d Ubuntu -- ls /mnt
wsl -d Ubuntu -- podman info --format 'rootless={{.Host.Security.Rootless}}'
```

### 2. Enable NVIDIA GPU CDI *(Skip if no NVIDIA GPU — `USE_GPU=auto` falls back to CPU-only automatically)*
Install the standard NVIDIA Windows driver on Windows 11, then once inside **Ubuntu WSL2**:
```bash
curl -fsSL https://nvidia.github.io/libnvidia-container/gpgkey | sudo gpg --dearmor -o /usr/share/keyrings/nvidia-container-toolkit-keyring.gpg
curl -fsSL https://nvidia.github.io/libnvidia-container/stable/deb/nvidia-container-toolkit.list | sed 's#deb https://#deb [signed-by=/usr/share/keyrings/nvidia-container-toolkit-keyring.gpg] https://#g' | sudo tee /etc/apt/sources.list.d/nvidia-container-toolkit.list >/dev/null
sudo apt-get update && sudo apt-get install -y nvidia-container-toolkit
sudo mkdir -p /etc/cdi && sudo nvidia-ctk cdi generate --output=/etc/cdi/nvidia.yaml && sudo chmod 644 /etc/cdi/nvidia.yaml
```

### 3. Stage Recipe Files & Build Image (`3–8 min`)
From **Windows PowerShell** (inside this downloaded folder; `cmd /c` prevents PowerShell 5.1 from altering binary `.tar` stdout):
```powershell
wsl -d Ubuntu -- mkdir -p ~/agent-sandbox
cmd /c "tar --exclude=keys --exclude=docs --exclude=.git -cf - . | wsl -d Ubuntu -- tar -xf - -C ~/agent-sandbox"
```
Inside **Ubuntu WSL2**:
```bash
cd ~/agent-sandbox
sed -i 's/\r$//' *.sh proxy/*.sh
chmod +x entrypoint.sh sandbox.sh bwrap-sandbox.sh proxy/*.sh
./sandbox.sh check
./sandbox.sh build
```

### 4. Generate Dedicated SSH Key (Private Key Stays on Windows!)
From **Windows PowerShell**:
```powershell
mkdir "$HOME\.ssh" -Force | Out-Null
ssh-keygen -t ed25519 -f "$HOME\.ssh\wsl2_podman_box_ed25519" -C "WSL2-Podman-Box"
wsl.exe -d Ubuntu -- podman secret rm wsl2_podman_box_pubkey 2>$null
(Get-Content "$HOME\.ssh\wsl2_podman_box_ed25519.pub" -Raw).Replace("`r","") | wsl.exe -d Ubuntu -- podman secret create wsl2_podman_box_pubkey -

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

### 5. Launch, Audit & Connect Your Desktop App
Inside **Ubuntu WSL2**: `./sandbox.sh start && ./sandbox.sh audit`  
From **Windows PowerShell**: `ssh WSL2-Podman-Box "id && hostname && (nvidia-smi || echo CPU-only)"`  
Then open **Antigravity Desktop** (`Ctrl+Shift+P` → **Connect to SSH Host...** → **`WSL2-Podman-Box`** → `/home/agent/workspace`) or **Claude Desktop** (**Code → SSH → `WSL2-Podman-Box`**).  
*(Tip: keep one Ubuntu WSL2 window open or run `sudo loginctl enable-linger $USER` so Windows doesn't idle-stop WSL2 after 8s.)*

---

## Need More? (Advanced Options)

| When You Want... | Where to Go |
| :--- | :--- |
| **Switch security modes in 1 command (`standard`, `hardened`, `proxy`, `hardened-proxy`, `offline`)** | `./sandbox.sh mode hardened` or `./sandbox.sh mode hardened-proxy` ([GUIDE.md](GUIDE.md#2-security-levels-13-modular-squid-proxy--zero-trust-api-keys)) |
| **Domain allowlist proxy profiles (`core,bio,ml,agents,rust`)** | `PROXY_PROFILES=core,bio,ml,agents ./sandbox.sh reload-proxy` ([allowed-domains.txt](proxy-config/allowed-domains.txt)) |
| **2-minute CLI folder jail without building a container** | `./bwrap-sandbox.sh --allow-host-bin ~/my-project -- claude` ([GUIDE.md](GUIDE.md#5-2-minute-wsl2-cli-folder-jail-bwrap-sandboxsh)) |
| **Optional alternative: Windows 11 Podman Desktop GUI (`sandbox.ps1`, port `2223`)** | [GUIDE.md](GUIDE.md#6-secondary-alternative-windows-11-podman-desktop-sandboxps1) |
| **Complete handbook (9 interactive SVGs, 4-click setup wizard, Word handout, 18-slide deck)** | [docs/Agent_Sandbox_Guide_Win11.html](docs/Agent_Sandbox_Guide_Win11.html), [Agent_Sandbox_Guide_Win11.docx](docs/Agent_Sandbox_Guide_Win11.docx), [Agent_Sandbox_Presentation.pptx](docs/Agent_Sandbox_Presentation.pptx) |
