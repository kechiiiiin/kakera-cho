-- かけら帳の初期スキーマ（設計「かけら帳設計・詳細」§3 のまま）
-- 適用: npm run db:local / npm run db:remote
-- ⚠️ これは「初期」の形。新しく立てる環境では、このあと migrations/0001〜0012・0013・0014 を番号順に流して最終形にする
--    （0010 は本番で記号方式を数日動かしてから。0013・0014 は最新の 1 日のページ・軌跡機能）。
--    特に 0004 で kakera.katachi_id / sort_order は落ち、置き場所は katachi_kakera に移る。
--    0005 で katachi_kakera.sort_order も落ち、かたちの中の並びは常に書いた順（written_at）になる。
--    0013 で 1 日のページの気分・場所・タイムラインの非表示を追加。
--    0014 で 移動の軌跡（track_point）を追加。

-- かけら
CREATE TABLE IF NOT EXISTS kakera (
  id          TEXT PRIMARY KEY,   -- ULID。端末で採番（オフラインでも作れる）
  body        TEXT NOT NULL,      -- Markdown。写真は ![](url) で本文中に
  written_at  TEXT NOT NULL,      -- ISO8601(JST・+09:00)。書いた日時。書くときに指定・後から修正できる（直すと控えのパスが移る）
  katachi_id  TEXT,               -- NULL = まだかたちになっていない
  sort_order  REAL,               -- かたちの中での並び（小数で間に挿せる）
  updated_at  TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_kakera_nagare  ON kakera(katachi_id, written_at DESC);
CREATE INDEX IF NOT EXISTS idx_kakera_katachi ON kakera(katachi_id, sort_order);

-- かたち
CREATE TABLE IF NOT EXISTS katachi (
  id         TEXT PRIMARY KEY,    -- ULID
  date       TEXT NOT NULL,       -- 'YYYY-MM-DD'（日記の日付）
  title      TEXT NOT NULL DEFAULT '',
  updated_at TEXT NOT NULL
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_katachi_date ON katachi(date);   -- ★1日1かたち

-- 日記そのもの（1つのかたちにつき1行）
CREATE TABLE IF NOT EXISTS nikki (
  katachi_id   TEXT PRIMARY KEY,
  slug         TEXT NOT NULL,     -- 'YYYY-MM-DD'（astro-blog のファイル名）
  published_at TEXT NOT NULL,
  updated_at   TEXT NOT NULL      -- 書き足した日時
);

-- 日記に出したかけら（1行＝かけら1枚）
CREATE TABLE IF NOT EXISTS nikki_kakera (
  katachi_id TEXT NOT NULL,
  kakera_id  TEXT NOT NULL,
  position   INTEGER NOT NULL,    -- 公開版での並び
  PRIMARY KEY (katachi_id, kakera_id)
);

-- 端末（iOS 用の長期トークン。第二段で使うが表は最初から作る）
CREATE TABLE IF NOT EXISTS device (
  id           TEXT PRIMARY KEY,  -- ULID
  name         TEXT NOT NULL,     -- 'iPhone'
  token_hash   TEXT NOT NULL,     -- SHA-256 の16進。★平文は保存しない
  created_at   TEXT NOT NULL,
  last_used_at TEXT
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_device_token ON device(token_hash);

-- 1 日のページ（かけら帳 1 日のページ設計・段階 1・2026-11-28）
-- 1 日ごとの気分の記録

CREATE TABLE IF NOT EXISTS day (
  date        TEXT PRIMARY KEY,                                                    -- 'YYYY-MM-DD'（JST）
  mood        TEXT CHECK (mood IS NULL OR mood IN ('嬉', '楽', '穏', '疲', '哀')),
  updated_at  TEXT NOT NULL                                                        -- ISO8601(JST)
);

-- 訪問場所
-- at の先頭 10 文字がその日（JST）になる（kakera.written_at と同じ）。
-- 手入力の名前は端末でジオコーディングして座標ごと保存。取れなければ lat / lng は NULL（両方そろって NULL）

CREATE TABLE IF NOT EXISTS place (
  id          TEXT PRIMARY KEY,                                                    -- ULID（端末で採番）
  at          TEXT NOT NULL,                                                       -- ISO8601（+09:00 付き）
  name        TEXT NOT NULL,
  lat         REAL CHECK (lat IS NULL OR (lat >= -90 AND lat <= 90)),
  lng         REAL CHECK (lng IS NULL OR (lng >= -180 AND lng <= 180)),
  source      TEXT NOT NULL DEFAULT 'manual' CHECK (source IN ('manual', 'visit')),
  created_at  TEXT NOT NULL,
  updated_at  TEXT NOT NULL,
  CHECK ((lat IS NULL) = (lng IS NULL))
);
CREATE INDEX IF NOT EXISTS idx_place_at ON place(at);

-- 端末のカレンダーの予定・写真を一覧から外した印
-- 本体は消さない。見せ方の制御のみ

CREATE TABLE IF NOT EXISTS timeline_hidden (
  kind        TEXT NOT NULL CHECK (kind IN ('event', 'photo')),
  ref         TEXT NOT NULL,
  date        TEXT NOT NULL,                                                       -- 'YYYY-MM-DD'（JST・その日の一覧から外した）
  created_at  TEXT NOT NULL,
  PRIMARY KEY (kind, ref)
);
CREATE INDEX IF NOT EXISTS idx_timeline_hidden_date ON timeline_hidden(date);

-- 移動の軌跡（かけら帳 1 日のページ設計「追加: 移動の軌跡」・2026-11-28）
-- 大きく動いたときの点と訪問の点。at の先頭 10 文字がその日（JST）になる（place.at と同じ）。
-- ⚠️ 控え（kakera-data）と書き出し（/api/export）には載せない（自宅の座標が大量に乗るため）

CREATE TABLE IF NOT EXISTS track_point (
  id          TEXT PRIMARY KEY,                                                    -- ULID（端末で採番）
  at          TEXT NOT NULL,                                                       -- ISO8601（+09:00 付き）
  lat         REAL NOT NULL CHECK (lat >= -90 AND lat <= 90),
  lng         REAL NOT NULL CHECK (lng >= -180 AND lng <= 180),
  accuracy    REAL CHECK (accuracy IS NULL OR accuracy >= 0),
  source      TEXT NOT NULL CHECK (source IN ('slc', 'visit')),
  created_at  TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_track_point_at ON track_point(at);
