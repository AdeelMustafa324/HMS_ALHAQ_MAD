import {readFile, realpath} from 'node:fs/promises';
import {join,sep,extname} from 'node:path';
const types={'.html':'text/html; charset=utf-8','.js':'text/javascript','.mjs':'text/javascript','.wasm':'application/wasm','.css':'text/css','.json':'application/json','.woff2':'font/woff2','.ttf':'font/ttf','.png':'image/png','.svg':'image/svg+xml','.otf':'font/otf'};
export async function sendWebAsset(root,req,res){
 try{
  if(!['GET','HEAD'].includes(req.method))throw Error();
  const path=decodeURIComponent(new URL(req.url,'http://127.0.0.1').pathname);
  const file=await realpath(join(root,path==='/'?'index.html':path));
  if(!file.startsWith(root+sep))throw Error();
  const data=await readFile(file);
  res.writeHead(200,{'Content-Type':types[extname(file)]??'application/octet-stream','Cache-Control':'no-store','X-Content-Type-Options':'nosniff','Referrer-Policy':'no-referrer','X-Frame-Options':'DENY'});
  res.end(req.method==='HEAD'?undefined:data);
 }catch{res.writeHead(404);res.end();}
}
