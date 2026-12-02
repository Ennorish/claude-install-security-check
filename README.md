# Install security check for Claude Code

Stops Claude Code from installing open-source packages until it has checked them and you have approved.

## What's in the bundle

| Part | File | What it does |
|---|---|---|
| Hook | `hooks/install-security-gate.sh` | Runs before every Bash command Claude makes. Blocks installs (npm/npx/yarn/pnpm/bun, pip/pipx/uv/poetry, brew, gem, cargo, go, Claude plugins and MCP servers) and `curl … \| sh`, unless that package was approved in the last 24 hours. |
| Skill | `skill/install-security-review/SKILL.md` | Tells Claude how to review a package and show you a short card with a risk level (LOW/MEDIUM/HIGH/CRITICAL) and a score out of 10. |
| Script | `skill/.../scripts/gather.sh` | Looks the package up without downloading it: npm, PyPI, Homebrew or GitHub registry data, known vulnerabilities from OSV.dev, and the GitHub repo's health. |
| Script | `skill/.../scripts/approve.sh` | Records your approval. The hook lets that package through for the approval window you chose at setup. |
| Script | `skill/.../scripts/map.sh` | First-run check of your machine: OS, required tools, which package managers you have, and existing hooks. |
| Script | `skill/.../scripts/save-config.sh` | Checks and saves your setup answers to `~/.claude/install-security-review.json`. |

## First-time setup

The first time Claude tries to install something, the hook stops it and asks Claude to run setup. You can also start it yourself by asking Claude to *"set up the install security check"*. Claude will:

1. Check your machine and tell you what it found.
2. Ask you a few questions:
   - whose name to record on approvals
   - which package managers to gate
   - how long an approval lasts (24 hours, 1 hour or 7 days)
   - whether to block `curl … | sh` installers
   - whether you ship software to clients, which decides whether GPL/AGPL licences are flagged
3. Save your answers, then carry on with the install that started setup.

To change your answers later, ask Claude to set it up again.

## How it works

1. You ask Claude to install something, for example `npm install some-package`.
2. The hook blocks the command and tells Claude to run the review.
3. Claude gathers the facts and shows you a card with the risk, the score and a recommendation.
4. You say **go**. Claude records the approval and runs the install. If you say no, nothing is installed.

Installing an existing project from its lockfile (`npm install` or `npm ci` with no package name, `pip install -r requirements.txt`, `uv sync`) isn't blocked.

## Requirements

- macOS or Linux with `bash`, `jq` and `curl` (macOS: `brew install jq`)
- Claude Code

## Install

```bash
git clone https://github.com/Ennorish/claude-install-security-check.git
```

```bash
bash claude-install-security-check/install.sh
```

No git? On the GitHub page, click **Code → Download ZIP**, unzip it, and run `install.sh` from the unzipped folder.

The installer copies the skill to `~/.claude/skills/` and the hook to `~/.claude/hooks/`. It then adds the hook to `~/.claude/settings.json` and saves a backup of that file first. Running it again won't add the hook twice. Restart Claude Code when it finishes.

If you'd rather edit settings yourself, copy the files across and merge `settings-snippet.json` into the `hooks` section of your settings.

## Check it works

In Claude Code, ask: *"install left-pad with npm"*. The first time, Claude runs setup. After that it shows you a review card and waits for you to say **go**.

## Notes

- Approvals are saved in `~/.claude/state/install-reviews/`. Each one lasts for the window you chose at setup (24 hours by default).
- The review never downloads or runs the package.
- To remove it, delete the hook entry from `~/.claude/settings.json`, then delete `~/.claude/hooks/install-security-gate.sh`, `~/.claude/skills/install-security-review/` and `~/.claude/install-security-review.json`.
