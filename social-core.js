export const socialChannels=['instagram','linkedin'];
export const socialLabels={draft:'Concept',planned:'Gepland · nog niet vrijgegeven',scheduled:'Goedgekeurd · automatisch ingepland',publishing:'Publicatie wordt verwerkt',published:'Gepubliceerd',uncertain:'Uitkomst controleren',failed:'Niet gepubliceerd'};
export function socialMediaUrl(value){
 if(!value)return '';
 if(/^nexora-media:[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/.test(value))return value;
 const u=new URL(value);if(u.protocol!=='https:'||u.hostname!=='nexint.eu'||u.port||u.username||u.password||!u.pathname.startsWith('/assets/')||u.search||u.hash||!/^.+\.jpe?g$/i.test(u.pathname))throw Error('Kies een openbare JPEG uit de Nexora-beeldbank.');
 return u.href;
}
export function validateSocialPost(input){
 const channel=input.channel,caption=String(input.caption||'').trim(),image_url=socialMediaUrl(input.image_url||''),planned_at=input.planned_at?new Date(input.planned_at).toISOString():null;
 if(!socialChannels.includes(channel))throw Error('Kies Instagram of LinkedIn.');
 if(!caption||caption.length>(channel==='instagram'?2200:3000))throw Error('Controleer de tekstlengte: Instagram maximaal 2.200, LinkedIn maximaal 3.000 tekens.');
 if(channel==='instagram'&&!image_url)throw Error('Instagram vereist een afbeelding.');
 return {channel,caption,image_url,planned_at,rights_confirmed:input.rights_confirmed===true};
}
export async function publishSocial(post,config,{fetcher=fetch,mediaUrl='',wait=ms=>new Promise(resolve=>setTimeout(resolve,ms))}={}){
 const p=validateSocialPost(post);if(!p.rights_confirmed)throw Error('Bevestig het gebruiksrecht voor deze inhoud.');
 if(!config?.token||!config.accountId)throw Error('Koppel eerst het Nexora-account.');
 let imageUrl=p.image_url;
 if(imageUrl.startsWith('nexora-media:')){const u=new URL(mediaUrl);if(u.origin!=='https://inndqvdryjiupfzkzsdl.supabase.co'||u.pathname!=='/storage/v1/object/sign/nexora-social-media/'+imageUrl.slice(13)+'.jpg'||!u.searchParams.get('token'))throw Error('Invalid private media URL');imageUrl=u.href;}
 const request=async(url,init={})=>{const r=await fetcher(url,{...init,redirect:'error',signal:AbortSignal.timeout(25000)});if(!r.ok)throw Error('Het sociale platform heeft de aanvraag niet bevestigd. Controleer de publicatiestatus vóór een nieuwe poging.');return r;};
 if(p.channel==='instagram'){
  if(!/^\d+$/.test(config.accountId)||!config.username)throw Error('Bevestig eerst het juiste Instagram-account.');
  const host=['facebook','unified'].includes(config.login)?'https://graph.facebook.com':'https://graph.instagram.com',base=host+'/'+(config.version||'v26.0'),headers={Authorization:'Bearer '+config.token};
  const me=await (await request(base+'/'+config.accountId+'?fields=id,username',{headers})).json();
  if(String(me.id)!==config.accountId||String(me.username).toLowerCase()!==config.username.toLowerCase())throw Error('Het gekoppelde Instagram-account is niet het ingestelde Nexora-account.');
  const create=await (await request(base+'/'+config.accountId+'/media',{method:'POST',headers,body:new URLSearchParams({image_url:imageUrl,caption:p.caption})})).json();
  if(!/^\d+$/.test(String(create.id)))throw Error('Instagram bevestigde geen mediacontainer.');
  let ready=false;
  for(let attempt=0;attempt<12;attempt++){
   const status=await (await request(base+'/'+create.id+'?fields=status_code',{headers})).json();
   if(status.status_code==='FINISHED'){ready=true;break;}
   if(status.status_code!=='IN_PROGRESS')throw Error('Instagram media preparation failed');
   if(attempt<11)await wait(2000);
  }
  if(!ready)throw Error('Instagram media preparation timed out');
  const published=await (await request(base+'/'+config.accountId+'/media_publish',{method:'POST',headers,body:new URLSearchParams({creation_id:create.id})})).json();
  if(!/^\d+$/.test(String(published.id)))throw Error('Instagram bevestigde geen publicatie.');
  return {provider_id:String(published.id),permalink:''};
 }
 if(config.accountId!=='urn:li:organization:147172503')throw Error('De LinkedIn-bedrijfspagina Nexora International (nexinteu) is vereist.');
 const headers={Authorization:'Bearer '+config.token,'Content-Type':'application/json','LinkedIn-Version':config.version||'202609','X-Restli-Protocol-Version':'2.0.0'};
 let content;
 if(p.image_url){
  const image=await request(imageUrl),length=Number(image.headers.get('content-length'));if(length>8*1024*1024||!/^image\/jpeg/i.test(image.headers.get('content-type')||''))throw Error('Gebruik een JPEG van maximaal 8 MB.');
  const bytes=new Uint8Array(await image.arrayBuffer());if(bytes.length>8*1024*1024||bytes[0]!==255||bytes[1]!==216)throw Error('Ongeldig JPEG-bestand.');
  const upload=await (await request('https://api.linkedin.com/rest/images?action=initializeUpload',{method:'POST',headers,body:JSON.stringify({initializeUploadRequest:{owner:config.accountId}})})).json();
  const url=new URL(upload.value?.uploadUrl);if(url.protocol!=='https:'||url.port||url.username||url.password||!(url.hostname==='linkedin.com'||url.hostname.endsWith('.linkedin.com'))||!/^urn:li:image:[A-Za-z0-9_-]+$/.test(upload.value?.image||''))throw Error('Ongeldige LinkedIn-media-upload.');
  await request(url.href,{method:'PUT',headers:{Authorization:'Bearer '+config.token,'Content-Type':'image/jpeg'},body:bytes});
  content={media:{id:upload.value.image}};
 }
 const response=await request('https://api.linkedin.com/rest/posts',{method:'POST',headers,body:JSON.stringify({author:config.accountId,commentary:p.caption,visibility:'PUBLIC',distribution:{feedDistribution:'MAIN_FEED',targetEntities:[],thirdPartyDistributionChannels:[]},lifecycleState:'PUBLISHED',isReshareDisabledByAuthor:false,...(content?{content}:{})})});
 const id=response.headers.get('x-restli-id');if(!/^urn:li:(share|ugcPost):\d+$/.test(id||''))throw Error('LinkedIn gaf geen controleerbaar publicatienummer terug.');
 return {provider_id:id,permalink:'https://www.linkedin.com/feed/update/'+encodeURIComponent(id)+'/'};
}
