// Node 24+ local handler tests. Supabase HTTP responses are synthetic.
import assert from 'node:assert/strict';
import { registerHooks } from 'node:module';
import test from 'node:test';

registerHooks({ resolve(specifier, context, next) {
  return next(specifier === 'npm:@supabase/supabase-js@2' ? '@supabase/supabase-js' : specifier, context);
}});
let handler;
globalThis.Deno = {
  serve(callback) { handler = callback; },
  env: { get(name) { return name === 'SUPABASE_URL' ? 'http://synthetic.invalid' : 'synthetic-key'; } },
};
let role = 'admin';
let savedPassword;
globalThis.fetch = async (input, options) => {
  const req = new Request(input, options);
  const url = new URL(req.url);
  assert.equal(url.hostname, 'synthetic.invalid');
  if (url.pathname === '/auth/v1/user') return Response.json({id:'10000000-0000-4000-8000-000000000001',aud:'authenticated',role:'authenticated'});
  if (url.pathname.startsWith('/auth/v1/admin/users')) {
    if (req.method === 'PUT' || req.method === 'POST') savedPassword = (await req.json()).password;
    return Response.json({id:'10000000-0000-4000-8000-000000000002',aud:'authenticated',role:'authenticated'});
  }
  if (url.pathname === '/rest/v1/doctors') return Response.json([]);
  if (url.pathname === '/rest/v1/staff_profiles') {
    if (req.method === 'GET') return Response.json([{id:'10000000-0000-4000-8000-000000000001',role,status:'active'}]);
    if (req.method === 'POST') return Response.json(await req.json());
    return new Response(null, {status:204});
  }
  throw Error(`Unexpected mock request ${req.method} ${url.pathname}`);
};
const secret = ' synthetic password ';
const payloads = {
  'create-staff': {username:'test.staff',full_name:'Synthetic',role:'receptionist',status:'active',password:secret},
  'reset-password': {staff_id:'10000000-0000-4000-8000-000000000002',password:secret},
  'set-staff-status': {staff_id:'10000000-0000-4000-8000-000000000002',status:'disabled'},
  'delete-staff': {staff_id:'10000000-0000-4000-8000-000000000002'},
  'change-own-password': {password:secret},
};
for (const [name, payload] of Object.entries(payloads)) {
  test(name, async () => {
    await import(new URL(`../supabase/functions/${name}/index.ts`,import.meta.url));
    const call = (method, body, signed = true) => handler(new Request('http://localhost/', {
      method, headers: signed ? {Authorization:'Bearer test-session'} : {},
      body: body === undefined ? undefined : JSON.stringify(body),
    }));
    role='admin';
    assert.equal((await call('OPTIONS')).status,200);
    assert.equal((await call('GET')).status,405);
    assert.equal((await call('POST',payload,false)).status,401);
    if(name!=='change-own-password'){
      role='nurse';
      assert.equal((await call('POST',payload)).status,403);
      role='admin';
    }
    if ('password' in payload) {
      assert.equal((await call('POST',{...payload,password:'short'})).status,400);
      assert.equal((await call('POST',{...payload,password:'x'.repeat(129)})).status,400);
    }
    const result=await call('POST',payload);
    assert.ok(result.ok,`Expected successful ${name}, got ${result.status} ${await result.text()}`);
    if ('password' in payload) assert.equal(savedPassword,secret);
  });
}
