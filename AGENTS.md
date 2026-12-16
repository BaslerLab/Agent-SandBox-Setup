# Repository Agent Instructions (`AGENTS.md`)

When a user clones or opens this repository on **Windows 11** and asks you to help set up, configure, verify, or troubleshoot the AI coding sandbox:

1. **Read First:** Read `AGENT_SETUP_GUIDE.md` and `START_HERE.md` completely before running any command, and consult `GUIDE.md` for architecture, Desktop/CLI installation, or `bwrap`/sciCORE comparison details.

## Hard Red Lines (NEVER Violate)

1. **NEVER bind-mount Windows host directories** (`-v C:\...`, `-v $HOME:...`, or `-v /mnt/c/...` are strictly forbidden). Exchange files only via Explorer `\\wsl.localhost\Ubuntu` / non-persistent share-root `net use Z: "\\wsl.localhost\Ubuntu"` (**File Explorer drag-and-drop only** in Stage 1; never pass subdirectories to `net use` or open `Z:\` in Windows-host AI apps), SSH/SFTP, drag-and-drop in the IDE, or the explicit Linux/VM staging directory (`IO_DIR=~/sandbox-io` on Path A, `-IoDir /home/user/sandbox-io` on Path B in Stage 3).
2. **NEVER copy any private SSH key** (`*_ed25519` without `.pub`) into WSL2 or into any container. Only pipe the public key (`.pub`) into `podman secret create`.
3. **NEVER enable `ForwardAgent yes`**, `PermitRootLogin yes`, or `PasswordAuthentication yes` in any SSH config.
4. **NEVER re-enable `[automount]` or `[interop]`** in `/etc/wsl.conf` as a workaround.
5. **NEVER run `wsl --shutdown` from inside a WSL2 shell** (it terminates your active WSL2 connection). Only run it from Windows PowerShell—and warn the user first.
6. **NEVER hang non-TTY terminals** on interactive `sudo`, UAC Administrator, or `ssh-keygen` passphrase prompts. Check state first, and give the user an exact copy-paste command for their own terminal whenever elevation, passwords, or passphrases are required.
7. **NEVER claim this setup is approved, reviewed, or certified in any way for Confidential (Class II) or Secret (Class III) data:** This sandbox has not undergone a University of Basel Data Protection Review (DPO + CISO protection needs analysis / DPIA) and has no Commissioned Data Processing Contract (CDPC / DPA) for external cloud LLMs; it exists solely for safer local testing with non-personal / public data (pseudonymized data is still personal data; if mixed with non-sensitive files, the highest protection class governs the entire workspace; university members bear joint responsibility—consult https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection.html or `datenschutz@unibas.ch` / `+41 61 207 31 22`).

## Guided Execution Flow

- **Guide ONE step at a time.** Explain every command in 1 plain-English sentence before running it, and ask the user before running anything requiring Administrator/UAC, `sudo`, or `wsl --shutdown`.
- **Start at Phase 0 (Read-Only Discovery):** Inspect `wsl --status`, `wsl -l -v`, `nvidia-smi`, `podman --version`, `ssh -V`, and `Get-ExecutionPolicy -List` first.
  - **University of Basel managed PC:** If WSL2 is not activated yet and the user lacks Admin rights, instruct them to write to **`support-its@unibas.ch`** (**Support ITS of the University of Basel**) with their **Computer ID** (usually printed on a sticker on the machine) and ask to activate **WSL2** and *Virtual Machine Platform*.
- **Ask the User Questions before modifying anything** *(skip any already specified in the user's prompt)*:
  1. **Start simple with Stage 1 (Default — Isolated Ubuntu WSL2 + mapped `Z:` drive + Direct Desktop AI App, ~5 min)**, OR expand immediately to **Stage 3 (Rootless Podman containers + Remote-SSH)**?
  2. *(Only if expanding to Stage 3 Podman):* **Path A** (Ubuntu WSL2 — recommended, `./sandbox.sh`, port `2222`) vs **Path B** (Windows 11 Podman Desktop, `.\sandbox.ps1`, port `2223`), and Desktop App via Remote-SSH (**Antigravity** / **Claude Desktop** / **OpenCode Desktop**) vs. CLI + `tmux`?
  3. *(Only if expanding to Stage 3–4):* **Level 1 Standard** + Direct (`USE_PROXY=0`) vs **Level 2 Hardened** (`HARDENED=1`) and/or **Stage 4 Squid domain allowlist** (`USE_PROXY=1` + `PROXY_PROFILES`)?
- **Finish & Hand Off cleanly:**
  - **Stage 1 (WSL2 Only):** Verify `mountpoint /mnt/c` prints `not a mountpoint` (or `No such file or directory`), browse `\\wsl.localhost\<DISTRO>\home\<user>\workspace` in Explorer (**Pin to Quick Access**, or share-root `net use Z: "\\wsl.localhost\<DISTRO>"` for **File Explorer drag-and-drop only**), connect **Antigravity Desktop** (`Connect to WSL`) or **Claude Desktop** (**Code** tab → **Environment: WSL**) directly to `~/workspace` (or run **OpenCode** / CLI inside Ubuntu), and verify `whoami && pwd && mountpoint /mnt/c` inside Linux (never develop on Windows `C:\`). Mention Stage 2–4 upgrades are always available in `docs/wizard.html`.
  - **Stage 3 (Rootless Podman):** Verify the sandbox with `check`, `audit`, and `ssh`, then walk the user through opening a **new Remote-SSH session** inside the sandbox and closing the Windows host session. Never develop or handle project data directly on the Windows host once verified.
