# Isolated Windows 11 AI Coding Sandbox (4-Stage Ladder: WSL2 -> GPU -> Podman -> Squid)

Run AI coding assistants (**Antigravity**, **Claude Desktop / Code**, **Codex**, **OpenCode**) safely on **Windows 11**: start in **~5 minutes** with our **Simple 5-Step Isolated Ubuntu WSL2 Quick Start** ([`docs/index.html`](docs/index.html) — individual commands, no `C:\` mounts, no Podman, open WSL2 & map `\\wsl.localhost\Ubuntu` as drive `Z:`, Desktop apps connect directly to WSL2), and optionally add **Stage 2 (NVIDIA GPU)**, **Stage 3 (Rootless Podman + Remote-SSH + 2s OS resets)**, and **Stage 4 (Squid allowlist proxy)** using the **Interactive Setup Wizard** ([`docs/wizard.html`](docs/wizard.html)).

> [!WARNING]
> **NOT AN APPROVED SYSTEM (Public & Non-Sensitive Experimentation Only):** This sandbox and proxy guide has **not** undergone a University of Basel [Data Protection Review](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Data-protection-review.html) (DPO + CISO protection needs analysis / DPIA) and carries **no Commissioned Data Processing Contract / Data Processing Agreement (CDPC / DPA)** for external cloud LLMs—it is **not approved, reviewed, or certified in any way** as an institutional service. It exists solely to make local testing, coding, and experimentation with non-personal / public data safer for your workstation. **Never** use it with Confidential (Class II: e.g., personal, HR/student, or unpublished sensitive research data) or Secret (Class III: e.g., medical/patient/genetic/HRA data, confidential contracts, or keys/credentials)—note that **pseudonymized data is still personal data** under [Basel-Stadt IDG-BS / Swiss FADP / EU-GDPR](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Legal-grounds.html) and that any sensitive file in a mixed folder raises the **protection class of the whole folder**—because external LLMs still receive accessed context, and university members bear joint responsibility under the mandatory data & information classification directive (effective Oct 1, 2025). Official resources: [UniBas Data Protection Portal](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection.html) | [Approval of New IT Services & Review](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Data-protection-review.html) | [Teaching & Research (CDPC / Consent)](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Data-protection-in-teaching-and-research.html) | [Glossary & FAQ](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Data-protection-Glossary-and-FAQ.html) | [Trainings & Data Classification](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/E-learning-Tool-and-training.html) — questions: `datenschutz@unibas.ch` (Tel. `+41 61 207 31 22`).

---

## Fastest Start: Simple Quick-Start Page (`index.html`), Interactive Wizard (`wizard.html`), or AI-Guided Clone

- **Simple Beginner Landing Page (Web UI — Recommended Start):** Open **[https://baslerlab.github.io/Agent-SandBox-Setup/](https://baslerlab.github.io/Agent-SandBox-Setup/)** (or open [`docs/index.html`](docs/index.html) locally) — walks you through 5 individual-command steps from plain Windows 11 (including contacting **`support-its@unibas.ch`** with your **Computer ID** at the University of Basel if WSL2 is not activated yet), pins Ubuntu `~/workspace` in File Explorer (or maps `\\wsl.localhost\Ubuntu` as `Z:` for drag-and-drop only), and connects Desktop apps directly to WSL2. Prefer slides? Grab the **[5-Slide Quick-Start Deck](docs/Agent_Sandbox_QuickStart.pptx)**.
- **Full Interactive Setup Wizard (More Options):** Jump from `index.html` to **[`docs/wizard.html`](docs/wizard.html)** whenever you want NVIDIA GPU passthrough, Rootless Podman (Level 1–3), or Squid domain allowlist proxy commands.
- **Or Let Your AI Coding Agent Guide You:** Open your AI assistant on **Windows 11** and paste:

```text
Clone https://github.com/BaslerLab/Agent-SandBox-Setup, read AGENTS.md and AGENT_SETUP_GUIDE.md, and guide me step-by-step through setting up the sandbox on my Windows 11 PC.
```

*(If you already cloned or downloaded this folder, open it in your AI assistant and paste the prompt from [`AGENT_SETUP_GUIDE.md`](AGENT_SETUP_GUIDE.md#copy-pasteable-prompt-for-beginners).)*

`AGENTS.md` (and `CLAUDE.md` for Claude Code) sit at the repository root so **Antigravity**, **Claude Code**, **Codex**, **Cursor**, **OpenCode**, and **GitHub Copilot** automatically pick up the step-by-step setup runbook and strict host-isolation rules.

### Other Ways to Set Up

- **Interactive Windows Installer (PowerShell — installs Stage 1 + Stage 3 Path A Podman):**
  ```powershell
  git clone https://github.com/BaslerLab/Agent-SandBox-Setup.git
  cd Agent-SandBox-Setup
  powershell -ExecutionPolicy Bypass -File .\setup-win11.ps1
  ```
- **Manual Quickstart:** Follow [`START_HERE.md`](START_HERE.md) (**Stage 1 in ~5 min**, optional Stages 2–4 anytime with zero rework).
- **Desktop Apps vs. CLI Equivalents:** Connect **Antigravity Desktop** ([`antigravity.google`](https://antigravity.google), **Connect to WSL**) or **Claude Desktop** ([`claude.ai/download`](https://claude.ai/download), **Code** tab → **Environment: WSL**) directly to **Stage 1 WSL2** (`~/workspace`), run **OpenCode** ([`opencode.ai/download`](https://opencode.ai/download), `opencode` / `opencode serve`) or CLI agents (`claude`, `agy`) inside Ubuntu, or upgrade to **Stage 3 Rootless Podman** (`agent-box`, encrypted Remote-SSH `:2222`) whenever you want 2-second OS resets and read-only container isolation (see [`START_HERE.md`](START_HERE.md)). Use `\\wsl.localhost\Ubuntu` (`Z:`) strictly for File Explorer drag-and-drop.

---

## 4-Stage Building-Block Ladder (Start Small, Add Layers Only When Needed)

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

*(Stop at Stage 1 for an isolated WSL2 workspace + mapped `Z:` drive + direct Desktop app connection, or add Stages 2–4 later without redoing WSL2. Grab the beginner 5-slide [`docs/Agent_Sandbox_QuickStart.pptx`](docs/Agent_Sandbox_QuickStart.pptx), or explore all vector diagrams inside [`docs/Agent_Sandbox_Guide_Win11.html`](docs/Agent_Sandbox_Guide_Win11.html), [`docs/Agent_Sandbox_Guide_Win11.docx`](docs/Agent_Sandbox_Guide_Win11.docx), and the 20-slide illustrated [`docs/Agent_Sandbox_Presentation.pptx`](docs/Agent_Sandbox_Presentation.pptx).)*

---

## Security Model at a Glance

- **No Windows Drive Exposure:** `/etc/wsl.conf` disables `[automount]` and `[interop]`, and container scripts never bind-mount `C:\` or `/mnt/c`. Files move strictly over SSH/SFTP or an explicit scoped staging folder (`~/sandbox-io` / `IO_DIR`).
- **Private SSH Keys Stay on Windows 11:** Only the `.pub` key enters WSL2/Podman (`podman secret`), `ForwardAgent` stays disabled, and root/password SSH logins are off.
- **Rootless Podman Level 1 & Level 2:** Starts cleanly at **Level 1** (`mask=/proc/*`, `--dns-search=.`, `--tz=local`) and supports **Level 2 (`HARDENED=1`)** with `--cap-drop=ALL`, `--read-only` rootfs, and no `sudo`.
- **Optional Egress Allowlist Proxy:** Enable `USE_PROXY=1` with modular [`proxy-config/profiles/`](proxy-config/profiles/) (`core`, `bio`, `ml`, `agents`, `rust`) and hot-reload anytime via `reload-proxy`.
- **Auto-GPU CDI:** `USE_GPU=auto` (`-Gpu auto` on PowerShell) detects `/etc/cdi/nvidia.yaml` and passes GPUs only when configured, falling back cleanly to CPU-only.

> [!WARNING]
> **EVEN MAXIMUM PROTECTION IS NOT AN APPROVED SYSTEM FOR CONFIDENTIAL OR SECRET DATA:** Even at Stage 4 / Level 3 (`--read-only`, Squid domain allowlists, or `--network none`), this setup has **not** passed a DPO + CISO [Data Protection Review](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Data-protection-review.html) / protection needs analysis and has **no [CDPC / DPA](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Data-protection-in-teaching-and-research.html)**—it is **not approved, reviewed, or certified in any way** for Confidential (Class II) or Secret (Class III) data (including personal, **pseudonymized**, HR/student, unpublished sensitive research, patient/medical/genetic, or contract-bound data; mixed folders inherit the highest class). Local controls only limit workstation risk during experimentation while external LLMs still receive accessed context. Consult the [UniBas Data Protection Portal](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection.html), [Glossary & FAQ](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Data-protection-Glossary-and-FAQ.html), [Trainings & Data Classification](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/E-learning-Tool-and-training.html), and [Legal Grounds](https://www.unibas.ch/en/University/Administration-Services/General-Secretariat/Data-Protection/Legal-grounds.html), or contact `datenschutz@unibas.ch` (`+41 61 207 31 22`).

---

## Repository Map

| Path | Purpose |
| :--- | :--- |
| [`START_HERE.md`](START_HERE.md) | 4-Stage Ladder quickstart (5-min WSL2 default -> optional Podman) & daily cheat sheet |
| [`AGENT_SETUP_GUIDE.md`](AGENT_SETUP_GUIDE.md) | Full AI-guided setup state machine (Phases 0–7) & safety contract |
| [`GUIDE.md`](GUIDE.md) | Complete reference manual: architecture, Levels 1–3, built-in `bwrap` / sciCORE comparison, & Desktop/CLI setup |
| [`AGENTS.md`](AGENTS.md) / [`CLAUDE.md`](CLAUDE.md) | Root AI agent instructions auto-loaded on repo clone/open |
| [`setup-win11.ps1`](setup-win11.ps1) | Guided interactive Windows 11 setup script (supports `-DryRun`, `-SkipBuild`) |
| [`sandbox.sh`](sandbox.sh) | Path A launcher & lifecycle manager for Ubuntu WSL2 (recommended) |
| [`sandbox.ps1`](sandbox.ps1) | Path B launcher & lifecycle manager for Windows 11 Podman Desktop |
| [`Containerfile`](Containerfile) & [`entrypoint.sh`](entrypoint.sh) | Container image recipe and hardened SSH/workspace entrypoint |
| [`proxy/`](proxy/) & [`proxy-config/`](proxy-config/) | Optional Squid egress allowlist container and modular domain profiles |
| [`docs/`](docs/) | Simple Quick Start ([`docs/index.html`](docs/index.html)), 5-Slide Quick-Start ([`Agent_Sandbox_QuickStart.pptx`](docs/Agent_Sandbox_QuickStart.pptx)), Interactive Wizard ([`docs/wizard.html`](docs/wizard.html)), Full Guide ([`Agent_Sandbox_Guide_Win11.html`](docs/Agent_Sandbox_Guide_Win11.html)), Word (`.docx`), & 20-Slide Illustrated Deck (`.pptx`) |

> **Live Web Pages (GitHub Pages):** **https://baslerlab.github.io/Agent-SandBox-Setup/** opens the Simple 5-Step Quick-Start Page ([`docs/index.html`](docs/index.html)) directly, with a button to open the Interactive Wizard ([`docs/wizard.html`](docs/wizard.html)) and deep-links into [`docs/Agent_Sandbox_Guide_Win11.html`](docs/Agent_Sandbox_Guide_Win11.html). *(Enable under GitHub **Settings → Pages → branch `main`, folder `/docs`**.)*

---

## License & Attribution

Created by [Marek Basler](https://www.biozentrum.unibas.ch/basler) (developed with Antigravity). Licensed under the [MIT License](LICENSE).
