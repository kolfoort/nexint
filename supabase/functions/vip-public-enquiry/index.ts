import {createClient} from 'npm:@supabase/supabase-js@2.102.0';
import nodemailer from 'npm:nodemailer@7.0.11';
import {validateEnquiry} from './validation.mjs';
const origins=new Set(['https://vipcapital.eu','https://www.vipcapital.eu']);
Deno.serve(async request=>{
 const origin=request.headers.get('origin')||'';
 const headers={'Access-Control-Allow-Origin':origins.has(origin)?origin:'https://vipcapital.eu','Vary':'Origin','Access-Control-Allow-Headers':'content-type, authorization, apikey','Access-Control-Allow-Methods':'POST, OPTIONS','Cache-Control':'no-store'};
 const reply=(status:number,message:string)=>Response.json({message},{status,headers});
 if(!origins.has(origin))return reply(403,'Request not permitted');
 if(request.method==='OPTIONS')return new Response(null,{status:204,headers});
 if(request.method!=='POST')return reply(405,'POST required');
 if(!request.headers.get('content-type')?.startsWith('application/json'))return reply(415,'JSON required');
 let data;
 try{const raw=await request.text();if(new TextEncoder().encode(raw).length>24000)return reply(413,'Request too large');data=validateEnquiry(JSON.parse(raw));}catch{return reply(400,'Please check your details');}
 if(data.spam)return reply(200,'Message received');
 const user='jp@kolfoort.com',password=Deno.env.get('KOLFOORT_JP_MAIL_PASSWORD'),salt=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
 if(!user||!password||!salt)return reply(503,'Message delivery is not configured');
 // Hash the gateway-provided address; never retain the address or message body in rate-limit records.
 const ip=request.headers.get('x-real-ip')||request.headers.get('x-forwarded-for')?.split(',')[0].trim();
 if(!ip)return reply(503,'Please try again later');
 const hash=Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(salt+':'+ip)))).map(v=>v.toString(16).padStart(2,'0')).join('');
 const db=createClient(Deno.env.get('SUPABASE_URL')!,Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,{auth:{persistSession:false}});
 const limit=await db.rpc('claim_public_enquiry_slot',{p_key:hash});
 if(limit.error)return reply(503,'Please try again later');
 if(limit.data!==true)return reply(429,'Please try again later');
 const transport=nodemailer.createTransport({host:'smtp.transip.email',port:465,secure:true,auth:{user,pass:password},tls:{minVersion:'TLSv1.2',rejectUnauthorized:true},connectionTimeout:12000,greetingTimeout:12000,socketTimeout:20000});
 try{
  const result=await transport.sendMail({from:{name:'VIP Capital via Kolfoort.com',address:user},to:'info@kolfoort.com',replyTo:{name:data.name,address:data.email},subject:'[VIP Capital] '+data.subject,text:['VIP Capital website enquiry','',`Name: ${data.name}`,`Company: ${data.company||'—'}`,`Email: ${data.email}`,`Language: ${data.language}`,'',data.message].join('\n')});
  if(!result.accepted?.length)return reply(502,'Message could not be delivered');
  return reply(200,'Message sent');
 }catch{return reply(502,'Message could not be delivered');}finally{transport.close();}
});
