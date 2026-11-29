#!/bin/bash
# 1枚だけ撮る。make shot DATE=YYYY-MM-DD [NAME=...] [ARGS="..."] [WAIT=秒]（make が先に差分ビルドする）。
# 検証用のシミュレータ（Kakera-Fixture・起動したまま使い回す）に入れ直し、-kakeraDate DATE で「今日」を DATE にして開き、
# WAIT 秒待って ios/build/shot-NAME.png に撮る。XCUITest は使わない。
#   ARGS は -kakeraDate より前に渡すので、ARGS に -kakeraDate を書けばそちらが勝つ。
#   ARGS の例: -kakeraScrollTo map（きょうの地図まで送る）・-kakeraScrollTo <一覧の行の id>（例 "2026-11-27|18|material-hevy|workout:fixture-1"）・-kakeraOpen katachi・-kakeraDate 2026-11-27T09:00
set -euo pipefail

IOS="$(cd "$(dirname "$0")/.." && pwd)"
SIM="${SIM:-Kakera-Fixture}"
BUNDLE=jp.kechiiiiin.kakera
APP="$IOS/build-sim/Build/Products/Debug-iphonesimulator/Kakera.app"
DATE="${DATE:?DATE=YYYY-MM-DD を付けてください}"
NAME="${NAME:-$DATE}"
WAIT="${WAIT:-4}"
OUT="$IOS/build/shot-$NAME.png"

xcrun simctl list devices | grep -q "$SIM (" || { echo "❌ シミュレータ $SIM がありません。先に make fixture" >&2; exit 1; }
# 生きているかは API で見る（/ は立ち上がり直後の初回の描画に数秒かかり、短い待ちだと動いていないと誤る）
curl -s -o /dev/null --max-time 20 "http://127.0.0.1:4321/api/kakera?date=$DATE" || { echo "❌ かけら帳（:4321）が動いていません。先に make dev-up" >&2; exit 1; }
xcrun simctl list devices booted | grep -q "$SIM (" || { xcrun simctl boot "$SIM"; xcrun simctl bootstatus "$SIM" -b > /dev/null; }
# 状態の帯を揃える（撮るたびに時計や電池が変わらないように）
xcrun simctl status_bar "$SIM" override --time 21:00 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 2>/dev/null || true

xcrun simctl install "$SIM" "$APP"
# shellcheck disable=SC2086 # ARGS は空白で区切って渡す
xcrun simctl launch --terminate-running-process "$SIM" $BUNDLE \
  -kakeraBaseURL http://127.0.0.1:4321 -minatoBaseURL http://127.0.0.1:8793 ${ARGS:-} -kakeraDate "$DATE" > /dev/null
sleep "$WAIT"
xcrun simctl io "$SIM" screenshot "$OUT" > /dev/null 2>&1
echo "撮りました: $OUT"
