#!/bin/bash
# App Store Connect API（読むだけ）で、上げたビルドの処理状態を見張り、VALID になった時刻を build/timing.jsonl に残す。
#   scripts/asc-watch.sh <ビルド番号> [--once] [--since 秒(epoch)]
#   --once: 1回だけ読んで状態を表示（記録は VALID のときだけ）。付けなければ VALID／FAILED／INVALID か 30分まで 20秒おきに読む
# 鍵（Release.local.env と .p8）の値は表示しない・ログに出さない・書き出さない。JWT は openssl で作り、メモリ上だけで使う（20分で切れる）
set -uo pipefail
IOS="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="${1:?ビルド番号}"; shift
ONCE=0; SINCE=""
while [ $# -gt 0 ]; do case "$1" in --once) ONCE=1;; --since) SINCE="$2"; shift;; esac; shift; done
ENV="$IOS/Release.local.env"
val() { sed -n "s/^$1=//p" "$ENV" 2>/dev/null | tail -1 | tr -d '\r"'"'"; }
KID=$(val ASC_KEY_ID); ISS=$(val ASC_ISSUER_ID); KP=$(val ASC_KEY_PATH)
[ -z "$KP" ] && KP="$HOME/.appstoreconnect/private_keys/AuthKey_${KID}.p8"
KP="${KP/#\~/$HOME}"
{ [ -n "$KID" ] && [ -n "$ISS" ] && [ -f "$KP" ]; } || { echo "❌ ASC の鍵設定が読めません（Release.local.env と .p8）"; exit 1; }

b64u() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
jwt() {
  local h p exp si
  exp=$(( $(date +%s) + 1100 ))
  h=$(printf '{"alg":"ES256","kid":"%s","typ":"JWT"}' "$KID" | b64u)
  p=$(printf '{"iss":"%s","exp":%s,"aud":"appstoreconnect-v1"}' "$ISS" "$exp" | b64u)
  si="$h.$p"
  # openssl の署名は DER。JWT の ES256 は r||s の64バイト
  sig=$(printf '%s' "$si" | openssl dgst -sha256 -sign "$KP" | python3 -I -c '
import sys, base64
d = sys.stdin.buffer.read()
i = 2 + (d[1] - 0x80 if d[1] & 0x80 else 0)
rl = d[i+1]; r = d[i+2:i+2+rl]; j = i+2+rl
sl = d[j+1]; s = d[j+2:j+2+sl]
r = r.lstrip(b"\0").rjust(32, b"\0"); s = s.lstrip(b"\0").rjust(32, b"\0")
print(base64.urlsafe_b64encode(r+s).decode().rstrip("="))
')
  printf '%s.%s' "$si" "$sig"
}
api() { curl -s --max-time 30 -H "Authorization: Bearer $(jwt)" "https://api.appstoreconnect.apple.com$1"; }

APPID=$(api "/v1/apps?filter%5BbundleId%5D=jp.kechiiiiin.kakera&fields%5Bapps%5D=bundleId" | python3 -I -c 'import sys,json; d=json.load(sys.stdin); print(d["data"][0]["id"] if d.get("data") else "")')
[ -n "$APPID" ] || { echo "❌ アプリの id が取れませんでした（鍵の権限か番号）"; exit 1; }

state() {
  api "/v1/builds?filter%5Bapp%5D=${APPID}&filter%5Bversion%5D=${BUILD}&fields%5Bbuilds%5D=processingState,version,uploadedDate,expired" | python3 -I -c '
import sys, json
d = json.load(sys.stdin)
x = d.get("data") or []
print(x[0]["attributes"].get("processingState","?") if x else "NOT_FOUND")
'
}

n=0
while :; do
  st=$(state)
  echo "$(date +%H:%M:%S) ビルド ${BUILD} の処理状態: ${st}"
  case "$st" in
    VALID)
      now=$(date +%s)
      secs=0; [ -n "$SINCE" ] && secs=$(( now - SINCE ))
      printf '{"stage":"asc-valid","start":"%s","end":"%s","seconds":%s,"wait_seconds":0,"rc":0,"build":"%s","config":""}\n' \
        "$(date -u -r "${SINCE:-$now}" +%Y-%m-%dT%H:%M:%SZ)" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$secs" "$BUILD" >> "$IOS/build/timing.jsonl"
      exit 0;;
    FAILED|INVALID) exit 2;;
  esac
  [ "$ONCE" = 1 ] && exit 0
  n=$((n+1)); [ "$n" -ge 90 ] && { echo "30分待っても処理が終わりませんでした"; exit 3; }
  sleep 20
done
