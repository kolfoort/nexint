import {createClient} from 'https://esm.sh/@supabase/supabase-js@2';
import {publishSocial} from '../../../social-core.js';
const configs=()=>({instagram:{token:Deno.env.get('NEXORA_INSTAGRAM_TOKEN'),accountId:Deno.env.get('NEXORA_INSTAGRAM_ACCOUNT_ID'),username:'nexora_int',login:Deno.env.get('NEXORA_INSTAGRAM_LOGIN')||'instagram'},linkedin:{token:Deno.env.get('NEXORA_LINKEDIN_TOKEN'),accountId:Deno.env.get('NEXORA_LINKEDIN_ORGANIZATION_URN'),version:'202609'}});
const configured=(c:any)=>!!c.token&&!!c.accountId;
Deno.serve(async req=>{
 const origin=req.headers.get('origin')||'',allowed=['https://nexint.eu','https://hub.nexint.eu'].includes(origin),headers={'Content-Type':'application/json','Cache-Control':'no-store',...(allowed?{'Access-Control-Allow-Origin':origin,'Vary':'Origin','Access-Control-Allow-Headers':'authorization,apikey,content-type,x-client-info,x-portal-authorization'}:{})};
 const reply=(value:unknown,status=200)=>new Response(JSON.stringify(value),{status,headers});
 if(origin&&!allowed)return reply({error:'Origin not allowed'},403);
 if(req.method==='OPTIONS')return new Response(null,{status:204,headers});
 if(req.method!=='POST')return reply({error:'POST required'},405);
 let claim:any=null,service:any;
 try{
  const bearer=req.headers.get('x-portal-authorization')||req.headers.get('authorization')||'';
  if(!bearer.startsWith('Bearer '))return reply({error:'Sign in required'},401);
  const db=createClient(Deno.env.get('SUPABASE_URL')!,Deno.env.get('SUPABASE_ANON_KEY')!,{global:{headers:{Authorization:bearer}},auth:{persistSession:false}});
  const user=await db.auth.getUser(bearer.slice(7));if(user.error||!user.data.user)return reply({error:'Sign in required'},401);
  const posts=await db.rpc('social_posts');if(posts.error)return reply({error:'Management access required'},403);
  const input=await req.json(),config=configs();
  if(input.action==='status')return reply({accounts:[{channel:'instagram',name:'@nexora_int',configured:configured(config.instagram)},{channel:'linkedin',name:'Nexora International',configured:configured(config.linkedin)}]});
  if(input.action!=='publish'||input.confirm!==true||!Number.isInteger(input.revision))return reply({error:'Explicit publication confirmation required'},400);
  const post=posts.data.find((p:any)=>p.id===input.id);if(!post)return reply({error:'Post unavailable'},404);
  const connection=config[post.channel as keyof typeof config];if(!configured(connection))return reply({error:'De publicatiekoppeling is nog niet geactiveerd.'},409);
  const result=await db.rpc('social_claim',{p_id:input.id,p_revision:input.revision});if(result.error)return reply({error:'Bericht gewijzigd, niet vrijgegeven of nog niet aan de beurt.'},409);
  claim=result.data;service=createClient(Deno.env.get('SUPABASE_URL')!,Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,{auth:{persistSession:false}});
  const receipt=await publishSocial(claim,connection);
  const finished=await service.rpc('social_finish',{p_id:claim.id,p_lease:claim.lease,p_provider_id:receipt.provider_id,p_permalink:receipt.permalink});
  if(finished.error)throw Error('Receipt persistence failed');
  return reply({published:true,...receipt});
 }catch{
  if(claim&&service)await service.rpc('social_finish',{p_id:claim.id,p_lease:claim.lease,p_provider_id:null,p_permalink:null});
  return reply({error:claim?'Publicatie niet bevestigd. Controleer het platform vóór een nieuwe poging.':'Aanvraag niet afgerond. Je concept is behouden.'},409);
 }
});
