# Agent-Guided Sandbox Setup Runbook (`AGENT_SETUP_GUIDE.md`)

This runbook lets a beginner on **Windows 11** open this folder in an AI coding assistant (**Antigravity**, **Claude Code**, **Codex**, or **OpenCode**) and have the assistant walk them step by step to a verified, isolated Linux sandbox without common setup traps or security mistakes.

---

## Copy-Pasteable Prompt for Beginners

Open this folder on Windows 11 with your AI assistant and paste:

```text
You are helping me set up an isolated AI coding sandbox on my Windows 11 PC using the files in this folder.
First, read AGENT_SETUP_GUIDE.md and START_HERE.md (and GUIDE.md) completely before running any command.

Follow these strict rules:
1. Guide me ONE step at a time. Ask me before running anything requiring Administrator/UAC, sudo passwords, or wsl --shutdown.
2. NEVER mount C:\ or my Windows user folder into any container, NEVER copy private SSH keys into WSL2/containers, and NEVER enable SSH ForwardAgent.
3. Start by checking what is already installed on my PC (read-only: wsl -l -v, nvidia-smi, podman --version, ssh -V, Get-ExecutionPolicy) and ask me 3 quick questions (GUI vs CLI, Path A vs B, Level 1 vs Level 2) before changing anything.
4. Explain every command in 1 plain-English sentence before running it.
5. Verify the finished sandbox with check, audit, and ssh, then walk me through opening a NEW Remote-SSH session inside the sandbox and closing this Windows host chat.
```

*(Note: Beginners who prefer a guided interactive PowerShell script instead of AI chat can run `powershell -ExecutionPolicy Bypass -File .\setup-win11.ps1`.)*

---

## Agent Operating Contract (Hard Red Lines — NEVER Violate)

If you are an AI agent reading this file to assist a user on **Windows 11**:

1. **NEVER bind-mount Windows host directories** (`-v C:\...`, `-v $HOME:...`, or `-v /mnt/c/...` are strictly forbidden). File exchange happens only via SSH/SFTP, drag-and-drop, or a scoped Linux/VM staging folder (`IO_DIR=~/sandbox-io` on Path A, `-IoDir /home/user/sandbox-io` on Path B).
2. **NEVER copy any private SSH key** (`*_ed25519` without `.pub`) into WSL2 or into any container. Only pipe `.pub` into `podman secret create`.
3. **NEVER set `ForwardAgent yes`**, `PermitRootLogin yes`, or `PasswordAuthentication yes`.
4. **NEVER re-enable `[automount]` or `[interop]`** in `/etc/wsl.conf` as a workaround for permission or file-transfer issues.
5. **NEVER run `wsl --shutdown` from inside a WSL2 shell.** Running `wsl --shutdown` kills every active WSL2 process (including your own WSL2 connection if you are running via WSL2). Always run it from Windows PowerShell or ask the user to run it, and warn them beforehand.
6. **NEVER let interactive prompts hang non-TTY terminals:**
   - Do **not** blindly run `sudo ...`, `wsl --install`, or un-guarded `ssh-keygen` inside a non-interactive tool call. Check state first, pass non-interactive flags where safe, or give the user an exact one-line copy-paste command for their own terminal whenever UAC Admin, a `sudo` password, or a passphrase decision is needed.
7. **STOP and hand off at Phase 7:** Never start analyzing the user's real scientific data or writing project code on the Windows host once the sandbox is verified.

---

## Phase 0 — Read-Only Host Discovery & 3 User Questions

First, inspect the Windows 11 host read-only (explain in plain English what you are checking):

```powershell
wsl --status
wsl -l -v
nvidia-smi
podman --version
ssh -V
Get-ExecutionPolicy -List
```

Record these facts silently:
- **GPU status:** Both `sandbox.sh` (`USE_GPU=auto`) and `sandbox.ps1` (`-Gpu auto`) now auto-detect `/etc/cdi/nvidia.yaml` and fall back cleanly to CPU-only if absent. Still record whether `nvidia-smi` succeeds so you know whether to run GPU CDI setup in Gate 3.
- **PowerShell script policy (if using Path B `sandbox.ps1`):** If `Get-ExecutionPolicy` for `CurrentUser` and `LocalMachine` is `Undefined`/`Restricted`, run Path B commands with `powershell -ExecutionPolicy Bypass -File .\sandbox.ps1 ...` (or ask the user to run `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned` once).

Before modifying anything, confirm or ask the user these **3 quick questions** *(unless the user already specified them in their prompt)*:
1. **Desktop GUI App or CLI over SSH?**
   - *Default (Recommended):* **Desktop App via Remote-SSH** (**Antigravity Desktop** `antigravity.google`, **Claude Desktop** `claude.ai/download`, or **OpenCode Desktop** `opencode.ai/download`) connected to the Rootless Podman container (API keys stay safely on Windows).
   - *CLI-only workflow:* Same Rootless Podman container accessed via `ssh` + `tmux` (installing `agy`, `claude`, or `opencode` inside the sandbox).
2. **Path A (Ubuntu WSL2 — recommended) or Path B (Windows 11 Podman Desktop)?**
   - Pick **Path A** (`WSL2-Podman-Box`, port `2222`, `./sandbox.sh`) unless the user specifically prefers managing via Podman Desktop on Windows (`Win11-Podman-Box`, port `2223`, `.\sandbox.ps1`).
3. **Security Level & Network Mode?**
   - *Start here:* **Level 1 Standard** (`sudo apt` works inside container, `mask=/proc/*`, `--dns-search=.`, `--tz=local`) + Direct network (`USE_PROXY=0`), OR
   - *Stricter:* **Level 2 Hardened** (`HARDENED=1`, no `sudo`, `--cap-drop=ALL`, `--read-only` rootfs) and/or **Squid domain allowlist proxy** (`USE_PROXY=1` + `PROXY_PROFILES=core,bio,ml,agents`). *(Using modular `PROXY_PROFILES` enables CLI/ML/bio domains cleanly without manually editing `proxy-config/allowed-domains.txt`; reload anytime with `./sandbox.sh reload-proxy` or `.\sandbox.ps1 reload-proxy`.)*

Proceed through Phases 1–7 matching their Path A or Path B and Desktop GUI vs. CLI preferences.

---

## Phase 1 — Checkpointed Setup State Machine

Run each gate **in order**, checking whether it is already done before asking the user to act.

### Gate 1: WSL2 Ubuntu Installed (if Path A and Ubuntu missing)
- Inspect `wsl -l -v` output and set `<DISTRO>` to the user's installed Ubuntu distribution name (typically `Ubuntu` or `Ubuntu-26.04` — use `<DISTRO>` in all `wsl -d <DISTRO>` commands below).
- If `wsl -l -v` does **not** show an Ubuntu distro (or WSL2 is missing):
  - **Human Action Required:** Ask the user to open **Windows PowerShell (Run as Administrator)**, approve the UAC prompt, run:
    ```powershell
    wsl --install -d Ubuntu
    ```
    reboot Windows if requested, and finish creating their Ubuntu Linux username/password in the Ubuntu window that opens. Stop and wait until the user confirms Ubuntu opens cleanly.
  - **If WSL2 is not enabled or `wsl --install` fails:**
    - Have the user run `systeminfo | findstr /i "Virtualization Hyper-V"` (or check Task Manager → Performance → CPU for *Virtualization: Enabled*). If error `0x80370102` appears, tell them to enable **Intel VT-x / AMD-V** in BIOS/UEFI.
    - If Windows features are disabled, give them these Admin PowerShell commands, ask them to **reboot Windows**, then run `wsl --set-default-version 2`, `wsl --update`, and `wsl --install -d Ubuntu`:
      ```powershell
      dism.exe /online /enable-feature /featurename:Microsoft-Windows-Subsystem-Linux /all /norestart
      dism.exe /online /enable-feature /featurename:VirtualMachinePlatform /all /norestart
      ```
    - If they lack local Administrator rights (managed work/university PC), tell them IT must enable *Windows Subsystem for Linux* and *Virtual Machine Platform* once. If `wsl -l -v` shows Version `1`, instruct them to run `wsl --update` then `wsl --set-version <DISTRO> 2`.

### Gate 2: Ensure `systemd=true`, Disable `C:\` Automount & Interop + Install Rootless Podman
- **Path A (Ubuntu WSL2):**
  1. Check `/etc/wsl.conf`, `PID 1`, `/mnt/c`, and Podman first read-only:
     ```powershell
     wsl -d <DISTRO> -- cat /etc/wsl.conf
     wsl -d <DISTRO> -- ps -p 1 -o comm=
     wsl -d <DISTRO> -- mountpoint /mnt/c
     wsl -d <DISTRO> -- ls -A /mnt/c
     wsl -d <DISTRO> -- podman info --format 'rootless={{.Host.Security.Rootless}}'
     ```
  2. If `/mnt/c` still exists, `PID 1` is not `systemd`, or `podman` is missing, give the user this exact block to paste into their **Ubuntu WSL2 terminal** (it needs their `sudo` password interactively):
     ```bash
     [ -f /etc/wsl.conf ] && cat /etc/wsl.conf || echo "(No /etc/wsl.conf yet)"
     # Include [boot] systemd=true if not already present (required for rootless Podman)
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
     *(Tell the user: if `[boot]`, `[automount]`, or `[interop]` headers already exist in `/etc/wsl.conf`, edit them rather than duplicating headers.)*
  3. After the user confirms `apt` finished, tell them WSL2 will briefly restart, and run (or have them run) from **Windows PowerShell**:
     ```powershell
     wsl --shutdown
     ```
  4. Wait a few seconds, then verify in **Windows PowerShell**:
     ```powershell
     wsl -d <DISTRO> -- ps -p 1 -o comm=
     wsl -d <DISTRO> -- mountpoint /mnt/c
     wsl -d <DISTRO> -- ls -A /mnt/c
     wsl -d <DISTRO> -- podman info --format 'rootless={{.Host.Security.Rootless}} networkBackend={{.Host.NetworkBackend}} cgroupVersion={{.Host.CgroupsVersion}}'
     ```
     Confirm `PID 1` prints `systemd`, `mountpoint /mnt/c` prints `/mnt/c is not a mountpoint` (`ls -A /mnt/c` empty — note empty stub directories in `ls /mnt` are harmless), and `rootless=true`.

- **Path B (Windows 11 Podman Desktop):**
  - Verify `podman machine inspect --format "{{.Rootful}}"` prints `false`. If creating a dedicated VM (`podman machine init --now agent-vm`, then `podman system connection default agent-vm` on separate lines for PowerShell 5.1 compatibility), pass `-MachineName agent-vm` (or let `sandbox.ps1` auto-detect it). Inside `podman machine ssh <vm>`, disable `[automount]` and `[interop]`, then restart the VM (`podman machine stop <vm>` followed by `podman machine start <vm>`) and verify `mountpoint /mnt/c` reports `not a mountpoint`.

### Gate 3: NVIDIA GPU CDI Setup (ONLY if Phase 0 `nvidia-smi` succeeded)
- If Phase 0 showed no NVIDIA GPU, **skip Gate 3 completely** and use `USE_GPU=0` / `-CpuOnly` from now on.
- If NVIDIA GPU is present, check read-only whether `/etc/cdi/nvidia.yaml` already exists (`nvidia-ctk cdi list` prints `nvidia.com/gpu=all`).
- If missing, ask the user to run the `nvidia-container-toolkit` + `sudo nvidia-ctk cdi generate --output=/etc/cdi/nvidia.yaml` commands from `START_HERE.md` Step 2 (Path A) or `GUIDE.md` Section 6 (Path B) in their interactive shell (`sudo` required).

### Gate 4: Stage Project Files, Strip CRLF Line Endings, Run `check` & Build Image
- On **Path A (Ubuntu WSL2)**:
  1. Remember `/mnt/c` is now disabled inside WSL2, so do **not** run `cp /mnt/c/...` from inside WSL2! Stream the recipe files cleanly from Windows PowerShell via `cmd /c` (prevents PowerShell 5.1 binary pipe corruption and automatically excludes `keys/`, `docs/`, and `.git/`):
     ```powershell
     wsl -d <DISTRO> -- mkdir -p ~/agent-sandbox
     cmd /c "tar --exclude=keys --exclude=docs --exclude=.git -cf - -C <REPO_FOLDER> . | wsl -d <DISTRO> -- tar -xf - -C ~/agent-sandbox"
     ```
     *(Alternatively, copy via Windows Explorer to `\\wsl.localhost\<DISTRO>\home\<user>\agent-sandbox` skipping `keys/` and `docs/`.)*
  2. Always normalize line endings (prevents `bash\r` errors from Windows file copies!) and mark executables inside `~/agent-sandbox`:
     ```bash
     cd ~/agent-sandbox
     sed -i 's/\r$//' *.sh proxy/*.sh
     chmod +x entrypoint.sh sandbox.sh proxy/entrypoint.sh proxy/reload-allowlist.sh
     ./sandbox.sh check
     ```
  3. Build the image (warn the user that the first build downloads ~1–2 GB and takes **3–8 minutes**; set command timeout >= 10 minutes instead of assuming it hung):
     ```bash
     USE_PROXY=<0_or_1> ./sandbox.sh build
     ```
- On **Path B (PowerShell)**:
  ```powershell
  powershell -ExecutionPolicy Bypass -File .\sandbox.ps1 check
  powershell -ExecutionPolicy Bypass -File .\sandbox.ps1 build
  ```

### Gate 5: Idempotent SSH Keypair, Podman Secret & `~/.ssh/config`
Run these checks in **Windows PowerShell** so duplicate keys/config entries never happen:
1. Check if the dedicated private key already exists (`Test-Path "$HOME\.ssh\wsl2_podman_box_ed25519"` for Path A, or `win11_podman_box_ed25519` for Path B).
   - If missing, either ask the user to run `ssh-keygen -t ed25519 -f "$HOME\.ssh\wsl2_podman_box_ed25519" -C "WSL2-Podman-Box"` (telling them they can press Enter twice for no passphrase or set one), or confirm before generating cleanly.
2. Pipe **ONLY `.pub`** with clean LF endings (stripped on the Linux side via `tr -d \\015` so PowerShell 5.1 never re-adds `\r\n`) to Podman secret (run `podman secret rm <name>` first only if replacing an existing secret):
   - Path A: `Get-Content "$HOME\.ssh\wsl2_podman_box_ed25519.pub" -Raw | wsl.exe -d <DISTRO> -- sh -c 'tr -d \\015 | podman secret create wsl2_podman_box_pubkey -'`
   - Path B: `Get-Content "$HOME\.ssh\win11_podman_box_ed25519.pub" -Raw | podman machine ssh -- 'tr -d \\015 | podman secret create win11_podman_box_pubkey -'`
3. **Check `~/.ssh/config` BEFORE appending** (`Select-String -Path "$HOME\.ssh\config" -Pattern "Host WSL2-Podman-Box"` — only append the `Host ...` block if absent, always ensuring `ForwardAgent no`, `IdentitiesOnly yes`, `UserKnownHostsFile ~/.ssh/known_hosts_...`, `StrictHostKeyChecking accept-new`).

### Gate 6: Launch Container & Run Automated Security Verification
1. Clear any stale known_hosts file if replacing an old container (`Remove-Item "$HOME\.ssh\known_hosts_wsl2_podman_box" -ErrorAction SilentlyContinue`).
2. Launch matching the user's Phase 0 choices (`USE_GPU=auto` / `-Gpu auto` is automatic unless forcing `USE_GPU=0` / `-CpuOnly`; `./sandbox.sh mode <standard|hardened|proxy|hardened-proxy|offline>` switches cleanly anytime):
   - Path A: `[HARDENED=1] [USE_PROXY=1] [PROXY_PROFILES=core,bio,ml,agents] ./sandbox.sh start` (or `./sandbox.sh mode ...`).
   - Path B: `powershell -ExecutionPolicy Bypass -File .\sandbox.ps1 start [-Hardened] [-UseProxy] [-ProxyProfiles core,bio,ml,agents]` (or `.\sandbox.ps1 mode ...`).
3. Run live security scorecard inside the running container:
   - Path A: `./sandbox.sh audit`
   - Path B: `powershell -ExecutionPolicy Bypass -File .\sandbox.ps1 audit`
4. Verify from **Windows PowerShell**:
   - `ssh WSL2-Podman-Box "id && hostname && uv --version && pixi --version"` (expect non-root `uid=1000(agent)`; also test `sudo id` if Level 1, or verify `sudo` blocked if Level 2).
   - If GPU enabled: `ssh WSL2-Podman-Box "nvidia-smi"`.
   - If `USE_PROXY=1`: verify `curl -I -sS https://pypi.org` succeeds while `curl -I -sS https://example.com` returns HTTP `403` and `curl --noproxy '*' -I --max-time 3 https://1.1.1.1` fails.

---

## Phase 7 — Mandatory Safe Handoff (Agent MUST Stop Here)

Once Gate 6 passes, **DO NOT** run the user's research analysis or coding tasks on the Windows 11 host! Tell the user clearly:

1. **WSL2 idle tip (Path A):** Keep one Ubuntu WSL2 terminal window open/minimized (or enable `sudo loginctl enable-linger $USER` once in WSL2) so Windows does not stop WSL2 ~8 seconds after the last terminal closes.
2. **Open a NEW window inside the sandbox:**
   - **Antigravity Desktop** ([`antigravity.google`](https://antigravity.google)): Open Command Palette (`Ctrl+Shift+P`) → **Connect to SSH Host...** → **`WSL2-Podman-Box`** (or `Win11-Podman-Box`) → open `/home/agent/workspace`. *(CLI inside box: `curl -fsSL https://antigravity.google/cli/install.sh | bash` + `tmux new -s agy`.)*
   - **Claude Desktop** ([`claude.ai/download`](https://claude.ai/download)): Open **Code** tab → select **SSH** → **`WSL2-Podman-Box`**. *(CLI inside box: `curl -fsSL https://claude.ai/install.sh | bash` + `tmux new -s claude`.)*
   - **OpenCode Desktop / CLI** ([`opencode.ai/download`](https://opencode.ai/download)): **Add SSH server** → **`WSL2-Podman-Box`**, or run `ssh WSL2-Podman-Box`, install `curl -fsSL https://opencode.ai/v2/install | bash`, and launch inside `tmux`.
3. **Verify before starting work:** Confirm the app shows **`SSH: WSL2-Podman-Box`** (or `Win11-Podman-Box`) — **NOT `Local Windows`**.
4. **Close this Windows host setup chat.** All future code edits, package installs, and data analysis should happen inside the new Remote-SSH window.
