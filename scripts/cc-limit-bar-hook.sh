#!/usr/bin/env bash
# Claude Code の statusLine から標準入力で渡される JSON を ~/.claude/menubar_limits.json に保存し、
# 引数に既存の statusLine コマンドが指定されていればそのまま標準入力としてパイプ中継します。
# 新しい JSON で rate_limits の一部（five_hour 等）が欠落している場合は前回値を保持し、
# 放置中の別セッションが再描画で送ってくる古い数値による上書きを防ぎます。
#
# 数値の大小では新旧を判定しません。Claude の利用枠リセット機能を使うと、リセット日時は変わらないまま
# 使用率だけが下がるため、「下がった値は古い」とみなすとリセット前の数値から動かなくなります。
# 代わりにセッションごとの前回値を _sessions に記録し、前回から値が変わったときだけ採用します
# （値が変わった = そのセッションが新しい応答を受け取った、と判断できるため）。

set -euo pipefail

PAYLOAD="$(cat)"
OUT_FILE="$HOME/.claude/menubar_limits.json"

if [ -n "$PAYLOAD" ]; then
  mkdir -p "$HOME/.claude"
  if command -v python3 >/dev/null 2>&1; then
    python3 -I -c '
import fcntl, json, os, sys, time
from pathlib import Path

SESSION_TTL = 8 * 24 * 3600

def as_dict(value):
    return value if isinstance(value, dict) else {}

out_path = Path(sys.argv[1])
new_data = json.loads(sys.stdin.read())

# 複数セッションの同時書き込みで _sessions の記録が失われないよう、読み込みから置き換えまで排他する
# （ロックはプロセス終了時に自動で外れる）
lock_fd = os.open(str(out_path.parent), os.O_RDONLY)
fcntl.flock(lock_fd, fcntl.LOCK_EX)

if isinstance(new_data, dict):
    try:
        old_data = as_dict(json.loads(out_path.read_text(encoding="utf-8")))
    except Exception:
        old_data = {}
    old_rl = as_dict(old_data.get("rate_limits"))
    new_rl = as_dict(new_data.get("rate_limits"))
    now = int(time.time())
    sessions = {
        sid: entry
        for sid, entry in as_dict(old_data.get("_sessions")).items()
        if now - as_dict(entry).get("t", 0) < SESSION_TTL
    }
    session_id = new_data.get("session_id")
    seen = as_dict(as_dict(sessions.get(session_id)).get("rl"))

    merged_rl = dict(old_rl)
    for key, new_val in new_rl.items():
        old_val = old_rl.get(key)
        if isinstance(old_val, dict) and isinstance(new_val, dict):
            if key in seen:
                # 前回と同じ値 = 新しい応答を受け取っていない再描画
                if seen[key] == new_val:
                    continue
            else:
                # 初めて見るセッションは、放置中で古い値を持っているのか新しい応答なのか区別できない。
                # 新しい期間のデータだけ採用し、同じ期間なら記録だけして次に値が変わるのを待つ
                old_reset = old_val.get("resets_at")
                new_reset = new_val.get("resets_at")
                if (
                    isinstance(old_reset, (int, float))
                    and isinstance(new_reset, (int, float))
                    and new_reset <= old_reset
                ):
                    continue
        merged_rl[key] = new_val
    if merged_rl:
        new_data["rate_limits"] = merged_rl
    if session_id:
        sessions[session_id] = {"t": now, "rl": {**seen, **new_rl}}
    new_data["_sessions"] = sessions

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
