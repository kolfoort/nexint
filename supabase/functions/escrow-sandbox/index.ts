import {createClient} from 'npm:@supabase/supabase-js@2.102.0';
import {ESCROW_SANDBOX_URL,sandboxPayload,providerSnapshot,sandboxReadiness} from '../../../escrow-core.js';
const url=Deno.env.get('SUPABASE_URL')!,key=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,anon=Deno.env.get('SUPABASE_ANON_KEY')!;
const db=createClient(url,key,{auth:{persistSession:false}});
const email=Deno.env.get('ESCROW_SANDBOX_EMAIL')||'',apiKey=Deno.env.get('ESCROW_SANDBOX_API_KEY')||'';
const allowed=(Deno.env.get('ESCROW_SANDBOX_ALLOWED_EMAILS')||'').split(',').map(s=>s.trim().toLowerCase()).filter(Boolean);
const readiness=sandboxReadiness({email,apiKey,allowed}),configured=readiness.configured;
async function provider(path:string,method='GET',body?:unknown){
 const r=await fetch(ESCROW_SANDBOX_URL+path,{method,headers:{Authorization:'Basic '+btoa(email+':'+apiKey),'Content-Type':'application/json'},...(body?{body:JSON.stringify(body)}:{}),signal:AbortSignal.timeout(20000),redirect:'error'});
 if(!r.ok)throw Error('Provider request unavailable');return await r.json();
}
Deno.serve(async req=>{
 const origin=req.headers.get('origin'),origins=['https://nexint.eu','https://www.nexint.eu','https://hub.nexint.eu'];
 const headers={'Access-Control-Allow-Origin':origin&&origins.includes(origin)?origin:origins[0],'Access-Control-Allow-Headers':'authorization,apikey,content-type,x-portal-authorization','Access-Control-Allow-Methods':'POST,OPTIONS','Cache-Control':'no-store','Vary':'Origin'};
 const reply=(status:number,body:unknown)=>Response.json(body,{status,headers});
 if(origin&&!origins.includes(origin))return reply(403,{error:'Origin not allowed'});
 if(req.method==='OPTIONS')return new Response(null,{status:204,headers});
 if(req.method!=='POST')return reply(405,{error:'POST required'});
 const jwt=req.headers.get('x-portal-authorization')?.replace(/^Bearer /i,'');if(!jwt)return reply(401,{error:'Sign in required'});
 const {data:{user},error}=await db.auth.getUser(jwt);if(error||!user)return reply(401,{error:'Sign in required'});
 const caller=createClient(url,anon,{global:{headers:{Authorization:'Bearer '+jwt}},auth:{persistSession:false}});
 const security=await caller.rpc('my_portal_security');
 if(security.error||!security.data?.active||!security.data?.allowed)return reply(403,{error:'Active account with MFA required'});
 const staff=await caller.rpc('my_staff_context');if(staff.error||(!security.data.admin&&staff.data?.finance!==true))return reply(403,{error:'Assigned Finance access required'});
 let b;try{const raw=await req.text();if(raw.length>1500)return reply(413,{error:'Too large'});b=JSON.parse(raw)}catch{return reply(400,{error:'Invalid request'})}
 if(b.action==='health')return reply(200,{...readiness,can_create:configured});
 if(!configured)return reply(503,{error:'Escrow.com sandbox API-toegang is nog niet geconfigureerd.'});
 if(b.action==='verify'){try{const account=await provider('/customer/me');if(typeof account.email!=='string'||account.email.toLowerCase()!==email.toLowerCase())throw Error('Account mismatch');return reply(200,{environment:'sandbox',verified:true,can_release_funds:false})}catch{return reply(502,{error:'Sandbox API-account kon niet worden bevestigd. Controleer de serverconfiguratie.'})}}
 if(!['create','sync'].includes(b.action)||typeof b.id!=='string'||!/^[0-9a-f-]{36}$/i.test(b.id)||!Number.isInteger(b.revision))return reply(400,{error:'Invalid sandbox request'});
 const result=await caller.from('portal_escrow_sandbox').select('*').eq('id',b.id).single();const e=result.data;
 if(result.error||!e)return reply(404,{error:'Sandbox record unavailable'});
 if(!allowed.includes(e.buyer_email.toLowerCase())||!allowed.includes(e.seller_email.toLowerCase()))return reply(403,{error:'Gebruik uitsluitend vooraf ingestelde sandbox-testadressen.'});
 if(b.action==='sync'){
  if(e.state!=='submitted'||!Number.isSafeInteger(e.provider_id))return reply(409,{error:'Geen bekende providertransactie; controleer onzekere aanvragen handmatig.'});
  try{const snapshot=providerSnapshot(await provider('/transaction/'+e.provider_id),e);
   if(snapshot.id!==e.provider_id)throw Error('Provider mismatch');
   const saved=await db.from('portal_escrow_sandbox').update({provider_snapshot:snapshot,provider_checked_at:new Date().toISOString()}).eq('id',e.id).eq('provider_id',e.provider_id).eq('state','submitted');if(saved.error)throw saved.error;
   await db.from('portal_escrow_sandbox_events').insert({escrow_id:e.id,actor:user.id,event:'sandbox_provider_refetched'});return reply(200,{environment:'sandbox',id:e.id,provider_id:e.provider_id});
  }catch{return reply(502,{error:'Providerstatus kon niet worden gecontroleerd. De bestaande status is behouden.'})}
 }
 if(b.confirm_sandbox!==true)return reply(400,{error:'Confirm sandbox creation'});
 let payload;try{payload=sandboxPayload(e,email)}catch{return reply(400,{error:'Sandboxverkoper moet overeenkomen met het API-account.'})}
 const claimed=await caller.rpc('claim_escrow_sandbox',{p_id:e.id,p_revision:b.revision});if(claimed.error)return reply(409,{error:'Record gewijzigd of al verstuurd. Vernieuw eerst.'});
 const record=claimed.data;
 try{
  const response=await provider('/transaction','POST',payload),snapshot=providerSnapshot(response,record);
  const saved=await db.rpc('complete_escrow_sandbox',{p_id:record.id,p_attempt:record.attempt_id,p_provider_id:snapshot.id,p_snapshot:snapshot});
  if(saved.error)throw saved.error;
  return reply(200,{environment:'sandbox',id:record.id,provider_id:snapshot.id});
 }catch{
  await db.rpc('complete_escrow_sandbox',{p_id:record.id,p_attempt:record.attempt_id,p_provider_id:null,p_snapshot:null});
  return reply(502,{error:'Resultaat onzeker. Maak geen tweede transactie: controleer eerst het Escrow.com-sandboxaccount met deze Nexora-referentie.'});
 }
});
