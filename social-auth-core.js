export const metaSettings=Object.freeze({appId:'1479979337455291',configId:'1743603903907500',businessId:'1191982923444974',accountId:'17841467506447918',username:'nexora_int',version:'v27.0',redirect:'https://inndqvdryjiupfzkzsdl.supabase.co/functions/v1/social-publish',returnUrl:'https://hub.nexint.eu/workspace.html#social'});
export async function hashState(value){return Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(value))),b=>b.toString(16).padStart(2,'0')).join('');}
export function newOAuthState(){return Array.from(crypto.getRandomValues(new Uint8Array(32)),b=>b.toString(16).padStart(2,'0')).join('');}
export function loginUrl(state){if(!/^[a-f0-9]{64}$/.test(state))throw Error('Invalid state');const u=new URL('https://www.facebook.com/dialog/oauth');u.search=new URLSearchParams({client_id:metaSettings.appId,config_id:metaSettings.configId,redirect_uri:metaSettings.redirect,response_type:'code',override_default_response_type:'true',prompt:'login',state}).toString();return u.href;}
export async function exchangeInstagramCode(code,secret,{fetcher=fetch,now=Date.now()}={}){
 if(!secret||typeof code!=='string'||code.length<8||code.length>4096)throw Error('Invalid authorization');
 const api='https://graph.facebook.com/'+metaSettings.version;
 const request=async(url,init)=>{const r=await fetcher(url,{...init,redirect:'error',signal:AbortSignal.timeout(20000)});if(!r.ok)throw Error('Provider authorization failed');return r.json();};
 const result=await request(api+'/oauth/access_token',{method:'POST',body:new URLSearchParams({client_id:metaSettings.appId,client_secret:secret,code,redirect_uri:metaSettings.redirect})});
 if(typeof result.access_token!=='string'||result.access_token.length<20)throw Error('Missing token');
 const headers={Authorization:'Bearer '+result.access_token};
 const business=await request(api+'/me?fields=client_business_id',{headers});
 if(String(business.client_business_id)!==metaSettings.businessId)throw Error('Wrong business');
 const accounts=await request(api+'/me/assigned_instagram_accounts?fields=id,username',{headers});
 if(!accounts.data?.some(a=>String(a.id)===metaSettings.accountId&&String(a.username).toLowerCase()===metaSettings.username))throw Error('Wrong Instagram account');
 const permissions=await request(api+'/me/permissions',{headers});
 for(const name of ['instagram_basic','instagram_content_publish'])if(!permissions.data?.some(p=>p.permission===name&&p.status==='granted'))throw Error('Missing permission');
 const expires=Number(result.expires_in);if(!Number.isFinite(expires)||expires<=300||expires>61*86400)throw Error('Unconfirmed token expiry');
 return {token:result.access_token,expiresAt:new Date(now+expires*1000).toISOString()};
}
