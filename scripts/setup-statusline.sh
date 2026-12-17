#!/usr/bin/env bash
# ~/.claude/settings.json の statusLine 設定を自動検出し、
# 未設定なら新規追加・設定済みなら既存コマンドを壊さずラップします。
# 使い方:
#   ./scripts/setup-statusline.sh             # セットアップ
#   ./scripts/setup-statusline.sh --uninstall # フック解除（元の statusLine に戻す）

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
HOOK_SRC="$ROOT_DIR/scripts/cc-limit-bar-hook.sh"
CLAUDE_DIR="$HOME/.claude"
SCRIPTS_DIR="$CLAUDE_DIR/scripts"
HOOK_DEST="$SCRIPTS_DIR/cc-limit-bar-hook.sh"
HOOK_CMD="~/.claude/scripts/cc-limit-bar-hook.sh"
SETTINGS_FILE="$CLAUDE_DIR/settings.json"

MODE="install"
if [ "${1:-}" = "--uninstall" ]; then
  MODE="uninstall"
fi

mkdir -p "$SCRIPTS_DIR"

if [ "$MODE" = "install" ]; then
  cp "$HOOK_SRC" "$HOOK_DEST"
  chmod +x "$HOOK_DEST"
  echo "==> Installed hook script: $HOOK_DEST"
fi

if [ -f "$SETTINGS_FILE" ]; then
  cp "$SETTINGS_FILE" "${SETTINGS_FILE}.bak"
  echo "==> Backed up settings.json -> ${SETTINGS_FILE}.bak"
fi

python3 - "$SETTINGS_FILE" "$HOOK_CMD" "$MODE" << 'PYEOF'
import json
import sys
from pathlib import Path

settings_path = Path(sys.argv[1])
hook_cmd = sys.argv[2]
mode = sys.argv[3]

if settings_path.exists():
    try:
        data = json.loads(settings_path.read_text(encoding="utf-8"))
        if not isinstance(data, dict):
            raise ValueError("Root of settings.json is not a JSON object")
    except Exception as e:
        print(f"Error: Failed to parse {settings_path}: {e}", file=sys.stderr)
        sys.exit(1)
else:
    if mode == "uninstall":
        print("==> settings.json does not exist. Nothing to uninstall.")
        sys.exit(0)
    data = {}

sl = data.get("statusLine")

if mode == "install":
    if sl is None:
        data["statusLine"] = {
            "type": "command",
            "command": hook_cmd,
        }
        print("==> Added new statusLine configuration to settings.json.")
    elif isinstance(sl, dict):
        existing = (sl.get("command") or "").strip()
        if existing == hook_cmd or existing.startswith(hook_cmd + " "):
            print("==> cc-limit-bar hook is already configured in settings.json (no changes needed).")
        elif existing:
            sl["type"] = sl.get("type", "command")
            sl["command"] = f"{hook_cmd} {existing}"
            print(f"==> Wrapped existing statusLine command:\n    Before: {existing}\n    After : {sl['command']}")
        else:
            sl["type"] = "command"
            sl["command"] = hook_cmd
            print("==> Set statusLine command in settings.json.")
    else:
        print("Error: Unexpected 'statusLine' format in settings.json. Please configure manually.", file=sys.stderr)
        sys.exit(1)
else:
    if isinstance(sl, dict):
        existing = (sl.get("command") or "").strip()
        if existing == hook_cmd:
            del data["statusLine"]
            print("==> Removed statusLine configuration added by cc-limit-bar.")
        elif existing.startswith(hook_cmd + " "):
            restored = existing[len(hook_cmd):].strip()
            sl["command"] = restored
            print(f"==> Restored original statusLine command: {restored}")
        else:
            print("==> cc-limit-bar hook was not found in settings.json.")
    else:
        print("==> No statusLine configuration found in settings.json.")

settings_path.parent.mkdir(parents=True, exist_ok=True)
settings_path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
PYEOF

if [ "$MODE" = "uninstall" ]; then
  rm -f "$HOOK_DEST"
  echo "==> Uninstall completed."
else
  echo "==> Setup completed! Send one message in Claude Code to populate menu bar data."
fi