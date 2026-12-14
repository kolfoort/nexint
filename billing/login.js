import {verifyAuthenticator} from './verify-authenticator.js?v=mfa-choice-20261203';
import {loginAccess} from './login-access.js?v=20261214-session1';
import {config} from './portal-config.js';
import {portalAuthStorage as portalStorage} from '../portal-auth-storage.js?v=20261211-remember1';
import {createClient} from 'https://esm.sh/@supabase/supabase-js@2.102.0';
const db=createClient(config.url,config.publishableKey,{auth:{storage:portalStorage,persistSession:true,autoRefreshToken:true,detectSessionInUrl:false}});
const $=id=>document.getElementById(id);let factorId;
function checked(result){if(result.error)throw result.error;return result.data}
async function finish(){
 const access=await loginAccess(db);
 if(access.step==='login')return;
 if(access.step==='ready'){const params=new URL(location.href).searchParams;const concept=params.get('concept');location.replace(params.get('next')==='product'?'./product-invoice.html'+(/^[a-f0-9-]{36}$/.test(concept||'')?'?concept='+encodeURIComponent(concept):''):'./index.html#invoices');return;}
 factorId=access.factorId;
 $('factor').replaceChildren(...access.factors.map(f=>{const option=document.createElement('option');option.value=f.id;option.textContent=f.name;return option}));
 $('factor').value=factorId;
 $('login').hidden=true;$('mfa').hidden=false;$('status').textContent='Bevestig je login met je authenticator.';$('code').focus();
}

async function run(form,fn){$('error').hidden=true;const button=form.querySelector('button[type="submit"]');button.disabled=true;try{await fn()}catch(error){$('error').textContent=error.message;$('error').hidden=false}finally{button.disabled=false}}
$('remember').checked=localStorage.getItem('vip-remember-device')==='yes';
$('login').onsubmit=e=>{e.preventDefault();run($('login'),async()=>{if($('remember').checked)localStorage.setItem('vip-remember-device','yes');else localStorage.removeItem('vip-remember-device');checked(await db.auth.signInWithPassword({email:$('email').value.trim(),password:$('password').value}));$('password').value='';await finish()})};
$('mfa').onsubmit=e=>{e.preventDefault();run($('mfa'),async()=>{
 const code=$('code').value.replace(/\s/g,'');$('code').value='';
 await verifyAuthenticator(db,$('factor').value,code);
 await finish();
})};
$('cancel').onclick=async()=>{await db.auth.signOut({scope:'local'});location.reload()};
finish().catch(error=>{$('error').textContent=error.message;$('error').hidden=false});
