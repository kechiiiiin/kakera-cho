import { describe, expect, it } from 'vitest';
import { dimsFromFields, imageDimensions } from './dimensions';

// 先頭だけを手で組んだ見本（画素は入れない・寸法を読む所だけ）

function jpegHead(w: number, h: number, orientation?: number): Uint8Array {
  const parts: number[] = [0xff, 0xd8];
  if (orientation) {
    // APP1 Exif（ビッグエンディアン・IFD0 に Orientation 1件）
    const tiff = [0x4d, 0x4d, 0x00, 0x2a, 0, 0, 0, 8, 0, 1, 0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, orientation, 0, 0, 0, 0, 0, 0];
    const body = [0x45, 0x78, 0x69, 0x66, 0, 0, ...tiff];
    const len = body.length + 2;
    parts.push(0xff, 0xe1, len >> 8, len & 0xff, ...body);
  }
  // DQT の代わりの適当な区画（読み飛ばされること）
  parts.push(0xff, 0xdb, 0x00, 0x04, 0x00, 0x00);
  // SOF0: 長さ 17・精度 8・高さ・幅・成分 3
  parts.push(0xff, 0xc0, 0x00, 0x11, 0x08, h >> 8, h & 0xff, w >> 8, w & 0xff, 0x03, 1, 0x22, 0, 2, 0x11, 1, 3, 0x11, 1);
  parts.push(0xff, 0xda);
  return new Uint8Array(parts);
}

function pngHead(w: number, h: number): Uint8Array {
  const b = new Uint8Array(33);
  b.set([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52]);
  new DataView(b.buffer).setUint32(16, w);
  new DataView(b.buffer).setUint32(20, h);
  return b;
}

describe('imageDimensions', () => {
  it('JPEG の SOF から幅・高さを読む（横長・縦長）', () => {
    expect(imageDimensions(jpegHead(1600, 1200))).toEqual({ w: 1600, h: 1200 });
    expect(imageDimensions(jpegHead(1200, 1600))).toEqual({ w: 1200, h: 1600 });
  });

  it('EXIF の向きが 6（90度回転）なら縦横を入れ替える・1 ならそのまま', () => {
    expect(imageDimensions(jpegHead(4032, 3024, 6))).toEqual({ w: 3024, h: 4032 });
    expect(imageDimensions(jpegHead(4032, 3024, 1))).toEqual({ w: 4032, h: 3024 });
  });

  it('PNG の IHDR', () => {
    expect(imageDimensions(pngHead(320, 200))).toEqual({ w: 320, h: 200 });
  });

  it('GIF の論理画面の大きさ', () => {
    expect(imageDimensions(new Uint8Array([0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x40, 0x01, 0xc8, 0x00]))).toEqual({ w: 320, h: 200 });
  });

  it('読めないものは null', () => {
    expect(imageDimensions(new Uint8Array([1, 2, 3]))).toBeNull();
    expect(imageDimensions(new Uint8Array([0xff, 0xd8, 0xff, 0xd9]))).toBeNull();
    expect(imageDimensions(new TextEncoder().encode('hello world, not an image'))).toBeNull();
  });
});

describe('dimsFromFields', () => {
  it('正の整数の文字列だけ受ける', () => {
    expect(dimsFromFields('1600', '1200')).toEqual({ w: 1600, h: 1200 });
    expect(dimsFromFields('0', '1200')).toBeNull();
    expect(dimsFromFields('1.5', '2')).toBeNull();
    expect(dimsFromFields(null, '2')).toBeNull();
  });
});
