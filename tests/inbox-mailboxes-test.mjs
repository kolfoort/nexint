import {PGlite} from '@electric-sql/pglite';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import {inboxMail,inboxAIRequest,parseInboxAI,intakeFlags,inboxRewriteRequest,parseInboxRewrite,inboxAddresses,inboxReplyAll,inboxEnvelope,inboxWithoutBcc,inboxBodyHTML,inboxTranslationRequest,parseInboxTranslation} from '../inbox-core.js';
const db=new PGlite(),owner='1df95ca6-aae3-495b-831d-4fec872e0ba9',other='00000000-0000-0000-0000-000000000002',sales='00000000-0000-0000-0000-000000000003',client='00000000-0000-0000-0000-000000000004';
await db.exec(`create role anon;create role authenticated;create role service_role;create schema auth;create schema portal_private;
create function auth.uid() returns uuid language sql stable as $$select nullif(current_setting('test.uid',true),'')::uuid$$;
create table public.portal_members(user_id uuid primary key,email text,active boolean,is_admin boolean,is_staff boolean);
create table public.portal_staff(user_id uuid primary key,display_name text,role text,active boolean);
create table public.portal_companies(id uuid primary key);
create function portal_private.session_mfa_allowed() returns boolean language sql stable as $$select coalesce(current_setting('test.aal',true)='aal2',false)$$;
create function portal_private.is_active() returns boolean language sql stable security definer as $$select exists(select 1 from public.portal_members where user_id=auth.uid() and active)$$;
create function portal_private.is_admin() returns boolean language sql stable security definer as $$select exists(select 1 from public.portal_members where user_id=auth.uid() and active and is_admin)$$;
create function portal_private.crm_internal() returns boolean language sql stable security definer as $$select portal_private.is_active() and portal_private.session_mfa_allowed() and exists(select 1 from public.portal_members where user_id=auth.uid() and (is_admin or is_staff))$$;
insert into public.portal_members values('${owner}','info@nexint.eu',true,true,false),('${other}','other@example.invalid',true,true,false),('${sales}','sales@example.invalid',true,false,true),('${client}','client@example.invalid',true,false,false);
insert into public.portal_staff values('${sales}','Trader','sales_operations',true);`);
await db.exec(await fs.readFile('supabase/migrations/20261205233000_inbox.sql','utf8'));
await db.exec(await fs.readFile('supabase/migrations/20261205235000_inbox_internal_notifications.sql','utf8'));
await db.exec(await fs.readFile('supabase/migrations/20261205235500_inbox_rewrite.sql','utf8'));
await db.exec(await fs.readFile('supabase/migrations/20261205235700_inbox_new_instruction.sql','utf8'));
await db.exec(await fs.readFile('supabase/migrations/20261205235900_inbox_template_without_review_footer.sql','utf8'));
await db.exec(await fs.readFile('supabase/migrations/20261206002500_inbox_recipients.sql','utf8'));
await db.exec(await fs.readFile('supabase/migrations/20261206004000_inbox_salutation_style.sql','utf8'));
const guardMigration=await fs.readFile('supabase/migrations/20261205233500_inbox_checkpoint_guard.sql','utf8');await db.exec(guardMigration);assert.equal((guardMigration.match(/where id=true/g)||[]).length,2);
async function user(id,aal='aal2',role='authenticated'){await db.exec('reset role');await db.query("select set_config('test.uid',$1,false),set_config('test.aal',$2,false)",[id||'',aal]);await db.exec('set role '+role)}
async function rpc(name,args=[]){return (await db.query('select to_jsonb(public.'+name+'('+args.map((_,i)=>'$'+(i+1)).join(',')+')) v',args)).rows[0].v}
const denies=fn=>assert.rejects(fn);

await db.exec('reset role');
await db.exec(await fs.readFile('supabase/migrations/20261206003500_inbox_default_cc.sql','utf8'));
await db.exec(await fs.readFile('supabase/migrations/20261206010500_inbox_translations.sql','utf8'));
await db.exec(await fs.readFile('supabase/migrations/20261206013000_owned_mailboxes.sql','utf8'));
await db.exec("create table public.commission_assets(name text primary key,png_base64 text);insert into public.commission_assets values('signature','iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLbtAAAAABJRU5ErkJggg==')");
await db.exec(await fs.readFile('supabase/migrations/20261206013100_mailbox_brand_template.sql','utf8'));
const jp='00000000-0000-0000-0000-000000000005';
await db.exec(`insert into public.portal_members values('${jp}','jpk@nexint.eu',true,true,true);update public.portal_inbox_mailboxes set owner_user_id='${jp}' where address in('jpk@nexint.eu','jp@kolfoort.com')`);
await user(owner);assert.deepEqual((await rpc('inbox_mailboxes')).map(b=>b.address),['info@nexint.eu']);
await denies(()=>rpc('inbox_mailbox_context',['jp@kolfoort.com']));
await denies(()=>rpc('inbox_mailbox_signature',['jp@kolfoort.com']));await denies(()=>rpc('inbox_mailbox_state',['jp@kolfoort.com']));await denies(()=>rpc('inbox_mailbox_configure',['jp@kolfoort.com',true,true,true]));
await user(jp);assert.deepEqual((await rpc('inbox_mailboxes')).map(b=>b.address),['jp@kolfoort.com','jpk@nexint.eu']);await denies(()=>rpc('inbox_state'));await denies(()=>rpc('inbox_mailbox_state',['info@nexint.eu']));
for(const address of ['jp@kolfoort.com','jpk@nexint.eu'])await rpc('inbox_mailbox_configure',[address,true,false,true]);
await user(owner);await rpc('inbox_configure',[true,false,true]);
await user(null,'aal1','service_role');
const ids={};for(const address of ['info@nexint.eu','jpk@nexint.eu','jp@kolfoort.com']){
 const args=[address,'same-validity',42,'buyer@example.invalid','Buyer',null,'Fixture','Dear JP, signed Buyer.','<test@example.invalid>',new Date().toISOString(),[]];
 ids[address]=await rpc('inbox_import_mailbox',args);assert.equal(await rpc('inbox_import_mailbox',args),ids[address]);
 await rpc('inbox_store_recipients',[ids[address],[address],[address,'copy@example.invalid']]);
 await rpc('inbox_mailbox_checkpoint',[address,'same-validity',42]);
}
assert.equal(new Set(Object.values(ids)).size,3);
for(const address of Object.keys(ids))assert.deepEqual(await rpc('inbox_mailbox_ai_candidates',[address]),[ids[address]]);
for(const [who,allowed] of [[owner,['info@nexint.eu']],[jp,['jp@kolfoort.com','jpk@nexint.eu']],[other,[]],[sales,[]],[client,[]]]){
 await user(who);
 for(const address of Object.keys(ids)){
  const id=ids[address];if(allowed.includes(address)){assert.equal((await rpc('inbox_message',[id])).message.mailbox,address);continue}
  await denies(()=>rpc('inbox_message',[id]));await denies(()=>rpc('inbox_save_reply',[id,2,'buyer@example.invalid',[],[],'Reply','Text','en',null]));await denies(()=>rpc('inbox_approve_send',[id,2,true]));await denies(()=>rpc('inbox_rewrite_versions',[id]));await denies(()=>rpc('inbox_prepare_translation',[id,'source','nl',null,false]));
 }
 await denies(()=>db.query('select * from public.portal_inbox_mailboxes'));
}
// Even a mistaken assignment must not expose a personal dossier to staff.
await db.exec('reset role');await db.query('update public.portal_inbox_messages set assigned_to=$1 where id=$2',[sales,ids['jp@kolfoort.com']]);await user(sales);await denies(()=>rpc('inbox_message',[ids['jp@kolfoort.com']]));
await user(jp,'aal1');await denies(()=>rpc('inbox_mailboxes'));await denies(()=>rpc('inbox_message',[ids['jp@kolfoort.com']]));
await user(jp);const id=ids['jp@kolfoort.com'];const current=(await rpc('inbox_message',[id])).message;
assert.deepEqual(current.draft_cc,['copy@example.invalid']);
await denies(()=>rpc('inbox_save_reply',[id,current.revision,'buyer@example.invalid',[],[],'Reply','Hello Buyer,','en',sales]));
const revision=await rpc('inbox_save_reply',[id,current.revision,'buyer@example.invalid',['jp@kolfoort.com','copy@example.invalid'],['jp@kolfoort.com'],'Reply','Dear Buyer,\nThank you.','en',null]);
assert.deepEqual((await rpc('inbox_message',[id])).message.draft_cc,['copy@example.invalid']);await denies(()=>rpc('inbox_approve_send',[id,revision,true]));
await rpc('inbox_mailbox_configure',['jp@kolfoort.com',true,true,true]);const job=await rpc('inbox_approve_send',[id,revision,true]);await denies(()=>rpc('inbox_approve_send',[id,revision,true]));
await user(null,'aal1','service_role');await denies(()=>rpc('inbox_claim_send',[job.id,owner]));const frozen=await rpc('inbox_claim_send',[job.id,jp]);assert.equal(frozen.payload.from,'jp@kolfoort.com');assert.equal(frozen.payload.brand,'kolfoort');assert.equal(frozen.payload.template_version,6);assert.ok(frozen.smtp_message_id.endsWith('@kolfoort.com>'));
await db.exec('reset role');await db.exec("insert into portal_private.inbox_worker_tokens(token_hash,expires_at,mailbox) values(encode(sha256(convert_to('personal-token','UTF8')),'hex'),now()+interval '1 minute','jp@kolfoort.com')");await user(null,'aal1','service_role');assert.equal(await rpc('inbox_claim_mailbox_worker',['personal-token','info@nexint.eu']),false);assert.equal(await rpc('inbox_claim_mailbox_worker',['personal-token','jp@kolfoort.com']),true);assert.equal(await rpc('inbox_claim_mailbox_worker',['personal-token','jp@kolfoort.com']),false);
const kolfoort=inboxMail(frozen.payload);assert.ok(kolfoort.html.includes('cid:jp-handwritten@kolfoort.com'));assert.ok(inboxMail(frozen.payload,{preview:true}).html.includes('data:image/png;base64,'));assert.ok(kolfoort.html.includes('width="160" height="53"'));assert.ok(kolfoort.html.includes('kolfoort-signature-logo.png'));assert.ok(kolfoort.html.includes('F26522')||kolfoort.html.includes('f26522'));assert.ok(kolfoort.text.includes('jp@kolfoort.com'));assert.ok(!kolfoort.text.includes('Herengracht'));assert.ok(kolfoort.text.includes('CONFIDENTIALITY'));assert.ok(kolfoort.html.includes('font-weight:700'));
assert.throws(()=>inboxMail({...frozen.payload,brand:'nexora'}));assert.throws(()=>inboxMail({...frozen.payload,template_version:5}));
const nexora=inboxMail({...frozen.payload,from:'jpk@nexint.eu',brand:'nexora'});assert.ok(nexora.text.includes('Jan Peter Kolfoort'));assert.ok(!nexora.text.includes('NEXA'));assert.ok(nexora.text.includes('jpk@nexint.eu'));assert.ok(nexora.html.includes('#002040'));assert.ok(!nexora.html.includes('kolfoort-signature-logo'));
console.log('PASS owned mailboxes: owner-only/MFA, info/personal/admin/staff/client isolation, raw-table denial, scoped UID/checkpoint/candidates, self CC exclusion, no personal sharing, explicit frozen sender/brand approval, scoped one-use workers, legacy templates and distinct signatures. No email sent.');
await db.exec('reset role');await db.exec(await fs.readFile('supabase/migrations/20261206020500_remove_inbox_ai_daily_limits.sql','utf8'));
await db.query("insert into portal_private.inbox_events(actor,event) select $1::uuid,e from generate_series(1,100),unnest(array['ai_draft_started','ai_rewrite_started','private_translation_started']) e",[jp]);
await user(jp);const manual=ids['jpk@nexint.eu'],manualMessage=(await rpc('inbox_message',[manual])).message;
const working={to:'buyer@example.invalid',subject:'Reply',body:'Current text',language:'en',assigned:null,cc:[],bcc:[]};
assert.equal((await rpc('inbox_request_rewrite',['bbbbbbbb-0000-0000-0000-000000000001',manual,manualMessage.revision,'Make this more concise',working])).state,'queued');
assert.equal((await rpc('inbox_prepare_translation',[manual,'source','nl',null,false])).state,'claimed');
await user(null,'aal1','service_role');assert.ok((await rpc('inbox_claim_ai',[manual])).ai_lease);
console.log('PASS quota regression: 100 prior auto-draft/rewrite/translation events do not block owner actions; ownership, MFA and approval remain enforced.');
await db.exec('reset role');
await db.exec(await fs.readFile('supabase/migrations/20261206170000_inbox_workbench.sql','utf8'));
await user(jp);const deskid=ids['jpk@nexint.eu'];
assert.equal((await rpc('inbox_desk_get',[deskid])).desk.revision,0);
assert.equal(await rpc('inbox_desk_save',[deskid,0,'waiting','2027-01-01T10:00:00Z','Private note']),1);
await denies(()=>rpc('inbox_desk_save',[deskid,0,'done',null,'Overwrite']));
assert.equal((await rpc('inbox_search',['jpk@nexint.eu','Buyer','waiting',0])).messages.length,1);
assert.equal(await rpc('inbox_contact_save',['jpk@nexint.eu','buyer@example.invalid',0,{name:'Buyer',greeting:'Hi Buyer,',relationship:'Client',language:'en',style:'Warm'}]),1);
const composed=await rpc('inbox_compose',['jpk@nexint.eu','new@example.invalid','New draft','en',null,false]);
assert.equal((await rpc('inbox_message',[composed])).message.status,'draft');
assert.equal((await rpc('inbox_thread',[deskid])).length>=1,true);
await denies(()=>rpc('inbox_approve_send',[composed,1,true]));
const r2=await rpc('inbox_outgoing_file_add',[composed,1,'fixture.pdf','application/pdf',10,composed+'/outgoing/fixture/file.pdf','a'.repeat(64)]);assert.equal(r2,2);
await denies(()=>rpc('inbox_outgoing_file_add',[composed,1,'stale.pdf','application/pdf',10,composed+'/outgoing/stale/file.pdf','b'.repeat(64)]));
await rpc('inbox_save_reply',[composed,2,'new@example.invalid',[],[],'New draft','Hello, fixture only.','en',null]);
await rpc('inbox_mailbox_configure',['jpk@nexint.eu',true,true,true]);const approvedJob=await rpc('inbox_approve_send',[composed,3,true]);
const attachedId=(await rpc('inbox_desk_get',[composed])).files[0].id;await denies(()=>rpc('inbox_outgoing_file_remove',[composed,attachedId,4]));
await db.exec('reset role');const manifest=(await db.query('select payload from public.portal_inbox_outbox where id=$1',[approvedJob.id])).rows[0].payload.attachments;assert.equal(manifest.length,1);assert.equal(manifest[0].sha256,'a'.repeat(64));
await user(jp);await denies(()=>db.query('select * from public.portal_inbox_contacts'));await denies(()=>rpc('inbox_contact_context',[deskid]));
console.log('PASS attachment approval: exact manifest frozen with digest; stale uploads and mutation after approval rejected.');
await user(owner);for(const name of ['inbox_desk_get','inbox_thread'])await denies(()=>rpc(name,[deskid]));
await denies(()=>rpc('inbox_search',['jpk@nexint.eu','', 'all',0]));
await denies(()=>rpc('inbox_contact_save',['jpk@nexint.eu','buyer@example.invalid',1,{}]));
console.log('PASS workbench: private notes and contact isolation, optimistic edits, full search, draft-only compose and conversations.');

await db.exec('reset role');
await db.exec(await fs.readFile('supabase/migrations/20261208210000_inbox_presence.sql','utf8'));
await db.query("update public.portal_inbox_mailboxes set sync_enabled=true,uid_validity='presence-1' where address='jpk@nexint.eu'");
await db.query("update public.portal_inbox_messages set uid_validity='presence-1',imported_at=now()-interval '1 minute' where id=$1",[deskid]);
const beforePresence=(await db.query('select body,status,revision from public.portal_inbox_messages where id=$1',[deskid])).rows[0];
await user(jp);await denies(()=>rpc('inbox_reconcile_presence',['jpk@nexint.eu','presence-1',[],new Date().toISOString()]));
await user(null,'aal2','service_role');
await denies(()=>rpc('inbox_reconcile_presence',['jpk@nexint.eu','wrong-validity',[],new Date().toISOString()]));
await denies(()=>rpc('inbox_reconcile_presence',['jpk@nexint.eu','presence-1',null,new Date().toISOString()]));
await rpc('inbox_reconcile_presence',['jpk@nexint.eu','presence-1',[],new Date().toISOString()]);
await user(jp);
assert.ok(!(await rpc('inbox_search',['jpk@nexint.eu','','received',0])).messages.some(m=>m.id===deskid));
assert.ok((await rpc('inbox_search',['jpk@nexint.eu','','all',0])).messages.some(m=>m.id===deskid));
await db.exec('reset role');
assert.deepEqual((await db.query('select body,status,revision from public.portal_inbox_messages where id=$1',[deskid])).rows[0],beforePresence);
const presentUid=(await db.query('select imap_uid from public.portal_inbox_messages where id=$1',[deskid])).rows[0].imap_uid;
await user(null,'aal2','service_role');await rpc('inbox_reconcile_presence',['jpk@nexint.eu','presence-1',[Number(presentUid)],new Date().toISOString()]);
await user(jp);assert.ok((await rpc('inbox_search',['jpk@nexint.eu','','received',0])).messages.some(m=>m.id===deskid));
console.log('PASS presence reconciliation: restricted worker, complete snapshot required, removed mail leaves active inbox, audit/body retained and return to server inbox restores visibility.');

await db.close();
