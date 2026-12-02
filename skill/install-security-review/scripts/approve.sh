#!/usr/bin/env bash
# approve.sh <ecosystem> <package> <RATING 0-10> <RISK LOW|MEDIUM|HIGH|CRITICAL>
# Records that the user approved the install after seeing the review card. The PreToolUse
# hook (install-security-gate.sh) lets the install through only when this file exists
# and is younger than approval_hours in ~/.claude/install-security-review.json (default 24).
set -euo pipefail
d=~/.claude/state/install-reviews; mkdir -p "$d"
who=$(jq -r '.approver // "user"' ~/.claude/install-security-review.json 2>/dev/null || echo user)
key=$(printf '%s__%s' "$1" "$2" | tr '/@:' '___')
jq -nc --arg e "$1" --arg p "$2" --arg r "${3:-}" --arg k "${4:-}" --arg w "$who (in chat)" --arg t "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  '{ecosystem:$e,package:$p,rating:$r,risk:$k,approved_at:$t,approved_by:$w}' > "$d/$key.json"
echo "approved: $d/$key.json"
