# Agent-Guided Sandbox Setup Runbook (`AGENT_SETUP_GUIDE.md`)

This runbook lets a beginner on **Windows 11** open this folder in an AI coding assistant (**Antigravity**, **Claude Code**, **Codex**, or **OpenCode**) and have the assistant walk them step by step to a verified, isolated Linux sandbox without common setup traps or security mistakes.

> [!WARNING]
> **NOT AN APPROVED SYSTEM (Public & Non-Sensitive Experimentation Only):** This sandbox and proxy guide has **not** undergone a University of Basel [Data Protection Review](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Data-protection-review.html) (DPO + CISO protection needs analysis / DPIA) and carries **no Commissioned Data Processing Contract / Data Processing Agreement (CDPC / DPA)** for external cloud LLMs—it is **not approved, reviewed, or certified in any way** as an institutional service. It exists solely to make local testing, coding, and experimentation with non-personal / public data safer for your workstation. **Never** use it with Confidential (Class II: e.g., personal, HR/student, or unpublished sensitive research data) or Secret (Class III: e.g., medical/patient/genetic/HRA data, confidential contracts, or keys/credentials)—note that **pseudonymized data is still personal data** under [Basel-Stadt IDG-BS / Swiss FADP / EU-GDPR](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Legal-grounds.html) and mixed folders inherit the highest class—because cloud LLMs still transmit accessed context externally. See [UniBas Data Protection Portal](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection.html) or contact `datenschutz@unibas.ch` (`+41 61 207 31 22`). Do not represent this setup—at any stage or hardening level—as approved or certified for Confidential (Class II) or Secret (Class III) data.

---

## Copy-Pasteable Prompt for Beginners

Open this folder on Windows 11 with your AI assistant and paste:

```text
You are helping me set up an isolated AI coding sandbox on my Windows 11 PC using the files in this folder.
First, read AGENT_SETUP_GUIDE.md and START_HERE.md (and GUIDE.md) completely before running any command.

Follow these strict rules:
1. Guide me ONE step at a time. Ask me before running anything requiring Administrator/UAC, sudo passwords, or wsl --shutdown.
2. NEVER mount C:\ or my Windows user folder into any container, NEVER copy private SSH keys into WSL2/containers, and NEVER enable SSH ForwardAgent.
3. Start by checking what is already installed on my PC (read-only: wsl --status, wsl -l -v, nvidia-smi, podman --version, ssh -V, Get-ExecutionPolicy) and ask me whether to start simple with Stage 1 (Isolated Ubuntu WSL2 + Z: drive + Direct Desktop App) or expand to Stage 3 Rootless Podman (Path A vs B, Level 1 vs Level 2, Squid proxy) before changing anything.
4. Explain every command in 1 plain-English sentence before running it.
5. Verify the finished Stage 1 WSL2 workspace (or Stage 3 Podman sandbox with check, audit, and ssh) and hand off cleanly into the isolated workspace so I never work directly on Windows C:\.
```

*(Note: Beginners who prefer a guided interactive PowerShell script instead of AI chat can run `powershell -ExecutionPolicy Bypass -File .\setup-win11.ps1`.)*

---

## Agent Operating Contract (Hard Red Lines — NEVER Violate)

If you are an AI agent reading this file to assist a user on **Windows 11**:

1. **NEVER bind-mount Windows host directories** (`-v C:\...`, `-v $HOME:...`, or `-v /mnt/c/...` are strictly forbidden). File exchange happens only via Explorer `\\wsl.localhost\Ubuntu` / share-root drive `Z:` (**File Explorer drag-and-drop only** in Stage 1), SSH/SFTP, drag-and-drop, or a scoped Linux/VM staging folder (`IO_DIR=~/sandbox-io` on Path A, `-IoDir /home/user/sandbox-io` on Path B in Stage 3).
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

Before modifying anything, confirm or ask the user these **quick questions** *(unless the user already specified them in their prompt)*:
1. **Stage Choice (Default Start vs. Full Container Isolation):**
   - *Default (Recommended Beginner Start):* **Stage 1 — Simple Isolated Ubuntu WSL2** (`[automount]` & `[interop]` disabled, `explorer.exe` / share-root `Z:` for File Explorer drag-and-drop only, Desktop AI app connected directly to WSL2 — takes ~5 min, no Podman needed).
   - *Expanded:* **Stage 3 — Rootless Podman Container + Remote-SSH** (adds 2-second disposable OS resets, multi-project isolation, Level 2 read-only OS, and optional Stage 4 Squid proxy).
2. **If expanding to Stage 3 Podman — Which Host Path & Client?**
   - **Path A** (`WSL2-Podman-Box`, port `2222`, `./sandbox.sh` inside Ubuntu WSL2 — recommended) vs. **Path B** (`Win11-Podman-Box`, port `2223`, `.\sandbox.ps1` via Windows 11 Podman Desktop).
   - **Desktop GUI via Remote-SSH** (**Antigravity Desktop**, **Claude Desktop**, or **OpenCode Desktop**) vs. **CLI over SSH + `tmux`**.
3. **If expanding to Stage 3–4 — Security Level & Network Mode?**
   - *Start here:* **Level 1 Standard** (`sudo apt` works inside container, `mask=/proc/*`, `--dns-search=.`, `--tz=local`) + Direct network (`USE_PROXY=0`), OR
   - *Stricter:* **Level 2 Hardened** (`HARDENED=1`, no `sudo`, `--cap-drop=ALL`, `--read-only` rootfs) and/or **Squid domain allowlist proxy** (`USE_PROXY=1` + `PROXY_PROFILES=core,bio,ml,agents`). *(Using modular `PROXY_PROFILES` enables CLI/ML/bio domains cleanly without manually editing `proxy-config/allowed-domains.txt`; reload anytime with `./sandbox.sh reload-proxy` or `.\sandbox.ps1 reload-proxy`.)*

Proceed through **Stage 1** (and **Stages 2–4** if requested) matching the user's choices.

---

## Phase 1 — Checkpointed Setup State Machine

Run each gate **in order**, checking whether it is already done before asking the user to act.

### Gate 1: WSL2 Ubuntu Installed (if Path A and Ubuntu missing)
- Inspect `wsl -l -v` output and set `<DISTRO>` to the user's installed Ubuntu distribution name (typically `Ubuntu` or `Ubuntu-26.04` — use `<DISTRO>` in all `wsl -d <DISTRO>` commands below).
- If `wsl -l -v` does **not** show an Ubuntu distro (or WSL2 is missing):
  - **Human Action Required:** Ask the user to open **Windows PowerShell (Run as Administrator)**, approve the UAC prompt, run:
    ```powershell
    wsl --install -d Ubuntu
    # If Microsoft Store is blocked on a managed PC after ITS enables WSL2, use:
    # wsl --install --web-download -d Ubuntu
    ```
    reboot Windows if requested, and finish creating their Ubuntu Linux username/password in the Ubuntu window that opens. Stop and wait until the user confirms Ubuntu opens cleanly.
  - **If WSL2 is not enabled or `wsl --install` fails:**
    - Have the user run `systeminfo | findstr /i "Virtualization Hyper-V"` (or check Task Manager → Performance → CPU for *Virtualization: Enabled*). If error `0x80370102` appears, tell them to enable **Intel VT-x / AMD-V** in BIOS/UEFI.
    - If Windows features are disabled, give them these Admin PowerShell commands, ask them to **reboot Windows**, then run `wsl --set-default-version 2`, `wsl --update`, and `wsl --install -d Ubuntu`:
      ```powershell
      dism.exe /online /enable-feature /featurename:Microsoft-Windows-Subsystem-Linux /all /norestart
      dism.exe /online /enable-feature /featurename:VirtualMachinePlatform /all /norestart
      ```
    - If they lack local Administrator rights (managed work/university PC — e.g., at the University of Basel), tell them to write to **`support-its@unibas.ch`** (**Support ITS of the University of Basel**) with their **Computer ID** (usually printed on a sticker on the machine) and request activation of **WSL2** (*Windows Subsystem for Linux* and *Virtual Machine Platform*). If `wsl -l -v` shows Version `1`, instruct them to run `wsl --update` then `wsl --set-version <DISTRO> 2`.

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
  2. If `/mnt/c` still exists, `PID 1` is not `systemd`, or `podman` is missing, give the user this exact block to paste into their **Ubuntu WSL2 terminal** (it needs their `sudo` password interactively and preserves their Linux default user):
     ```bash
     cat /etc/wsl.conf 2>&1 || true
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
     sudo apt-get update && sudo apt-get install -y podman openssh-client acl
     ```
     *(Tell the user: writing unquoted `<<EOF` sets `default=$(whoami)` safely and avoids duplicating `[boot]` headers if `/etc/wsl.conf` already existed.)*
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
     Confirm `PID 1` prints `systemd`, `mountpoint /mnt/c` prints `/mnt/c is not a mountpoint` or `No such file or directory` (`ls -A /mnt/c` empty or missing — note empty stub directories in `ls /mnt` are harmless), and `rootless=true` (skip checking `podman` if stopping at Stage 1).

#### Stage 1 Completion & Handoff *(Stop Here If User Chose Stage 1 Only)*
1. Inside `<DISTRO>` (`wsl -d <DISTRO>`), create `~/workspace`, install starter tools (`sudo apt-get update && sudo apt-get install -y git curl tmux python3`), and note `whoami`.
2. In Windows PowerShell, show the user how to open Ubuntu in Explorer (and **Pin to Quick Access**) or map the share root non-persistently as drive `Z:` (never use a subdirectory with `net use` — Windows fails with System error 67 — and never use `Z:` inside AI apps; use Explorer drag-and-drop only, and never double-click untrusted agent-generated files on Windows):
   ```powershell
   explorer.exe "\\wsl.localhost\<DISTRO>\home\<YOUR_LINUX_USER>\workspace"
   # Optional drive letter (share root only, omit /persistent:yes; use W: if Z: is taken):
   net use Z: "\\wsl.localhost\<DISTRO>"
   ```
3. Have the user connect **Antigravity Desktop** (`Ctrl+Shift+P` → **Connect to WSL**) or **Claude Desktop** (**Code** tab → **Environment: WSL** → `<DISTRO>`) directly to `~/workspace`, or run **OpenCode** / CLI agents (`opencode`, `opencode serve`, `claude`, `agy`) inside Ubuntu, and verify `whoami && pwd && mountpoint /mnt/c` before closing the Windows setup session. Clarify that Stage 1 leaves outbound network and WSL2 credentials accessible until Stages 3–4 (`docs/wizard.html`).

- **Path B (Windows 11 Podman Desktop):**
  - Verify `podman machine inspect --format "{{.Rootful}}"` prints `false`. If creating a dedicated VM (`podman machine init --now agent-vm`, then `podman system connection default agent-vm` on separate lines for PowerShell 5.1 compatibility), pass `-MachineName agent-vm` (or let `sandbox.ps1` auto-detect it). Inside `podman machine ssh <vm>`, disable **only `[automount]`** (`enabled = false` — leave `[interop]` alone inside Podman Desktop's managed VM), then restart the VM (`podman machine stop <vm>` followed by `podman machine start <vm>`) and verify `mountpoint /mnt/c` reports `not a mountpoint` or `No such file or directory`.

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
2. Pipe **ONLY `.pub`** directly into Podman secret (`entrypoint.sh` strips any Windows `\r` safely inside the container — never pass `tr` through `wsl.exe -- sh -c`; run `podman secret rm <name>` first only if replacing an existing secret):
   - Path A: `Get-Content "$HOME\.ssh\wsl2_podman_box_ed25519.pub" -Raw | wsl.exe -d <DISTRO> -- podman secret create wsl2_podman_box_pubkey -`
   - Path B: `Get-Content "$HOME\.ssh\win11_podman_box_ed25519.pub" -Raw | podman secret create win11_podman_box_pubkey -`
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
