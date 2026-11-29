import type { APIRoute } from 'astro';
import { handle, json, readJson } from '../../lib/http';
import { ctxOf } from '../../lib/ctx';
import { parseDateParam, parseMaterialLink } from '../../lib/kakera/day-input';
import { linkMaterial, listMaterialLinksOn } from '../../lib/kakera/day-db';

export const prerender = false;

// 港の材料に付けたコメント（かけら）の紐づけ（かけら帳1日のページ設計「追加: 思い出す材料を一覧に混ぜる」・migrations/0015）。
// iOS の1日のページが、材料の行のすぐ下にそのかけらを出すのに使う。かけら自体はふつうのかけら（/api/kakera）で、かたち・日記にもそのまま使える。
// 控え（kakera-data）には載せない（見せ方なので）。

/** GET /api/material-link?date=YYYY-MM-DD → {links: [{kakera_id, material_ref}]}（その日に書いたかけらの分） */
export const GET: APIRoute = ({ locals, url }) =>
  handle(async () => {
    const { env } = ctxOf(locals);
    const date = parseDateParam(url.searchParams.get('date'));
    return json({ links: await listMaterialLinksOn(env.DB, date) });
  });

/** POST /api/material-link — {kakera_id, material_ref} → 201 {link}。同じかけらにもう一度送ると付け替え */
export const POST: APIRoute = ({ locals, request }) =>
  handle(async () => {
    const { env } = ctxOf(locals);
    const link = await linkMaterial(env.DB, parseMaterialLink(await readJson(request)));
    return json({ link }, 201);
  });
