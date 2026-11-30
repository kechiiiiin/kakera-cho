// 画像の画素の幅・高さを、先頭のバイトだけ読んで返す（展開しない・DOM に依存しない純粋関数）。
//
// 使い道: POST /api/photo が R2 の customMetadata に w・h を残し、GET /api/kakera の photos で返す。
// iOS の書く欄は、写真を読み込む前に最終の高さで場所を空ける（高さが「仮の 0.75 → 実の値」と2回変わらないように）。
// iOS 側の写し: ios/App/Core/PreviewRules.swift の ImageSize（JPEG の SOF・PNG の IHDR）。
// こちらは Web から上げる写真もあるので、GIF・WebP と JPEG の EXIF の向き（5〜8 は縦横を入れ替える）も見る。

export interface ImageDims {
  w: number;
  h: number;
}

function u16be(b: Uint8Array, i: number): number {
  return (b[i]! << 8) | b[i + 1]!;
}
function u16le(b: Uint8Array, i: number): number {
  return b[i]! | (b[i + 1]! << 8);
}
function u32be(b: Uint8Array, i: number): number {
  return ((b[i]! << 24) >>> 0) + (b[i + 1]! << 16) + (b[i + 2]! << 8) + b[i + 3]!;
}
function u24le(b: Uint8Array, i: number): number {
  return b[i]! | (b[i + 1]! << 8) | (b[i + 2]! << 16);
}

function ok(w: number, h: number): ImageDims | null {
  return w > 0 && h > 0 ? { w, h } : null;
}

/** APP1 Exif の Orientation（1〜8）。無ければ 1 */
function exifOrientation(b: Uint8Array, start: number, end: number): number {
  // "Exif\0\0" の後に TIFF ヘッダ
  if (end - start < 14) return 1;
  if (String.fromCharCode(b[start]!, b[start + 1]!, b[start + 2]!, b[start + 3]!) !== 'Exif') return 1;
  const t = start + 6;
  const le = b[t] === 0x49 && b[t + 1] === 0x49;
  const r16 = (i: number) => (le ? u16le(b, i) : u16be(b, i));
  const r32 = (i: number) => (le ? (b[i]! | (b[i + 1]! << 8) | (b[i + 2]! << 16) | ((b[i + 3]! << 24) >>> 0)) >>> 0 : u32be(b, i));
  const ifd = t + r32(t + 4);
  if (ifd + 2 > end) return 1;
  const n = r16(ifd);
  for (let k = 0; k < n; k++) {
    const e = ifd + 2 + k * 12;
    if (e + 12 > end) return 1;
    if (r16(e) === 0x0112) return r16(e + 8) || 1;
  }
  return 1;
}

function jpeg(b: Uint8Array): ImageDims | null {
  let i = 2;
  let orientation = 1;
  while (i + 3 < b.length) {
    if (b[i] !== 0xff) {
      i++;
      continue;
    }
    let m = b[i + 1]!;
    let j = i + 1;
    while (m === 0xff && j + 1 < b.length) m = b[++j]!; // 埋めの FF
    i = j - 1;
    if (m === 0xd8 || m === 0x01 || (m >= 0xd0 && m <= 0xd7)) {
      i += 2;
      continue;
    }
    if (m === 0xd9 || m === 0xda) return null; // 画素の前に SOF が無かった
    if (i + 3 >= b.length) return null;
    const len = u16be(b, i + 2);
    if (m === 0xe1) orientation = exifOrientation(b, i + 4, Math.min(b.length, i + 2 + len));
    if (m >= 0xc0 && m <= 0xcf && m !== 0xc4 && m !== 0xc8 && m !== 0xcc) {
      if (i + 8 >= b.length) return null;
      const h = u16be(b, i + 5);
      const w = u16be(b, i + 7);
      return orientation >= 5 && orientation <= 8 ? ok(h, w) : ok(w, h);
    }
    if (len < 2) return null;
    i += 2 + len;
  }
  return null;
}

/** 画素の幅・高さ（表示の向き）。読めない形式・壊れた先頭なら null */
export function imageDimensions(bytes: Uint8Array): ImageDims | null {
  const b = bytes;
  if (b.length >= 24 && b[0] === 0x89 && b[1] === 0x50 && b[2] === 0x4e && b[3] === 0x47) {
    return ok(u32be(b, 16), u32be(b, 20));
  }
  if (b.length >= 10 && b[0] === 0x47 && b[1] === 0x49 && b[2] === 0x46) {
    return ok(u16le(b, 6), u16le(b, 8));
  }
  if (b.length >= 30 && String.fromCharCode(...b.slice(0, 4)) === 'RIFF' && String.fromCharCode(...b.slice(8, 12)) === 'WEBP') {
    const kind = String.fromCharCode(...b.slice(12, 16));
    if (kind === 'VP8X') return ok(u24le(b, 24) + 1, u24le(b, 27) + 1);
    if (kind === 'VP8L') {
      const v = (b[21]! | (b[22]! << 8) | (b[23]! << 16) | (b[24]! << 24)) >>> 0;
      return ok((v & 0x3fff) + 1, ((v >>> 14) & 0x3fff) + 1);
    }
    if (kind === 'VP8 ') return ok(u16le(b, 26) & 0x3fff, u16le(b, 28) & 0x3fff);
    return null;
  }
  if (b.length >= 4 && b[0] === 0xff && b[1] === 0xd8) return jpeg(b);
  return null;
}

/** 画面から添えられた width・height（文字列）を正の整数として読む。どちらか読めなければ null */
export function dimsFromFields(w: unknown, h: unknown): ImageDims | null {
  const n = (v: unknown) => (typeof v === 'string' && /^\d{1,6}$/.test(v) ? Number(v) : 0);
  return ok(n(w), n(h));
}
