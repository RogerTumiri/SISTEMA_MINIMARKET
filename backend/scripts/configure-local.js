// Explicit first-time configuration for docker-compose.local.yml. No DB mutations.
const fs = require('fs');
const path = require('path');
const { randomBytes } = require('crypto');
const dotenv = require('dotenv');
const root = path.resolve(__dirname, '../..');
const runtime = path.join(root, '.runtime');
const envFile = path.join(root, 'backend/.env');
const marker = path.join(runtime, 'local-configured');
if (fs.existsSync(marker)) {
  console.log('Configuración local existente conservada.');
  process.exit(0);
}
fs.mkdirSync(runtime, { recursive: true });
const original = fs.existsSync(envFile) ? fs.readFileSync(envFile, 'utf8') : '';
const config = dotenv.parse(original);
if (config.DATABASE_ADMIN_URL && !config.DATABASE_ADMIN_URL.includes('REEMPLAZAR')) {
  throw new Error('Ya existe una conexión administrativa. Revise su configuración antes de preparar otra instalación.');
}
fs.writeFileSync(path.join(runtime, 'backend.env.before-local'), original, { flag: 'wx' });
require('./generate-security-env');
Object.assign(config, dotenv.parse(fs.readFileSync(envFile, 'utf8')));
const url = (user, password, port, database) =>
  `postgresql://${user}:${encodeURIComponent(password)}@127.0.0.1:${port}/${database}`;
Object.assign(config, {
  NODE_ENV: 'development', PORT: '3001', HOST: '127.0.0.1',
  DB_HOST: '127.0.0.1', DB_PORT: '5432', DB_NAME: 'minimarket_db',
  DB_USER: 'minimarket_app', DB_PASSWORD: config.DB_RUNTIME_PASSWORD,
  DATABASE_ADMIN_URL: url('minimarket_owner', config.DB_ADMIN_PASSWORD, 5432, 'minimarket_db'),
  AUDIT_ADMIN_DATABASE_URL: url('minimarket_audit_owner', config.AUDIT_ADMIN_PASSWORD, 5433, 'minimarket_audit'),
  IDENTITY_DATABASE_URL: url('minimarket_auth', config.DB_IDENTITY_PASSWORD, 5432, 'minimarket_db'),
  OUTBOX_DATABASE_URL: url('minimarket_outbox', config.OUTBOX_PASSWORD, 5432, 'minimarket_db'),
  AUDIT_WRITER_DATABASE_URL: url('minimarket_audit_append', config.AUDIT_WRITER_PASSWORD, 5433, 'minimarket_audit'),
  AUDIT_READER_DATABASE_URL: url('minimarket_audit_read', config.AUDIT_READER_PASSWORD, 5433, 'minimarket_audit'),
  REDIS_URL: `redis://:${encodeURIComponent(config.REDIS_PASSWORD)}@127.0.0.1:6379`,
  FRONTEND_URL: 'http://localhost:8080,http://127.0.0.1:8080',
  IA_SERVICE_URL: 'http://127.0.0.1:8001',
  ADMIN_INITIAL_USERNAME: config.ADMIN_INITIAL_USERNAME || 'admin',
  ADMIN_INITIAL_EMAIL: config.ADMIN_INITIAL_EMAIL || 'admin@minimarket.local',
  ADMIN_INITIAL_PASSWORD: config.ADMIN_INITIAL_PASSWORD || `MiniMarket!${randomBytes(9).toString('base64url')}7`,
  AUDITOR_USERNAME: config.AUDITOR_USERNAME || 'auditor',
  AUDITOR_EMAIL: config.AUDITOR_EMAIL || 'auditor@minimarket.local',
  AUDITOR_PASSWORD: config.AUDITOR_PASSWORD || `Auditor!${randomBytes(9).toString('base64url')}7`,
  AUDITOR_EMPRESA_ID: '00000000-0000-4000-8000-000000000001',
  AUDITOR_SUCURSAL_ID: '00000000-0000-4000-8000-000000000002',
});
if (!config.JWT_SECRET || config.JWT_SECRET.length < 32) config.JWT_SECRET = randomBytes(32).toString('hex');
const serialize = values => Object.entries(values).map(([k, v]) => `${k}="${v}"`).join('\n') + '\n';
fs.writeFileSync(envFile, serialize(config));
const iaEnv = path.join(root, 'ia_service/.env');
if (fs.existsSync(iaEnv)) fs.copyFileSync(iaEnv, path.join(runtime, 'ia.env.before-local'));
fs.writeFileSync(iaEnv, serialize({
  DATABASE_URL: url('minimarket_app', config.DB_RUNTIME_PASSWORD, 5432, 'minimarket_db'),
  IA_SERVICE_KEY: config.IA_SERVICE_KEY,
}));
fs.writeFileSync(marker, new Date().toISOString());
console.log('Conexiones locales y credenciales iniciales guardadas en backend/.env. Configuración anterior respaldada en .runtime.');
