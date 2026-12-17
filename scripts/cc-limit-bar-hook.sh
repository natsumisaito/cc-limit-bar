#!/usr/bin/env bash
# Claude Code の statusLine から標準入力で渡される JSON を ~/.claude/menubar_limits.json に保存し、
# 引数に既存の statusLine コマンドが指定されていればそのまま標準入力としてパイプ中継します。
# 新しい JSON で rate_limits の一部（five_hour 等）が欠落している場合は前回値を保持し、
# 同じリセット期間内での数値の巻き戻りや古い期間のデータによる上書きを防ぎます。

set -euo pipefail

PAYLOAD="$(cat)"
OUT_FILE="$HOME/.claude/menubar_limits.json"

if [ -n "$PAYLOAD" ]; then
  mkdir -p "$HOME/.claude"
  if command -v python3 >/dev/null 2>&1; then
    python3 -c '
import json, sys
from pathlib import Path

out_path = Path(sys.argv[1])
new_data = json.loads(sys.stdin.read())

if isinstance(new_data, dict) and out_path.exists():
    try:
        old_data = json.loads(out_path.read_text(encoding="utf-8"))
    except Exception:
        old_data = {}
    if isinstance(old_data, dict):
        old_rl = old_data.get("rate_limits")
        new_rl = new_data.get("rate_limits")
        if isinstance(old_rl, dict):
            if not isinstance(new_rl, dict):
                new_rl = {}
            merged_rl = dict(old_rl)
            for key, new_val in new_rl.items():
                old_val = old_rl.get(key)
                if isinstance(old_val, dict) and isinstance(new_val, dict):
                    old_reset = old_val.get("resets_at")
                    new_reset = new_val.get("resets_at")
                    old_pct = old_val.get("used_percentage")
                    new_pct = new_val.get("used_percentage")
                    if isinstance(old_reset, (int, float)) and isinstance(new_reset, (int, float)):
                        if new_reset < old_reset:
                            continue
                        if (
                            new_reset == old_reset
                            and isinstance(old_pct, (int, float))
                            and isinstance(new_pct, (int, float))
                            and new_pct < old_pct
                        ):
                            continue
                merged_rl[key] = new_val
            new_data["rate_limits"] = merged_rl

tmp_path = out_path.with_suffix(out_path.suffix + ".tmp")
tmp_path.write_text(json.dumps(new_data, ensure_ascii=False) + "\n", encoding="utf-8")
tmp_path.replace(out_path)
' "$OUT_FILE" <<< "$PAYLOAD" || { printf '%s\n' "$PAYLOAD" > "${OUT_FILE}.tmp" && mv "${OUT_FILE}.tmp" "$OUT_FILE"; }
  else
    printf '%s\n' "$PAYLOAD" > "${OUT_FILE}.tmp" && mv "${OUT_FILE}.tmp" "$OUT_FILE"
  fi
fi

# 既存の statusLine コマンドがあれば `bash -lc` 経由でそのまま実行（パイプや引数付きコマンドにも対応）
if [ "$#" -gt 0 ]; then
  printf '%s' "$PAYLOAD" | bash -lc "$*"
fi
