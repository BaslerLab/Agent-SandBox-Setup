# Isolated Windows 11 AI Coding Sandbox (Rootless Podman + Auto-GPU + WSL2)

A hardened, rootless Linux sandbox for running AI coding assistants (**Antigravity**, **Claude Code**, **Codex**, **OpenCode**, etc.) on **Windows 11** with optional **NVIDIA GPU passthrough**, **no `C:\` drive mounts**, **Windows-only SSH private keys**, and an optional **Squid domain allowlist proxy**.

---

## Fastest Start: Interactive Setup Wizard or AI-Guided Clone

- **Interactive Setup Wizard (Web UI — Transparent by Default):** Open **[https://baslerlab.github.io/Agent-SandBox-Setup/](https://baslerlab.github.io/Agent-SandBox-Setup/)** (or open [`docs/index.html`](docs/index.html) locally) — answer a few quick questions to get **only your exact step-by-step commands** with clear outputs, expandable explanations, and deep links into the full manual.
- **Or Let Your AI Coding Agent Guide You:** Open your AI assistant on **Windows 11** and paste:

```text
Clone https://github.com/BaslerLab/Agent-SandBox-Setup, read AGENTS.md and AGENT_SETUP_GUIDE.md, and guide me step-by-step through setting up the sandbox on my Windows 11 PC.
```

*(If you already cloned or downloaded this folder, open it in your AI assistant and paste the prompt from [`AGENT_SETUP_GUIDE.md`](AGENT_SETUP_GUIDE.md#copy-pasteable-prompt-for-beginners).)*

`AGENTS.md` (and `CLAUDE.md` for Claude Code) sit at the repository root so **Antigravity**, **Claude Code**, **Codex**, **Cursor**, **OpenCode**, and **GitHub Copilot** automatically pick up the step-by-step setup runbook and strict host-isolation rules.

### Other Ways to Set Up

- **Interactive Windows Installer (PowerShell):**
  ```powershell
  git clone https://github.com/BaslerLab/Agent-SandBox-Setup.git
  cd Agent-SandBox-Setup
  powershell -ExecutionPolicy Bypass -File .\setup-win11.ps1
  ```
- **Manual Quickstart:** Follow [`START_HERE.md`](START_HERE.md) (5 one-time steps, ~15 minutes).
- **Desktop Apps vs. CLI Equivalents:** Use **Antigravity Desktop** ([`antigravity.google`](https://antigravity.google)), **Claude Desktop** ([`claude.ai/download`](https://claude.ai/download)), or **OpenCode Desktop** ([`opencode.ai/download`](https://opencode.ai/download)) on Windows 11 via Remote-SSH — or install their native CLIs (`agy`, `claude`, `opencode`) inside the sandbox + `tmux` (see [`START_HERE.md`](START_HERE.md#5-install-launch-audit--connect-your-ai-app)).

---

## 5-Step Setup Overview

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

*(One-time setup → daily routine is simply `./sandbox.sh start` + connecting via Desktop Remote-SSH. Full vector diagrams live inside [`docs/Agent_Sandbox_Guide_Win11.html`](docs/Agent_Sandbox_Guide_Win11.html), [`docs/Agent_Sandbox_Guide_Win11.docx`](docs/Agent_Sandbox_Guide_Win11.docx), and [`docs/Agent_Sandbox_Presentation.pptx`](docs/Agent_Sandbox_Presentation.pptx).)*

---

## Security Model at a Glance

- **No Windows Drive Exposure:** `/etc/wsl.conf` disables `[automount]` and `[interop]`, and container scripts never bind-mount `C:\` or `/mnt/c`. Files move strictly over SSH/SFTP or an explicit scoped staging folder (`~/sandbox-io` / `IO_DIR`).
- **Private SSH Keys Stay on Windows 11:** Only the `.pub` key enters WSL2/Podman (`podman secret`), `ForwardAgent` stays disabled, and root/password SSH logins are off.
- **Rootless Podman Level 1 & Level 2:** Starts cleanly at **Level 1** (`mask=/proc/*`, `--dns-search=.`, `--tz=local`) and supports **Level 2 (`HARDENED=1`)** with `--cap-drop=ALL`, `--read-only` rootfs, and no `sudo`.
- **Optional Egress Allowlist Proxy:** Enable `USE_PROXY=1` with modular [`proxy-config/profiles/`](proxy-config/profiles/) (`core`, `bio`, `ml`, `agents`, `rust`) and hot-reload anytime via `reload-proxy`.
- **Auto-GPU CDI:** `USE_GPU=auto` (`-Gpu auto` on PowerShell) detects `/etc/cdi/nvidia.yaml` and passes GPUs only when configured, falling back cleanly to CPU-only.

---

## Repository Map

| Path | Purpose |
| :--- | :--- |
| [`START_HERE.md`](START_HERE.md) | 5-step Golden Path quickstart and daily cheat sheet |
| [`AGENT_SETUP_GUIDE.md`](AGENT_SETUP_GUIDE.md) | Full AI-guided setup state machine (Phases 0–7) & safety contract |
| [`GUIDE.md`](GUIDE.md) | Complete reference manual: architecture, Levels 1–3, built-in `bwrap` / sciCORE comparison, & Desktop/CLI setup |
| [`AGENTS.md`](AGENTS.md) / [`CLAUDE.md`](CLAUDE.md) | Root AI agent instructions auto-loaded on repo clone/open |
| [`setup-win11.ps1`](setup-win11.ps1) | Guided interactive Windows 11 setup script (supports `-DryRun`, `-SkipBuild`) |
| [`sandbox.sh`](sandbox.sh) | Path A launcher & lifecycle manager for Ubuntu WSL2 (recommended) |
| [`sandbox.ps1`](sandbox.ps1) | Path B launcher & lifecycle manager for Windows 11 Podman Desktop |
| [`Containerfile`](Containerfile) & [`entrypoint.sh`](entrypoint.sh) | Container image recipe and hardened SSH/workspace entrypoint |
| [`proxy/`](proxy/) & [`proxy-config/`](proxy-config/) | Optional Squid egress allowlist container and modular domain profiles |
| [`docs/`](docs/) | Interactive Setup Wizard ([`docs/index.html`](docs/index.html)), Full Guide ([`Agent_Sandbox_Guide_Win11.html`](docs/Agent_Sandbox_Guide_Win11.html)), Word (`.docx`), & Slides (`.pptx`) |

> **Live Interactive Setup Wizard (GitHub Pages):** **https://baslerlab.github.io/Agent-SandBox-Setup/** opens the Interactive Setup Wizard ([`docs/index.html`](docs/index.html)) directly, linking straight into sections of [`docs/Agent_Sandbox_Guide_Win11.html`](docs/Agent_Sandbox_Guide_Win11.html). *(Enable under GitHub **Settings → Pages → branch `main`, folder `/docs`**.)*

---

## License & Attribution

Created by [Marek Basler](https://www.biozentrum.unibas.ch/basler) (developed with Antigravity). Licensed under the [MIT License](LICENSE).
