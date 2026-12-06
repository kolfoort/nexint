import {getLanguage} from './portal-language.js?v=20261205-languagefix1';
import {inboxText as t} from './inbox-copy.js?v=20261206-current-signatures1';
import {inboxEscape as e} from './inbox-core.js?v=20261206-current-signatures1';
const names={nl:'Nederlands',en:'English',de:'Deutsch',es:'Español',ar:'العربية'};
export function mountInboxTranslation(target,{edge,id,kind,readText=()=>null,signal}){
 target._translationAbort?.abort();const abort=new AbortController();target._translationAbort=abort;const language=getLanguage();let busy=false,snapshot=null,poll=null,attempts=0;
 const stop=()=>{abort.abort();clearTimeout(poll)};signal?.addEventListener('abort',stop,{once:true});abort.signal.addEventListener('abort',()=>clearTimeout(poll),{once:true});
 const active=()=>!abort.signal.aborted&&target.isConnected;
 target.innerHTML=`<section class="inbox-translation" dir="${language==='ar'?'rtl':'ltr'}"><div class="translation-heading"><h4>${t(kind==='source'?'sourceTranslation':'replyTranslation')} · ${names[language]}</h4><button type="button" class="secondary" data-translate>${t('translateNow')}</button></div><p data-translation-status role="status" aria-live="polite"></p><div data-translation-output></div><small>${t('translationInternal')}</small></section>`;
 const status=value=>{if(active())target.querySelector('[data-translation-status]').textContent=value};
 function current(){const text=readText();return text?{subject:text.subject.trim(),body:text.body.trim(),language:text.language}:null}
 function output(result){target.querySelector('[data-translation-output]').innerHTML=`<strong>${e(result.subject)}</strong>${result.summary?`<p><b>${t('summary')}</b><br>${e(result.summary)}</p>`:''}<pre>${e(result.body)}</pre>`}
 function changed(){if(kind!=='reply'||snapshot===null||!active())return;if(JSON.stringify(current())!==snapshot){target.querySelector('[data-translation-output]').replaceChildren();status(t('translationChanged'))}}
 async function run(retry=false){
  if(busy||!active())return;const working=kind==='reply'?current():null;if(kind==='reply'&&!working?.body){status(t('translationEmpty'));return}
  snapshot=JSON.stringify(working);target.querySelector('[data-translation-output]').replaceChildren();
  if(kind==='reply'&&working.language===language){status(t('translationSame'));return}
  busy=true;target.querySelector('[data-translate]').disabled=true;status(t('translating'));
  try{
   const response=await edge('translate',{id,kind,language,working,retry});if(!active())return;
   if(kind==='reply'&&JSON.stringify(current())!==snapshot){status(t('translationChanged'));return}
   if(response.state==='processing'){status(t('translating'));if(attempts++<12)poll=setTimeout(()=>run(false),5000);else status(t('translationFailed'));return}
   if(response.state!=='ready'||!response.result)throw Error('Translation unavailable');attempts=0;
   if(response.same_language){status(t('translationSame'));return}
   output(response.result);status(response.cached?t('translationCached'):t('translationReady'));
  }catch{status(t('translationFailed'))}finally{busy=false;if(active())target.querySelector('[data-translate]').disabled=false}
 }
 target.querySelector('[data-translate]').addEventListener('click',()=>{clearTimeout(poll);attempts=0;void run(true)},{signal:abort.signal});
 if(kind==='reply')target.closest('form')?.addEventListener('input',event=>{if(!target.contains(event.target))changed()},{signal:abort.signal});
 queueMicrotask(()=>{if(active())void run()});return stop;
}
