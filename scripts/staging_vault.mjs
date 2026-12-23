// Decrypt only on the Windows account that provisioned the synthetic staging accounts.
import {readFileSync,writeFileSync,existsSync,mkdirSync,renameSync} from 'node:fs';
import {join} from 'node:path';
import {execFileSync} from 'node:child_process';
const dir=join(process.env.LOCALAPPDATA,'AlHaqHMS','wcqupnyrowjovqabocrr');
const path=join(dir,'staging.dpapi');
const vault=(action,input)=>execFileSync('powershell.exe',['-NoProfile','-NonInteractive','-Command',
 "$ErrorActionPreference='Stop'; $s=[Console]::In.ReadToEnd(); "+(action==='seal'?
 'ConvertFrom-SecureString (ConvertTo-SecureString -AsPlainText -Force $s)':
 '[System.Net.NetworkCredential]::new("",(ConvertTo-SecureString $s)).Password')],
 {input,encoding:'utf8',windowsHide:true,stdio:['pipe','pipe','pipe']}).trim();
export const accounts=existsSync(path)?JSON.parse(vault('open',readFileSync(path,'utf8'))):{};
export function persist(){
 mkdirSync(dir,{recursive:true});
 const sealed=vault('seal',JSON.stringify(accounts));
 if(!sealed.startsWith('01000000'))throw Error('Windows credential protection failed.');
 writeFileSync(path+'.new',sealed);
 renameSync(path+'.new',path);
}

// A saved fixture can keep its original alias or use a named login for the same role.
export function fixtureUsername(slot){
 const a=accounts[slot];
 const role=slot==='verifier'?'lab':slot==='relief'?'nurse':slot;
 const parts=a?.username?.split('.')??[];
 if(!a?.password||a.pending||!a.id||
    (a.username!=='hms.'+slot&&!(parts.length===3&&parts[0]==='hms'&&parts[1]===role&&/^[a-z][a-z0-9_-]*$/.test(parts[2])))){
   throw Error('Invalid staging fixture for '+slot);
 }
 return a.username;
}
