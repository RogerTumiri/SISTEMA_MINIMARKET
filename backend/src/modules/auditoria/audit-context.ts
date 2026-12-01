import {IdentityDataSource} from '@database/data-source';

/** Context is resolved at read time, separately from the signed immutable event. */
export async function enrichAuditRows(rows:any[]) {
  const parsed=rows.map(r=>({...r,event:JSON.parse(r.event_text),event_text:undefined}));
  const ids=[...new Set(parsed.map(r=>r.event.usuario_id).filter(Boolean))];
  const users=ids.length?await IdentityDataSource.query(`SELECT u.id,u.nombre_completo,u.username,r.nombre AS rol
    FROM usuarios u JOIN roles r ON r.id=u.rol_id WHERE u.id=ANY($1::uuid[])`,[ids]):[];
  const actors=new Map(users.map((u:any)=>[u.id,u]));
  return parsed.map(r=>({...r,actor:actors.get(r.event.usuario_id)||null}));
}
