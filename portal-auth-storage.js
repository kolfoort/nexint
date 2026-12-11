// Remember Supabase sessions on this device. MFA and account authorization stay server-enforced.
// Storage keys are supplied by the auth client; no credentials are logged or transmitted here.
export function createPortalAuthStorage(persistent,temporary){
 const marker=key=>'nexora-auth-migrated:'+key;
 return {
  getItem(key){
   try{
    const saved=persistent.getItem(key);if(saved!==null){temporary.setItem(key,saved);return saved;}
    if(persistent.getItem(marker(key)))return null;
    const previous=temporary.getItem(key);
    if(previous!==null)persistent.setItem(key,previous);
    persistent.setItem(marker(key),'1');return previous;
   }catch{return temporary.getItem(key);}
  },
  setItem(key,value){
   try{persistent.setItem(key,value);persistent.setItem(marker(key),'1');temporary.setItem(key,value);}
   catch{temporary.setItem(key,value);}
  },
  removeItem(key){
   // Keep the migration marker: a stale tab must never resurrect a signed-out session.
   try{persistent.removeItem(key);persistent.setItem(marker(key),'1');}catch{}
   temporary.removeItem(key);
  }
 };
}
const unavailable={getItem(){throw Error('Persistent browser storage unavailable');},setItem(){throw Error('Persistent browser storage unavailable');},removeItem(){}};
let persistent;try{persistent=window.localStorage;}catch{persistent=unavailable;}
export const portalAuthStorage=createPortalAuthStorage(persistent,window.sessionStorage);
