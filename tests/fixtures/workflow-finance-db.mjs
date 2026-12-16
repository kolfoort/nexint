import assert from 'node:assert/strict';import fs from 'node:fs/promises';import {PGlite} from '@electric-sql/pglite';
const id=n=>'00000000-0000-0000-0000-'+String(n).padStart(12,'0');const [owner,legal,finance,sales,client,other,legacy,newUser]=[1,2,3,4,5,6,7,8].map(id);
const db=new PGlite();await db.exec(`create role anon;create role authenticated;create role service_role;create schema auth;create schema portal_private;
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('test.uid',true),'')::uuid$$;
create function auth.role() returns text language sql stable as $$select current_setting('test.role',true)$$;
create function auth.jwt() returns jsonb language sql stable as $$select jsonb_build_object('aal',coalesce(current_setting('test.aal',true),'aal2'))$$;
create table auth.users(id uuid primary key,email text,raw_user_meta_data jsonb default '{}');create table auth.mfa_factors(user_id uuid,status text);
create table public.portal_members(user_id uuid primary key,email text,active boolean,is_admin boolean);
insert into public.portal_members values('${owner}','owner@nexint.eu',true,true),('${legal}','legal@nexint.eu',true,false),('${finance}','finance@nexint.eu',true,false),('${sales}','sales@nexint.eu',true,false),('${client}','buyer@example.invalid',true,false),('${other}','other@example.invalid',true,false),('${legacy}','legacy@nexint.eu',true,true);
create table public.portal_companies(id uuid primary key,details jsonb,access_state text);create table public.portal_company_members(user_id uuid,company_id uuid);
create table portal_private.mfa_policy(singleton boolean primary key,enforce_admin boolean);insert into portal_private.mfa_policy values(true,true);
create function portal_private.session_mfa_allowed() returns boolean language sql stable as $$select true$$;
create function portal_private.is_active_before_mfa() returns boolean language sql stable security definer as $$select exists(select 1 from public.portal_members where user_id=auth.uid() and active)$$;
create function portal_private.is_active() returns boolean language sql stable security definer as $$select portal_private.is_active_before_mfa()$$;
create function portal_private.is_admin() returns boolean language sql stable security definer as $$select exists(select 1 from public.portal_members where user_id=auth.uid() and active and is_admin) and portal_private.session_mfa_allowed()$$;
create table public.portal_quote_requests(id uuid primary key,recipient uuid,reference text,status text,revision integer,transaction jsonb,created_at timestamptz default now(),updated_at timestamptz default now());
create table public.spa_agreements(id uuid primary key,recipient uuid,transaction_code text,status text,data jsonb);create table public.fco_agreements(like public.spa_agreements);create table public.jv_agreements(like public.spa_agreements);create table public.commission_agreements(like public.spa_agreements);alter table public.commission_agreements add client_user_id uuid;
insert into auth.mfa_factors values('${owner}','verified'),('${legacy}','verified');
grant usage on schema auth,portal_private to authenticated;
select set_config('test.uid','${owner}',false);select set_config('test.role','authenticated',false);select set_config('test.aal','aal2',false);
`);
await db.exec(await fs.readFile(new URL('../../supabase/migrations/20261205110000_escrow_sandbox.sql',import.meta.url),'utf8'));
await db.exec(await fs.readFile(new URL('../../supabase/migrations/20261205130000_staff_accounts.sql',import.meta.url),'utf8'));
const as=async user=>db.query("select set_config('test.uid',$1,false)",[user]);
const call=async(name,args=[])=>{const placeholders=args.map((_,n)=>'$'+(n+1)).join(',');return (await db.query(`select public.${name}(${placeholders}) value`,args)).rows[0].value};

await db.exec(await fs.readFile(new URL('../../supabase/migrations/20261205160000_finance_concepts.sql',import.meta.url),'utf8'));
await call('set_staff_role',[finance,0,'Finance','finance',true,true]);await call('assign_staff_client',[finance,client,true]);await db.query("insert into auth.mfa_factors values($1,'verified')",[finance]);

// The base quote fixture is empty; expose its normal read endpoint to the browser.
await db.exec('grant select on portal_quote_requests to authenticated');
export {db,owner,finance,client,as,call};
