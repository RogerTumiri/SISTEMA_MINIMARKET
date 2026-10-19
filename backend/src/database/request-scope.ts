import { AsyncLocalStorage } from 'async_hooks';
import { EntityManager } from 'typeorm';
export const databaseScope = new AsyncLocalStorage<EntityManager>();
