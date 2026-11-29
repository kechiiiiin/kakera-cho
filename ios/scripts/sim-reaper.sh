#!/bin/bash
# 起動したまま放置されたシミュレータを止める見張り（launchd で5分ごと・Mac 全体・どのプロジェクトのシミュレータも対象）。
# 入れ方: make install-sim-reaper（ios/Makefile）。止めるのは xcrun simctl shutdown だけで、端末もデータも消さない。
#
# なぜ: 2026-11-28〜29、各プロジェクトの担当が起動したまま残したシミュレータが 5〜11台たまり（スワップ 38/40GB）、
# かけら帳のビルドやテストが 7〜10分、音沙汰の archive が30分かかっていた（空いていれば 30秒・7分）。
# 担当への「使い終えたら止める」の指示だけでは守られなかったので、Mac の側で片付ける。
#
# 止める条件（どちらも「いまビルド・テストに使われていない」ときだけ）:
#   - 起動か最後のインストールの遅い方から IDLE_MIN 分（既定 20）経った
#   - 3台以上起動しているときは CROWD_MIN 分（既定 10）で止める
# 使っている = そのシミュレータの名前か UDID を含む xcodebuild / simctl / xctest のプロセスがある
# DRY_RUN=1 なら止めずに判定だけ出す。
set -uo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

IDLE_MIN="${IDLE_MIN:-20}"
CROWD_MIN="${CROWD_MIN:-10}"
DEV=~/Library/Developer/CoreSimulator/Devices
now=$(date +%s)
ts() { date '+%Y-%m-%d %H:%M:%S'; }

booted=$(xcrun simctl list devices booted 2>/dev/null | sed -nE 's/^ +(.+) \(([0-9A-F-]{36})\) \(Booted\).*/\2|\1/p')
[ -z "$booted" ] && exit 0
count=$(printf '%s\n' "$booted" | wc -l | tr -d ' ')
limit=$IDLE_MIN; [ "$count" -ge 3 ] && limit=$CROWD_MIN

procs=$(ps -axo command | grep -E "xcodebuild|simctl|xctest|XCTRunner|testmanagerd" | grep -v grep | grep -v sim-reaper)

printf '%s\n' "$booted" | while IFS='|' read -r udid name; do
  if printf '%s\n' "$procs" | grep -qF -e "$udid" -e "name=$name"; then
    echo "$(ts) 使用中のため残す: $name ($udid)"; continue
  fi
  # 起動した時刻（launchd_sim の経過時間）と最後にアプリを入れた時刻の遅い方
  boot_s=$(ps -axo etime=,command= | awk -v u="$udid" '$0 ~ "launchd_sim" && $0 ~ u {print $1; exit}')
  boot_age=0
  if [ -n "$boot_s" ]; then
    boot_age=$(echo "$boot_s" | awk -F'[-:]' '{n=NF; s=$n+$(n-1)*60; if(n>=3)s+=$(n-2)*3600; if(n>=4)s+=$(n-3)*86400; print s}')
  fi
  last_install=$(stat -f %m "$DEV/$udid"/data/Containers/Bundle/Application/* 2>/dev/null | sort -n | tail -1)
  inst_age=$(( now - ${last_install:-0} ))
  idle=$boot_age; [ "$inst_age" -lt "$idle" ] && idle=$inst_age
  idle_min=$(( idle / 60 ))
  if [ "$idle_min" -ge "$limit" ]; then
    if [ "${DRY_RUN:-0}" = 1 ]; then
      echo "$(ts) [試し] 止める対象: $name ($udid) 使われずに ${idle_min}分（起動中 ${count}台・線 ${limit}分）"
    else
      xcrun simctl shutdown "$udid" 2>/dev/null && echo "$(ts) 止めた: $name ($udid) 使われずに ${idle_min}分（起動中 ${count}台・線 ${limit}分）"
    fi
  else
    echo "$(ts) 残す: $name 使われずに ${idle_min}分（線 ${limit}分）"
  fi
done
