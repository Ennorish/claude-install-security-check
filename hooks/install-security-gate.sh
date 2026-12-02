#!/usr/bin/env bash
# PreToolUse (Bash) hook: blocks package-install commands until the install-security-review
# skill has run and the user has approved (approve.sh writes a marker under ~/.claude/state/install-reviews).
# Settings come from ~/.claude/install-security-review.json, written by the skill's first-run setup.
# Exempt: bare `npm install` / `npm ci` / `pip install -r` / `uv sync` (lockfile installs of an existing project).
set -uo pipefail
input=$(cat)
cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty' 2>/dev/null)
[ -z "$cmd" ] && exit 0

mtime() { if [ "$(uname)" = Darwin ]; then stat -f %m "$1"; else stat -c %Y "$1"; fi; }
cfg=~/.claude/install-security-review.json
if [ -f "$cfg" ]; then
  hours=$(jq -r '.approval_hours // 24' "$cfg" 2>/dev/null || echo 24)
  gated=$(jq -r '(.ecosystems // ["npm","pypi","brew","gem","cargo","go","plugin"]) | join(" ")' "$cfg" 2>/dev/null || echo "npm pypi brew gem cargo go plugin")
  pipe_block=$(jq -r 'if .block_pipe_to_shell == false then "no" else "yes" end' "$cfg" 2>/dev/null || echo yes)
else
  hours=24; gated="npm pypi brew gem cargo go plugin"; pipe_block=yes
fi
SETUP_MSG="FIRST-TIME SETUP NEEDED: the install security check has not been set up on this machine. Invoke the install-security-review skill and run its First-time setup (map the machine, ask the user the setup questions, save the config). Then review this package and retry."
deny() { jq -nc --arg r "$1" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'; exit 0; }

# Split on && ; | and check each segment
IFS=$'\n' read -r -d '' -a segs < <(printf '%s' "$cmd" | sed -E 's/(&&|\|\||;|\|)/\n/g' && printf '\0')
for seg in "${segs[@]}"; do
  # trim, drop sudo/env prefixes, and strip shell redirections (2>/dev/null, >file, &>x) so they are never read as package names
  s=$(printf '%s' "$seg" | sed -E 's/^[[:space:]]+//; s/^(sudo|env [^ ]+=[^ ]+) +//; s/[[:space:]]*[0-9]*&?>[>&]?[[:space:]]*[^[:space:]]*//g; s/[[:space:]]+$//')
  eco=""; pkgs=""
  case "$s" in
    npm\ i\ *|npm\ install\ *|npm\ add\ *|npm\ i|npm\ install)
      pkgs=$(printf '%s' "$s" | sed -E 's/^npm +(i|install|add)//' | tr ' ' '\n' | grep -vE '^(-|$)' || true)
      [ -z "$pkgs" ] && continue          # bare npm install = lockfile, exempt
      eco=npm;;
    npm\ exec\ *|npx\ *)
      eco=npm; pkgs=$(printf '%s' "$s" | sed -E 's/^(npx|npm exec) +//' | tr ' ' '\n' | grep -vE '^(-|$)' | head -1 || true);;
    yarn\ add\ *|yarn\ global\ add\ *|pnpm\ add\ *|pnpm\ i\ *|pnpm\ install\ *|bun\ add\ *|bun\ i\ *|bun\ install\ *)
      pkgs=$(printf '%s' "$s" | sed -E 's/^(yarn|pnpm|bun) +(global +)?(add|i|install)//' | tr ' ' '\n' | grep -vE '^(-|$)' || true)
      [ -z "$pkgs" ] && continue; eco=npm;;
    pip\ install\ *|pip3\ install\ *|pipx\ install\ *|uv\ pip\ install\ *|uv\ add\ *|uv\ tool\ install\ *|uvx\ *|poetry\ add\ *)
      case "$s" in *" -r "*|*requirements*) continue;; esac
      pkgs=$(printf '%s' "$s" | sed -E 's/^(pip3?|pipx|uv pip|uv tool|uv|uvx|poetry) +(install|add)? *//' | tr ' ' '\n' | grep -vE '^(-|$)' || true)
      [ -z "$pkgs" ] && continue; eco=pypi;;
    brew\ install\ *|brew\ tap\ *) eco=brew; pkgs=$(printf '%s' "$s" | sed -E 's/^brew +(install|tap) *//' | tr ' ' '\n' | grep -vE '^(-|$)' || true)
      [ -z "$pkgs" ] && continue;;     # `brew tap` / `brew install` with no package = list, exempt
    gem\ install\ *) eco=gem; pkgs=$(printf '%s' "$s" | sed -E 's/^gem +install *//' | tr ' ' '\n' | grep -vE '^(-|$)' || true);;
    cargo\ install\ *) eco=cargo; pkgs=$(printf '%s' "$s" | sed -E 's/^cargo +install *//' | tr ' ' '\n' | grep -vE '^(-|$)' || true);;
    go\ install\ *) eco=go; pkgs=$(printf '%s' "$s" | sed -E 's/^go +install *//' | tr ' ' '\n' | grep -vE '^(-|$)' || true);;
    claude\ plugin\ install\ *|claude\ mcp\ add\ *) eco=plugin; pkgs=$(printf '%s' "$s" | awk '{print $NF}');;
    *) continue;;
  esac
  [ -z "$eco" ] && continue
  [ -f "$cfg" ] || deny "$SETUP_MSG"
  case " $gated " in *" $eco "*) ;; *) continue;; esac
  for p in $pkgs; do
    [ -z "$p" ] && continue
    base=$(printf '%s' "$p" | sed -E 's/^(@[^/]+\/[^@]+|[^@]+).*/\1/; s/[=<>!~].*$//')
    key=$(printf '%s__%s' "$eco" "$base" | tr '/@:' '___')
    f=~/.claude/state/install-reviews/$key.json
    if [ -f "$f" ] && [ $(( $(date +%s) - $(mtime "$f") )) -lt $(( hours * 3600 )) ]; then continue; fi
    deny "INSTALL BLOCKED: '$base' ($eco) has not been security-reviewed in the last ${hours}h. Invoke the install-security-review skill for it, show the user the review card, and only after they approve run scripts/approve.sh $eco $base <rating> <risk> and retry the install."
  done
done
# Remote script piped straight into a shell: a curl/wget segment that carries a URL, then a pipe into sh/bash/zsh.
# Requiring the URL avoids false positives on commands that merely mention the pattern in text.
if [ "$pipe_block" = yes ] && printf '%s' "$cmd" | grep -qE '(curl|wget)[^|]*https?://[^|]*\|[[:space:]]*(sudo[[:space:]]+(-E[[:space:]]+)?)?(ba|z|da)?sh([[:space:]]|$)'; then
  deny "Piping a remote script into a shell is blocked. Review the source with install-security-review first, then download the script to a file, read it, and run it explicitly."
fi
exit 0
