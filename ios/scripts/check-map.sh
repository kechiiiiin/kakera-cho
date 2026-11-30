#!/bin/bash
# AGENTS.md（担当用の地図）と App/ の全 .swift が一致しているか検査する（make unit から呼ぶ）。
# - App/ の .swift が地図に `名前.swift`（バッククォート囲み）で載っていなければ失敗
# - 地図に載っているのに App/ に無い .swift があれば失敗
# - AGENTS.md が80行を超えたら失敗
set -uo pipefail
cd "$(dirname "$0")/.."
bad=0
lines=$(wc -l < AGENTS.md | tr -d ' ')
[ "$lines" -le 80 ] || { echo "❌ AGENTS.md が ${lines} 行（80行以内）"; bad=1; }
files=$(find App -name '*.swift' -type f | sed 's#.*/##' | sort)
for f in $files; do
  grep -qF "\`$f\`" AGENTS.md || { echo "❌ 地図（AGENTS.md）に載っていない: $f"; bad=1; }
done
listed=$(grep -o '`[A-Za-z0-9+_.-]*\.swift`' AGENTS.md | tr -d '`' | sort -u)
for f in $listed; do
  echo "$files" | grep -qxF "$f" || { echo "❌ 地図にあるが App/ に無い: $f"; bad=1; }
done
[ "$bad" = 0 ] && echo "✅ 地図 AGENTS.md は App/ の全 .swift と一致（${lines} 行）"
exit $bad
