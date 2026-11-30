#!/bin/bash
# サーバー無しで場面を1つ撮る。make snap SCENE=<名前> [AT=0,100,300,1000] [ARGS="..."]（make が先に差分ビルドする）。
# 録った応答（ios/Fixtures/api）をアプリが自分で返し（-kakeraFixtureAPI）、場面の台帳（App/Debug/Scenes.swift）の状態で開き、
# 読み込みが全部済んだ合図でアプリ自身が build/snap/<名前>.png と .json（主な部品の位置）を書いて終わる。決め打ちの待ちはしない。
#   AT を付けると、場面の操作（写真を貼るなど）の後、その時刻（ms）ごとに build/snap/<名前>@<ms>ms.png / .json を撮る
#   RECORD=1 は make fixtures-record から（検証用サーバーへ流して応答を録る）
set -euo pipefail

IOS="$(cd "$(dirname "$0")/.." && pwd)"
SIM="${SIM:-Kakera-Fixture}"
BUNDLE=jp.kechiiiiin.kakera
APP="$IOS/build-sim/Build/Products/Debug-iphonesimulator/Kakera.app"
SCENE="${SCENE:?SCENE=<場面の名前> を付けてください（App/Debug/Scenes.swift の table）}"
OUT_DIR="$IOS/build/snap"
OUT="$OUT_DIR/$SCENE"
MISSES="$IOS/build/fixture-misses.log"

mkdir -p "$OUT_DIR"
# 前回の撮り終わりの印と、録りの無い GET の控えを空にする（PNG・JSON は上書きされる）
: > "$MISSES"
[ ! -f "$OUT.done" ] || mv -f "$OUT.done" "$OUT.done.prev"
xcrun simctl list devices | grep -q "$SIM (" || { echo "❌ シミュレータ $SIM がありません。先に make fixture" >&2; exit 1; }
xcrun simctl list devices booted | grep -q "$SIM (" || { xcrun simctl boot "$SIM"; xcrun simctl bootstatus "$SIM" -b > /dev/null; }
xcrun simctl status_bar "$SIM" override --time 21:00 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 2>/dev/null || true
xcrun simctl install "$SIM" "$APP"

args=(-kakeraFixtureAPI "$IOS/Fixtures/api" -kakeraScene "$SCENE" -kakeraShot "$OUT")
[ -n "${AT:-}" ] && args+=(-kakeraShotAt "$AT")
[ "${RECORD:-}" = 1 ] && args+=(-kakeraFixtureRecord)
# shellcheck disable=SC2086 # ARGS は空白で区切って渡す
xcrun simctl launch --terminate-running-process "$SIM" $BUNDLE "${args[@]}" ${ARGS:-} > /dev/null

# アプリが書き終えると <名前>.done を置いて自分で終わる
for _ in $(seq 1 300); do [ -f "$OUT.done" ] && break; sleep 0.1; done
[ -f "$OUT.done" ] || { echo "❌ 30秒で撮り終わりませんでした（場面 $SCENE）" >&2; exit 1; }

python3 "$IOS/scripts/snap-summary.py" "$OUT.done"
if [ -s "$MISSES" ]; then
  echo "⚠️ 録った応答が無い GET（make fixtures-record で録り直す）:"; sort -u "$MISSES" | sed 's/^/   /'
fi
