import { AsyncLocalStorage } from 'async_hooks';
import { randomUUID } from 'crypto';
import { EntityManager } from 'typeorm';
import { AppDataSource } from '@database/data-source';

export interface RequestContext {
  requestId: string;
  userId?: string;
  companyId?: string;
  branchId?: string;
}
export const requestContext = new AsyncLocalStorage<RequestContext>();
const allowed = new Set(['resultado', 'importe', 'moneda', 'estado', 'estado_anterior', 'cantidad', 'desde', 'hasta', 'consultados']);
export function auditPayload(payload: Record<string, unknown> = {}) {
  const clean: Record<string, string | number | boolean | null> = {};
  for (const [key, value] of Object.entries(payload)) {
    if (!allowed.has(key)) throw new Error('Campo de auditoría no permitido: ' + key);
    if (value !== null && !['string', 'number', 'boolean'].includes(typeof value)) throw new Error('Payload debe ser escalar');
    clean[key] = value as any;
  }
  if (Buffer.byteLength(JSON.stringify(clean)) > 65536) throw new Error('Payload de auditoría excede 64 KiB');
  return clean;
}
export async function audit(action: string, resource: string, resourceId?: string, payload = {}, manager?: EntityManager, userId?: string) {
  const ctx = requestContext.getStore();
  await (manager || AppDataSource.manager).query(
    'INSERT INTO audit_outbox (usuario_id,empresa_id,sucursal_id,solicitud_id,accion,recurso,recurso_id,payload) VALUES ($1,$2,$3,$4,$5,$6,$7,$8)',
    [userId || ctx?.userId || null, ctx?.companyId || null, ctx?.branchId || null, ctx?.requestId || randomUUID(),
      action, resource, resourceId || null, JSON.stringify(auditPayload(payload))]);
}
