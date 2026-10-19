import test from 'node:test';
import assert from 'node:assert/strict';
import ExcelJS from 'exceljs';
import nodemailer from 'nodemailer';

test('Excel export and import preserve report values after dependency updates', async () => {
  const workbook = new ExcelJS.Workbook();
  const sheet = workbook.addWorksheet('Ventas');
  sheet.addRow(['Recibo', 'Total']);
  sheet.addRow(['V-0001', 123.45]);
  const restored = new ExcelJS.Workbook();
  await restored.xlsx.load(await workbook.xlsx.writeBuffer());
  assert.equal(restored.getWorksheet('Ventas')!.getCell('A2').value, 'V-0001');
  assert.equal(restored.getWorksheet('Ventas')!.getCell('B2').value, 123.45);
});

test('Password recovery email can be serialized without sending external mail', async () => {
  const transport = nodemailer.createTransport({ streamTransport: true, buffer: true });
  const message = await transport.sendMail({
    from: 'MiniMarket <no-reply@example.invalid>',
    to: 'admin@example.invalid',
    subject: 'Recuperar contraseña',
    html: '<a href="http://localhost:8080/#/reset-password?token=test">Restablecer</a>',
  });
  assert.deepEqual(message.envelope.to, ['admin@example.invalid']);
  assert.match(message.message.toString(), /Restablecer/);
});
