#!/bin/bash
# Installer for claude-code-statusline.
# Copies the script into ~/.claude and registers it in settings.json.
set -e

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/claude-statusline.sh"
CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
DEST="$CLAUDE_DIR/statusline-command.sh"
SETTINGS="$CLAUDE_DIR/settings.json"

command -v jq >/dev/null 2>&1 || { echo "error: jq is required (https://jqlang.github.io/jq/)"; exit 1; }
[ -f "$SRC" ] || { echo "error: cannot find claude-statusline.sh next to install.sh"; exit 1; }

mkdir -p "$CLAUDE_DIR"
cp "$SRC" "$DEST"
chmod +x "$DEST"
echo "installed -> $DEST"

# Merge the statusLine entry into settings.json, preserving everything else.
line='{ "type": "command", "command": "bash ~/.claude/statusline-command.sh" }'
if [ -f "$SETTINGS" ]; then
  tmp=$(mktemp)
  if jq --argjson sl "$line" '.statusLine = $sl' "$SETTINGS" >"$tmp" 2>/dev/null; then
    cp "$SETTINGS" "$SETTINGS.bak.$(date +%s)"
    mv "$tmp" "$SETTINGS"
    echo "updated   -> $SETTINGS (backup saved)"
  else
    rm -f "$tmp"
    echo "warning: could not parse $SETTINGS — add this manually:"
    echo "  \"statusLine\": $line"
  fi
else
  printf '{\n  "statusLine": %s\n}\n' "$line" >"$SETTINGS"
  echo "created   -> $SETTINGS"
fi

echo
echo "Done. Open a new Claude Code session to see the dashboard."
echo "Tip: edit the PER-MODEL PRICING block in $DEST to match your own rates."
