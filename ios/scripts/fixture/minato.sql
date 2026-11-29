-- 検証用の港（minato）D1 の擬似データ（make fixture が migrations の後に流す）。2026-11-27 の材料だけ
-- 記事2・天気・からだ帳・本・筋トレ・Mac の作業（一覧に出てはいけない見本）
-- 記事の URL は example.com（開いても何も無い）。天気に座標は入れない
INSERT INTO materials (source, external_id, occurred_at, date, title, url, detail, collected_at) VALUES
  ('tayori', 'item:900001', '2026-11-27T08:20:00+09:00', '2026-11-27', '冬の朝に読む短い随筆', 'https://example.com/essay',
   '{"feed_title":"読みもの便り","comment":null,"published_at":"2026-11-26T21:00:00+09:00"}', '2026-11-27T12:00:00Z'),
  ('tayori', 'item:900002', '2026-11-27T21:10:00+09:00', '2026-11-27', '紙の手帳を続けるこつ', 'https://example.com/techo',
   '{"feed_title":"道具の話","comment":"帯の書き方が参考になる","published_at":"2026-11-27T07:00:00+09:00"}', '2026-11-27T13:00:00Z'),
  ('weather', 'day:2026-11-27', NULL, '2026-11-27', '晴れ・最高 14℃／最低 6℃', NULL,
   '{"weather_code":0,"temperature_max":14,"temperature_min":6,"precipitation_sum":0}', '2026-11-27T12:00:00Z'),
  ('health', 'day:2026-11-27', NULL, '2026-11-27', '歩数 8,432歩', NULL,
   '{"kind":"day","metrics":[{"metric":"steps","label":"歩数","unit":"歩","decimals":0,"value":8432}],"sleep":null}', '2026-11-27T12:00:00Z'),
  ('nobu', 'read:2026-11-27:900', NULL, '2026-11-27', '読んだ: 手帳と暮らしの小さな本', NULL,
   '{"kind":"read","book_id":900,"book_title":"手帳と暮らしの小さな本","cover_url":null}', '2026-11-27T12:00:00Z'),
  ('hevy', 'workout:fixture-1', '2026-11-27T18:30:00+09:00', '2026-11-27', '脚の日', NULL,
   '{"end_time":"2026-11-27T19:20:00+09:00","description":null,"exercises":[{"title":"スクワット","sets":[{"type":"normal","weight_kg":60,"reps":8},{"type":"normal","weight_kg":60,"reps":8},{"type":"normal","weight_kg":60,"reps":8}]},{"title":"レッグプレス","sets":[{"type":"normal","weight_kg":100,"reps":10},{"type":"normal","weight_kg":100,"reps":10}]}]}', '2026-11-27T12:00:00Z'),
  ('ambient', 'fixture-mac-1', '2026-11-27T10:00:00+09:00', '2026-11-27', 'Mac の作業（出てはいけない）', NULL, '{}', '2026-11-27T12:00:00Z');

INSERT INTO collect_log (run_at, trigger, date, source, status, count, reason) VALUES
  ('2026-11-27T12:00:00Z', 'cron', '2026-11-27', 'tayori', 'ok', 2, NULL),
  ('2026-11-27T12:00:00Z', 'cron', '2026-11-27', 'weather', 'ok', 1, NULL),
  ('2026-11-27T12:00:00Z', 'cron', '2026-11-27', 'health', 'ok', 1, NULL),
  ('2026-11-27T12:00:00Z', 'cron', '2026-11-27', 'nobu', 'ok', 1, NULL),
  ('2026-11-27T12:00:00Z', 'cron', '2026-11-27', 'hevy', 'ok', 1, NULL);
