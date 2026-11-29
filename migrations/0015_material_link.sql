-- 思い出す材料を一覧に混ぜる（かけら帳1日のページ設計「追加: 思い出す材料を一覧に混ぜる」・2026-11-30）:
-- 材料（港の materials）に付けたコメント＝かけらの紐づけと、材料を一覧から外した印。
-- 適用: npm run db:migrate:material-link:local / npm run db:migrate:material-link:remote
-- ⚠️ DDL だけ。IF NOT EXISTS なので再適用しても壊れない。既存の表（kakera・timeline_hidden など）には一切手を入れていない。
--    timeline_hidden は kind の CHECK が event|photo なので、材料の外した印は別の表に置く（API は /api/timeline-hidden の kind=material で同じ口）。
--
-- 決まり:
--   - material_ref は「出どころ|出どころの中の id」（例 tayori|item:123・weather|day:2026-11-27）。港の行 id は入れ替えで変わるので使わない
--   - kakera_material: かけら1つに材料1つまで（kakera_id が主キー）。かけらを消しても行は残るが、引くときは kakera と突き合わせるので出ない
--   - material_hidden: ref ごとに1行。date はその日の一覧から外した日（JST）
--   - 控え（kakera-data）には載せない（見せ方なので）。かけらの本文はふつうのかけらとして今までどおり控えに出る

CREATE TABLE IF NOT EXISTS kakera_material (
  kakera_id     TEXT PRIMARY KEY,                                                  -- kakera.id（ULID）
  material_ref  TEXT NOT NULL,                                                     -- 出どころ|id
  created_at    TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_kakera_material_ref ON kakera_material(material_ref);

CREATE TABLE IF NOT EXISTS material_hidden (
  ref         TEXT PRIMARY KEY,                                                    -- 出どころ|id
  date        TEXT NOT NULL,                                                       -- 'YYYY-MM-DD'（JST・その日の一覧から外した）
  created_at  TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_material_hidden_date ON material_hidden(date);
