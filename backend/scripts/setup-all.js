// Run explicitly with migration-owner credentials; never on every API startup.
require('dotenv').config();
const {spawnSync}=require('child_process');
const path=require('path');
for(const [file,...args] of [
 ['setup-database.js'],['scripts/migrate.js','--audit'],['scripts/provision-db-logins.js'],
]){
 const result=spawnSync(process.execPath,[path.join(__dirname,'..',file),...args],{stdio:'inherit',env:process.env});
 if(result.status!==0)process.exit(result.status||1);
}
