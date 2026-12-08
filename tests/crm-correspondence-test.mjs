import {PGlite} from '@electric-sql/pglite';import assert from 'node:assert/strict';import fs from 'node:fs/promises';import * as core from '../inbox-core.js';
const base=(await fs.readFile('tests/inbox-mailboxes-test.mjs','utf8')).replace(/^import .*$/gm,'').replace('await db.close();','');
const extra=`
await db.exec('reset role');
await db.exec("alter table public.portal_companies add column details jsonb default '{}';create table public.portal_crm_items(company_id uuid,kind text,data jsonb,archived boolean default false);create function portal_private.crm_company_allowed(p uuid) returns boolean language sql stable security definer as $$select portal_private.crm_internal() and exists(select 1 from public.portal_companies where id=p)$$;");
const companyId='00000000-0000-0000-0000-000000000088';await db.query("insert into public.portal_companies(id,details) values($1,$2)",[companyId,{B_EMAIL:'buyer@example.invalid'}]);
await db.exec(await fs.readFile('supabase/migrations/20261208160000_crm_correspondence.sql','utf8'));
for(const address of ['info@nexint.eu','jpk@nexint.eu'])await db.query("insert into public.portal_inbox_outbox(message_id,approved_revision,approved_by,payload,digest,state,smtp_message_id,sent_at) values($1,999,$2,$3,'fixture','sent',$4,now())",[ids[address],actorFor(address),{from:address,to:'buyer@example.invalid',subject:'Reply',body:'Approved customer reply',cc:[],bcc:['secret@example.invalid']},'<sent-'+address+'>']);
function actorFor(address){return address==='info@nexint.eu'?owner:jp}
await user(owner);let result=await rpc('crm_correspondence',[companyId,0]);assert.ok(result.events.some(e=>e.direction==='incoming'));assert.ok(result.events.some(e=>e.direction==='outgoing'));assert.ok(result.events.every(e=>e.mailbox==='info@nexint.eu'));assert.ok(!JSON.stringify(result).includes('secret@example.invalid'));assert.ok(!JSON.stringify(result).includes('signature_png'));
await user(jp);result=await rpc('crm_correspondence',[companyId,0]);assert.ok(result.events.length>=2);assert.ok(result.events.every(e=>e.mailbox==='jpk@nexint.eu'));assert.ok(!JSON.stringify(result).includes('jp@kolfoort.com'));
await user(other);assert.equal((await rpc('crm_correspondence',[companyId,0])).events.length,0);
await user(sales);assert.equal((await rpc('crm_correspondence',[companyId,0])).events.length,0);
await db.exec('reset role');await db.query('update public.portal_inbox_messages set assigned_to=$1 where id=$2',[sales,ids['info@nexint.eu']]);await user(sales);assert.ok((await rpc('crm_correspondence',[companyId,0])).events.every(e=>e.mailbox==='info@nexint.eu'));
await user(client);await denies(()=>rpc('crm_correspondence',[companyId,0]));await user(owner,'aal1');await denies(()=>rpc('crm_correspondence',[companyId,0]));await user(null,'aal1','anon');await denies(()=>rpc('crm_correspondence',[companyId,0]));await user(owner);await denies(()=>rpc('crm_correspondence',['00000000-0000-0000-0000-000000000089',0]));await denies(()=>rpc('crm_correspondence',[companyId,-1]));
await db.exec('reset role');await db.query('update public.portal_companies set details=$1 where id=$2',[{B_EMAIL:'other@same-domain.invalid'},companyId]);await user(owner);assert.equal((await rpc('crm_correspondence',[companyId,0])).events.length,0);
await db.close();console.log('PASS CRM correspondence: exact address/dossier matching, received and frozen sent rows, company+mailbox/MFA isolation, assigned staff only, no BCC or private mailbox, no domain guessing.');
`;
await new (Object.getPrototypeOf(async function(){}).constructor)('PGlite','assert','fs',...Object.keys(core),base+extra)(PGlite,assert,fs,...Object.values(core));
