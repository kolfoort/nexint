// Inspect RFC822.SIZE before allocating the complete message in an Edge worker.
export async function boundedMessageSource(client,uid,limit=20000000){
 if(!Number.isSafeInteger(Number(uid))||Number(uid)<1)throw Error('Invalid IMAP UID');
 const size=await client.fetchOne(String(uid),{size:true},{uid:true});
 if(!size||!Number.isSafeInteger(size.size)||size.size<1||size.size>limit)throw Error('Historical source exceeds the safe intake limit; manual review required');
 const message=await client.fetchOne(String(uid),{source:true},{uid:true});
 if(!message?.source||!Number.isSafeInteger(message.source.byteLength)||message.source.byteLength>limit)throw Error('Message source unavailable or exceeds safe intake limit');
 return message.source;
}
