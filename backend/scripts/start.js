const path=require('path');
const paths=Object.fromEntries(Object.entries(require('../tsconfig.json').compilerOptions.paths)
 .map(([alias,targets])=>[alias,targets.map(target=>target.replace(/^\.\/src\//,'./'))]));
require('tsconfig-paths').register({baseUrl:path.join(__dirname,'../dist'),paths});
require('../dist/main.js');
