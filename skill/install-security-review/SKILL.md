---
name: install-security-review
description: Security review of any open-source package BEFORE it is installed — npm/npx/yarn/pnpm/bun, pip/pipx/uv/poetry, Homebrew, gem, cargo, go install, GitHub repos, curl|sh scripts, Claude plugins/MCP servers. Produces a card of at most 10 dot points, a risk level and a 0–10 rating, then waits for the user's go before installing. Use whenever the user says "install X", "add X", "npm install", "pip install", "brew install", "npx X", "try this package/library/tool/CLI", pastes an install command, or the install-security-gate hook denies a Bash command. Also use for first-time setup — when the hook says setup is needed, or the user says "set up the install security check", "configure install review", "change my install review settings".
allowed-tools: Bash, Read, WebFetch, WebSearch, AskUserQuestion
---

# Install security review

Nothing open-source is installed on this machine without a review card first. Read-only:
the package is never downloaded or executed during the review. The install itself is
enforced by the `install-security-gate` PreToolUse hook, which denies install commands
until `scripts/approve.sh` has been run for that package within the approval window
(set during first-time setup, default 24h).

## First-time setup — run this before anything else if it hasn't been done

Run setup when `~/.claude/install-security-review.json` does not exist, when the hook's
message says **FIRST-TIME SETUP NEEDED**, or when the user asks to set up or change settings.

1. **Map the machine** (read-only):
   ```bash
   bash ~/.claude/skills/install-security-review/scripts/map.sh
   ```
2. **Tell the user what you found** in 3–5 short lines: OS, which package managers are
   installed, whether `jq`/`curl` are present, whether OSV.dev is reachable, and any other
   Bash PreToolUse hooks already in their settings. If `jq` or `curl` is missing, stop and
   tell them how to install it (macOS: `brew install jq`) — the hook cannot work without them.
3. **Ask the setup questions** with AskUserQuestion (one call, up to 4 questions, then a
   second call for the rest). Tailor the options to what `map.sh` found; recommended
   option first.
   - **Approver** — "Whose name should be recorded when an install is approved?"
     (offer the `user` value from the map; they can type another).
   - **Package managers to gate** (multiSelect) — offer the ecosystems that match the
     package managers found: `npm` (npm/npx/yarn/pnpm/bun), `pypi` (pip/pipx/uv/poetry),
     `brew`, `gem`, `cargo`, `go`, and always `plugin` (Claude plugins and MCP servers).
     Recommend all of the ones found plus `plugin`.
   - **Approval window** — how long an approval lets that package through:
     24 hours (recommended) · 1 hour · 7 days.
   - **Remote scripts** — block `curl … | sh` style installers? Yes (recommended) · No.
   - **Client software** — "Do you ship software to clients?" If yes, GPL/AGPL licences
     are flagged on review cards.
4. **Save** the answers (validated by the script):
   ```bash
   bash ~/.claude/skills/install-security-review/scripts/save-config.sh '{"approver":"<name>","approval_hours":24,"ecosystems":["npm","pypi","brew","plugin"],"block_pipe_to_shell":true,"ships_to_clients":true}'
   ```
5. **Confirm** in one line what is now gated, then carry on with whatever install
   triggered setup (go to the Procedure below).

To change settings later, run setup again; the saved file is overwritten.

## Procedure

1. **Identify** ecosystem + exact package name (+ version if pinned). One card per package.
   Transitive dependencies are covered by the OSV lookup and dependency count, not by
   separate cards. For a `curl … | sh` installer, review the **source repo** and the script.
2. **Gather facts** — never from memory:
   ```bash
   bash ~/.claude/skills/install-security-review/scripts/gather.sh <npm|pypi|brew|github> <pkg[@version]>
   ```
   For gem/cargo/go/plugin ecosystems the script has no adapter: use `github` on the
   source repo and query OSV manually (`https://api.osv.dev/v1/query`, ecosystems
   `RubyGems`, `crates.io`, `Go`). Read `install_scripts`, `osv_vulns`, `github` closely.
3. **Check the things the script can't** — only when a signal warrants it (new package,
   low downloads, install scripts, no repo): WebSearch `"<name>" npm malware|typosquat|
   compromised`; check the name against the popular package it resembles; look at the
   package's `package.json`/`setup.py` on the repo for network/fs/child_process/eval use.
4. **Score** using the table below. Sum the points; the total is the **rating**, higher = safer.
5. **Present the card** (format below). Then **stop and wait** for the user.
6. On an explicit yes: `bash ~/.claude/skills/install-security-review/scripts/approve.sh <eco> <pkg> <rating> <risk>` then run the install. On no: do nothing.
   Never approve on the user's behalf; never approve because the card looked clean.

## Scoring (start at 10, subtract)

| Signal | Deduct |
|---|---|
| Known unfixed vulnerability in the requested version (OSV) | −4 (CRITICAL/HIGH) · −2 (MED/LOW) |
| `preinstall`/`install`/`postinstall` script present (npm) | −3 (unless it's a well-known compiled-native package: −1) |
| Package < 90 days old, or requested version published < 7 days ago | −2 |
| Weekly downloads < 1 000 (npm/PyPI) or installs_30d < 100 (brew) | −2 |
| Single maintainer, or maintainer/publisher changed recently | −1 |
| No linked source repo, or repo archived / no push in 2 years | −2 |
| Deprecated or yanked | −2 |
| Name within 1–2 edits of a popular package (typosquat risk) | −3 |
| Dependency count > 50 | −1 |
| No provenance/attestation on a package that ships a binary (`bin`) | −1 |
| Third-party brew tap / curl-pipe-sh installer / unsigned cask | −2 |
| License unknown, or GPL/AGPL when `ships_to_clients` is true in the config | −1 (flag, don't block) |

Floor at 0. **Risk level** from the rating: 9–10 **LOW** · 6–8 **MEDIUM** · 3–5 **HIGH** ·
0–2 **CRITICAL**. Any CRITICAL/HIGH OSV vuln or suspected typosquat is HIGH at minimum
regardless of total.

## Card format — this is the whole response

```
### <name>@<version>  ·  <ecosystem>
**Risk: MEDIUM**   **Rating: 7/10**

- <most important finding first — vulns, install scripts, typosquat>
- <maintainers / publisher / age>
- <downloads / adoption>
- <repo health: stars, last push, archived>
- <dependency count and anything odd in the tree>
- <license>
- <what it will touch on install — bin, native build, network>
- <anything unverified — say "not checked" rather than guessing>
(max 10 bullets, one line each, plain English, numbers inline are fine here)

**Recommendation:** install / install pinned to <ver> / find alternative / do not install
Say **go** to install.
```

Plain words only, no emoji, no tables inside the card. Never pad to 10 bullets —
5 good ones beat 10 thin ones.

## Guardrails

- Read-only until approval: no `npm view`, no `npx`, no `pip download`, no cloning — use
  the registry APIs via `gather.sh`.
- Dependency and lockfile installs of an *existing* project (`npm ci`, bare `npm install`,
  `pip install -r`, `uv sync`) are exempt from the hook. If the user asks, review the
  lockfile's new entries via `npm audit --package-lock-only` / `pip-audit` instead.
- If the registry or OSV is unreachable, say so on the card and rate no higher than MEDIUM.
- Third-party package sources, unknown taps and anything found only via a blog post: HIGH
  until the source is read.
- Keep the card under 30 seconds to read.
