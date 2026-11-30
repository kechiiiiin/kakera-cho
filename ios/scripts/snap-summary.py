#!/usr/bin/env python3
"""make snap の結果（<名前>.done に並ぶ撮った頭）を1枚ずつ要約する。数字は JSON（アプリが書いた部品の位置）から読む。
書く欄の場面では、12-01 の不具合の条件（カーソルが写真の板の下・contentSize が板の下端以上・板が帯とキーボードに重ならない）と、
時間差の連写で写真の板の高さが変わらなかったかを出す。"""
import json
import sys

heads = [l.strip() for l in open(sys.argv[1]) if l.strip()]
heights = []
for h in heads:
    o = json.load(open(h + ".json"))
    img = o.get("image") or {}
    line = [f"撮りました: {h}.png", f"{img.get('w')}x{img.get('h')}"]
    if o.get("at"):
        line.append(f"操作から {o.get('ms_since_action')}ms")
    print("  ".join(str(x) for x in line))
    e = o.get("editor")
    if e:
        boards = [b for b in e.get("boards", []) if b["kind"] == "photo"]
        c = e.get("caret") or {}
        print(f"  書く欄: contentSize.h={e['content_size']['h']} offset.y={e['content_offset']['y']} カーソル上端={c.get('y')}"
              f" 帯の上端={(o.get('toolbar') or {}).get('y')} キーボードの上端={o.get('keyboard_top')}")
        for b in boards:
            print(f"  写真の板: 上端={b['content']['y']} 高さ={b['content']['h']} 下端={b['content']['bottom']}"
                  f"（画面の上 {b['window']['y']}〜{b['window']['bottom']}）{'読込済' if b['image_loaded'] else '未読込'}")
        if boards:
            heights.append(boards[-1]["content"]["h"])
    ch = o.get("checks")
    if ch:
        print("  条件: " + "  ".join(f"{k}={'OK' if v else 'NG'}" for k, v in sorted(ch.items())))
if len(heights) > 1:
    same = max(heights) - min(heights) < 0.5
    print(f"写真の板の高さ（{len(heights)}枚）: {heights} → {'変わらない OK' if same else '変わった NG'}")
