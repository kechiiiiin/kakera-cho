// 1日のページの D1（migrations/0013・かけら帳1日のページ設計・段階1）。気分（day）・場所（place）・一覧から外した印（timeline_hidden）。
// ★既存の表（kakera など）には触らない。かけらは今までどおり listKakeraOn（db.ts）で引き、画面が場所と時刻順に混ぜる。
//
// その日（JST）の決め方はかけらと同じ: at は必ず +09:00 で保存するので、先頭10文字がそのまま JST の日付になる。

import { ApiError } from '../http';
import { nowJst } from '../time';
import type { HiddenKey, HiddenKind, MaterialLinkCreate, Mood, PlaceCreate, PlacePatch, PlaceSource } from './day-input';

export interface Day {
  date: string;
  /** 外した・まだ押していない日は null */
  mood: Mood | null;
  /** 行が無い（一度も押していない）日は null */
  updated_at: string | null;
}

export interface Place {
  id: string;
  /** ISO8601（+09:00 付き） */
  at: string;
  name: string;
  lat: number | null;
  lng: number | null;
  source: PlaceSource;
  created_at: string;
  updated_at: string;
}

export interface TimelineHidden {
  kind: HiddenKind;
  ref: string;
  date: string;
  created_at: string;
}

/** at の範囲でその日（JST の 0:00〜23:59:59）を引く。listKakeraOn と同じ境目 */
function dayBounds(date: string): [string, string] {
  return [`${date}T00:00`, `${date}T24:00`];
}

/* ---------------- 気分 ---------------- */

export async function getDay(db: D1Database, date: string): Promise<Day> {
  const row = await db.prepare('SELECT date, mood, updated_at FROM day WHERE date = ?').bind(date).first<Day>();
  return row ?? { date, mood: null, updated_at: null };
}

/** 気分を付ける・外す（null）。行は残す（外した日も updated_at を持つ） */
export async function putDayMood(db: D1Database, date: string, mood: Mood | null): Promise<Day> {
  const now = nowJst();
  await db
    .prepare(
      `INSERT INTO day (date, mood, updated_at) VALUES (?, ?, ?)
       ON CONFLICT(date) DO UPDATE SET mood = excluded.mood, updated_at = excluded.updated_at`
    )
    .bind(date, mood, now)
    .run();
  return { date, mood, updated_at: now };
}

/* ---------------- 場所 ---------------- */

const PLACE_COLUMNS = 'id, at, name, lat, lng, source, created_at, updated_at';

/** その日（JST）の場所（時刻順・同時刻は id 順） */
export async function listPlacesOn(db: D1Database, date: string): Promise<Place[]> {
  const [from, to] = dayBounds(date);
  const { results } = await db
    .prepare(`SELECT ${PLACE_COLUMNS} FROM place WHERE at >= ? AND at < ? ORDER BY at, id`)
    .bind(from, to)
    .all<Place>();
  return results ?? [];
}

export async function getPlace(db: D1Database, id: string): Promise<Place | null> {
  return await db.prepare(`SELECT ${PLACE_COLUMNS} FROM place WHERE id = ?`).bind(id).first<Place>();
}

export async function insertPlace(db: D1Database, p: PlaceCreate): Promise<Place> {
  if (await getPlace(db, p.id)) throw new ApiError(409, 'その id の場所はもうあります');
  const now = nowJst();
  await db
    .prepare(`INSERT INTO place (${PLACE_COLUMNS}) VALUES (?, ?, ?, ?, ?, ?, ?, ?)`)
    .bind(p.id, p.at, p.name, p.lat, p.lng, p.source, now, now)
    .run();
  return { ...p, created_at: now, updated_at: now };
}

/** 直す。控えの日が変わるかもしれないので、直す前の場所も返す */
export async function updatePlace(db: D1Database, id: string, patch: PlacePatch): Promise<{ place: Place; before: Place }> {
  const before = await getPlace(db, id);
  if (!before) throw new ApiError(404, 'その場所はありません');
  const next: Place = {
    ...before,
    at: patch.at ?? before.at,
    name: patch.name ?? before.name,
    lat: patch.lat !== undefined ? patch.lat : before.lat,
    lng: patch.lat !== undefined ? (patch.lng ?? null) : before.lng,
    updated_at: nowJst(),
  };
  await db
    .prepare('UPDATE place SET at = ?, name = ?, lat = ?, lng = ?, updated_at = ? WHERE id = ?')
    .bind(next.at, next.name, next.lat, next.lng, next.updated_at, id)
    .run();
  return { place: next, before };
}

export async function deletePlace(db: D1Database, id: string): Promise<Place> {
  const p = await getPlace(db, id);
  if (!p) throw new ApiError(404, 'その場所はありません');
  await db.prepare('DELETE FROM place WHERE id = ?').bind(id).run();
  return p;
}

/* ---------------- 一覧から外した予定・写真 ---------------- */

export async function listHiddenOn(db: D1Database, date: string): Promise<TimelineHidden[]> {
  // 予定・写真は timeline_hidden（0013）、港の材料は material_hidden（0015・timeline_hidden の kind の CHECK に入らないため別の表）
  const { results } = await db
    .prepare(
      `SELECT kind, ref, date, created_at FROM timeline_hidden WHERE date = ?
       UNION ALL
       SELECT 'material' AS kind, ref, date, created_at FROM material_hidden WHERE date = ?
       ORDER BY created_at, kind, ref`
    )
    .bind(date, date)
    .all<TimelineHidden>();
  return results ?? [];
}

/** 外す。同じものをもう一度外しても1行のまま（日付は新しいほうに寄せる） */
export async function addHidden(db: D1Database, h: HiddenKey & { date: string }): Promise<TimelineHidden> {
  const now = nowJst();
  if (h.kind === 'material') {
    await db
      .prepare(
        `INSERT INTO material_hidden (ref, date, created_at) VALUES (?, ?, ?)
         ON CONFLICT(ref) DO UPDATE SET date = excluded.date`
      )
      .bind(h.ref, h.date, now)
      .run();
    const row = await db
      .prepare(`SELECT 'material' AS kind, ref, date, created_at FROM material_hidden WHERE ref = ?`)
      .bind(h.ref)
      .first<TimelineHidden>();
    return row ?? { ...h, created_at: now };
  }
  await db
    .prepare(
      `INSERT INTO timeline_hidden (kind, ref, date, created_at) VALUES (?, ?, ?, ?)
       ON CONFLICT(kind, ref) DO UPDATE SET date = excluded.date`
    )
    .bind(h.kind, h.ref, h.date, now)
    .run();
  const row = await db
    .prepare('SELECT kind, ref, date, created_at FROM timeline_hidden WHERE kind = ? AND ref = ?')
    .bind(h.kind, h.ref)
    .first<TimelineHidden>();
  return row ?? { ...h, created_at: now };
}

/** 外した印を戻す（一覧に戻る）。もう無ければ removed: false（失敗にしない） */
export async function removeHidden(db: D1Database, h: HiddenKey): Promise<{ removed: boolean }> {
  const res =
    h.kind === 'material'
      ? await db.prepare('DELETE FROM material_hidden WHERE ref = ?').bind(h.ref).run()
      : await db.prepare('DELETE FROM timeline_hidden WHERE kind = ? AND ref = ?').bind(h.kind, h.ref).run();
  return { removed: (res.meta.changes ?? 0) > 0 };
}

/* ---------------- 材料に付けたコメント（0015 の kakera_material） ---------------- */

export interface MaterialLink {
  kakera_id: string;
  material_ref: string;
}

/** その日（JST）に書いたかけらのうち、材料に紐づいたもの。消したかけらの行は kakera と突き合わせるので出ない */
export async function listMaterialLinksOn(db: D1Database, date: string): Promise<MaterialLink[]> {
  const [from, to] = dayBounds(date);
  const { results } = await db
    .prepare(
      `SELECT m.kakera_id, m.material_ref FROM kakera_material m JOIN kakera k ON k.id = m.kakera_id
       WHERE k.written_at >= ? AND k.written_at < ? ORDER BY k.written_at, k.id`
    )
    .bind(from, to)
    .all<MaterialLink>();
  return results ?? [];
}

/** かけらを材料に紐づける（付け替えは上書き）。かけらが無ければ 404 */
export async function linkMaterial(db: D1Database, l: MaterialLinkCreate): Promise<MaterialLink> {
  const k = await db.prepare('SELECT id FROM kakera WHERE id = ?').bind(l.kakera_id).first<{ id: string }>();
  if (!k) throw new ApiError(404, 'そのかけらはありません');
  await db
    .prepare(
      `INSERT INTO kakera_material (kakera_id, material_ref, created_at) VALUES (?, ?, ?)
       ON CONFLICT(kakera_id) DO UPDATE SET material_ref = excluded.material_ref`
    )
    .bind(l.kakera_id, l.material_ref, nowJst())
    .run();
  return { kakera_id: l.kakera_id, material_ref: l.material_ref };
}
