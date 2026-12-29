import {PGlite} from '@electric-sql/pglite';import fs from 'node:fs/promises';import assert from 'node:assert/strict';
const db=new PGlite(),id='00000000-0000-4000-8000-000000000001',lease='00000000-0000-4000-8000-000000000002';
await db.exec(`create schema portal_private;create table public.portal_inbox_messages(id uuid,status text,revision integer,ai_lease uuid,sender text,reply_to text,draft_to text,source_language text,category text,summary text,draft_subject text,draft_body text,draft_language text,ai_assisted boolean,updated_at timestamptz);create table portal_private.inbox_events(message_id uuid,event text);`);
const base=await fs.readFile('supabase/migrations/20261206010500_inbox_translations.sql','utf8');await db.exec(base.slice(base.indexOf('create or replace function public.inbox_finish_ai')));
await db.exec(await fs.readFile('supabase/migrations/20261229190000_inbox_reply_to_default.sql','utf8'));
const result={language:'en',category:'general',summary:'Fixture',subject:'Reply',body:'Hello'};
for(const reply of ['answer@other.invalid',null,'']){
 await db.query('delete from portal_inbox_messages');await db.query("insert into portal_inbox_messages(id,status,revision,ai_lease,sender,reply_to) values($1,'new',2,$2,'sender@example.invalid',$3)",[id,lease,reply]);
 await db.query('select inbox_finish_ai($1,$2,2,$3)',[id,lease,result]);const row=(await db.query('select * from portal_inbox_messages')).rows[0];assert.equal(row.draft_to,reply||'sender@example.invalid');assert.equal(row.status,'draft');assert.equal(row.revision,3);assert.equal(row.ai_lease,null);
 await assert.rejects(db.query('select inbox_finish_ai($1,$2,2,$3)',[id,lease,result]));assert.equal((await db.query('select draft_to from portal_inbox_messages')).rows[0].draft_to,row.draft_to);
}
await db.close();console.log('PASS SQL actual AI finalizer: Reply-To and blank/absent fallback; revision/lease guards retained; existing draft not rewritten.');
