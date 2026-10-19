// Prints no secrets. Existing values are never overwritten.
const fs=require('fs');
const path=require('path');
const {randomBytes}=require('crypto');
const dotenv=require('dotenv');
const file=path.join(__dirname,'../.env');
const original=fs.existsSync(file)?fs.readFileSync(file,'utf8'):'';
const config=dotenv.parse(original);
const keys=['JWT_SECRET','MFA_ENCRYPTION_KEY','AUDIT_HMAC_KEY','IA_SERVICE_KEY',
 'DB_ADMIN_PASSWORD','AUDIT_ADMIN_PASSWORD','REDIS_PASSWORD','MINIO_PASSWORD',
 'DB_RUNTIME_PASSWORD','DB_IDENTITY_PASSWORD','OUTBOX_PASSWORD','AUDIT_WRITER_PASSWORD','AUDIT_READER_PASSWORD'];
const lines=keys.filter(key=>!config[key]).map(key=>key+'='+randomBytes(32).toString('hex'));
if(lines.length)fs.appendFileSync(file,'\n# Generated security keys; keep outside version control.\n'+lines.join('\n')+'\n');
console.log('Variables de seguridad preparadas en backend/.env sin reemplazar valores existentes. Complete las URLs de conexión usando esas contraseñas.');
