import {test} from 'node:test';
import assert from 'node:assert/strict';
import {normalizeBarcode, validGtin, barcodeVariants} from '../src/modules/productos/barcode';

test('reader framing preserves zeros and GS1 GTIN equivalence', () => {
  assert.equal(normalizeBarcode('  ]E00012345678905\r\n'), '0012345678905');
  for (const code of ['012345678905', '0012345678905', '00012345678905']) {
    assert.equal(validGtin(code), true);
    assert.deepEqual(barcodeVariants(code), ['012345678905','0012345678905','00012345678905']);
  }
  assert.equal(validGtin('96385074'),true);
  assert.equal(validGtin('012345678906'),false);
  assert.deepEqual(barcodeVariants('012345678906'),['012345678906']);
  assert.deepEqual(barcodeVariants('LOCAL-001'),['LOCAL-001']);
  assert.deepEqual(barcodeVariants('123456'),['123456']);
});

test('compound GS1 payloads, control characters and oversized identifiers are explicit errors', () => {
  for (const code of ['', 'A\nB', ']C10101234567890128', 'A'.repeat(201)]) {
    assert.throws(() => normalizeBarcode(code), /código de producto/);
  }
});
