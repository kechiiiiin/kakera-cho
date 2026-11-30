# かけら帳 iOS — 担当用の地図（80行以内・`make unit` が App/ の全 .swift の載り漏れと起動引数の散らばりを検査する）

全画面 SwiftUI（WebView 不使用）。API は Web 版と共有（Worker `:4321`・港 `:8793`）。仕様の経緯は vault `hestia/projects/blog-cms-design/かけら帳・引き継ぎ.md`。作業は `cd ~/work/kakera-cho/ios`。

## 守ること
- **本体の作業ツリーで作業（worktree を使わない）**。iOS のビルドを伴う担当は Mac 全体で同時に1人（`build/ios-build.lock` が順番待ちにする）
- 最初に `make doctor`。**⚠️ が出たら待たず、その表示のまま報告して止まる**
- シミュレータ・dev サーバーを使ったら**最後に必ず `make down`**
- **XCUITest（画面を自動操作するテスト）は作らない**。確かめは `make unit`＋`make snap`（場面1つ・サーバー不要）
- ファイルを足した・消したら地図（下の表）に1行足す／消す。`make app` などが自動で `xcodegen` を流す
- `App/Core/` に UIKit・Theme を持ち込まない（Mac で swift test するため）。秘密（Secrets.xcconfig・キーチェーン・Release.local.env・.p8）は表示も書き出しもしない
- 検査用の起動引数は `App/Debug/Scenes.swift` だけで読む（画面は `SceneRequest` を読むだけ）。新しい見たい状態は場面として台帳に足す
- push・TestFlight 配布（`make release`）・`scripts/ship.sh` はヘスティアが担う。コミットは日本語・実名を書かない（public リポジトリ）

## 確かめ方（ふだんはサーバー無し）
```
make unit                                   # Mac で swift test（App/Core）＋地図と起動引数の検査
make snap SCENE=day                         # 差分ビルド→入れ直し→build/snap/day.png と day.json（部品の位置）
make snap SCENE=editor.pasted-photo AT=0,100,300,1000   # 操作の後の時間差の連写（@0ms.png …）
make down                                   # 終わったら必ず
```
- 場面（`App/Debug/Scenes.swift` の table）: `day`（2026-11-27）・`day.map`・`day.photo-comment`（2026-11-28・見本の写真2枚の下に写真のコメント）・`editor.empty`・`editor.pasted-photo`（横長4:3）・`editor.pasted-photo-portrait`（縦長3:4）・`editor.pasted-photo-wide`（3:1）・`editor.pasted-photo-kb-hide`（貼ってキーボードを閉じる）・`editor.photos-in-text`（文の間に写真2枚と埋め込み・寸法は読むまで不明）・`katachi.read`・`convert`
- アプリが自分で撮る: 読み込みが済んだ合図（通信が止まった）で PNG と JSON を書いて終わる。決め打ちの待ちは無い。PNG にキーボードは写らない（位置は JSON の `keyboard_top`）
- JSON（書く欄の場面）: `editor.caret`・`boards[].content`（本文の座標）・`content_size`・`content_offset`・`toolbar`・`keyboard_top`、`checks` に12-01 の不具合の条件（カーソルが板の下・contentSize が板の下端以上・板が帯とキーボードに重ならない）と、記法の文字が欄に無い・文字が板に重ならない・板どうしが重ならない
- 録った応答 `Fixtures/api/<kakera|minato>/<METHOD>_<path>[@<query>].json`（検証用 D1 の擬似データだけ・実名を入れない）。書き込み（かけら・写真の upload）は決まった応答、写真の GET は 600ms 遅らせる。録りの無い GET は `build/fixture-misses.log` に出る
- 録り直し: `make fixture`（初回だけ・検証用 D1・シミュレータ Kakera-Fixture）→ `make fixtures-record`（検証用サーバーを立てて全場面を流す）→ `make down`
- 本物の検証用サーバーで見たいとき: `make dev-up` → `make shot DATE=2026-11-27 NAME=x [ARGS="-kakeraScrollTo map"]` → `make down`
- 時間は `build/timing.jsonl`（`scripts/timing-report.sh`）

## 直しの型ごとの手順
| 型 | 手順 |
|---|---|
| 文言・余白・色 | 表で画面→ファイルを引く → 直す → `make unit` → `make snap SCENE=…`（その画面）→ PNG と JSON を見て報告 |
| 並び・表示の条件 | 決まりは `App/Core/*Rules.swift`（単体テスト付き）。直したらテストに1件足す → `make unit` → `make snap` |
| API・D1 をまたぐ | Web の `src/`・`migrations/` も触る（`npm test`・`npm run check`・`npx tsc --noEmit -p .`・`npm run build`）。形は `App/Core/API.swift`・`Models.swift` と往復一致。応答の形を変えたら `make fixtures-record`。出荷は `scripts/ship.sh`（ヘスティア） |
| 書く欄（貼る・写真） | `MarkdownEditor.swift`（写真・カード・埋め込みの行は添付の1文字・元の行は添付が持つ。分け方は `Core/EditorDocument.swift`）。`make snap SCENE=editor.pasted-photo AT=0,100,300,1000` の `checks` → `make unit-sim`（往復・×・削除キー・コピー・配置の数値）。本文の取り出しを触ったら `make roundtrip`（本番の全件・読むだけ） |

## 画面の呼び名 → ファイル
| 画面・部品 | ファイル | 確かめ |
|---|---|---|
| アプリの入口・日ごとの画面（きょうの一覧・件数・地図の節） | `DayView.swift`・`KakeraApp.swift` | `make snap SCENE=day` |
| 一覧の行・時刻の列・入力の帯（EntryDock）・写真の並び | `DayPage.swift`・`Materials.swift` | `make snap SCENE=day` |
| 書く画面（かけらを書く・直す） | `EditorView.swift`・`MarkdownEditor.swift`（書く欄の本体と道具の帯） | `make snap SCENE=editor.pasted-photo`・`make unit-sim` |
| 本文の描画（太字・リンク・言葉リンク） | `RichText.swift`・`Core/Markdown.swift` | `make unit` |
| かたち・日記・ことば・かたちにする（上の帯と行き先） | `AppScreens.swift`・`ComposeScreens.swift`・`NikkiWordsScreens.swift` | `make snap SCENE=katachi.read` |
| 変換（名前を公開用に置き換え・顔のモザイク） | `ConvertScreen.swift`・`Faces.swift` | `make snap SCENE=convert`・`make unit-sim` |
| 地図・軌跡・訪問 | `Chizu.swift`・`Kiseki.swift`・`Houmon.swift`・`Places.swift` | `make snap SCENE=day.map` |
| 写真・予定・材料（読む側） | `Photos.swift`・`Yotei.swift`・`Support.swift` | `make snap SCENE=day` |
| 選ぶ画面・検索・月 | `PickSheets.swift`・`DaySearch.swift`・`Tsuki.swift` | 場面が無ければ台帳に足す |
| 設定・共通の部品・色 | `SettingsView.swift`・`Store.swift`・`Theme.swift` | `make snap SCENE=day` |
| 場面の台帳・検査用の起動引数／録った応答の再生（`App/Debug/`・DEBUG だけ） | `Scenes.swift`・`FixtureAPI.swift` | `make snap`・`make unit` |

## App/Core（画面に依らない決まり・Mac で `make unit`）
`API.swift`（通信・写真の寸法 PhotoSizes）・`Config.swift`（つなぎ先・トークン）・`Models.swift`（データの形）・`Rules.swift`・`DayPageRules.swift`・`DaySearchRules.swift`・`ChizuRules.swift`・`KisekiRules.swift`・`HoumonRules.swift`・`TsukiRules.swift`・`YoteiRules.swift`・`MaterialTimelineRules.swift`・`PreviewRules.swift`（写真の高さ・画像の寸法 ImageSize）・`PasteRules.swift`（貼り付けの決まり）・`PublishRecovery.swift`・`FaceRules+Jpeg.swift`・`MinatoMaterials.swift`（港の材料）・`Support+Core.swift`・`Markdown.swift`・`EditorDocument.swift`（書く欄の本文を文字と塊に分ける・往復一致）

## 配布（ヘスティアの仕事・担当は流さない）
`make release`＝Beta（最適化なし・速い）で archive→TestFlight。最適化つきは `make release-optimized`。Apple 側の処理完了は裏で見張り `build/timing.jsonl` に残る。
中くらいの直しは `scripts/ship.sh`（リポジトリ直下）: D1 の remote 適用（足された migrations だけ・件数を前後で控える）→ push と `make release` を同時に。`--dry-run` で流さず段取りだけ。
