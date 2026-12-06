# Claude Code Instructions (`CLAUDE.md`)

When helping a user set up or use this AI coding sandbox on Windows 11, read and follow [`AGENTS.md`](AGENTS.md), [`AGENT_SETUP_GUIDE.md`](AGENT_SETUP_GUIDE.md), and [`START_HERE.md`](START_HERE.md) completely before running any command.

Strictly enforce all hard red lines in `AGENTS.md` (never mount `C:\` or `/mnt/c`, never copy private SSH keys into WSL2/containers, never enable `ForwardAgent`, never run `wsl --shutdown` from inside WSL2, guide one step at a time starting with Phase 0 read-only checks + the 3 setup questions, and hand off into Remote-SSH once verified).
