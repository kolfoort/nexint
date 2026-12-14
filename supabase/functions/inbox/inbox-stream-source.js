// Retrieve MIME parts directly. Parsing large base64 MIME documents on the
// Edge worker exceeds CPU limits; IMAP already provides their structure.
import {Transform,Writable} from 'node:stream';
import {pipeline} from 'node:stream/promises';
import {createWriteStream} from 'node:fs';
import {mkdtemp,readFile,rm} from 'node:fs/promises';
import {Buffer} from 'node:buffer';
function fail(message,code){const error=Error(message);error.code=code;return error;}
async function spool(source,cap,path){
 if(typeof Deno==='undefined')return pipeline(source,cap,createWriteStream(path,{flags:'wx',mode:0o600}));
 const file=await Deno.open(path,{createNew:true,write:true,mode:0o600});
 try{
  const sink=new Writable({write(chunk,encoding,callback){(async()=>{let offset=0;while(offset<chunk.byteLength){const written=await file.write(chunk.subarray(offset));if(written<1)throw Error('Temporary write incomplete');offset+=written;}})().then(()=>callback(),callback);}});
  await pipeline(source,cap,sink);
 }finally{file.close();}
}
export function inboxMimeParts(root){
 const parts=[];
 function walk(node,depth=0){
  if(!node||depth>30||parts.length>100)throw fail('MIME structure requires manual review','MIME_STRUCTURE');
  const type=String(node.type||'application/octet-stream').toLowerCase();
  // An attached email is one file; do not also import its internal parts.
  if(type.startsWith('multipart/')&&node.disposition!=='attachment'){
   if(!Array.isArray(node.childNodes)||!node.childNodes.length)throw fail('MIME structure incomplete','MIME_STRUCTURE');
   for(const child of node.childNodes)walk(child,depth+1);return;
  }
  const filename=node.dispositionParameters?.filename||node.parameters?.name;
  const body=['text/plain','text/html'].includes(type)&&node.disposition!=='attachment'&&!filename;
  const part=String(node.part||'1');
  if(!/^\d+(?:\.\d+)*$/.test(part))throw fail('Invalid MIME part','MIME_STRUCTURE');
  parts.push({part,type,body,filename,encodedSize:Number(node.size)||0});
 }
 walk(root);return parts;
}
export async function parseStreamedMessage(client,uid,parse,limit=100000000){
 if(!Number.isSafeInteger(Number(uid))||Number(uid)<1)throw fail('Invalid IMAP UID','IMAP_UID');
 const item=await client.fetchOne(String(uid),{size:true,headers:true,bodyStructure:true},{uid:true});
 const expected=Number(item?.size);
 console.info(JSON.stringify({event:'inbox_source_size',bytes:Number.isFinite(expected)?expected:null}));
 if(!item||!Number.isSafeInteger(expected)||expected<1||expected>limit)throw fail('Message exceeds the safe intake limit; manual review required','IMAP_SIZE_LIMIT');
 if(!item.headers||item.headers.byteLength>256000)throw fail('Message headers require manual review','IMAP_HEADERS');
 const parts=inboxMimeParts(item.bodyStructure);
 const message=await parse(item.headers,{skipTextToHtml:true});
 const directory=await mkdtemp('/tmp/nexora-inbox-'),cleanup=()=>rm(directory,{recursive:true,force:true});
 const attachments=[],plain=[],html=[];
 let active;
 try{
  for(const part of parts){
   const downloaded=await client.download(String(uid),part.part,{uid:true,chunkSize:1048576,binary:true});
   active=downloaded?.content;
   if(!active)throw fail('MIME part unavailable','IMAP_NO_SOURCE');
   const capBytes=part.body?1000000:15000000;
   let length=0;
   const cap=new Transform({transform(chunk,encoding,callback){length+=chunk.byteLength;callback(length>capBytes?fail('Message part requires manual review',part.body?'BODY_SIZE_LIMIT':'ATTACHMENT_SIZE_LIMIT'):null,chunk);}});
   if(part.body){
    const chunks=[];
    await pipeline(active,cap,new Writable({write(chunk,encoding,callback){chunks.push(chunk);callback();}}));
    const text=Buffer.concat(chunks).toString('utf8');
    (part.type==='text/plain'?plain:html).push(text);
   }else{
    const path=directory+'/'+attachments.length;
    await spool(active,cap,path);
    attachments.push({filename:downloaded.meta?.filename||part.filename||'attachment',contentType:part.type,size:length,read:()=>typeof Deno==='undefined'?readFile(path):Deno.readFile(path)});
   }
   if(!length&&part.encodedSize>0)throw fail('MIME part incomplete','IMAP_INCOMPLETE');
   active=null;
  }
  return {...message,text:plain.join('\n\n'),html:html.join('\n\n'),attachments,cleanup};
 }catch(error){active?.destroy();await cleanup();if(!error.code)error.code='MIME_PART';throw error;}
}
