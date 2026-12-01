// New installations exclude historical example data, without rewriting applied migrations.
const EMPTY_MARKER='001_empty_installation.sql';
function installationSql(file,sql,empty) {
 if(!empty)return sql;
 if(file==='001_initial_schema.sql') {
  const marker='-- DATOS INICIALES (SEED)';
  if(!sql.includes(marker))throw Error('No se reconoce el esquema inicial');
  return sql.slice(0,sql.indexOf(marker))+"\nINSERT INTO roles(nombre,descripcion) VALUES ('ADMINISTRADOR','Administración del negocio'),('VENDEDOR','Ventas de la sucursal');\n";
 }
 if(file==='003_integrity.sql')return sql.replace(/^INSERT INTO (empresas|sucursales)\(id,.*;\r?\n/gm,'');
 if(file==='013_branch_sessions.sql') {
  const marker="UPDATE sucursales SET nombre='Jumbo'";
  if(!sql.includes(marker))throw Error('No se reconoce la migración de sucursales');
  return sql.slice(0,sql.indexOf(marker));
 }
 if(file==='016_receipt_branch_address.sql')return '-- Dirección exclusiva del piloto; no se copia a negocios nuevos.';
 return sql;
}
module.exports={EMPTY_MARKER,installationSql};
