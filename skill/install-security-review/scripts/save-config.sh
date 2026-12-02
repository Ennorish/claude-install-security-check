#!/usr/bin/env bash
# save-config.sh '<json>' — validates and writes ~/.claude/install-security-review.json.
# Expected keys:
#   approver            string   name recorded on each approval
#   approval_hours      number   how long an approval lets the install through (1–720)
#   ecosystems          array    any of: npm pypi brew gem cargo go plugin
#   block_pipe_to_shell boolean  block `curl … | sh`
#   ships_to_clients    boolean  flag GPL/AGPL licences on the review card
set -euo pipefail
in="${1:-}"; [ -z "$in" ] && in=$(cat)
cfg="$HOME/.claude/install-security-review.json"

printf '%s' "$in" | jq -e '
  (.approver|type=="string" and length>0) and
  (.approval_hours|type=="number" and .>=1 and .<=720) and
  (.ecosystems|type=="array" and length>0 and all(.[]; IN("npm","pypi","brew","gem","cargo","go","plugin"))) and
  (.block_pipe_to_shell|type=="boolean") and
  (.ships_to_clients|type=="boolean")' >/dev/null \
  || { echo "Invalid config. See the key list at the top of this script." >&2; exit 1; }

printf '%s' "$in" | jq --arg t "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '. + {configured_at:$t}' > "$cfg"
echo "saved: $cfg"
cat "$cfg"
