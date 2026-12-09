import { readdir, readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';
import { pgcrypto } from '@electric-sql/pglite/contrib/pgcrypto';

// In-memory fixture for Supabase-owned objects referenced by HMS migrations.
const db = await PGlite.create({ extensions: { pgcrypto } });
try {
  await db.exec(`
    create role anon; create role authenticated; create role service_role;
    create schema extensions; create schema auth; create schema storage;
    create table auth.users(id uuid primary key);
    create function auth.uid() returns uuid language sql stable as $$
      select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
    create table storage.buckets(id text primary key,name text,public boolean,file_size_limit bigint,allowed_mime_types text[]);
    create table storage.objects(id uuid primary key,bucket_id text,name text);
    grant usage on schema public,auth to anon,authenticated;
    alter default privileges in schema public grant all on tables to authenticated;
    alter default privileges in schema public grant usage on sequences to authenticated;
  `);
  for (const [folder, pattern] of [
    ['supabase/migrations', /^\d+_.+\.sql$/],
    ['guide/implement', /_test\.sql$/],
  ]) {
    const directory = new URL(`../${folder}/`, import.meta.url);
    for (const file of (await readdir(directory)).filter(name => pattern.test(name)).sort()) {
      try {
        await db.exec(await readFile(new URL(file, directory), 'utf8'));
        console.log(`PASS ${file}`);
      } catch (error) {
        throw new Error(`${file}: ${error.message}\n${error.where ?? ''}`);
      }
    }
  }
  // Plan each guide diagnostic against the migrated catalog, including the
  // XML-based row counter. Data-quality checks on real rows belong to staging.
  const guide = await readFile(new URL('../guide/11_DIAGNOSTIC_SQL.txt', import.meta.url), 'utf8');
  const diagnostics = guide.match(/^SELECT\b[^;]*;/gim) ?? [];
  if (!diagnostics.length) throw Error('No diagnostic SELECT statements found');
  for (const query of diagnostics) await db.query('explain ' + query);
  console.log(`PASS ${diagnostics.length} diagnostic queries planned`);
} finally {
  await db.close();
}
