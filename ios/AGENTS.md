# かけら帳 iOS — 担当用の地図（80行以内・`make unit` が App/ の全 .swift の載り漏れを検査する）

全画面 SwiftUI（WebView 不使用）。API は Web 版と共有（Worker `:4321`・港 `:8793`）。仕様の経緯は vault `hestia/projects/blog-cms-design/かけら帳・引き継ぎ.md`。作業は `cd ~/work/kakera-cho/ios`。

## 守ること
- **本体の作業ツリーで作業（worktree を使わない）**。iOS のビルドを伴う担当は Mac 全体で同時に1人（`build/ios-build.lock` が順番待ちにする）
- 最初に `make doctor`。**⚠️ が出たら待たず、その表示のまま報告して止まる**
- シミュレータ・dev サーバーを使ったら**最後に必ず `make down`**
- **XCUITest（画面を自動操作するテスト）は作らない**。確かめは `make unit`＋`make shot`（画面1枚）
- ファイルを足した・消したら地図（下の表）に1行足す／消す。`make app` などが自動で `xcodegen` を流す
- `App/Core/` に UIKit・Theme を持ち込まない（Mac で swift test するため）。秘密（Secrets.xcconfig・キーチェーン・Release.local.env・.p8）は表示も書き出しもしない
- push・TestFlight 配布（`make release`）はヘスティアが担う。コミットは日本語・実名を書かない（public リポジトリ）

## 確かめ方
```
make fixture   # 初回だけ（検証用 D1・擬似写真・シミュレータ Kakera-Fixture）
make dev-up    # 検証用サーバー :4321・:8793
make unit      # Mac で swift test（App/Core）＋地図の検査
make shot DATE=2026-11-27 NAME=x [ARGS="-kakeraScrollTo map"]   # 差分ビルド→build/shot-x.png
make down      # 終わったら必ず
```
起動引数（DEBUG のみ）: `-kakeraDate YYYY-MM-DD[THH:mm]`・`-kakeraOpen katachi`・`-kakeraScrollTo <map|行の id>`・`-kakeraDemoPastedPhoto`。時間は `build/timing.jsonl`（`scripts/timing-report.sh`）。

## 直しの型ごとの手順
| 型 | 手順 |
|---|---|
| 文言・余白・色 | 表で画面→ファイルを引く → 直す → `make unit` → `make shot`（その画面）→ 報告 |
| 並び・表示の条件 | 決まりは `App/Core/*Rules.swift`（単体テスト付き）。直したらテストに1件足す → `make unit` → `make shot` |
| API・D1 をまたぐ | Web の `src/`・`migrations/` も触る。形は `App/Core/API.swift`・`Models.swift` と往復一致。依頼どおりの範囲で止まり、Web 側の確認はヘスティアへ |
| 書く欄（貼る・写真） | `MarkdownEditor.swift`。直したら `make unit-sim`（シミュレータの XCTest）も通す |

## 画面の呼び名 → ファイル
| 画面・部品 | ファイル | 確かめ |
|---|---|---|
| アプリの入口・日ごとの画面（きょうの一覧・件数・地図の節） | `DayView.swift`・`KakeraApp.swift` | `make shot DATE=…` |
| 一覧の行・時刻の列・入力の帯（EntryDock）・写真の並び | `DayPage.swift`・`Materials.swift` | `make shot DATE=2026-11-27` |
| 書く画面（かけらを書く・直す） | `EditorView.swift`・`MarkdownEditor.swift`（書く欄の本体と道具の帯） | `make shot ARGS="-kakeraDemoPastedPhoto"`・`make unit-sim` |
| 本文の描画（太字・リンク・言葉リンク） | `RichText.swift`・`Core/Markdown.swift` | `make unit` |
| かたち・日記・ことば・かたちにする（上の帯と行き先） | `AppScreens.swift`・`ComposeScreens.swift`・`NikkiWordsScreens.swift` | `make shot ARGS="-kakeraOpen katachi"` |
| 変換（名前を公開用に置き換え・顔のモザイク） | `ConvertScreen.swift`・`Faces.swift` | `make unit-sim` |
| 地図・軌跡・訪問 | `Chizu.swift`・`Kiseki.swift`・`Houmon.swift`・`Places.swift` | `make shot ARGS="-kakeraScrollTo map"` |
| 写真・予定・材料（読む側） | `Photos.swift`・`Yotei.swift`・`Support.swift` | `make shot` |
| 選ぶ画面・検索・月 | `PickSheets.swift`・`DaySearch.swift`・`Tsuki.swift` | `make shot` |
| 設定・共通の部品・色 | `SettingsView.swift`・`Store.swift`・`Theme.swift` | `make shot` |
| 場面の台帳・録った応答（DEBUG だけ） | `Debug/Scenes.swift`→`Scenes.swift`・`FixtureAPI.swift` | `make snap SCENE=…` |

## App/Core（画面に依らない決まり・Mac で `make unit`）
`API.swift`（通信）・`Config.swift`（つなぎ先・トークン）・`Models.swift`（データの形）・`Rules.swift`・`DayPageRules.swift`・`DaySearchRules.swift`・`ChizuRules.swift`・`KisekiRules.swift`・`HoumonRules.swift`・`TsukiRules.swift`・`YoteiRules.swift`・`MaterialTimelineRules.swift`・`PreviewRules.swift`・`PasteRules.swift`（貼り付けの決まり）・`PublishRecovery.swift`・`FaceRules+Jpeg.swift`・`MinatoMaterials.swift`（港の材料）・`Support+Core.swift`・`Markdown.swift`

## 配布（ヘスティアの仕事・担当は流さない）
`make release`＝Beta（最適化なし・速い）で archive→TestFlight。最適化つきは `make release-optimized`。Apple 側の処理完了は裏で見張り `build/timing.jsonl` に残る。
