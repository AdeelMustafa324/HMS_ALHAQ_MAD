import {createClient} from '@supabase/supabase-js';
import {ensureAdmin} from './initial_admin.mjs';
import {readFileSync} from 'node:fs';
import {parseEnv} from 'node:util';
const {SUPABASE_URL:url,SUPABASE_SECRET_KEY:key}=process.env;
if(!url||!key) throw Error('Set SUPABASE_URL and SUPABASE_SECRET_KEY.');
const app=parseEnv(readFileSync(new URL('../.env.flutter',import.meta.url),'utf8'));
if(app.SUPABASE_URL!==url || app.HMS_SCHEMA_VERSION!=='staff_v2'){
 throw Error('Bootstrap stopped. Match the shell and Flutter project before creating an administrator.');
}
if(!process.stdout.isTTY) throw Error('Run in a private interactive terminal to receive the single-use password.');
const client=createClient(url,key,{auth:{autoRefreshToken:false,persistSession:false}});
const created=await ensureAdmin(client);
if(created) console.log('Initial administrator created. Complete setup within 72 hours.\nUsername: '+created.username+'\nOne-time password: '+created.password);
else console.log('Administrator already exists. No changes made.');
