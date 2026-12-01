// Reads secrets through stdin only; never prints them or places them in argv.
const fs = require('node:fs');
const path = require('node:path');
const dotenv = require('dotenv');
const nodemailer = require('nodemailer');
const envPath = path.resolve(__dirname, '../.env');

async function main() {
  const original = fs.readFileSync(envPath, 'utf8');
  const existing = dotenv.parse(original);
  // Only the sender address is exposed to the local configuration form.
  if (process.argv.includes('--public')) return {ok:true,user:existing.SMTP_USER?.trim().toLowerCase() === 'tu_email@gmail.com' ? '' : existing.SMTP_USER || ''};
  const checking = process.argv.includes('--check');
  let config = existing;
  if (!checking) {
    let input = '';
    for await (const chunk of process.stdin) {
      input += chunk;
      if (input.length > 4096) throw new Error('INPUT');
    }
    const values = JSON.parse(input);
    const user = String(values.user || '').trim().toLowerCase();
    const password = String(values.password || '').replace(/\s/g, '');
    if (user === 'tu_email@gmail.com') {
      return {ok:false,code:'CONFIG',message:'Reemplaza el correo de ejemplo por la cuenta real que enviara los codigos.'};
    }
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(user) || !/^[a-zA-Z0-9]{16}$/.test(password)) {
      return {ok:false,message:'Escribe el correo remitente y la contraseña de aplicación de Google de 16 caracteres.'};
    }
    config = {SMTP_HOST:'smtp.gmail.com',SMTP_PORT:'587',SMTP_USER:user,SMTP_PASS:password};
  }
  if (!config.SMTP_HOST || !config.SMTP_USER || !config.SMTP_PASS || config.SMTP_USER.trim().toLowerCase() === 'tu_email@gmail.com') {
    return {ok:false,code:'CONFIG',message:'Falta configurar el remitente y su contraseña de aplicación.'};
  }
  const port = Number(config.SMTP_PORT || 587);
  const transport = nodemailer.createTransport({host:config.SMTP_HOST,port,secure:port===465,requireTLS:port!==465,
    auth:{user:config.SMTP_USER,pass:config.SMTP_PASS},connectionTimeout:10000,greetingTimeout:10000,socketTimeout:15000});
  try { await transport.verify(); }
  catch (error) {
    return {ok:false,code:error.code || 'SMTP',message:error.code==='EAUTH'
      ? 'Google rechazó las credenciales. Usa una contraseña de aplicación de la misma cuenta remitente, no la contraseña habitual de Gmail.'
      : 'No se pudo conectar al servidor de correo. Revisa la conexión y vuelve a intentar.'};
  } finally { transport.close(); }
  if (!checking) {
    let content = original;
    for (const key of ['SMTP_HOST','SMTP_PORT','SMTP_USER','SMTP_PASS']) {
      const line = `${key}=${JSON.stringify(config[key])}`;
      const pattern = new RegExp(`^${key}=.*$`, 'm');
      content = pattern.test(content) ? content.replace(pattern, () => line) : content.replace(/\s*$/, '') + '\r\n' + line + '\r\n';
    }
    fs.writeFileSync(envPath, content);
    const runtime = path.resolve(__dirname, '../../.runtime');
    fs.mkdirSync(runtime,{recursive:true});
    fs.writeFileSync(path.join(runtime,'mail-configured.json'),JSON.stringify({verifiedAt:new Date().toISOString()}));
  }
  return {ok:true,message:checking?'Autenticación SMTP verificada.':'Cuenta remitente guardada y autenticación verificada.'};
}
main().then(result=>{console.log(JSON.stringify(result));process.exitCode=result.ok?0:1;})
  .catch(()=>{console.log(JSON.stringify({ok:false,message:'No se pudo completar la configuración local.'}));process.exitCode=1;});
