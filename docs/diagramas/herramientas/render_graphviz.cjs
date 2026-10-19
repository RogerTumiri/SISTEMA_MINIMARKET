const fs = require('fs');
const path = require('path');
const runtime = 'C:/Users/roger/.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules';
const {instance} = require(path.join(runtime,'@viz-js/viz/dist/viz.cjs'));
const sharp = require(path.join(runtime,'sharp'));
(async()=>{
  const viz=await instance();
  const manifest='D:/app/03_PROYECTO_MINIMARKET/tmp_guia_imagenes/diagramas_uml/manifest.json';
  const jobs=JSON.parse(fs.readFileSync(manifest,'utf8'));
  for(const j of jobs){
    const result=viz.render(j.source,{format:'svg',engine:j.engine});
    if(result.status!=='success') throw new Error(j.key+': '+JSON.stringify(result.errors));
    const svg=result.output;
    fs.writeFileSync(j.svg,svg);
    await sharp(Buffer.from(svg),{density:200,limitInputPixels:false}).resize({width:3200}).png().toFile(j.path);
    const m=await sharp(j.path).metadata();
    console.log(j.key+' '+m.width+'x'+m.height);
  }
})().catch(e=>{console.error(e);process.exit(1)});
