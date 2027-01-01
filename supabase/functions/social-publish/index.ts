import {createClient} from 'https://esm.sh/@supabase/supabase-js@2';
import {publishSocial} from '../../../social-core.js';
import {metaSettings,newOAuthState,hashState,loginUrl,exchangeInstagramCode} from '../../../social-auth-core.js';
import {jpegSize,mediaPath,boundedBody} from '../../../social-media-core.js';
const serviceDb=()=>createClient(Deno.env.get('SUPABASE_URL')!,Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,{auth:{persistSession:false}});
const configs=()=>({instagram:{token:null,accountId:metaSettings.accountId,username:metaSettings.username,login:'unified',version:metaSettings.version},linkedin:{token:Deno.env.get('NEXORA_LINKEDIN_TOKEN'),accountId:'urn:li:organization:147172503',version:'202609'}});
const configured=(c:any)=>!!c.token&&!!c.accountId;
async function connection(channel:string,service:any){const c=configs()[channel];if(channel==='instagram'){const t=await service.rpc('social_connection_token');if(t.error)throw Error('Connection unavailable');c.token=t.data;}return c;}
async function signedMedia(service:any,ref:string,seconds=300){const r=await service.storage.from('nexora-social-media').createSignedUrl(mediaPath(ref),seconds);if(r.error||!r.data?.signedUrl)throw Error('Image unavailable');return r.data.signedUrl;}
async function deliver(claim:any,service:any){
 let stage='connection';
 try{
  const c=await connection(claim.channel,service);if(!configured(c))throw Error('Connection unavailable');
  stage='image';
  const mediaUrl=claim.image_url?.startsWith('nexora-media:')?await signedMedia(service,claim.image_url,3600):'';
  stage='provider';
  const receipt=await publishSocial(claim,c,{mediaUrl});
  stage='receipt';
  const finished=await service.rpc('social_finish',{p_id:claim.id,p_lease:claim.lease,p_provider_id:receipt.provider_id,p_permalink:receipt.permalink});if(finished.error)throw Error('Receipt persistence failed');
  return receipt;
 }catch{
  console.error(JSON.stringify({event:'social_delivery_unconfirmed',post_id:claim.id,stage}));
  await service.rpc('social_finish',{p_id:claim.id,p_lease:claim.lease,p_provider_id:null,p_permalink:null});
  throw Error('Publication not confirmed. Check the platform before retrying.');
 }
}
Deno.serve(async req=>{
 const origin=req.headers.get('origin')||'',allowed=['https://nexint.eu','https://hub.nexint.eu'].includes(origin),headers={'Content-Type':'application/json','Cache-Control':'no-store',...(allowed?{'Access-Control-Allow-Origin':origin,'Vary':'Origin','Access-Control-Allow-Methods':'GET,POST,OPTIONS','Access-Control-Allow-Headers':'authorization,apikey,content-type,x-client-info,x-portal-authorization'}:{})};
 const reply=(value:unknown,status=200)=>new Response(JSON.stringify(value),{status,headers});
 if(origin&&!allowed)return reply({error:'Origin not allowed'},403);
 if(req.method==='OPTIONS')return new Response(null,{status:204,headers});
 const url=new URL(req.url);
 if(req.method==='GET'){
  let connected=false;
  try{
   const state=url.searchParams.get('state')||'';if(!/^[a-f0-9]{64}$/.test(state))throw Error('Invalid state');
   const service=serviceDb(),actor=await service.rpc('social_oauth_consume',{p_hash:await hashState(state)});if(actor.error||!actor.data)throw Error('Invalid connection request');
   const receipt=await exchangeInstagramCode(url.searchParams.get('code')||'',Deno.env.get('NEXORA_META_APP_SECRET'));
   const result=await service.rpc('social_connection_store',{p_token:receipt.token,p_expiry:receipt.expiresAt,p_actor:actor.data});if(result.error)throw Error('Connection storage failed');connected=true;
  }catch{/* Never log codes, credentials or provider responses. */}
  return new Response(null,{status:303,headers:{Location:metaSettings.returnUrl+'?connection='+ (connected?'connected':'failed'),'Cache-Control':'no-store','Referrer-Policy':'no-referrer'}});
 }
 if(req.method!=='POST')return reply({error:'POST required'},405);
 let claimed=false;
 try{
  const bearer=req.headers.get('x-portal-authorization')||req.headers.get('authorization')||'';
  const input=await boundedBody(req,bearer.startsWith('Bearer ')?5700000:250);
  if(input.action==='worker'){
   if(!/^[a-f0-9-]{36}$/.test(input.ticket||''))return reply({error:'Not authorized'},401);
   const service=serviceDb(),result=await service.rpc('social_worker_claim',{p_ticket:input.ticket});if(result.error||!result.data)return reply({error:'Not authorized'},401);
   claimed=true;await deliver(result.data,service);return reply({processed:true});
  }
  if(!bearer.startsWith('Bearer '))return reply({error:'Sign in required'},401);
  const db=createClient(Deno.env.get('SUPABASE_URL')!,Deno.env.get('SUPABASE_ANON_KEY')!,{global:{headers:{Authorization:bearer}},auth:{persistSession:false}});
  const user=await db.auth.getUser(bearer.slice(7));if(user.error||!user.data.user)return reply({error:'Sign in required'},401);
  const posts=await db.rpc('social_posts');if(posts.error)return reply({error:'Management access required'},403);
  const config=configs();
  if(input.action==='connect'){
   if(!Deno.env.get('NEXORA_META_APP_SECRET'))return reply({error:'Meta server configuration unavailable'},409);
   const state=newOAuthState(),result=await db.rpc('social_oauth_begin',{p_hash:await hashState(state)});if(result.error)throw Error('Connection request failed');return reply({url:loginUrl(state)});
  }
  if(input.action==='status'){
   const state=await db.rpc('social_connection_status'),scheduler=await db.rpc('social_scheduler_status');if(state.error)throw Error('Connection status unavailable');
   return reply({scheduler:!scheduler.error&&scheduler.data===true,accounts:[{channel:'instagram',name:'@nexora_int',configured:!!state.data?.configured,expiresAt:state.data?.expiresAt,canConnect:!!Deno.env.get('NEXORA_META_APP_SECRET')},{channel:'linkedin',name:'Nexora International',configured:configured(config.linkedin)}]});
  }
  if(input.action==='upload'){
   if(typeof input.data!=='string'||input.data.length>5592410||!/^[A-Za-z0-9+/]+={0,2}$/.test(input.data))return reply({error:'Invalid image'},400);
   const bytes=Uint8Array.from(atob(input.data),c=>c.charCodeAt(0));jpegSize(bytes);const ref='nexora-media:'+crypto.randomUUID(),service=serviceDb();
   const r=await service.storage.from('nexora-social-media').upload(mediaPath(ref),bytes,{contentType:'image/jpeg',upsert:false});if(r.error)throw Error('Upload failed');
   return reply({image_url:ref,preview_url:await signedMedia(service,ref)});
  }
  if(input.action==='preview')return reply({preview_url:await signedMedia(serviceDb(),input.image_url)});
  const post=posts.data.find((p:any)=>p.id===input.id);if(!post)return reply({error:'Post unavailable'},404);
  if(!Number.isInteger(input.revision))return reply({error:'Revision required'},400);
  if(input.action==='unschedule'){const r=await db.rpc('social_unschedule',{p_id:post.id,p_revision:input.revision});if(r.error)throw Error('Planning already changed or publication started');return reply({cancelled:true});}
  if(input.confirm!==true)return reply({error:'Explicit confirmation required'},400);
  if(!['publish','schedule'].includes(input.action))return reply({error:'Invalid action'},400);
  const c=await connection(post.channel,serviceDb());if(!configured(c))return reply({error:'Connect the account first'},409);
  if(input.action==='schedule'){
   const scheduler=await db.rpc('social_scheduler_status');if(scheduler.error||scheduler.data!==true)return reply({error:'Automatic scheduling unavailable'},409);
   if(post.channel==='instagram'){const state=await db.rpc('social_connection_status');if(!state.data?.configured||Date.parse(state.data.expiresAt)<=Date.parse(post.planned_at)+60000)return reply({error:'Reconnect Instagram or choose a date before authorization expires'},409);}
   const r=await db.rpc('social_schedule',{p_id:post.id,p_revision:input.revision});if(r.error)throw Error('Save the post and choose an available future time within 90 days');return reply({scheduled:true});
  }
  const r=await db.rpc('social_claim',{p_id:post.id,p_revision:input.revision});if(r.error)throw Error('Post changed, not approved or not due');claimed=true;
  const receipt=await deliver(r.data,serviceDb());return reply({published:true,...receipt});
 }catch(error){return reply({error:claimed?'Publication not confirmed. Check the platform before retrying.':String(error?.message||'Request not completed').slice(0,180)},409);}
});
