import sharp from 'sharp';
import path from 'path';
import { randomUUID } from 'crypto';
import { mkdir, writeFile, unlink } from 'fs/promises';
import { AppError } from '@shared/utils/AppError';

const root = path.resolve(__dirname, '../../../uploads/img/productos');
const prefix = '/uploads/img/productos/';
export const catalogSuffix = '-catalog-v2.webp';

// Normalize the presentation copy only; keep the full photo unchanged.
export async function createCatalogThumbnail(input: Buffer): Promise<Buffer> {
  const oriented = await sharp(input, {limitInputPixels: 40_000_000})
    .rotate().flatten({background: '#ffffff'}).png().toBuffer();
  let content = oriented;
  try {
    content = await sharp(oriented).trim({background: '#ffffff', threshold: 8}).toBuffer();
  } catch { /* A uniform/blank photo has no border to trim. */ }
  return sharp(content).resize(276, 276, {fit: 'contain', background: '#ffffff'})
    .extend({top: 12, bottom: 12, left: 12, right: 12, background: '#ffffff'})
    .webp({quality: 80}).toBuffer();
}
export async function optimizeProductImage(input: Buffer) {
  if (input.length > 5 * 1024 * 1024) throw new AppError('IMAGEN_GRANDE','La imagen supera 5 MB',413);
  try {
    const source = sharp(input, { limitInputPixels: 40_000_000, failOn: 'error' });
    const meta = await source.metadata();
    if (!['jpeg','png','webp'].includes(meta.format || '') || (meta.pages || 1) > 1)
      throw new Error('Formato no admitido');
    let size = 800;
    let quality = 75;
    let full: Buffer;
    do {
      full = await source.clone().rotate().resize(size,size,{fit:'inside',withoutEnlargement:true}).webp({quality}).toBuffer();
      if (full.length <= 150 * 1024) break;
      if (quality > 45) quality -= 10; else size = Math.floor(size * .8);
    } while(size >= 200);
    if(full!.length > 150 * 1024) throw new Error('No se pudo comprimir');
    const thumbnail = await createCatalogThumbnail(full!);
    return {full:full!,thumbnail};
  } catch {
    throw new AppError('IMAGEN_INVALIDA','Selecciona una foto JPG, PNG o WebP válida, de hasta 40 megapíxeles',400);
  }
}
export async function saveProductImage(input:Buffer,empresaId:string) {
  if(!/^[\da-f-]{36}$/i.test(empresaId)) throw new Error('Empresa inválida');
  const {full,thumbnail}=await optimizeProductImage(input);
  const relative=`${empresaId}/${randomUUID()}.webp`;
  const url=prefix+relative;
  await mkdir(path.join(root,empresaId),{recursive:true});
  try {
    await writeFile(path.join(root,relative),full,{flag:'wx'});
    await writeFile(path.join(root,relative.replace('.webp','-300.webp')),thumbnail,{flag:'wx'});
    await writeFile(path.join(root,relative.replace('.webp',catalogSuffix)),thumbnail,{flag:'wx'});
  } catch(e){await removeProductImage(url);throw e;}
  return {url,bytes:full.length,thumbnailBytes:thumbnail.length};
}
export async function removeProductImage(url:string|null|undefined) {
  if(!url?.startsWith(prefix))return;
  const relative=url.slice(prefix.length);
  if(!/^[\da-f-]{36}\/[\da-f-]{36}\.webp$/i.test(relative))return;
  for(const file of [relative,relative.replace('.webp','-300.webp'),relative.replace('.webp',catalogSuffix)]){
    const target=path.resolve(root,file);
    if(!target.startsWith(root+path.sep))throw new Error('Ruta inválida');
    await unlink(target).catch((e:NodeJS.ErrnoException)=>{if(e.code!=='ENOENT')throw e;});
  }
}
