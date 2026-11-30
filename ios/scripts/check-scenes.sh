#!/bin/bash
# 検査用の起動引数が App/Debug/Scenes.swift の1か所にまとまっているか（make unit から呼ぶ）。
# ほかのファイルに -kakera〇〇 / -minato〇〇 が出てきたら失敗。トークンの流し込み（-kakeraAccessId・-kakeraAccessSecret・
# App/Core/Config.swift の LaunchConfig）は検査用ではないので除く
set -uo pipefail
cd "$(dirname "$0")/.."
hits=$(grep -rn -- '-kakera[A-Z]\|-minato[A-Z]' App | grep -v '^App/Debug/Scenes.swift:' | grep -v -- '-kakeraAccess\(Id\|Secret\)' || true)
if [ -n "$hits" ]; then
  echo "❌ 検査用の起動引数は App/Debug/Scenes.swift だけで読む:"; echo "$hits"; exit 1
fi
echo "✅ 検査用の起動引数は App/Debug/Scenes.swift の1か所"
