import assert from 'node:assert/strict';
import {syncInboxSeen,setInboxSeen} from '../inbox-seen-sync.js';
let calls=[];const rpc=async(name,args)=>{calls.push({name,args});return 2};
await syncInboxSeen({client:{search:async(q,o)=>{assert.deepEqual(q,{seen:true,deleted:false});assert.deepEqual(o,{uid:true});return [2,3,99]}},mailbox:'owner@test',validity:'100',present:[1,2,3],rpc});
assert.deepEqual(calls[0].args.p_seen,[2,3]);assert.equal(calls[0].name,'inbox_reconcile_seen');
for(const bad of [false,null,undefined,[0],['2']]){calls=[];await assert.rejects(syncInboxSeen({client:{search:async()=>bad},mailbox:'owner@test',validity:'100',present:[1,2],rpc}));assert.equal(calls.length,0)}
calls=[];await syncInboxSeen({client:{search:async()=>[]},mailbox:'owner@test',validity:'100',present:[],rpc});assert.deepEqual(calls[0].args.p_seen,[]);
let changes=[],flags=new Set(),release=0;const message={imap_uid:2,uid_validity:'100',message_id:'<id@test>',flags:[],in_server_inbox:true};
const client={mailbox:{uidValidity:100n},connect:async()=>{},getMailboxLock:async()=>({release(){release++}}),logout:async()=>{},fetchOne:async(uid,q)=>({uid:2,envelope:{messageId:'<id@test>'},flags}),messageFlagsAdd:async(uid,f,o)=>{changes.push(['add',uid,f,o]);flags.add('\\Seen')},messageFlagsRemove:async(uid,f,o)=>{changes.push(['remove',uid,f,o]);flags.delete('\\Seen')}};
assert.equal((await setInboxSeen({makeClient:()=>client,message,read:true})).read,true);assert.equal(flags.has('\\Seen'),true);
await setInboxSeen({makeClient:()=>client,message,read:false});assert.equal(flags.size,0);assert.equal(changes.length,2);assert.equal(release,2);
for(const bad of [{...message,uid_validity:'101'},{...message,message_id:'<other@test>'},{...message,flags:['outgoing_draft']},{...message,in_server_inbox:false}]){await assert.rejects(setInboxSeen({makeClient:()=>client,message:bad,read:true}));assert.equal(changes.length,2)}
console.log('PASS: complete server snapshots, invalid search never reconciled, new arrival isolation, verified Seen writes, UIDVALIDITY/message identity guards, lock release.');
