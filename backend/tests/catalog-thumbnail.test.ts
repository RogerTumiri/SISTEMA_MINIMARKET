import test from 'node:test';
import assert from 'node:assert/strict';
import sharp from 'sharp';
import {createCatalogThumbnail} from '../src/modules/productos/product-images';

test('catalog photos use equal canvas and subject extent despite white borders', async () => {
  for (const margin of [10, 100]) {
    const object = await sharp({create: {width: 100, height: 180, channels: 3, background: '#204080'}}).png().toBuffer();
    const input = await sharp(object).extend({top: margin, bottom: margin, left: margin, right: margin, background: '#ffffff'}).png().toBuffer();
    const output = await createCatalogThumbnail(input);
    const {data, info} = await sharp(output).removeAlpha().raw().toBuffer({resolveWithObject: true});
    assert.equal(info.width, 300); assert.equal(info.height, 300);
    let minX = 300, minY = 300, maxX = 0, maxY = 0;
    for (let y = 0; y < 300; y++) for (let x = 0; x < 300; x++) {
      if (data[(y*300+x)*3] < 100) { minX=Math.min(minX,x); maxX=Math.max(maxX,x); minY=Math.min(minY,y); maxY=Math.max(maxY,y); }
    }
    assert.ok(Math.abs(maxY-minY+1-276) <= 2);
    assert.ok(Math.abs((maxX-minX+1)/(maxY-minY+1)-100/180) < .02);
    assert.ok(output.length < 150*1024);
  }
});

test('transparent and wide photos keep a white square frame', async () => {
  const input = await sharp({create: {width: 300, height: 100, channels: 4, background: '#d04080'}}).png().toBuffer();
  const transparent = await sharp(input).extend({top: 50, bottom: 50, left: 50, right: 50, background: {r:0,g:0,b:0,alpha:0}}).png().toBuffer();
  const output = await createCatalogThumbnail(transparent);
  const {data, info} = await sharp(output).raw().toBuffer({resolveWithObject:true});
  assert.equal(info.width, 300); assert.equal(info.height, 300);
  assert.ok(data[0] > 245 && data[1] > 245 && data[2] > 245);
});
