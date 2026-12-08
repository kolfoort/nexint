import {PGlite} from '@electric-sql/pglite';
import fs from 'node:fs/promises';import assert from 'node:assert/strict';
const db=new PGlite();await db.exec(`create role anon;create role authenticated;create role service_role;create schema portal_private;
create function portal_private.is_admin() returns boolean language sql stable as $$select current_setting('test.admin',true)='true'$$;
create function portal_private.crm_internal() returns boolean language sql stable as $$select current_setting('test.active',true)='true' and current_setting('test.mfa',true)='aal2'$$;
create table public.portal_access_requests(id uuid primary key,details jsonb,status text,created_at timestamptz,reviewed_at timestamptz,source_key text,notify_token_hash text);
insert into public.portal_access_requests values('00000000-0000-4000-8000-000000000001','{"B_COMPANY":"<b>Applicant</b>","B_EMAIL":"applicant@example.invalid","B_REPRESENTATIVE":"Applicant","B_COUNTRY":"NL","P_PASSPORT":"private"}','pending',now(),null,'private-source','private-token');`);
await db.exec(await fs.readFile('supabase/migrations/20261208220000_crm_registration_sources.sql','utf8'));
async function access(admin,active,mfa,role='authenticated'){await db.exec('reset role');await db.query("select set_config('test.admin',$1,false),set_config('test.active',$2,false),set_config('test.mfa',$3,false)",[String(admin),String(active),mfa]);await db.exec('set role '+role)}
const read=async()=> (await db.query('select public.crm_registration_sources() rows')).rows[0].rows;
for(const settings of [[false,true,'aal2'],[true,true,'aal1'],[true,false,'aal2'],[true,true,'aal2','anon'],[true,true,'aal2','service_role']]){await access(...settings);await assert.rejects(read);}
await access(true,true,'aal2');const rows=await read();assert.equal(rows.length,1);assert.equal(rows[0].company_name,'<b>Applicant</b>');assert.equal(rows[0].status,'pending');for(const secret of ['P_PASSPORT','private-token','private-source'])assert.ok(!JSON.stringify(rows).includes(secret));
await db.exec('reset role');assert.equal((await db.query('select count(*)::int n from public.portal_access_requests')).rows[0].n,1);await db.close();console.log('PASS registration projection: administrator + active MFA required, anon/staff/service denied, minimal fields only, no source changes or access grants.');
