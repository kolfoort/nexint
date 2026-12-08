import {createClient} from 'npm:@supabase/supabase-js@2.102.0';
const url=Deno.env.get('SUPABASE_URL')!,secret=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,anon=Deno.env.get('SUPABASE_ANON_KEY')!;
const server=createClient(url,secret,{auth:{persistSession:false}});
Deno.serve(async req=>{
 const origin=req.headers.get('origin'),allowed=['https://nexint.eu','https://www.nexint.eu','https://hub.nexint.eu'];
 const headers={'Access-Control-Allow-Origin':origin&&allowed.includes(origin)?origin:allowed[0],'Access-Control-Allow-Headers':'authorization,apikey,content-type,x-portal-authorization','Access-Control-Allow-Methods':'POST,OPTIONS','Cache-Control':'no-store','Vary':'Origin'};
 const reply=(status:number,body:unknown)=>Response.json(body,{status,headers});
 if(origin&&!allowed.includes(origin))return reply(403,{error:'Origin not allowed'});
 if(req.method==='OPTIONS')return new Response(null,{status:204,headers});if(req.method!=='POST')return reply(405,{error:'POST required'});
 const jwt=req.headers.get('x-portal-authorization')?.replace(/^Bearer /i,'');if(!jwt)return reply(401,{error:'Sign in required'});
 const {data:{user},error}=await server.auth.getUser(jwt);if(error||!user)return reply(401,{error:'Sign in required'});
 const caller=createClient(url,anon,{global:{headers:{Authorization:'Bearer '+jwt}},auth:{persistSession:false}});
 const security=await caller.rpc('my_portal_security');if(security.error||!security.data?.active||!security.data?.allowed||!security.data?.admin)return reply(403,{error:'Management with MFA required'});
 let b;try{const raw=await req.text();if(raw.length>1500)return reply(413,{error:'Too large'});b=JSON.parse(raw)}catch{return reply(400,{error:'Invalid request'})}
 if(b.confirm!==true||typeof b.email!=='string'||typeof b.name!=='string'||!['management','legal','finance','sales_operations'].includes(b.role)||!['nl','en','de','es','ar'].includes(b.language))return reply(400,{error:'Complete and confirm employee invitation'});
 const queued=await caller.rpc('request_staff_invite',{p_email:b.email,p_name:b.name,p_role:b.role,p_language:b.language,p_confirm:true});
 if(queued.error)return reply(409,{error:queued.error.message});
 const claimed=await server.rpc('claim_staff_invite',{p_id:queued.data});if(claimed.error)return reply(409,{error:'Invitation already processing or unavailable'});const invitation=claimed.data;
 try{
  // A recovered Auth user does not prove that the earlier email was accepted.
  if(invitation.invitee)throw Error('Existing invitation needs delivery review');
  let id=null;
  if(!id){const sent=await server.auth.admin.inviteUserByEmail(invitation.email,{redirectTo:'https://nexint.eu/set-password.html',data:{nexora_staff_invite:invitation.id,company_name:'Nexora International B.V.',language:invitation.language}});if(sent.error||!sent.data.user)throw Error('Invitation unavailable');id=sent.data.user.id;}
  const finished=await server.rpc('finish_staff_invite',{p_id:invitation.id,p_lease:invitation.lease,p_user:id});if(finished.error)throw finished.error;
  return reply(200,{sent:true,role:invitation.role});
 }catch{
  await server.rpc('fail_staff_invite',{p_id:invitation.id,p_lease:invitation.lease});
  return reply(502,{error:'Invitation needs review. If the email already exists, use the existing-account form. Do not send duplicate invitations.'});
 }
});
