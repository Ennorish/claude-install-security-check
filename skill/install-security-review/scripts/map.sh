#!/usr/bin/env bash
# map.sh — first-run discovery. Prints a JSON picture of this machine so setup questions can be
# tailored: OS, required tools, which package managers exist, and what is already in settings.json.
# Read-only: nothing is installed or changed.
set -uo pipefail
have() { command -v "$1" >/dev/null 2>&1; }
ver() { have "$1" && { "$@" 2>/dev/null | head -1 | tr -d '\r'; } || true; }

settings="$HOME/.claude/settings.json"
cfg="$HOME/.claude/install-security-review.json"

pms=""
for pm in npm npx yarn pnpm bun pip pip3 pipx uv poetry brew gem cargo go claude; do
  have "$pm" && pms="$pms $pm"
done

hook_registered=false; other_bash_hooks=0
if [ -f "$settings" ] && have jq; then
  jq -e '[.hooks.PreToolUse[]?.hooks[]?.command] | map(select(test("install-security-gate"))) | length > 0' "$settings" >/dev/null 2>&1 && hook_registered=true
  other_bash_hooks=$(jq '[.hooks.PreToolUse[]? | select((.matcher // "") | test("Bash")) | .hooks[]?.command | select(test("install-security-gate") | not)] | length' "$settings" 2>/dev/null || echo 0)
fi

approvals=0
[ -d "$HOME/.claude/state/install-reviews" ] && approvals=$(find "$HOME/.claude/state/install-reviews" -name '*.json' | wc -l | tr -d ' ')

osv_reachable=false
have curl && curl -s -m 8 -o /dev/null -w '%{http_code}' -X POST https://api.osv.dev/v1/query -d '{"package":{"name":"left-pad","ecosystem":"npm"}}' 2>/dev/null | grep -q 200 && osv_reachable=true

# Build JSON without requiring jq (jq may be the thing that's missing)
list_json() { local out="" x; for x in $1; do out="$out\"$x\","; done; printf '[%s]' "${out%,}"; }
cat <<EOF
{
  "os": "$(uname -s)",
  "os_version": "$(uname -r)",
  "shell": "$(basename "${SHELL:-unknown}")",
  "user": "$(id -un)",
  "jq": $(have jq && echo true || echo false),
  "curl": $(have curl && echo true || echo false),
  "osv_reachable": $osv_reachable,
  "package_managers_found": $(list_json "$pms"),
  "node_version": "$(ver node --version)",
  "python_version": "$(ver python3 --version)",
  "settings_json_exists": $([ -f "$settings" ] && echo true || echo false),
  "hook_registered": $hook_registered,
  "other_bash_pretooluse_hooks": $other_bash_hooks,
  "config_exists": $([ -f "$cfg" ] && echo true || echo false),
  "existing_approvals": $approvals
}
EOF
