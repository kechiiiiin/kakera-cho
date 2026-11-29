#!/bin/bash
# ビルドの前に Mac の混み具合を見る（make doctor・make app / shot / sim / unit-sim / archive の前に自動で呼ぶ）。
# 2026-11-29 の計測: ビルドが 7〜10分かかっていた主な原因はコードではなくメモリ不足だった（別作業の whisper 17GB・
# Resolve・Chrome・シミュレータが 24GB を取り合い、コンパイラは CPU 2〜18% で待たされていた）。空いていれば 1行変更は約30秒。
# スワップの「使用量」は一度追い出された分が残るだけなので見ない。2秒間の出し入れ（解凍・スワップイン）で混雑を判定する。
# 止めはしない（警告だけ）。STRICT=1 なら混雑で exit 1。
set -uo pipefail

stat() { vm_stat | awk -v k="$1" -F: '$1==k {gsub(/[ .]/,"",$2); print $2}'; }
# 2秒間の解凍とスワップインを数え、詰まっていれば (busy=1)
sample() {
  local d0 s0 d1 s1
  d0=$(stat "Decompressions"); s0=$(stat "Swapins")
  sleep 2
  d1=$(stat "Decompressions"); s1=$(stat "Swapins")
  dec=$(( d1 - d0 )); swi=$(( s1 - s0 ))
  # 線は 2026-11-29 の実測から: 詰まっていたとき 2秒で解凍 約8.7万＋スワップインが続いた。
  # 空いていて 1行変更の画面1枚が 44秒で撮れたとき 解凍 1.8万〜5.5万・スワップイン 0（解凍だけなら普段から多い）
  busy=0
  [ "$dec" -gt 70000 ] && busy=1
  [ "$swi" -gt 1000 ] && busy=1
}
sample
# 一瞬の混み（ほかのビルドの山など）で止めないよう、10秒おいてもう一度見て、続けて詰まっているときだけ詰まりとする
# （2026-11-29: ビルド2本が重なった瞬間に解凍 8.6万・スワップイン 0 で止まり、直後は空いていた）
if [ "$busy" = 1 ]; then sleep 10; sample; fi
load=$(sysctl -n vm.loadavg | awk '{print $2}')

if [ "$busy" = 0 ]; then
  echo "✅ Mac は空いています（2秒の解凍 ${dec}・スワップイン ${swi}・負荷 ${load}）"
  exit 0
fi

echo "⚠️  Mac のメモリが詰まっています（2秒の解凍 ${dec}・スワップイン ${swi}・負荷 ${load}）。"
echo "   このままだとビルドが数倍〜10倍遅くなります（2026-11-29 は 30秒のビルドが 9分〜17分超）。"
echo "   メモリの多い順:"
top -l 1 -o mem -n 8 -stats pid,command,mem | tail -8 | sed 's/^/     /'
others=$(pgrep -fl "xcodebuild|swift-frontend|whisper|run_mlx" | grep -v "$$" | awk '{print $2}' | sed 's#.*/##' | sort | uniq -c | tr '\n' ' ')
[ -n "$others" ] && echo "   同時に動いている重い処理: $others"
booted=$(xcrun simctl list devices booted 2>/dev/null | grep -c Booted)
[ "$booted" -gt 1 ] && echo "   起動中のシミュレータが ${booted} 台（1台で約2〜15GB）。使っていないものは xcrun simctl shutdown <名前>"
echo "   担当へ: 10分待たずに、この表示をそのまま報告して止まること（ほかの作業の重い処理は止めない）。"
[ "${STRICT:-0}" = 1 ] && exit 1
exit 0
