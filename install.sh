#!/usr/bin/env bash
# Installs the install-security-review skill and the install-security-gate hook into ~/.claude.
# Safe to re-run: it backs up settings.json and never adds the hook twice.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
dest="$HOME/.claude"

for bin in jq curl; do
  command -v "$bin" >/dev/null || { echo "Missing '$bin'. Install it first (macOS: brew install $bin)."; exit 1; }
done

mkdir -p "$dest/skills" "$dest/hooks" "$dest/state/install-reviews"
rm -rf "$dest/skills/install-security-review"
cp -R "$here/skill/install-security-review" "$dest/skills/"
cp "$here/hooks/install-security-gate.sh" "$dest/hooks/"
chmod +x "$dest/hooks/install-security-gate.sh" "$dest/skills/install-security-review/scripts/"*.sh

settings="$dest/settings.json"
[ -f "$settings" ] || echo '{}' > "$settings"
hook_cmd="bash $dest/hooks/install-security-gate.sh"

if jq -e --arg c "$hook_cmd" '[.hooks.PreToolUse[]?.hooks[]?.command] | index($c)' "$settings" >/dev/null; then
  echo "Hook already registered in $settings"
else
  cp "$settings" "$settings.bak.$(date +%Y%m%d%H%M%S)"
  tmp=$(mktemp)
  jq --arg c "$hook_cmd" '.hooks.PreToolUse = ((.hooks.PreToolUse // []) + [{matcher:"Bash",hooks:[{type:"command",command:$c,timeout:10}]}])' \
    "$settings" > "$tmp" && mv "$tmp" "$settings"
  echo "Hook registered in $settings (backup saved alongside)"
fi

echo "Done. Restart Claude Code, then try: npm install left-pad"
