import vm from 'node:vm';import fs from 'node:fs/promises';import assert from 'node:assert/strict';import ts from 'typescript';
import {INBOX_MAILBOX,inboxMail,intakeFlags,inboxAIRequest,parseInboxAI} from '../inbox-core.js';
let handler,owner=true,sending=false,approved=false,claimed=false,failSMTP=false,transmissions=0,finished=[];
const actor='1df95ca6-aae3-495b-831d-4fec872e0ba9',job='00000000-0000-0000-0000-000000000001';
const payload={from:INBOX_MAILBOX,to:'fixture@example.invalid',subject:'Approved subject',body:'Approved body, never request body.',language:'en',ai_assisted:true,template_version:1};
const server={auth:{getUser:async()=>({data:{user:{id:owner?actor:'other'}},error:null})},rpc:async(name,args)=>{
 if(name==='inbox_service_context')return{data:{approver:actor,send_enabled:sending,sync_enabled:false}};
 if(name==='inbox_claim_worker')return{data:false};
 if(name==='inbox_claim_send'){if(claimed||!approved)return{error:{code:'DENIED'}};claimed=true;return{data:{id:job,message_id:'m',lease:'lease',smtp_message_id:'<fixture@nexint.eu>',payload}}}
 if(name==='inbox_finish_send'){finished.push(args);return{data:null}}
 return{error:{code:'UNKNOWN'}};
}};
const caller={rpc:async(name,args)=>{if(name==='my_portal_security')return{data:{active:true,allowed:true,admin:owner}};if(name==='inbox_approve_send'){if(!approved||claimed)return{error:{code:'DENIED'}};return{data:{id:job}}}return{error:{code:'DENIED'}}}};
const nodemailer={createTransport(options){if(options.streamTransport)return{sendMail:async()=>({message:Buffer.from('fixture MIME')})};return{close(){},sendMail:async()=>{transmissions++;if(failSMTP)throw Error('uncertain');return{accepted:['fixture@example.invalid']}}}}};
class ImapFlow{async connect(){}async list(){return[]}async logout(){}close(){}}
const env={SUPABASE_URL:'https://fixture.invalid',SUPABASE_SERVICE_ROLE_KEY:'server-fixture',SUPABASE_ANON_KEY:'anon-fixture',NEXORA_SMTP_PASSWORD:'nonsecret-test-fixture'};
const sandbox={Deno:{env:{get:k=>env[k]},serve:fn=>handler=fn},createClient:(_url,key)=>key==='server-fixture'?server:caller,ImapFlow,nodemailer,Buffer,INBOX_MAILBOX,inboxMail,intakeFlags,inboxAIRequest,parseInboxAI,Response,Request,AbortSignal,URL,crypto:globalThis.crypto,fetch:()=>{throw Error('Unexpected network request')},console};
const source=(await fs.readFile('supabase/functions/inbox/index.ts','utf8')).replace(/^import .*$/gm,'');const js=ts.transpileModule(source,{compilerOptions:{module:ts.ModuleKind.ESNext,target:ts.ScriptTarget.ES2022}}).outputText;vm.runInNewContext(js,sandbox);
async function post(body,token=true){return handler(new Request('https://fixture.invalid',{method:'POST',headers:{'content-type':'application/json',...(token?{'x-portal-authorization':'Bearer fixture'}:{})},body:JSON.stringify(body)}))}
assert.equal((await post({action:'send',confirm:true,revision:1},false)).status,401);
assert.equal((await post({action:'sync',worker_token:'wrong'},false)).status,403);
owner=false;assert.equal((await post({action:'send',confirm:true,revision:1})).status,403);owner=true;
assert.equal((await post({action:'send',confirm:true,revision:1})).status,409);assert.equal(transmissions,0);
sending=true;assert.equal((await post({action:'send',confirm:false,revision:1})).status,400);assert.equal((await post({action:'send',confirm:true,revision:1})).status,409);assert.equal(transmissions,0);
approved=true;assert.equal((await post({action:'send',id:'m',confirm:true,revision:1,body:'UNAPPROVED replacement',to:'evil@example.invalid'})).status,200);assert.equal(transmissions,1);assert.equal(finished[0].p_sent,true);
assert.equal((await post({action:'send',id:'m',confirm:true,revision:1})).status,409);assert.equal(transmissions,1);
claimed=false;failSMTP=true;assert.equal((await post({action:'send',id:'m',confirm:true,revision:2})).status,409);assert.equal(transmissions,2);assert.equal(finished.at(-1).p_sent,false);assert.equal((await post({action:'send',id:'m',confirm:true,revision:2})).status,409);assert.equal(transmissions,2);
console.log('PASS actual inbox handler: anonymous/invalid-worker/trader rejected, disabled mode and missing approval block SMTP, body/recipient come only from frozen job, uncertain send never automatically retried. Fake transport only.');
