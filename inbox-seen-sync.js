// Read server flags only. Never STORE flags or infer read state from message age.
export async function syncInboxSeen({client,mailbox,validity,present,rpc,now=()=>new Date().toISOString()}){
 const valid=xs=>Array.isArray(xs)&&xs.length<=200000&&xs.every(n=>Number.isSafeInteger(n)&&n>0);
 if(!valid(present))throw Error('Complete INBOX snapshot required');
 const snapshotAt=now();
 const seen=await client.search({seen:true,deleted:false},{uid:true});
 if(!valid(seen))throw Error('Complete seen snapshot required');
 const uids=[...new Set(present)],available=new Set(uids);
 // New arrivals after the presence search belong to the next complete snapshot.
 const seenUids=[...new Set(seen)].filter(uid=>available.has(uid));
 return await rpc('inbox_reconcile_seen',{p_mailbox:mailbox,p_validity:String(validity),p_uids:uids,p_seen:seenUids,p_snapshot_at:snapshotAt});
}

export async function setInboxSeen({makeClient,message,read}){
 if(typeof read!=='boolean'||!Number.isSafeInteger(Number(message.imap_uid))||Number(message.imap_uid)<1||!message.uid_validity||message.in_server_inbox===false||message.flags?.some(f=>['outgoing_draft','external_sent'].includes(f)))throw Error('Received INBOX message required');
 const client=makeClient();let lock;
 try{
  await client.connect();lock=await client.getMailboxLock('INBOX');
  if(String(client.mailbox.uidValidity)!==String(message.uid_validity))throw Error('Mailbox identity changed; synchronize first');
  const uid=Number(message.imap_uid),item=await client.fetchOne(String(uid),{uid:true,envelope:true},{uid:true});
  if(!item||Number(item.uid)!==uid||message.message_id&&item.envelope?.messageId!==message.message_id)throw Error('Message identity changed');
  if(read)await client.messageFlagsAdd(String(uid),['\\Seen'],{uid:true});
  else await client.messageFlagsRemove(String(uid),['\\Seen'],{uid:true});
  const result=await client.fetchOne(String(uid),{uid:true,flags:true},{uid:true});
  if(!result||Number(result.uid)!==uid||!result.flags||result.flags.has('\\Seen')!==read)throw Error('Read status not confirmed');
  return {read,validity:String(client.mailbox.uidValidity),uid};
 }finally{lock?.release();try{await client.logout()}catch{client.close?.()}}
}
