// Diagnóstico SMTP: npm run smtp:test -- destinatario@correo.com
// 1) comprueba que existan las variables, 2) verifica conexión y autenticación,
// 3) envía un correo de prueba real. Nunca imprime contraseñas.
import 'dotenv/config';
import { createSmtpTransport, missingSmtpVars } from '../src/config/mailer';

async function main() {
  const to = (process.argv[2] || '').trim();
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(to)) {
    console.error('Uso: npm run smtp:test -- destinatario@correo.com');
    process.exit(2);
  }
  console.log(`Servidor: ${process.env.SMTP_HOST || '(sin definir)'}:${process.env.SMTP_PORT || '587'}`);
  console.log(`Remitente: ${process.env.SMTP_USER || '(sin definir)'}`);
  console.log(`Contraseña SMTP: ${process.env.SMTP_PASS ? 'definida' : '(sin definir)'}`);
  const missing = missingSmtpVars();
  if (missing.length) {
    console.error(`NO VERIFICADO: faltan ${missing.join(', ')} en backend/.env. No se intentó ningún envío.`);
    process.exit(1);
  }
  const transport = createSmtpTransport();
  try {
    process.stdout.write('1/2 Conexión y autenticación... ');
    await transport.verify();
    console.log('OK');
    process.stdout.write(`2/2 Enviando correo de prueba a ${to}... `);
    const result = await transport.sendMail({
      from: `"PredictStock" <${process.env.SMTP_USER}>`,
      to,
      subject: 'Prueba de correo — PredictStock',
      text: 'Este es un correo de prueba de PredictStock. Si lo recibiste, la recuperación de contraseña puede enviar códigos.',
    });
    if (!result.accepted?.length || result.rejected?.length) throw Object.assign(new Error('El servidor rechazó el destinatario'), { code: 'EENVELOPE' });
    console.log('OK');
    console.log(`Aceptado por el servidor SMTP (id ${result.messageId}). Revisa la bandeja de entrada y la carpeta de spam de ${to}.`);
  } catch (error: any) {
    console.log('FALLÓ');
    console.error(`Código: ${error?.code || 'desconocido'}${error?.responseCode ? ` · respuesta ${error.responseCode}` : ''}`);
    if (error?.response) console.error(`Servidor: ${String(error.response).slice(0, 300)}`);
    if (error?.code === 'EAUTH') {
      console.error('Usuario o contraseña rechazados. Con Gmail se necesita verificación en 2 pasos y una "contraseña de aplicación" de 16 caracteres (configurar-correo.bat).');
    }
    process.exitCode = 1;
  } finally {
    transport.close();
  }
}

main();
