// Reemplaza imágenes ILUSTRATIVAS por fotos reales. Solo toca productos cuyo id
// figura en tmp/fotos-abiertas/reporte-ilustraciones.json y cuya imagen actual
// sigue siendo esa ilustración. Mismo proceso de la app (WebP + miniaturas),
// respaldo previo y una sola transacción; las ilustraciones viejas se borran al final.
//   node scripts/replace-illustrations.cjs <carpeta con <id>.jpg> [--apply]
const fs = require('node:fs');
const path = require('node:path');
const { randomUUID } = require('node:crypto');
const { spawnSync } = require('node:child_process');
require('dotenv').config({ path: path.resolve(__dirname, '../.env'), quiet: true });
require('ts-node').register({ transpileOnly: true, project: path.resolve(__dirname, '../tsconfig.json') });
require('tsconfig-paths/register');
const { Client } = require('pg');
const { saveProductImage, removeProductImage } = require('../src/modules/productos/product-images');

const dir = process.argv[2];
const apply = process.argv.includes('--apply');
const illustrated = JSON.parse(fs.readFileSync(path.resolve(__dirname, '../../tmp/fotos-abiertas/reporte-ilustraciones.json'), 'utf8'));

(async () => {
  if (!dir || !fs.existsSync(dir)) throw new Error('Indica la carpeta con las fotos.');
  const files = fs.readdirSync(dir).filter(f => /^[\da-f-]{36}\.(jpe?g|png|webp)$/i.test(f) && illustrated[f.slice(0, 36)]);
  const db = new Client({ connectionString: process.env.DATABASE_ADMIN_URL });
  await db.connect();
  try {
    const rows = (await db.query(`SELECT id,nombre,empresa_id,sucursal_id,imagen_url FROM productos
      WHERE id=ANY($1::uuid[]) AND deleted_at IS NULL`, [files.map(f => f.slice(0, 36))])).rows;
    console.log(JSON.stringify({ fotos: files.length, productos: rows.length, aplicar: apply }));
    if (!apply || !rows.length) return;
    const backup = spawnSync(process.execPath, ['scripts/backup-before-changes.cjs'], { cwd: path.resolve(__dirname, '..'), encoding: 'utf8', windowsHide: true });
    if (backup.status !== 0) throw new Error('No se pudo verificar el respaldo previo.');
    const saved = [], old = [];
    await db.query('BEGIN');
    try {
      const admin = (await db.query(`SELECT u.id FROM usuarios u JOIN roles r ON r.id=u.rol_id WHERE r.nombre='ADMINISTRADOR' AND u.activo ORDER BY u.created_at LIMIT 1`)).rows[0];
      for (const p of rows) {
        for (const [k, v] of Object.entries({ empresa_id: p.empresa_id, sucursal_id: p.sucursal_id, usuario_id: admin.id, solicitud_id: randomUUID() }))
          await db.query('SELECT set_config($1,$2,true)', ['app.' + k, v]);
        const file = files.find(f => f.startsWith(p.id));
        const result = await saveProductImage(fs.readFileSync(path.join(dir, file)), p.empresa_id);
        saved.push(result.url);
        const updated = await db.query('UPDATE productos SET imagen_url=$2,imagen_ilustrativa=false WHERE id=$1 AND imagen_url IS NOT DISTINCT FROM $3', [p.id, result.url, p.imagen_url]);
        if (updated.rowCount !== 1) throw new Error('La imagen de ' + p.nombre + ' cambió mientras se procesaba.');
        if (p.imagen_url) old.push(p.imagen_url);
      }
      await db.query('COMMIT');
    } catch (error) {
      await db.query('ROLLBACK');
      for (const url of saved) await removeProductImage(url);
      throw error;
    }
    for (const url of old) await removeProductImage(url).catch(() => {});
    for (const f of files) delete illustrated[f.slice(0, 36)];
    fs.writeFileSync(path.resolve(__dirname, '../../tmp/fotos-abiertas/reporte-ilustraciones.json'), JSON.stringify(illustrated, null, 2));
    console.log(JSON.stringify({ reemplazadas: saved.length, ilustraciones_restantes: Object.keys(illustrated).length }));
  } finally { await db.end(); }
})().catch(e => { console.error(e.message); process.exitCode = 1; });
