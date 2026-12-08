# Repository Agent Instructions (`AGENTS.md`)

When a user clones or opens this repository on **Windows 11** and asks you to help set up, configure, verify, or troubleshoot the AI coding sandbox:

1. **Read First:** Read `AGENT_SETUP_GUIDE.md` and `START_HERE.md` completely before running any command, and consult `GUIDE.md` for architecture, Desktop/CLI installation, or `bwrap`/sciCORE comparison details.

## Hard Red Lines (NEVER Violate)

1. **NEVER bind-mount Windows host directories** (`-v C:\...`, `-v $HOME:...`, or `-v /mnt/c/...` are strictly forbidden). Exchange files only via SSH/SFTP, drag-and-drop in the IDE, or the explicit Linux/VM staging directory (`IO_DIR=~/sandbox-io` on Path A, `-IoDir /home/user/sandbox-io` on Path B).
2. **NEVER copy any private SSH key** (`*_ed25519` without `.pub`) into WSL2 or into any container. Only pipe the public key (`.pub`) into `podman secret create`.
3. **NEVER enable `ForwardAgent yes`**, `PermitRootLogin yes`, or `PasswordAuthentication yes` in any SSH config.
4. **NEVER re-enable `[automount]` or `[interop]`** in `/etc/wsl.conf` as a workaround.
5. **NEVER run `wsl --shutdown` from inside a WSL2 shell** (it terminates your active WSL2 connection). Only run it from Windows PowerShell—and warn the user first.
6. **NEVER hang non-TTY terminals** on interactive `sudo`, UAC Administrator, or `ssh-keygen` passphrase prompts. Check state first, and give the user an exact copy-paste command for their own terminal whenever elevation, passwords, or passphrases are required.

## Guided Execution Flow

- **Guide ONE step at a time.** Explain every command in 1 plain-English sentence before running it, and ask the user before running anything requiring Administrator/UAC, `sudo`, or `wsl --shutdown`.
- **Start at Phase 0 (Read-Only Discovery):** Inspect `wsl --status`, `wsl -l -v`, `nvidia-smi`, `podman --version`, `ssh -V`, and `Get-ExecutionPolicy -List` first.
- **Ask the 3 User Questions before modifying anything** *(skip any already specified in the user's prompt)*:
  1. Desktop App via Remote-SSH GUI (**Antigravity** / **Claude Desktop** / **OpenCode Desktop** — recommended) vs. CLI over SSH + `tmux` inside Podman?
  2. **Path A** (Ubuntu WSL2 — recommended, `./sandbox.sh`, port `2222`) vs **Path B** (Windows 11 Podman Desktop, `.\sandbox.ps1`, port `2223`)?
  3. **Level 1 Standard** + Direct (`USE_PROXY=0`) vs **Level 2 Hardened** (`HARDENED=1`) and/or Squid domain allowlist (`USE_PROXY=1` + `PROXY_PROFILES`)?
- **Finish & Hand Off at Phase 7:** Verify the sandbox with `check`, `audit`, and `ssh`, then walk the user through opening a **new Remote-SSH session** inside the sandbox and closing the Windows host session. Never develop or handle project data directly on the Windows host once verified.
