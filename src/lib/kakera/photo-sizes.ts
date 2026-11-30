// GET /api/kakera の photos（本文の写真の URL → 幅・高さ）。POST /api/photo が R2 の customMetadata に残した w・h を読むだけ。
// 寸法の無い古い写真は載せない（iOS は今までどおり読み込み後に高さを決める）。足すだけの欄で、既存の kakera・cards は変えない。

import { keyFromPhotoUrl, photoUrlsToCopy } from '../publish/photos';
import type { ImageDims } from '../image/dimensions';

/** 1回の一覧で head する写真の上限（流れの一覧が長くても R2 を叩きすぎない） */
export const PHOTO_SIZES_MAX = 100;

/** R2 の customMetadata（文字列）から寸法を読む */
export function dimsFromMetadata(meta: Record<string, string> | undefined): ImageDims | null {
  const w = Number(meta?.w);
  const h = Number(meta?.h);
  return Number.isInteger(w) && Number.isInteger(h) && w > 0 && h > 0 ? { w, h } : null;
}

export async function photoSizesFor(
  bucket: Pick<R2Bucket, 'head'> | undefined,
  bodies: string[],
  max = PHOTO_SIZES_MAX,
): Promise<Record<string, ImageDims>> {
  if (!bucket) return {};
  const urls = photoUrlsToCopy(bodies)
    .filter((u) => keyFromPhotoUrl(u) !== null)
    .slice(0, max);
  const out: Record<string, ImageDims> = {};
  await Promise.all(
    urls.map(async (url) => {
      const head = await bucket.head(keyFromPhotoUrl(url)!).catch(() => null);
      const d = dimsFromMetadata(head?.customMetadata);
      if (d) out[url] = d;
    }),
  );
  return out;
}
