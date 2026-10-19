import { DataSource } from 'typeorm';
import * as dotenv from 'dotenv';
import { databaseScope } from './request-scope';

dotenv.config();

export const DatabaseConnection = new DataSource({
  type: 'postgres',
  host:     process.env.DB_HOST     || 'localhost',
  port:     parseInt(process.env.DB_PORT || '5432'),
  username: process.env.DB_USER     || 'postgres',
  password: process.env.DB_PASSWORD || '',
  database: process.env.DB_NAME     || 'minimarket_db',
  synchronize: false,
  logging: false, // SQL parameters can contain passwords and MFA secrets.
  entities: [__dirname + '/entities/**/*.entity{.ts,.js}'],
  migrations: [__dirname + '/migrations/**/*{.ts,.js}'],
  ssl: process.env.DATABASE_SSL === 'true'
    ? { rejectUnauthorized: true }
    : false,
  extra: {
    max: 10,
    connectionTimeoutMillis: 5000,
  },
});

// Existing repositories resolve to the current request's transaction manager.
export const AppDataSource = new Proxy(DatabaseConnection, {
  get(target, property) {
    const manager = databaseScope.getStore();
    if (property === 'getRepository') return (entity: any) => new Proxy(target.getRepository(entity), {
      get(repository, key) {
        const current = databaseScope.getStore()?.getRepository(entity) || repository;
        const value = (current as any)[key];
        return typeof value === 'function' ? value.bind(current) : value;
      },
    });
    if (manager && property === 'manager') return manager;
    if (manager && ['query', 'transaction', 'createQueryBuilder'].includes(String(property))) return (manager as any)[property].bind(manager);
    const value = (target as any)[property];
    return typeof value === 'function' ? value.bind(target) : value;
  },
});

// Identity connection is restricted to authentication tables; no commercial data.
export const IdentityDataSource = process.env.IDENTITY_DATABASE_URL
  ? new DataSource({type:'postgres',url:process.env.IDENTITY_DATABASE_URL,logging:false,synchronize:false,extra:{max:5}})
  : DatabaseConnection;
