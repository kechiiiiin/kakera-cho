# かけら帳

日記を「**かけら → かたち → 日記**」の三段で作る。

| 語 | 意味 |
|---|---|
| かけら | 書いた瞬間の一言。日付に属さない。書いた日時だけを持つ（書くときに指定・後から修正できる） |
| かたち | かけらを選んで日付と題を決めて束ねたもの。**非公開** |
| 日記 | かたちから選んで世に出したもの。astro-blog の `.md` |
| 1 日のページ | その日の予定・場所・写真・かけらを時刻順に並べる iOS アプリの画面。一覧から外した印（`timeline_hidden`）を持つ。気分（`day.mood`）は画面から外したが列は残す。公開しない |
| 場所 | 訪問場所。名前と座標（ジオコーディング）。端末が記録 |
| 軌跡 | 移動の軌跡。位置と精度。端末が記録 |

設計は vault の [[かけら帳設計]] / [[かけら帳設計・詳細]]（`hestia/projects/blog-cms-design/`）。
**ここに書いていないことは決まっていない。**

- 実装: Astro SSR / Cloudflare Workers / Preact / zod / octokit
- 認証: Cloudflare Access。JWT の検証は関所（`sekisho`・認証 Worker）に Service Binding `SEKISHO` の RPC で聞く（2026-11-05〜・`src/lib/auth/sekisho.ts`）。
  かけら帳が持つのは `CF_ACCESS_AUD` だけ。許可メールは関所の secret `ALLOWED_EMAILS`。関所が答えない・null・3 秒超は 401（fail-closed）。
  iOS アプリ（`ios/`）は Access のサービストークンで来る。関所を `allowServiceTokens: true` で呼び、Client ID が secret `ACCESS_SERVICE_CLIENT_IDS`（カンマ区切り・小文字で照合・未設定なら1本も通さない）に入っていれば通す。リスト外は 403
- 原本の真実: **D1**（`kakera` / `katachi` / `katachi_kakera`（置き場所） / `nikki` / `nikki_kakera`（書き出しの記録） / `device` / `day` / `place` / `timeline_hidden` / `track_point`（1 日のページ・軌跡））
- 原本の控え: **`kakera-data`（private）** に Markdown（保存の都度・`waitUntil` で裏に回す）
- 公開先: **`astro-blog`** の `src/content/diary/YYYY-MM-DD.md` へ octokit で直接 commit
- 写真: 非公開バケット **`kakera-photos`**。日記に出すときだけ公開バケット `images` へコピー
  （貼る前にブラウザで縮める。面積 ≤ 2048×2048 相当・縦横比 2 超の細長い画像は横幅優先で ≤ 12MP／長辺 ≤ 16384px。`src/lib/image/fit-size.ts`）
- 公開ドメイン: `kakera.kechiiiiin.com`（Cloudflare Access で保護・`workers.dev` は生やさない）

⚠️ **このリポジトリと astro-blog は public。** 原本（かけら・かたち）を置いてはいけない。
原本は D1 と `kakera-data`（private）にだけ置く。

---

## 初期構築（2026-09-12 に済み・記録）

作り直すときのための記録。いまは全部済んでいる。

1. GitHub の細粒度 PAT を2本（`kechiiiiin/astro-blog` 用・`kechiiiiin/kakera-data` 用、どちらも Contents: Read and write）
2. 一度 `npx wrangler deploy` して Worker を作る（`secret put` の置き場ができる）
3. `npx wrangler secret put` で `BLOG_GITHUB_TOKEN` / `DATA_GITHUB_TOKEN` / `CF_ACCESS_AUD` / `ACCESS_SERVICE_CLIENT_IDS`（iOS アプリのサービストークンの Client ID・カンマ区切り）
   （当初は `ALLOWED_EMAILS` / `CF_ACCESS_TEAM_DOMAIN` も入れていたが、2026-11-05 に検証を関所へ移して不要になった。関所を先にデプロイしておくこと）
4. Cloudflare Access の Self-hosted アプリを `kakera.kechiiiiin.com` に（Google ログイン・メール allowlist）
5. Custom Domain `kakera.kechiiiiin.com`（いまは `wrangler.toml` の `[[routes]]` にあり、deploy だけで揃う）

⚠️ `/api/*` を Access の Bypass にしない（ブラウザからの API に JWT が付かなくなり全部 401）。Bypass が要るのは iOS を足すとき。

---

## 自動デプロイ（GitHub Actions）

`main` へ push すると `.github/workflows/deploy.yml` が型チェック・astro check・テストを通して `npm run deploy` で本番へ出す（手動実行も可）。
必要な repository secrets は `CLOUDFLARE_API_TOKEN`（Workers 編集権限）と `CLOUDFLARE_ACCOUNT_ID`。

⚠️ **D1 のマイグレーションは自動で当てない**（一度だけのものがある）。**マイグレーションは push より先に手元で remote に当てる**（`npm run db:migrate:*:remote`）。

---

## 手元で動かす

```sh
npm install
npm run db:local      # ローカル D1 に初期スキーマを流す（初回だけ）
# 続けて migrations/0001〜0009・0011〜0014 を番号順に当てる（package.json の db:migrate:*:local。0010 は本番で数日動かしてから）
cp .dev.vars.example .dev.vars   # 値は空のままでよい（DEV_BYPASS_AUTH=1 だけ効く）
npm run dev
```

`.dev.vars` に `DEV_BYPASS_AUTH=1` があるときだけ認証を迂回する。

**本番で効かないことの保証**（`src/middleware.ts`）:

1. `import.meta.env.DEV` はビルド時に `false` へ静的置換されるので、本番バンドルでは
   `devBypassAllowed()` が丸ごと `return false;` に潰れる（`dist/_worker.js/` を見れば確認できる）
2. それでも、ホスト名が `localhost` / `127.0.0.1` のときしか通さない

トークンが無いので、ローカルでは **kakera-data への控えと astro-blog への書き出しは動かない**
（`BLOG_GITHUB_TOKEN が設定されていません` と返る）。D1 と R2 の流れは全部動く。

```sh
npm run check         # 型チェック（astro check）
npx tsc --noEmit -p . # ⚠️ astro check は API の import 忘れを見逃す。こちらも必ず通す
npm test              # 公開名変換の記号方式・関所の呼び出しなどのテスト（vitest・仮名の辞書）
npm run build         # 本番ビルド
# 本番 D1: 初期スキーマと 0001〜0008 は適用済み。0009（name_doc・name_ref）はデプロイより先に当てる。0010 は数日動かしてから
# 0011（photo_face・photo_face_scan＝顔モザイク）もデプロイより先に当てる（無いと写真のある日記を書き出せない）
# 0012（katachi_kakera.show_time・かけらごとの時刻）はデプロイより先に当てる（かたちを開く問い合わせがこの列を読む）
# 0013（day・place・timeline_hidden＝1 日のページ）・0014（track_point＝移動の軌跡）もデプロイより先に当てる（iOS アプリが必要とする）
```

---

## 覚えておくこと（踏むと痛い罠）

- **`written_at` は必ず `+09:00` 付き**。控えのファイル名 `DD_hhmm` がこれから決まるので、
  オフセットが揺れると削除時にどのファイルを消すか分からなくなる
- **`written_at` は直せる**（書く欄・「直す」の保存の左の日時）。直すと控えのファイル名が変わるので、
  流れにいるかけらは**新しいパスで書いてから旧パスを消す**（`src/lib/backup/kakera-data.ts` の `relocateKakera`）。
  かたちの中のかけらはかたちのファイルを書き直すだけ。id（ULID）と写真の R2 キーは変えない（時刻とずれてよい）。
  公開中の日記は即座に書き直さない（次に書き足したときに反映）
- **`pubDate` は JST の日付のみ**。時刻を入れると UTC 由来のズレを踏む（blog-cms で実際に起きた）
- **区切り線の前後には本物の空行**。無いと `---` が setext 見出しに化けて、上の段落ごと見出しになる
  （`src/lib/markdown.ts` の `ensureHrBlankLines` が保証する）
- **`nikki` に行が無い日付のファイルには書かない**（`src/lib/publish/astro-blog.ts` の安全弁）。
  既存の日記 233 件のうち 219 件は microCMS 移行分の `format: html` で、Markdown で上書きすると壊れる
- **かたちの日付を変えたら控えを改名する**（旧ファイルを消す）。blog-cms の「古いファイルが残る」罠
- **未来日で日記にすると X には投稿されない**（`post-diary-to-x.mjs` が弾き、その後も遡らない）
- **日記は毎回まるごと組み直す**。日記側で手直ししたものは次の書き出しで消える。直すのは原本の側で
- GitHub へ書くときは**必ず sha を取ってから**（`src/lib/backup/github.ts` の `putFile`）

## 構成

```
src/
  middleware.ts              Access JWT の確認（関所 sekisho に聞く・fail-closed）
  pages/
    index.astro              画面の入口（Preact を client:load で載せる）
    api/                     設計 §7 の API 一式
  lib/
    kakera/db.ts             D1 への問い合わせ（ドメインの処理の入口）
    backup/                  kakera-data への控え（github.ts / kakera-data.ts / sync.ts）
    publish/                 astro-blog への公開（astro-blog.ts / photos.ts）
    markdown.ts              区切り線の正規化・画像記法の出し入れ
    auth/sekisho.ts          関所（SEKISHO）の RPC 呼び出し・3 秒で打ち切り・fail-closed
    time.ts  ulid.ts  http.ts  ctx.ts
  components/                画面（Preact）。API を叩くだけの薄い層
schema.sql                   設計 §3 の DDL
wrangler.toml                バインディングと [vars]
```

## まだ作っていないもの（第二段）

かたちの全文検索（FTS5・trigram）／iOS ネイティブ（同じ API・共有シート・ウィジェット・オフライン）／
端末トークンの発行画面。`device` テーブルと `POST /api/device` は先に用意してあるが、
**Bearer での認証経路そのものは第二段**（Access と素直には両立しないため）。

## iPhone アプリ（ios/）

第一弾（設計: jinsei vault `hestia/projects/blog-cms-design/かけら帳iOS構想.md` §2）。SwiftUI・XcodeGen・iOS 26。便り（tayori/ios）と同じ組み立て。

- 日ごとの画面（日付を左右で移る）・かけらを書く／直す／消す・写真を添える（端末で JPEG にして `POST /api/photo`）
- 思い出す材料: その日（JST）に撮った写真（PhotoKit・複数選んで一つのかけらに・時刻は一番早い一枚）と、便りで既読にした記事（`GET /api/items/read-on`）。使った材料には端末の中で印を付ける
- 認証: Access のサービストークン「kakera-ios」を、かけら帳と便りの本番ホストにだけ付ける。Worker は `ACCESS_SERVICE_CLIENT_IDS` で照合
- `make sim`（ビルドだけ）／`make run-local`（ローカルの `astro dev --port 4321` と便りの `npm run dev` に向けて起動）／`make archive`・`make upload`（TestFlight。トークンは Mac のキーチェーン `kakera-token` の `client-id`・`client-secret` から `Secrets.xcconfig` を生成・gitignore）
