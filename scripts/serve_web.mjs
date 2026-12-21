// Loopback only. Serve only compiled client assets, never the repository.
import {createServer} from 'node:http';
import {realpath} from 'node:fs/promises';
import {sendWebAsset} from './web_assets.mjs';
import {fileURLToPath} from 'node:url';
const root=await realpath(fileURLToPath(new URL('../build/web/',import.meta.url)));
createServer((req,res)=>sendWebAsset(root,req,res)).listen(5237,'127.0.0.1',()=>console.log('Al-Haq HMS web running on http://127.0.0.1:5237/'));
