import {getLanguage} from './portal-language.js?v=20261205-languagefix1';
import {securityCopy} from './account-security-copy.js?v=20261029-multi1';
import {mountWorkspaceLink} from './workspace-nav.js';
const watched=new WeakSet();
export function securityDestination(){
 const destination=location.pathname+location.search+location.hash;
 return '/account-security.html?return='+encodeURIComponent(destination);
}
export async function ensurePortalSecurity(db){
 const {data,error}=await db.auth.getSession();if(error)throw error;
 if(!data.session){location.replace('/client-login.html');return false;}
 const result=await db.rpc('my_portal_security');if(result.error)throw result.error;
 if(!result.data?.active)throw Error((securityCopy[getLanguage()]||securityCopy.en).inactive);
 if(!result.data.allowed){location.replace(securityDestination());return false;}
 const pendingId='mfa-enrollment-prompt';
 const existingPrompt=document.getElementById(pendingId);
 if(result.data.mfa_deferred&&!result.data.enrolled){
  if(!existingPrompt){
   const copy=({en:['Secure your account','Set up two-step verification'],nl:['Beveilig je account','Tweestapsverificatie instellen'],de:['Konto schützen','Zwei-Faktor-Authentifizierung einrichten'],es:['Protege tu cuenta','Configurar verificación en dos pasos'],ar:['حماية حسابك','إعداد التحقق بخطوتين']})[getLanguage()]||['Secure your account','Set up two-step verification'];
   const box=document.createElement('section');box.id=pendingId;box.className='panel';box.style.cssText='margin:16px 0;padding:16px 20px;border-left:3px solid #c9a227;display:flex;align-items:center;justify-content:space-between;gap:14px;flex-wrap:wrap';
   const title=document.createElement('strong');title.textContent=copy[0];const a=document.createElement('a');a.className='button secondary';a.href=securityDestination();a.textContent=copy[1];box.append(title,a);document.querySelector('main')?.prepend(box);
  }
 }else existingPrompt?.remove();
 const text=(securityCopy[getLanguage()]||securityCopy.en).securityLink;
 for(const nav of document.querySelectorAll('header nav'))if(!nav.querySelector('[data-security-link]')){const a=document.createElement('a');a.href=securityDestination();a.dataset.securityLink='';a.dataset.i18nSkip='';a.textContent=text;nav.append(a)}
 if(!watched.has(db)){
  watched.add(db);let checking=false;
  const recheck=()=>{if(checking||document.visibilityState==='hidden')return;checking=true;ensurePortalSecurity(db).catch(()=>location.replace(securityDestination())).finally(()=>{checking=false})};
  db.auth.onAuthStateChange(event=>{if(['TOKEN_REFRESHED','MFA_CHALLENGE_VERIFIED'].includes(event))setTimeout(recheck,0)});
  document.addEventListener('visibilitychange',recheck);window.addEventListener('pageshow',event=>{if(event.persisted)recheck()});
 }
 mountWorkspaceLink();return true;
}
