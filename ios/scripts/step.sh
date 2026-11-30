#!/bin/bash
# iOS のビルドの1段を「順番待ち（flock）＋時間の記録」つきで流す。
#   scripts/step.sh <段の名前> [--nolock] -- <コマンド...>
# - ロック: build/ios-build.lock。iOS のビルド（app・shot・unit-sim・archive）は Mac 全体で同時に1本（待った秒数を表示）
# - 記録: build/timing.jsonl に1行（段・開始・終了・秒・待った秒・終了コード・ビルド番号）。待ち時間は秒に含めない
# - コマンドの終了コードをそのまま返す
set -uo pipefail
IOS="$(cd "$(dirname "$0")/.." && pwd)"
STAGE="${1:?段の名前}"; shift
LOCK=1
[ "${1:-}" = "--nolock" ] && { LOCK=0; shift; }
[ "${1:-}" = "--" ] && shift
mkdir -p "$IOS/build"
LOG="$IOS/build/timing.jsonl"
wait_s=0
if [ "$LOCK" = 1 ]; then
  exec 9>"$IOS/build/ios-build.lock"
  if ! flock -n 9; then
    t0=$(date +%s)
    echo "⏳ ほかの iOS ビルドが動いています。順番を待ちます（${STAGE}）…"
    flock 9
    wait_s=$(( $(date +%s) - t0 ))
    echo "⏳ ${wait_s} 秒待ちました。${STAGE} を始めます"
  fi
fi
start=$(date +%s); start_iso=$(date -u +%Y-%m-%dT%H:%M:%SZ)
"$@"; rc=$?
end=$(date +%s); end_iso=$(date -u +%Y-%m-%dT%H:%M:%SZ)
printf '{"stage":"%s","start":"%s","end":"%s","seconds":%s,"wait_seconds":%s,"rc":%s,"build":"%s","config":"%s"}\n' \
  "$STAGE" "$start_iso" "$end_iso" "$(( end - start ))" "$wait_s" "$rc" "${BUILD_NUMBER:-}" "${CONF_NAME:-}" >> "$LOG"
echo "⏱  ${STAGE}: $(( end - start )) 秒（記録 build/timing.jsonl）"
exit $rc
