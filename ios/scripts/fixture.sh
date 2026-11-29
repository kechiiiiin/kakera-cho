#!/bin/bash
# 置いておく検証用の環境を（作り直しも）作る。make fixture。何度流しても同じ所から作り直す（冪等）。
#   1. かけら帳の D1: schema.sql → migrations/0001〜 → scripts/fixture/kakera.sql を ios/build/fixture/kakera に
#   2. 港の D1: ~/work/minato の migrations → scripts/fixture/minato.sql を ios/build/fixture/minato に
#   3. 擬似写真: scripts/fixture/photos.swift → ios/build/fixture/media/*.jpg
#   4. 専用のシミュレータ（Kakera-Fixture）を消して作り直し、写真を入れ、写真・カレンダーの許可を与える
#   5. アプリを入れ、サーバーを立てて一度起動し、予定（-kakeraSeedEvents）と 11/27 の擬似の軌跡を入れる（UI テストと同じ id）
#      5 だけやり直すときは scripts/fixture.sh --seed-only
# 啓輔さんの .wrangler/state（かけら帳・港とも）は読みも書きもしない（必ず --persist-to で ios/build/fixture の下へ）
set -euo pipefail

IOS="$(cd "$(dirname "$0")/.." && pwd)"
ROOT="$(cd "$IOS/.." && pwd)"
MINATO="${MINATO_DIR:-$HOME/work/minato}"
FIX="$IOS/build/fixture"
SIM="${SIM:-Kakera-Fixture}"
SIM_TYPE="${SIM_TYPE:-iPhone 17}"
BUNDLE=jp.kechiiiiin.kakera
APP="$IOS/build-sim/Build/Products/Debug-iphonesimulator/Kakera.app"
DAY=2026-11-27
TODAY=2026-11-29
WRANGLER="$ROOT/node_modules/.bin/wrangler"

say() { printf '\n== %s\n' "$*"; }

# 動いている検証用サーバーは D1 を入れ替える前に止める（最後に元の状態へ戻す）
was_up=0
case "$("$IOS/scripts/dev.sh" status)" in *動いている*) was_up=1 ;; esac
[ "$was_up" = 1 ] && [ "${1:-}" != "--seed-only" ] && "$IOS/scripts/dev.sh" down

# --seed-only: D1・写真・シミュレータは作り直さず、5 だけ（予定と軌跡を入れ直す）
if [ "${1:-}" != "--seed-only" ]; then

say "かけら帳の D1（$FIX/kakera）"
rm -rf "$FIX/kakera" "$FIX/minato" "$FIX/media"
mkdir -p "$FIX"
{ cat "$ROOT/schema.sql"; for m in "$ROOT"/migrations/*.sql; do printf '\n'; cat "$m"; done
  printf '\n'; cat "$IOS/scripts/fixture/kakera.sql"; } > "$FIX/kakera-all.sql"
( cd "$ROOT" && "$WRANGLER" d1 execute kakera --local --persist-to "$FIX/kakera" --file "$FIX/kakera-all.sql" -y > "$FIX/kakera-d1.log" 2>&1 ) \
  || { tail -30 "$FIX/kakera-d1.log"; exit 1; }
( cd "$ROOT" && "$WRANGLER" d1 execute kakera --local --persist-to "$FIX/kakera" --json \
  --command "SELECT (SELECT count(*) FROM kakera) AS kakera, (SELECT count(*) FROM place) AS place" 2>/dev/null ) | tr -d ' \n' | grep -o '"results":\[[^]]*\]'

say "港の D1（$FIX/minato）"
( cd "$MINATO" && "$MINATO/node_modules/.bin/wrangler" d1 migrations apply minato --local --persist-to "$FIX/minato" > "$FIX/minato-d1.log" 2>&1 \
  && "$MINATO/node_modules/.bin/wrangler" d1 execute minato --local --persist-to "$FIX/minato" --file "$IOS/scripts/fixture/minato.sql" -y >> "$FIX/minato-d1.log" 2>&1 ) \
  || { tail -30 "$FIX/minato-d1.log"; exit 1; }
echo "ok"

say "擬似写真（$FIX/media）"
mkdir -p "$FIX/media"
swift "$IOS/scripts/fixture/photos.swift" "$FIX/media"

say "シミュレータ $SIM を作り直す"
if xcrun simctl list devices | grep -q "$SIM ("; then
  xcrun simctl shutdown "$SIM" 2>/dev/null || true
  xcrun simctl erase "$SIM"
else
  xcrun simctl create "$SIM" "$SIM_TYPE" > /dev/null
fi
xcrun simctl boot "$SIM"
xcrun simctl bootstatus "$SIM" -b > /dev/null
xcrun simctl addmedia "$SIM" "$FIX"/media/*.jpg
xcrun simctl privacy "$SIM" grant photos $BUNDLE
xcrun simctl privacy "$SIM" grant calendar $BUNDLE

fi

say "アプリを入れて、予定と軌跡を入れる"
make -C "$IOS" --no-print-directory app SIM="$SIM"
xcrun simctl install "$SIM" "$APP"
"$IOS/scripts/dev.sh" up
xcrun simctl launch --terminate-running-process "$SIM" $BUNDLE -kakeraBaseURL http://127.0.0.1:4321 -minatoBaseURL http://127.0.0.1:8793 \
  -kakeraDate $TODAY -kakeraSeedEvents $DAY -kakeraResetTrack -kakeraFakeTrack "tokyo,24,${DAY}T13:30:00+09:00,170" > /dev/null
n=0
for _ in $(seq 1 40); do
  n=$( { curl -s "http://127.0.0.1:4321/api/track?date=$DAY" || true; } | { grep -o '"lat"' || true; } | wc -l | tr -d ' ')
  [ "$n" -ge 24 ] && break
  sleep 1
done
sleep 2
xcrun simctl terminate "$SIM" $BUNDLE 2>/dev/null || true
echo "軌跡 $DAY: ${n} 点"
[ "$was_up" = 1 ] || "$IOS/scripts/dev.sh" down

date '+%Y-%m-%d %H:%M' > "$FIX/.ready"
say "できました。make dev-up → make shot DATE=$DAY"
