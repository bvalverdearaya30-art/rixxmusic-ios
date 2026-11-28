const fs = require('fs');
const zlib = require('zlib');

function crc32(buf) {
  let c = ~0;
  for (const b of buf) {
    c ^= b;
    for (let k = 0; k < 8; k++) c = (c >>> 1) ^ (0xEDB88320 & -(c & 1));
  }
  return (~c) >>> 0;
}
function chunk(type, data) {
  const len = Buffer.alloc(4); len.writeUInt32BE(data.length);
  const body = Buffer.concat([Buffer.from(type, 'ascii'), data]);
  const crc = Buffer.alloc(4); crc.writeUInt32BE(crc32(body));
  return Buffer.concat([len, body, crc]);
}
function png(width, height, pixel) {
  const raw = Buffer.alloc((width * 4 + 1) * height);
  let o = 0;
  for (let y = 0; y < height; y++) {
    raw[o++] = 0;
    for (let x = 0; x < width; x++) {
      const [r, g, b, a] = pixel(x, y, width, height);
      raw[o++] = r; raw[o++] = g; raw[o++] = b; raw[o++] = a;
    }
  }
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(width, 0); ihdr.writeUInt32BE(height, 4);
  ihdr[8] = 8; ihdr[9] = 6; ihdr[10] = 0; ihdr[11] = 0; ihdr[12] = 0;
  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
    chunk('IHDR', ihdr), chunk('IDAT', zlib.deflateSync(raw, { level: 9 })), chunk('IEND', Buffer.alloc(0))
  ]);
}

const icon = png(1024, 1024, (x, y, w, h) => {
  const u = x / w, v = y / h;
  const t = (u + v) / 2;
  let r = Math.round(244 - 20 * t), g = Math.round(102 - 42 * t), b = Math.round(156 - 38 * t);
  // Cuatro petalos suaves alrededor del centro.
  const cx = u - 0.5, cy = v - 0.5;
  const angles = [0, Math.PI / 2, Math.PI, 3 * Math.PI / 2];
  let petal = 0;
  for (const a of angles) {
    const rx = cx * Math.cos(a) + cy * Math.sin(a);
    const ry = -cx * Math.sin(a) + cy * Math.cos(a);
    const shifted = ry + 0.13;
    const d = Math.sqrt((rx / 0.115) ** 2 + (shifted / 0.235) ** 2);
    petal = Math.max(petal, Math.max(0, 1 - d));
  }
  const glow = Math.min(1, petal * 1.7);
  r = Math.round(r + (255 - r) * glow * 0.78);
  g = Math.round(g + (245 - g) * glow * 0.78);
  b = Math.round(b + (252 - b) * glow * 0.78);
  const center = Math.max(0, 1 - Math.sqrt(cx * cx + cy * cy) / 0.07);
  r = Math.round(r + (255 - r) * center);
  g = Math.round(g + (225 - g) * center);
  b = Math.round(b + (240 - b) * center);
  return [r, g, b, 255];
});

const dir = 'F:/Proyectos/PetalMusic_iOS_1.0/PetalMusic/Assets.xcassets/AppIcon.appiconset';
fs.mkdirSync(dir, { recursive: true });
fs.writeFileSync(dir + '/AppIcon.png', icon);
fs.writeFileSync(dir + '/Contents.json', JSON.stringify({
  images: [{ filename: 'AppIcon.png', idiom: 'universal', platform: 'ios', size: '1024x1024' }],
  info: { author: 'xcode', version: 1 }
}, null, 2));

const colorDir = 'F:/Proyectos/PetalMusic_iOS_1.0/PetalMusic/Assets.xcassets/AccentColor.colorset';
fs.mkdirSync(colorDir, { recursive: true });
fs.writeFileSync(colorDir + '/Contents.json', JSON.stringify({
  colors: [{ color: { 'color-space': 'srgb', components: { alpha: '1.000', blue: '0.580', green: '0.350', red: '0.950' } }, idiom: 'universal' }],
  info: { author: 'xcode', version: 1 }
}, null, 2));

fs.writeFileSync('F:/Proyectos/PetalMusic_iOS_1.0/PetalMusic/Assets.xcassets/Contents.json', JSON.stringify({
  info: { author: 'xcode', version: 1 }
}, null, 2));
console.log('ICONS_OK');
