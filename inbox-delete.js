function folderOf(boxes,kind){const special=kind==='trash'?'\\Trash':'\\Sent';const matches=boxes.filter(b=>b.specialUse===special);if(matches.length===1)return matches[0].path;if(matches.length>1)throw Error('Ambiguous mailbox folder');const re=kind==='trash'?/^(?:INBOX[./])?(?:Trash|Deleted Messages|Deleted Items|Prullenbak)$/i:/^(?:INBOX[./])?(?:Sent|Sent Messages|Sent Items|Verzonden)$/i;const named=boxes.filter(b=>re.test(b.path));if(named.length!==1)throw Error('Mailbox folder unavailable');return named[0].path;}
export async function moveMailboxItem({makeClient,source,restore=false,trashFolder=null}){
 const client=makeClient();let lock,attempted=false;try{await client.connect();const boxes=await client.list();const trash=folderOf(boxes,'trash');const from=restore?trashFolder||trash:source.folder||(source.sent?folderOf(boxes,'sent'):'INBOX');const to=restore?(source.folder||(source.sent?folderOf(boxes,'sent'):'INBOX')):trash;if(from===to)throw Error('Source and target are identical');
 lock=await client.getMailboxLock(from,{readOnly:false});let uid=Number(source.imap_uid);if(source.uid_validity&&String(client.mailbox.uidValidity)!==String(source.uid_validity))throw Error('Mailbox identity changed');
 if(!Number.isSafeInteger(uid)||uid<1){if(!source.message_id||/[\r\n]/.test(source.message_id))throw Error('Message identity missing');const found=await client.search({header:{'Message-ID':source.message_id}},{uid:true});if(!Array.isArray(found)||found.length!==1)throw Error('Message is not uniquely identifiable');uid=found[0];}
 const item=await client.fetchOne(String(uid),{uid:true,envelope:true},{uid:true});if(!item)throw Error('Message no longer available');if(source.message_id&&item.envelope?.messageId!==source.message_id)throw Error('Message identity changed');
 if(!client.capabilities.has('MOVE')||!client.capabilities.has('UIDPLUS'))throw Error('Safe mailbox move not supported');attempted=true;const moved=await client.messageMove(String(uid),to,{uid:true});const targetUid=moved?.uidMap?.get(uid);if(!Number.isSafeInteger(Number(targetUid))||!moved.uidValidity)throw Error('Move result needs reconciliation');return{outcome:'moved',uid:Number(targetUid),validity:String(moved.uidValidity),folder:to};
 }catch(error){return{outcome:attempted?'uncertain':'not_moved'};}finally{lock?.release();try{await client.logout()}catch{client.close?.()}}
}
export async function inboxDeleteAction({action,body,mailbox,caller,service,makeClient,checked,listTrash}){
 if(body.confirm!==true)throw Error('Confirm mailbox move');
 if(action==='trash-delete'){
 const original=checked(await caller.rpc('inbox_message',{p_id:body.id}));if(original?.message?.mailbox!==mailbox)throw Error('Mailbox mismatch');
 const plan=checked(await caller.rpc('inbox_trash_prepare',{p_id:body.id,p_sent_id:body.sent_id||null,p_draft:body.draft===true}));if(plan.mailbox!==mailbox)throw Error('Mailbox mismatch');if(plan.done)return{moved:true};
 const result=await moveMailboxItem({makeClient,source:plan.source});checked(await service.rpc('inbox_trash_finish',{p_entry:plan.id,p_token:plan.token,p_result:result,p_restore:false}));if(result.outcome!=='moved')throw Error('Mailbox move not confirmed');return{moved:true};
 }
 if(action==='trash-restore'){
 let plan=null;if(body.entry_id){plan=checked(await caller.rpc('inbox_trash_restore_prepare',{p_mailbox:mailbox,p_entry:body.entry_id}));if(plan.done)return{restored:true,kind:plan.kind};}
 const source=plan?{...plan.source,imap_uid:plan.trash_uid,uid_validity:plan.trash_validity}:{imap_uid:Number(body.uid),uid_validity:String(body.validity),message_id:body.message_id||null,folder:'INBOX'};
 // The source is Trash; the restore destination remains the original folder.
 const result=await moveMailboxItem({makeClient,source,restore:true,trashFolder:plan?.trash_folder});
 if(plan)checked(await service.rpc('inbox_trash_finish',{p_entry:plan.id,p_token:plan.token,p_result:result,p_restore:true}));if(result.outcome!=='moved')throw Error('Mailbox restore not confirmed');return{restored:true,kind:plan?.kind||'mail'};
 }
 throw Error('Unsupported mailbox action');
}
export function mergeDeletedItems(server,items,{query='',offset=0,since=null,until=null,files=false}={}){
 const q=String(query).toLowerCase();const drafts=items.filter(x=>x.kind==='draft').map(x=>x.message).filter(m=>(!q||[m.subject,m.sender,m.body].join(' ').toLowerCase().includes(q))&&(!since||new Date(m.received_at)>=new Date(since))&&(!until||new Date(m.received_at)<new Date(until))&&!files);
 const real=server.messages.map(m=>{const managed=items.find(x=>x.kind!=='draft'&&String(x.uid)===String(m.uid)&&String(x.uid_validity)===String(m.uid_validity));return managed?{...m,entry_id:managed.entry_id}:m;});return{...server,messages:[...real,...drafts].sort((a,b)=>new Date(b.received_at)-new Date(a.received_at)).slice(offset,offset+51)};
}

export async function listDeletedMailbox({listTrash,makeClient,caller,checked,mailbox,body}){
const offset=Math.max(0,Number(body.offset)||0);if(offset>5000)throw Error('Narrow the search to continue');
const items=checked(await caller.rpc('inbox_trash_items',{p_mailbox:mailbox}));let messages=[],server;
for(let page=0;page<=offset+50;page+=50){server=await listTrash({makeClient,query:body.query,offset:page,since:body.since,until:body.until,files:body.files===true});messages.push(...server.messages.slice(0,page>=offset?51:50));if(page>=offset||server.messages.length<=50)break;}
return mergeDeletedItems({...server,messages},items,{query:body.query,offset,since:body.since,until:body.until,files:body.files===true});
}
