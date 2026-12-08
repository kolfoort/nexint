import {inboxAssessmentReference} from './inbox-assessment.js?v=20261208-assessment-reply1';
import {inboxHandoffInstruction} from './inbox-handoff.js?v=20261208-assessment-reply1';
import {mountInboxTranslation} from './inbox-translation.js?v=20261206-onboarding1';
import {inboxText as t} from './inbox-copy.js?v=20261208-assessment-reply1';
import {inboxEscape as e} from './inbox-core.js?v=20261206-onboarding1';
const check=r=>{if(r.error)throw r.error;return r.data};
const same=(a,b)=>['to','subject','body','language','assigned'].every(k=>(a[k]??null)===(b[k]??null))&&['cc','bcc'].every(k=>JSON.stringify(a[k]||[])===JSON.stringify(b[k]||[]));
export function mountInboxRewrite(target,{db,edge,message,readWorking,onApplied,onPending,notice,available=true,signal}){
 target._rewriteAbort?.abort();const abort=new AbortController();target._rewriteAbort=abort;let versions=[],busy=false,dialog=null,selectedAssessment=null;
 abort.signal.addEventListener('abort',()=>{dialog?.remove();dialog=null},{once:true});const stop=()=>{abort.abort()};signal?.addEventListener('abort',stop,{once:true});
 target.innerHTML=`<section class="inbox-rewrite"><h4>${t('rewriteTitle')}</h4><label>${t('instructionLabel')}<textarea class="rewrite-instruction" rows="2" maxlength="2000" placeholder="${e(t('instructionPlaceholder'))}"></textarea></label><div class="rewrite-presets">${[['shorter','cmdShorter'],['longer','cmdLonger'],['businessTone','cmdBusiness'],['warmer','cmdWarmer'],['focusMissing','cmdFocus'],['moreDirect','cmdDirect']].map(([label,key])=>`<button type="button" class="secondary" data-rewrite-preset="${key}">${t(label)}</button>`).join('')}</div><button type="button" class="secondary" data-rewrite-action="generate">${t('rewriteButton')}</button><p class="rewrite-status" role="status" aria-live="polite"></p><small>${t('rewriteRule')}</small><details class="rewrite-history"><summary>${t('versions')}</summary><div data-rewrite-history></div></details><button type="button" class="secondary" data-rewrite-restore hidden>${t('restoreDraft')}</button></section>`;
 const status=s=>{if(!abort.signal.aborted)target.querySelector('.rewrite-status').textContent=s};
 function controls(){target.querySelectorAll('button').forEach(b=>b.disabled=busy||!available);const f=target.querySelector('textarea');f.disabled=busy}
 function history(){const restore=target.querySelector('[data-rewrite-restore]');restore.hidden=!versions.some(v=>v.state==='applied');const node=target.querySelector('[data-rewrite-history]');node.innerHTML=versions.length?versions.map(v=>`<button type="button" class="secondary" data-rewrite-view="${e(v.id)}">${e(new Date(v.created_at).toLocaleString(document.documentElement.lang||'en',{dateStyle:'short',timeStyle:'short'}))} · ${e(v.instruction.slice(0,90))}${v.state==='applied'?' · '+t('usedVersion'):''}</button>`).join(''):`<p>${t('noVersions')}</p>`}
 async function loadVersions(){versions=check(await db.rpc('inbox_rewrite_versions',{p_message:message.id}))||[];if(!abort.signal.aborted){selectedAssessment=selectedAssessment||versions.filter(v=>v.state==='applied').map(v=>inboxAssessmentReference(v.instruction)).find(Boolean)||null;history();controls()}}
 function close(){dialog?.querySelector('[data-proposal-translation]')?._translationAbort?.abort();const d=dialog;dialog=null;d?.remove();onPending(false)}
 function show(version){
  close();dialog=document.createElement('dialog');dialog.className='inbox-rewrite-dialog';const result=version.result;
  dialog.innerHTML=`<div class="rewrite-dialog-head"><h2>${t('proposal')}</h2><button type="button" class="secondary" data-rewrite-dialog="close">${t('backToDraft')}</button></div><p>${e(version.instruction)}</p>${result?`<label>${t('subject')}<input readonly value="${e(result.subject)}"></label><label>${t('body')}<textarea readonly rows="12">${e(result.body)}</textarea></label><div data-proposal-translation></div><details open><summary>${t('changes')}</summary><div class="rewrite-comparison"><div><strong>${t('previousDraft')}</strong><pre>${e(version.working_draft.body)}</pre></div><div><strong>${t('proposal')}</strong><pre>${e(result.body)}</pre></div></div></details><p>${t('rewriteRule')}</p><p data-rewrite-changed class="inbox-note" hidden>${t('rewriteChanged')}</p><div class="rewrite-dialog-actions"><button type="button" class="secondary" data-rewrite-dialog="close">${t('keepDraft')}</button><button type="button" data-rewrite-dialog="apply">${t('useVersion')}</button></div>`:`<p>${t(version.state==='failed'?'rewriteFailed':'generating')}</p>`}`;
  document.body.append(dialog);if(result)mountInboxTranslation(dialog.querySelector('[data-proposal-translation]'),{edge,id:message.id,kind:'reply',readText:()=>result,signal:abort.signal});const validate=()=>{const apply=dialog?.querySelector('[data-rewrite-dialog="apply"]');if(!apply)return;const stale=version.state!=='ready'||version.source_revision!==message.revision||!same(readWorking(),version.working_draft);apply.disabled=stale||busy;dialog.querySelector('[data-rewrite-changed]').hidden=!stale};
  validate();onPending(true);dialog.addEventListener('cancel',event=>{event.preventDefault();close()},{signal:abort.signal});
  dialog.addEventListener('click',async event=>{const action=event.target.closest('[data-rewrite-dialog]')?.dataset.rewriteDialog;if(action==='close'){close();return}if(action!=='apply'||busy)return;if(!same(readWorking(),version.working_draft)){validate();return}busy=true;validate();status(t('applying'));
   try{check(await db.rpc('inbox_apply_rewrite',{p_id:version.id,p_revision:message.revision}));close();await onApplied();notice(t('rewriteApplied'))}catch{status(t('rewriteChanged'));validate()}finally{busy=false;controls();validate()}
  },{signal:abort.signal});
  const form=target.closest('form');form?.addEventListener('input',validate,{signal:abort.signal});
  if(dialog.showModal)dialog.showModal();else dialog.setAttribute('open','');
 }
 target.addEventListener('nexora-use-assessment',event=>{const id=event.detail?.id;if(inboxAssessmentReference('[ASSESSMENT:'+id+']'))selectedAssessment=id;},{signal:abort.signal});
 target.addEventListener('click',async event=>{
  const preset=event.target.closest('[data-rewrite-preset]');if(preset){target.querySelector('textarea').value=t(preset.dataset.rewritePreset);target.querySelector('[data-rewrite-action=generate]').click();return}
  if(event.target.closest('[data-rewrite-restore]')){const old=versions.find(v=>v.state==='applied');const form=target.closest('form');if(old&&form){form.elements.body.value=old.working_draft.body;form.elements.subject.value=old.working_draft.subject;form.elements.body.dispatchEvent(new Event('input',{bubbles:true}));}return;}
  const view=event.target.closest('[data-rewrite-view]');if(view){const v=versions.find(v=>v.id===view.dataset.rewriteView);if(v)show(v);return}
  if(!event.target.closest('[data-rewrite-action="generate"]')||busy||!available)return;
  const instruction=target.querySelector('textarea').value.trim();let working;try{working=readWorking()}catch{status(t('failed'));return}if(!instruction){status(t('rewriteNeedsText'));return}
  busy=true;controls();onPending(true);status(t('generating'));
  try{const response=await edge('rewrite',{id:message.id,revision:message.revision,request_id:crypto.randomUUID(),instruction:((selectedAssessment?'[ASSESSMENT:'+selectedAssessment+'] ':'')+inboxHandoffInstruction(message,working)+instruction).slice(0,2000),working});if(abort.signal.aborted)return;await loadVersions();busy=false;controls();const version=versions.find(v=>v.id===response.rewrite);if(version){show(version);status(t('rewriteReady'))}else{onPending(false);status(t('rewriteFailed'))}}
  catch{onPending(false);status(t('rewriteFailed'));await loadVersions().catch(()=>{})}finally{busy=false;controls()}
 },{signal:abort.signal});
 controls();if(!available)status(t('rewriteConnection'));
 void loadVersions().catch(()=>{target.querySelector('.rewrite-history').hidden=true});
 return stop;
}
