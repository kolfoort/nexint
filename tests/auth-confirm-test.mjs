import {JSDOM} from 'jsdom';
import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
const html=await fs.readFile('auth-confirm.html','utf8'),token='a'.repeat(56);
for(const success of [true,false]){
 const dom=new JSDOM(html,{url:'https://example.invalid/auth-confirm.html?token_hash='+token,runScripts:'outside-only'});
 let calls=0,cleaned=0,navigated=0;
 const root=dom.window.document.getElementById('auth-confirm');dom.window.getLanguage=()=> 'en';dom.window.config={url:'https://example.invalid',publishableKey:'fixture-public-key'};const source=(await fs.readFile('auth-confirm.js','utf8')).replace(/^import .*$/gm,'').replace('export function','function').replace(/^if\(typeof document.*$/gm,'');dom.window.eval(source+'\nwindow.mountAuthConfirm=mountAuthConfirm');
 const loadClient=async()=>({createClient(_url,_key,options){
  assert.equal(options.auth.detectSessionInUrl,false);
  return {auth:{async verifyOtp(args){
   calls++;assert.equal(args.token_hash,token);assert.equal(args.type,'email');
   return success?{data:{session:{user:{id:'fixture'}}}}:{error:{message:token}};
  }}};
 }});
 dom.window.mountAuthConfirm(root,{search:'?token_hash='+token+'&next=https://evil.invalid',clean:()=>cleaned++,storage:{},navigate:()=>navigated++,loadClient});
 assert.equal(cleaned,1);assert.equal(calls,0);assert.ok(!root.textContent.includes(token));
 const b=root.querySelector('#auth-continue');await b.onclick();assert.equal(calls,1);assert.equal(navigated,success?1:0);
 await b.onclick();assert.equal(calls,1);assert.ok(!root.textContent.includes(token));dom.window.close();
}
assert.ok(html.includes('no-referrer'));
console.log('PASS: no authentication on email-link open, explicit one-time verification, token removed from URL, no token reflection, fixed redirect and generic failure. Local fixtures only.');
