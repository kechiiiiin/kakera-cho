#!/bin/bash
# 中くらいの直し（D1・Web・iOS をまたぐ）の出荷。ヘスティアが流す（担当は流さない）。かけら帳・すぐ届く作り設計 段階2。
#
#   scripts/ship.sh [--dry-run] [--migration migrations/00NN_x.sql]... [--no-ios]
#
#   1. 前の確かめ: main・未コミットなし・origin に先行が無い（あれば止まる。rebase してから）
#   2. D1（変更があるときだけ）: origin/main..HEAD で足された migrations/*.sql（か --migration）を番号順に
#      表ごとの件数を控える → remote へ当てる → 列と件数を確かめる（件数が減った表があれば push せず止まる）
#      ⚠️ 一度だけ当てるもの（0004・0005・0007 のような）を二度当てないよう、足された分だけを当てる
#   3. push（Web の自動デプロイ）と make -C ios release（TestFlight）を同時に始め、両方の結果を確かめる
#      Web は GitHub Actions のそのコミットの Deploy が success になるまで見る。ios/ に変更が無ければ iOS は飛ばす
#   各段の開始・終了は ios/build/timing.jsonl に stage=ship-*（同じ ship id）で残す。並んで走ったかは時刻で読める
#
#   --dry-run: 前の確かめだけ本当に行い、D1・push・release・デプロイの見張りは流さない（何を流すかを出し、同じ形で時間だけ記録）
#   push のコマンドは SHIP_PUSH_CMD で差し替えられる（既定 git push origin HEAD:main）
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
TIMING="$ROOT/ios/build/timing.jsonl"
LOGDIR="$ROOT/ios/build/ship"
DRY=0
NO_IOS=0
MIGRATIONS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY=1 ;;
    --no-ios) NO_IOS=1 ;;
    --migration) shift; MIGRATIONS+=("${1:?--migration にファイルを}") ;;
    *) echo "使い方: scripts/ship.sh [--dry-run] [--migration migrations/00NN_x.sql]... [--no-ios]" >&2; exit 2 ;;
  esac
  shift
done
mkdir -p "$LOGDIR" "$(dirname "$TIMING")"
SHIP_ID="ship-$(date +%Y%m%d-%H%M%S)"
PUSH_CMD="${SHIP_PUSH_CMD:-git push origin HEAD:main}"
REPO_API="https://api.github.com/repos/kechiiiiin/kakera-cho"

say() { printf '\n== %s\n' "$*"; }
now_iso() { date -u +%Y-%m-%dT%H:%M:%SZ; }
# record 段 開始epoch 終了epoch 開始iso 終了iso rc
record() {
  printf '{"stage":"%s","start":"%s","end":"%s","seconds":%s,"wait_seconds":0,"rc":%s,"ship":"%s","dry_run":%s}\n' \
    "$1" "$4" "$5" "$(( $3 - $2 ))" "$6" "$SHIP_ID" "$([ "$DRY" = 1 ] && echo true || echo false)" >> "$TIMING"
}
# run_stage 段 ログ コマンド…（終了コードを返す・時間を残す）
run_stage() {
  local stage=$1 log=$2; shift 2
  local s si e ei rc
  s=$(date +%s); si=$(now_iso)
  "$@" > "$log" 2>&1; rc=$?
  e=$(date +%s); ei=$(now_iso)
  record "$stage" "$s" "$e" "$si" "$ei" "$rc"
  return $rc
}

# ---------------- 1. 前の確かめ ----------------
say "前の確かめ（$SHIP_ID$([ "$DRY" = 1 ] && echo '・dry-run')）"
branch=$(git rev-parse --abbrev-ref HEAD)
[ "$branch" = main ] || { echo "❌ main ではありません（$branch）"; exit 1; }
[ -z "$(git status --porcelain --untracked-files=no)" ] || { echo "❌ コミットしていない変更があります"; git status --short; exit 1; }
if ! git fetch -q origin 2>"$LOGDIR/fetch.log"; then
  if [ "$DRY" = 1 ]; then echo "⚠️ git fetch に失敗（dry-run なので続ける・$LOGDIR/fetch.log）"
  else echo "❌ git fetch に失敗（$LOGDIR/fetch.log）"; exit 1; fi
fi
behind=$(git rev-list --count HEAD..origin/main 2>/dev/null || echo 0)
[ "$behind" = 0 ] || { echo "❌ origin/main が $behind 件先行しています。rebase してから"; git log --oneline HEAD..origin/main; exit 1; }
ahead=$(git rev-list --count origin/main..HEAD)
echo "送るコミット: $ahead 件"
git log --oneline origin/main..HEAD | sed 's/^/   /'
[ "$ahead" -gt 0 ] || { echo "送るものがありません"; exit 0; }
SHA=$(git rev-parse HEAD)

# ---------------- 2. D1 ----------------
if [ ${#MIGRATIONS[@]} -eq 0 ]; then
  while IFS= read -r m; do [ -n "$m" ] && MIGRATIONS+=("$m"); done < <(git diff --name-only --diff-filter=A origin/main..HEAD -- 'migrations/*.sql' | sort)
fi
WR="npx wrangler d1 execute kakera --remote --json"
counts() {
  # 表ごとの件数（FTS の仮想テーブルとその影の表・sqlite_ は除く）を「表 件数」の行で
  local tables q
  tables=$($WR --command "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE '%fts%' AND name NOT LIKE '_cf_%' ORDER BY name" 2>/dev/null \
    | python3 -c 'import json,sys; print("\n".join(r["name"] for r in json.load(sys.stdin)[0]["results"]))') || return 1
  # D1 は UNION の数に上限があるので、1行の副問い合わせで数える
  q="SELECT $(echo "$tables" | awk 'NF{printf "%s(SELECT count(*) FROM \"%s\") AS \"%s\"", (NR>1?", ":""), $1, $1}')"
  $WR --command "$q" 2>/dev/null | python3 -c 'import json,sys; [print(k, v) for k, v in json.load(sys.stdin)[0]["results"][0].items()]'
}
if [ ${#MIGRATIONS[@]} -eq 0 ]; then
  say "D1: 変更なし（飛ばす）"
else
  say "D1: ${#MIGRATIONS[@]} 件を当てる → ${MIGRATIONS[*]}"
  if [ "$DRY" = 1 ]; then
    for m in "${MIGRATIONS[@]}"; do
      echo "   (dry-run) 当てる: $WR --file=$m"
      echo "   (dry-run) 確かめる表: $(grep -oiE '(CREATE TABLE( IF NOT EXISTS)?|ALTER TABLE) +[A-Za-z_]+' "$m" | awk '{print $NF}' | sort -u | tr '\n' ' ')"
    done
    s=$(date +%s); si=$(now_iso); e=$(date +%s); record ship-d1 "$s" "$e" "$si" "$(now_iso)" 0
  else
    s=$(date +%s); si=$(now_iso)
    counts > "$LOGDIR/d1-before.txt" || { echo "❌ 件数を読めませんでした（wrangler の認証を確かめる）"; exit 1; }
    echo "当てる前の件数: $LOGDIR/d1-before.txt（$(wc -l < "$LOGDIR/d1-before.txt" | tr -d ' ') 表）"
    rc=0
    for m in "${MIGRATIONS[@]}"; do
      echo "当てる: $m"
      $WR -y --file="$m" > "$LOGDIR/d1-apply-$(basename "$m").log" 2>&1 || { rc=$?; echo "❌ $m で失敗（$LOGDIR/d1-apply-$(basename "$m").log）"; break; }
      for t in $(grep -oiE '(CREATE TABLE( IF NOT EXISTS)?|ALTER TABLE) +[A-Za-z_]+' "$m" | awk '{print $NF}' | sort -u); do
        cols=$($WR --command "SELECT group_concat(name) AS c FROM pragma_table_info('$t')" 2>/dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin)[0]["results"][0]["c"])')
        echo "   列 $t: $cols"
      done
    done
    counts > "$LOGDIR/d1-after.txt" || rc=1
    record ship-d1 "$s" "$(date +%s)" "$si" "$(now_iso)" "$rc"
    [ "$rc" = 0 ] || exit 1
    dropped=$(join <(sort "$LOGDIR/d1-before.txt") <(sort "$LOGDIR/d1-after.txt") | awk '$3 < $2 {print "   " $1 ": " $2 " → " $3}')
    if [ -n "$dropped" ]; then echo "❌ 件数が減った表があります。push せずに止まります:"; echo "$dropped"; exit 1; fi
    echo "✅ D1 を当てました（件数の減った表なし）"
  fi
fi

# ---------------- 3. push と release を同時に ----------------
IOS_CHANGED=$(git diff --name-only origin/main..HEAD -- ios/ | head -1)
[ -z "$IOS_CHANGED" ] && NO_IOS=1

web() {
  if [ "$DRY" = 1 ]; then
    echo "(dry-run) $PUSH_CMD"; sleep 2
    echo "(dry-run) GitHub Actions の Deploy（$SHA）が success になるまで見る"; sleep 3
    return 0
  fi
  $PUSH_CMD || { echo "❌ push に失敗"; return 1; }
  echo "push しました。Deploy を見ます（$SHA）"
  local tok st=""
  tok=$(gh auth token 2>/dev/null)
  for _ in $(seq 1 120); do
    st=$(curl -s -H "Authorization: Bearer $tok" "$REPO_API/actions/runs?head_sha=$SHA&per_page=5" \
      | python3 -c 'import json,sys
runs=[r for r in json.load(sys.stdin).get("workflow_runs",[]) if r.get("name")=="Deploy"]
print((runs[0]["status"]+" "+str(runs[0]["conclusion"])) if runs else "none")' 2>/dev/null)
    case "$st" in "completed success") echo "✅ Deploy: success"; return 0 ;; completed*) echo "❌ Deploy: $st"; return 1 ;; esac
    sleep 10
  done
  echo "❌ Deploy が20分で終わりませんでした（$st）"; return 1
}
ios() {
  if [ "$DRY" = 1 ]; then
    echo "(dry-run) make -C $ROOT/ios release"; sleep 4
    return 0
  fi
  make -C "$ROOT/ios" release
}

say "push（Web）$([ "$NO_IOS" = 1 ] && echo 'だけ（ios/ に変更なし）' || echo 'と make release（iOS）を同時に始めます')"
run_stage ship-push-web "$LOGDIR/web.log" web & WEB_PID=$!
if [ "$NO_IOS" = 0 ]; then run_stage ship-ios-release "$LOGDIR/ios.log" ios & IOS_PID=$!; fi
wait $WEB_PID; WEB_RC=$?
IOS_RC=0; [ "$NO_IOS" = 0 ] && { wait $IOS_PID; IOS_RC=$?; }

say "結果"
echo "Web（push・Deploy）: $([ $WEB_RC = 0 ] && echo ✅ || echo ❌)  ログ $LOGDIR/web.log"; tail -3 "$LOGDIR/web.log" | sed 's/^/   /'
if [ "$NO_IOS" = 0 ]; then echo "iOS（make release）: $([ $IOS_RC = 0 ] && echo ✅ || echo ❌)  ログ $LOGDIR/ios.log"; tail -3 "$LOGDIR/ios.log" | sed 's/^/   /'; fi
grep "\"ship\":\"$SHIP_ID\"" "$TIMING" | python3 -c 'import json,sys
rows=[json.loads(l) for l in sys.stdin]
for r in rows: print("   %-18s %s → %s  %s秒  rc=%s" % (r["stage"], r["start"], r["end"], r["seconds"], r["rc"]))
w=[r for r in rows if r["stage"]=="ship-push-web"]; i=[r for r in rows if r["stage"]=="ship-ios-release"]
if w and i:
    both = max(w[0]["start"], i[0]["start"]) < min(w[0]["end"], i[0]["end"])
    print("   Web と iOS が並んで走った: " + ("はい" if both else "いいえ"))'
[ $WEB_RC = 0 ] && [ $IOS_RC = 0 ]
