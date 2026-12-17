import {inboxLogoData} from './inbox-logo-data.js';
// Read-only original MIME view. Never changes mailbox flags or stored drafts.
export async function readInboxOriginal({client,message,parse}){
 let lock;
 try{
  await client.connect();
  let folder=message.folder||'INBOX',uid=message.imap_uid;
  if(message.sent&&!message.folder){const boxes=await client.list();const candidates=boxes.filter(b=>b.specialUse==='\\Sent');if(candidates.length!==1)throw Error('ORIGINAL_SENT_FOLDER');folder=candidates[0].path;}
  lock=await client.getMailboxLock(folder,{readOnly:true});
  if(message.sent&&!uid){const found=await client.search({header:{'message-id':message.message_id}},{uid:true});if(!Array.isArray(found)||found.length!==1)throw Error('ORIGINAL_IDENTITY');uid=found[0];}
  if(!/^\d+$/.test(String(uid)))throw Error('ORIGINAL_IDENTITY');
  if(message.uid_validity&&String(client.mailbox.uidValidity)!==String(message.uid_validity))throw Error('ORIGINAL_IDENTITY');
  const item=await client.fetchOne(String(uid),{headers:true,bodyStructure:true},{uid:true});
  if(!item?.headers||item.headers.byteLength>256000)throw Error('ORIGINAL_HEADERS');
  const header=await parse(item.headers,{skipTextToHtml:true});
  if(header.from?.value?.[0]?.address?.toLowerCase()!==message.sender.toLowerCase()||String(header.subject||'').slice(0,1000)!==message.subject||message.message_id&&header.messageId!==message.message_id)throw Error('ORIGINAL_IDENTITY');
  const parts=[];let visited=0;
  function walk(n,depth=0){if(!n||depth>25||++visited>100)throw Error('ORIGINAL_STRUCTURE');const type=String(n.type||'').toLowerCase();if(type==='message/rfc822')return;const imageCid=String(n.id||'').replace(/^<|>$/g,'');if(n.disposition==='attachment'&&!(imageCid&&['image/png','image/jpeg','image/gif','image/webp'].includes(type)))return;if(type.startsWith('multipart/')){for(const child of n.childNodes||[])walk(child,depth+1);return;}const cid=String(n.id||'').replace(/^<|>$/g,'');if(type==='text/html'||cid&&['image/png','image/jpeg','image/gif','image/webp'].includes(type)){if(!/^\d+(?:\.\d+)*$/.test(String(n.part||'1')))throw Error('ORIGINAL_PART');parts.push({part:String(n.part||'1'),type,cid,size:Number(n.size)||0});}}
  walk(item.bodyStructure);const htmlParts=parts.filter(p=>p.type==='text/html');if(!htmlParts.length)return {html:null,images:[]};
  let total=0;
  async function bytes(part){const d=await client.download(String(uid),part.part,{uid:true,binary:true,chunkSize:65536});if(!d?.content)throw Error('ORIGINAL_UNAVAILABLE');const chunks=[];let size=0;try{for await(const c of d.content){size+=c.byteLength;total+=c.byteLength;if(size>(part.type==='text/html'?3000000:2500000)||total>8000000)throw Error('ORIGINAL_LIMIT');chunks.push(c);}}catch(e){d.content.destroy?.();throw e;}const result=new Uint8Array(size);let offset=0;for(const c of chunks){result.set(c,offset);offset+=c.byteLength;}return result;}
  const html=new TextDecoder().decode(await bytes(htmlParts[0]));const images=[];
  for(const p of parts.filter(p=>p.cid&&p.type.startsWith('image/')).slice(0,12)){if(!html.toLowerCase().includes('cid:'+p.cid.toLowerCase())||p.size>2500000||total+p.size>8000000)continue;let data;try{data=await bytes(p);}catch{continue;}let binary='';for(let i=0;i<data.length;i+=8192)binary+=String.fromCharCode(...data.subarray(i,i+8192));images.push({cid:p.cid,mime:p.type,data:btoa(binary)});}
  return {html,images};
 }finally{lock?.release();try{await client.logout()}catch{client.close?.();}}
}

// The sandbox and CSP are independent of this markup allowlist.
export function inboxOriginalDocument(html,images=[],Parser=globalThis.DOMParser,sender=''){
 const doc=new Parser().parseFromString(String(html).slice(0,3000000),'text/html');
 const allowed=new Set('html head body title style div span p br hr table thead tbody tfoot tr td th col colgroup a img b strong i em u s small big font center blockquote ul ol li h1 h2 h3 h4 h5 h6 pre code sub sup'.split(' '));
 const attrs=new Set('style class id width height align valign bgcolor color face size colspan rowspan cellpadding cellspacing border alt title dir lang'.split(' '));
 const inline=new Map(images.filter(i=>['image/png','image/jpeg','image/gif','image/webp'].includes(i.mime)&&/^[A-Za-z0-9+/]*={0,2}$/.test(i.data)&&i.data.length<=3400000).map(i=>[i.cid.toLowerCase(),'data:'+i.mime+';base64,'+i.data]));
 for(const el of [...doc.querySelectorAll('*')]){
  if(!allowed.has(el.localName)){el.remove();continue;}
  const src=el.localName==='img'?el.getAttribute('src')||'':'';
  for(const a of [...el.attributes])if(!attrs.has(a.name.toLowerCase()))el.removeAttribute(a.name);
  if(el.localName==='img'){const cid=/^cid:(.+)$/i.exec(src),data=cid?inline.get(cid[1].toLowerCase()):null;if(data){el.setAttribute('src',data);if((el.getAttribute('alt')||'').toUpperCase()==='NEXORA')el.closest('table')?.classList.add('inbox-signature');}else if(['https://nexint.eu/nexora-email-logo.png','https://www.nexint.eu/nexora-email-logo.png'].includes(src)){el.setAttribute('src',inboxLogoData);el.closest('table')?.classList.add('inbox-signature');}else if(sender.toLowerCase()==='legal@nexint.eu'&&(el.getAttribute('alt')||'').trim().toUpperCase()==='NEXORA'){el.setAttribute('src',inboxLogoData);el.closest('table')?.classList.add('inbox-signature');}else {el.setAttribute('alt',el.getAttribute('alt')||'[External image blocked]');el.setAttribute('title','Blocked image: '+src);if((el.getAttribute('alt')||'').toUpperCase()==='NEXORA')el.closest('table')?.classList.add('inbox-signature');}}
 }
 const policy="default-src 'none'; script-src 'none'; img-src data:; style-src 'unsafe-inline'; font-src 'none'; connect-src 'none'; media-src 'none'; frame-src 'none'; base-uri 'none'; form-action 'none'";
 return '<!doctype html><html><head><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="'+policy+'"><meta name="referrer" content="no-referrer"><style>body{margin:12px;overflow-wrap:anywhere}img{max-width:100%;height:auto}table{max-width:100%}@media(max-width:600px){html,body{min-width:0!important;width:auto!important;max-width:100%!important}body{margin:8px}body *{min-width:0!important;max-width:100%!important;box-sizing:border-box!important;white-space:normal!important}pre{white-space:pre-wrap!important}table{max-width:100%!important;min-width:0!important}td,th{white-space:normal!important;overflow-wrap:anywhere}table.inbox-signature{width:100%!important;table-layout:fixed!important}table.inbox-signature>tbody>tr,table.inbox-signature>tbody>tr>td{display:block!important;width:100%!important;box-sizing:border-box!important}table.inbox-signature>tbody>tr>td{padding:10px 0!important;border-left:0!important;border-right:0!important}table.inbox-signature td table{width:100%!important}table.inbox-signature td table td{width:auto!important;white-space:normal!important}img{height:auto!important}body>div{max-width:100%!important;min-width:0!important}}</style>'+[...doc.head.querySelectorAll('style')].map(n=>n.outerHTML).join('')+'</head><body>'+doc.body.innerHTML+'</body></html>';
}
