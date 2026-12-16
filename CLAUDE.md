# Claude Code Instructions (`CLAUDE.md`)

When helping a user set up or use this AI coding sandbox on Windows 11, read and follow [`AGENTS.md`](AGENTS.md), [`AGENT_SETUP_GUIDE.md`](AGENT_SETUP_GUIDE.md), and [`START_HERE.md`](START_HERE.md) completely before running any command.

Strictly enforce all hard red lines in `AGENTS.md` (never mount `C:\` or `/mnt/c`, never copy private SSH keys into WSL2/containers, never enable `ForwardAgent`, never run `wsl --shutdown` from inside WSL2). Guide one step at a time starting with Phase 0 read-only checks and offering the staged ladder first: **Stage 1 (Simple Isolated Ubuntu WSL2 + mapped `Z:` drive + Direct Desktop AI App)** by default, with optional expansion to **Stage 2 (NVIDIA GPU)**, **Stage 3 (Rootless Podman + Remote-SSH)**, and **Stage 4 (Squid allowlist proxy)**.
