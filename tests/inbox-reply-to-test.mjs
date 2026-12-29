import {JSDOM} from 'jsdom';import {readFile} from 'node:fs/promises';import assert from 'node:assert/strict';import * as core from '../inbox-core.js';
const dom=new JSDOM('<div id="root"></div>',{url:'https://nexint.eu/workspace.html#crm/inbox',runScripts:'outside-only'}),w=dom.window;
Object.assign(w,core,{e:core.inboxEscape,t:k=>k,inboxStatus:k=>k,startInboxAutoRefresh:()=>{},decorateInbox(root){if(root.querySelector('.inbox-detail')&&!root.querySelector('[data-inbox=answer]')){const b=w.document.createElement('button');b.dataset.inbox='answer';root.append(b);}},revealInbox(){},mountInboxContacts(){},mountInboxEditor(){},mountInboxDesk:async()=>{},mountInboxAnalysis:async()=>{},mountInboxTranslation(){},mountInboxRewrite(){},protectForm(){},inboxForwardedParty:()=>null,inboxOriginalDocument:()=>'',renderDraftReview:()=>'',inboxPreflight:()=>[]});
const row={id:'fixture',mailbox:'ted.pikramenos@nexint.eu',sender:'marketing@example.invalid',reply_to:'answer@other.invalid',subject:'Reply header',body:'Hello',status:'new',revision:0,received_at:'2026-12-29T10:00:00Z',flags:['different_reply_to'],in_server_inbox:true,received_to:['ted.pikramenos@nexint.eu'],received_cc:['legal@nexint.eu']};let composeArgs;
const clone=x=>JSON.parse(JSON.stringify(x));
const db={auth:{getSession:async()=>({data:{session:{access_token:'fixture'}}})},functions:{invoke:async(name,req)=>({data:req.body.action==='health'?{mail_configured:true,send_enabled:false,ai_configured:false}:{}})},rpc:async(name,args)=>{
if(name==='inbox_mailboxes')return{data:[{address:row.mailbox,owner:true}]};if(name==='inbox_mailbox_state')return{data:{owner:true,settings:{sync_enabled:true},messages:[clone(row)],staff:[]}};
if(name==='inbox_search')return{data:{messages:[clone(row)]}};if(name==='inbox_read_states')return{data:{}};if(name==='inbox_sent_status')return{data:{}};
if(name==='inbox_message')return{data:{message:clone(row),history:[],attachments:[],outbox:[]}};
if(name==='inbox_compose'){composeArgs=args;return{error:Error('Stop after capturing composition; no record written')}};return{data:null}}};
w.eval((await readFile('inbox-workspace.js','utf8')).replace(/^import .*$/gm,'').replace(/export /g,'')+'\nwindow.mountInbox=mountInbox');
const root=w.document.getElementById('root'),tick=()=>new Promise(r=>setTimeout(r,60));
await w.mountInbox(root,{db,member:{user_id:'fixture'},notice(){}});root.querySelector('[data-message]').click();await tick();
assert.equal(root.querySelector('[name=to]').value,'answer@other.invalid');
assert.deepEqual(core.inboxReplyAll({...row,received_cc:['answer@other.invalid','legal@nexint.eu']}).cc,['legal@nexint.eu']);assert.equal(core.inboxReplyAll({...row,reply_to:null}).to,row.sender);
row.draft_to='chosen@example.invalid';root.querySelector('[data-message]').click();await tick();assert.equal(root.querySelector('[name=to]').value,'chosen@example.invalid');
row.status='sent';root.querySelector('[data-message]').click();await tick();root.querySelector('[data-inbox=answer]').click();await tick();assert.equal(composeArgs.p_to,'answer@other.invalid');
row.flags=['outgoing_draft'];root.querySelector('[data-message]').click();await tick();root.querySelector('[data-inbox=answer]').click();await tick();assert.equal(composeArgs.p_to,'chosen@example.invalid');
w.close();console.log('PASS actual Ted mailbox UI: Reply-To default, CC deduplication, From fallback, saved choice preserved, sent incoming reply, outgoing composition preserved; no send.');
