#!/bin/bash
# 検証用のかけら帳（astro dev :4321）と港（wrangler dev :8793）を裏で立てる・止める。make dev-up / dev-down / dev-status。
# どちらも ios/build/fixture/（make fixture が作る・gitignore）の D1 を見る。啓輔さんの .wrangler/state には触らない。
# 港の認証の迂回は --var DEV_BYPASS_AUTH:1 で渡す（~/work/minato に .dev.vars を置かない）。
# 立てたプロセスは build/fixture/run/*.pid（プロセスグループの頭）で持ち、止めるときはグループごと止める
set -euo pipefail

IOS="$(cd "$(dirname "$0")/.." && pwd)"
ROOT="$(cd "$IOS/.." && pwd)"
MINATO="${MINATO_DIR:-$HOME/work/minato}"
FIX="$IOS/build/fixture"
RUN="$FIX/run"
DAY="${FIXTURE_DAY:-2026-11-27}"

alive() { [ -f "$RUN/$1.pid" ] && kill -0 "$(cat "$RUN/$1.pid")" 2>/dev/null; }
port_busy() { lsof -nP -iTCP:"$1" -sTCP:LISTEN >/dev/null 2>&1; }

# start 名前 ポート 確かめるURL ディレクトリ コマンド…
start() {
  local name=$1 port=$2 url=$3 dir=$4; shift 4
  if alive "$name"; then echo "$name はもう動いています（pid $(cat "$RUN/$name.pid")）"; return 0; fi
  rm -f "$RUN/$name.pid"
  if port_busy "$port"; then
    echo "❌ :$port を別のプロセスが使っています（make dev-up で立てたものではない）。止めてからもう一度:" >&2
    lsof -nP -iTCP:"$port" -sTCP:LISTEN >&2 || true
    return 1
  fi
  mkdir -p "$RUN"
  # set -m: 裏のジョブを自分のプロセスグループにする（子の workerd までまとめて止められる）
  ( set -m; cd "$dir"; nohup "$@" > "$RUN/$name.log" 2>&1 < /dev/null & echo $! > "$RUN/$name.pid" )
  printf '%s を待っています' "$name"
  for _ in $(seq 1 120); do
    if ! alive "$name"; then echo; echo "❌ $name が落ちました（$RUN/$name.log）" >&2; tail -20 "$RUN/$name.log" >&2; return 1; fi
    if [ "$(curl -s -o /dev/null -w '%{http_code}' --max-time 20 "$url" 2>/dev/null)" = 200 ]; then echo " → 動きました（:$port・pid $(cat "$RUN/$name.pid")）"; return 0; fi
    printf '.'; sleep 1
  done
  echo; echo "❌ $name が 120 秒で応えませんでした（$RUN/$name.log）" >&2
  return 1
}

stop() {
  local name=$1 port=$2
  if [ -f "$RUN/$name.pid" ]; then
    local pid; pid=$(cat "$RUN/$name.pid")
    kill -TERM -- "-$pid" 2>/dev/null || kill -TERM "$pid" 2>/dev/null || true
    for _ in $(seq 1 20); do kill -0 "$pid" 2>/dev/null || pgrep -g "$pid" >/dev/null 2>&1 || break; sleep 0.5; done
    kill -KILL -- "-$pid" 2>/dev/null || true
    rm -f "$RUN/$name.pid"
    echo "$name を止めました"
  else
    echo "$name は動いていません"
  fi
  if port_busy "$port"; then
    echo "⚠️ :$port にまだ何か居ます（make dev-up で立てたものではない）:" >&2
    lsof -nP -iTCP:"$port" -sTCP:LISTEN >&2 || true
  fi
}

case "${1:-}" in
  up)
    [ -d "$FIX/kakera/v3" ] && [ -d "$FIX/minato/v3" ] || { echo "❌ 検証用の D1 がありません。先に make fixture" >&2; exit 1; }
    [ -f "$ROOT/.dev.vars" ] || { echo "❌ $ROOT/.dev.vars が無い（DEV_BYPASS_AUTH=1 が要る）" >&2; exit 1; }
    start kakera 4321 "http://127.0.0.1:4321/api/kakera?date=$DAY" "$ROOT" \
      env KAKERA_PERSIST_TO="$FIX/kakera" "$ROOT/node_modules/.bin/astro" dev --host 127.0.0.1 --port 4321
    start minato 8793 "http://127.0.0.1:8793/api/materials?date=$DAY" "$MINATO" \
      "$MINATO/node_modules/.bin/wrangler" dev --local --ip 127.0.0.1 --port 8793 --local-upstream 127.0.0.1:8793 \
      --define __LOCAL_DEV__:true --var DEV_BYPASS_AUTH:1 --persist-to "$FIX/minato" --show-interactive-dev-session=false
    ;;
  down)
    stop kakera 4321
    stop minato 8793
    ;;
  status)
    for n in kakera minato; do if alive "$n"; then echo "$n: 動いている（pid $(cat "$RUN/$n.pid")）"; else echo "$n: 止まっている"; fi; done
    ;;
  *) echo "使い方: $0 up|down|status" >&2; exit 2 ;;
esac
