import { describe, expect, it } from 'vitest';
import { dimsFromMetadata, photoSizesFor } from './photo-sizes';

function fakeBucket(meta: Record<string, Record<string, string> | null>) {
  const asked: string[] = [];
  return {
    asked,
    head: async (key: string) => {
      asked.push(key);
      const m = meta[key];
      return m === undefined ? null : ({ customMetadata: m ?? undefined } as unknown as R2Object);
    },
  };
}

describe('photoSizesFor', () => {
  it('本文の写真のうち、寸法が残っているものだけ URL → {w,h} で返す', async () => {
    const b = fakeBucket({
      'kakera/2026/11/27_2100_A_1.jpg': { w: '1600', h: '1200' },
      'kakera/2026/11/27_2100_A_2.jpg': null, // 古い写真（寸法なし）
    });
    const bodies = [
      '朝\n![](/api/photo/kakera/2026/11/27_2100_A_1.jpg)\n![](/api/photo/kakera/2026/11/27_2100_A_2.jpg)',
      '外の画像 ![](https://example.com/x.jpg) は見ない',
    ];
    expect(await photoSizesFor(b, bodies)).toEqual({ '/api/photo/kakera/2026/11/27_2100_A_1.jpg': { w: 1600, h: 1200 } });
    expect(b.asked).toEqual(['kakera/2026/11/27_2100_A_1.jpg', 'kakera/2026/11/27_2100_A_2.jpg']);
  });

  it('上限を超える枚数は head しない・バケットが無ければ空', async () => {
    const b = fakeBucket({});
    const body = Array.from({ length: 5 }, (_, i) => `![](/api/photo/kakera/2026/11/p_${i}.jpg)`).join('\n');
    await photoSizesFor(b, [body], 3);
    expect(b.asked.length).toBe(3);
    expect(await photoSizesFor(undefined, [body])).toEqual({});
  });
});

describe('dimsFromMetadata', () => {
  it('正の整数だけ', () => {
    expect(dimsFromMetadata({ w: '10', h: '20' })).toEqual({ w: 10, h: 20 });
    expect(dimsFromMetadata({ w: '0', h: '20' })).toBeNull();
    expect(dimsFromMetadata({ w: 'x', h: '20' })).toBeNull();
    expect(dimsFromMetadata(undefined)).toBeNull();
  });
});
