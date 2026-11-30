#!/bin/bash
# build/timing.jsonl から表を出す。
#   scripts/timing-report.sh            直近の「ビルド番号つき」の1件分（archive・export・upload・Apple の処理完了）
#   scripts/timing-report.sh all        全行
#   scripts/timing-report.sh <ビルド番号>
set -euo pipefail
IOS="$(cd "$(dirname "$0")/.." && pwd)"
LOG="$IOS/build/timing.jsonl"
[ -s "$LOG" ] || { echo "記録がありません（$LOG）"; exit 1; }
arg="${1:-}"
if [ "$arg" = all ]; then rows=$(cat "$LOG")
else
  b="$arg"
  [ -z "$b" ] && b=$(grep -o '"build":"[0-9.]*"' "$LOG" | grep -v '""' | tail -1 | sed 's/.*:"\(.*\)"/\1/')
  [ -z "$b" ] && { echo "ビルド番号つきの記録がありません。all で全行"; exit 1; }
  rows=$(grep "\"build\":\"$b\"" "$LOG")
  echo "ビルド $b"
fi
echo "$rows" | python3 -I -c '
import sys, json
print("%-18s %-7s %-20s %8s %8s %s" % ("段", "構成", "開始(UTC)", "秒", "待ち秒", "rc"))
for l in sys.stdin:
    l = l.strip()
    if not l: continue
    d = json.loads(l)
    print("%-18s %-7s %-20s %8s %8s %s" % (d["stage"], d.get("config",""), d["start"], d["seconds"], d.get("wait_seconds",0), d["rc"]))
'
