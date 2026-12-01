// Regenera los íconos de la app sin el fondo negro del recurso original.
// Uso (desde frontend/):  NODE_PATH=../backend/node_modules node tool/generate_app_icons.cjs
//
// El dibujo original es un cuadrado azul redondeado sobre NEGRO OPACO. Los
// lanzadores recortan el ícono con su propia forma, así que ese negro quedaba
// visible como borde. Aquí el negro se sustituye por el mismo azul (fondo a
// sangre) y se generan: ícono adaptativo de Android, íconos heredados con
// esquinas transparentes, íconos web (normal y "maskable") e íconos de iOS.
const sharp = require('sharp');
const fs = require('fs');
const path = require('path');

const BLUE = { r: 1, g: 65, b: 233 };
const HEX = '#0141E9';
const SOURCE = 'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png';
const MASTER = 'tool/app_icon_master.png';

async function master() {
  // Se conserva una copia del dibujo original para poder repetir el proceso.
  const original = 'tool/app_icon_original.png';
  if (!fs.existsSync(original)) fs.copyFileSync(SOURCE, original);
  const { data, info } = await sharp(original).ensureAlpha().raw().toBuffer({ resolveWithObject: true });
  for (let i = 0; i < data.length; i += 4) {
    const [r, g, b] = [data[i], data[i + 1], data[i + 2]];
    // Negro del fondo y su borde suavizado contra el azul: r y g bajos y b <
    // azul pleno. El blanco del logotipo (r,g,b altos) no se toca.
    if (r < 90 && g < 90 && b < 225) { data[i] = BLUE.r; data[i + 1] = BLUE.g; data[i + 2] = BLUE.b; }
    data[i + 3] = 255;
  }
  await sharp(data, { raw: info }).png().toFile(MASTER);
  return MASTER;
}

const rounded = (size, radius) => Buffer.from(
  `<svg width="${size}" height="${size}"><rect width="${size}" height="${size}" rx="${radius}" ry="${radius}"/></svg>`);

/** Ícono a sangre (azul hasta los bordes), sin transparencia. */
const fullBleed = (src, size) => sharp(src).resize(size, size).flatten({ background: HEX }).png();
/** Cuadrado azul redondeado con esquinas TRANSPARENTES (nunca negras). */
const roundedIcon = async (src, size) => sharp(await sharp(src).resize(size, size).png().toBuffer())
  .composite([{ input: rounded(size, Math.round(size * 0.22)), blend: 'dest-in' }]).png();
/** Logotipo reducido sobre azul: queda dentro de la zona segura al recortar. */
const padded = async (src, size, scale) => sharp({ create: { width: size, height: size, channels: 4, background: HEX } })
  .composite([{ input: await sharp(src).resize(Math.round(size * scale), Math.round(size * scale)).png().toBuffer(), gravity: 'centre' }]).png();

async function main() {
  const src = await master();
  // Se escribe desde memoria y con reintentos: en Windows un antivirus puede
  // bloquear el archivo unos instantes.
  const write = async (image, file) => {
    fs.mkdirSync(path.dirname(file), { recursive: true });
    const buffer = await (await image).toBuffer();
    for (let attempt = 0; ; attempt++) {
      try { fs.writeFileSync(file, buffer); return; }
      catch (e) { if (attempt >= 5) throw e; await new Promise(r => setTimeout(r, 400)); }
    }
  };
  const res = 'android/app/src/main/res';

  // Android: heredado (mipmap) + adaptativo (primer plano 108dp, fondo de color).
  const densities = { mdpi: 1, hdpi: 1.5, xhdpi: 2, xxhdpi: 3, xxxhdpi: 4 };
  for (const [name, factor] of Object.entries(densities)) {
    await write(roundedIcon(src, Math.round(48 * factor)), `${res}/mipmap-${name}/ic_launcher.png`);
    await write(padded(src, Math.round(108 * factor), 0.86), `${res}/mipmap-${name}/ic_launcher_foreground.png`);
  }
  fs.mkdirSync(`${res}/mipmap-anydpi-v26`, { recursive: true });
  fs.writeFileSync(`${res}/mipmap-anydpi-v26/ic_launcher.xml`, `<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
</adaptive-icon>
`);
  fs.writeFileSync(`${res}/values/ic_launcher_background.xml`, `<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">${HEX}</color>
</resources>
`);

  // Web / PWA.
  await write(roundedIcon(src, 192), 'web/icons/Icon-192.png');
  await write(roundedIcon(src, 512), 'web/icons/Icon-512.png');
  await write(padded(src, 192, 0.86), 'web/icons/Icon-maskable-192.png');
  await write(padded(src, 512, 0.86), 'web/icons/Icon-maskable-512.png');
  await write(roundedIcon(src, 64), 'web/favicon.png');

  // iOS: sin canal alfa y a sangre; el sistema aplica su propia máscara.
  const ios = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
  for (const file of fs.readdirSync(ios).filter(f => f.endsWith('.png'))) {
    const { width } = await sharp(path.join(ios, file)).metadata();
    await fs.promises.writeFile(path.join(ios, file), await fullBleed(src, width).removeAlpha().toBuffer());
  }
  console.log('Íconos regenerados desde', src);
}
main().catch(e => { console.error(e); process.exit(1); });
