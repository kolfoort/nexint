// Native disclosure controls preserve the actual forms, handlers and unsaved draft fields.
export function revealInbox(target){for(let node=target;node;node=node.parentElement)if(node.tagName==='DETAILS')node.open=true;}
export function decorateInbox(root,{t,key='',attachments=0,draft=false}={}){
 const detail=root.querySelector('.inbox-detail');if(!detail)return;
 let states={};try{states=JSON.parse(sessionStorage.getItem('nexora-inbox-folds:'+key)||'{}')}catch{}
 function fold(node,id,title,open=false){if(!node||node.parentElement?.matches('[data-inbox-fold]'))return;const box=document.createElement('details');box.className='inbox-fold';box.dataset.inboxFold=id;box.open=Object.hasOwn(states,id)?states[id]:open;const summary=document.createElement('summary');summary.textContent=title;node.before(box);box.append(summary,node);node.classList.add('inbox-fold-body');const heading=node.querySelector(':scope > h3,:scope > h4,:scope > strong');if(heading)heading.hidden=true;return box;}
 for(const [stage,label,open] of [['read','readStep',true],['write','writeStep',draft],['review','finalStep',false]])fold(detail.querySelector('[data-workflow-stage="'+stage+'"]'),'stage-'+stage,(['read','write','review'].indexOf(stage)+1)+'. '+t(label),open);
 fold(detail.querySelector('.inbox-summary'),'summary',t('summary'),true);
 fold(detail.querySelector('.inbox-intake-grid > section:first-child'),'original',t('original'),false);
 fold(detail.querySelector('.inbox-document-review'),'documents',t('documentsHeading')+' · '+attachments,attachments>0);
 const doc=detail.querySelector('.inbox-document-review'),question=doc?.querySelector('.analysis-label');
 if(question&&!question.closest('[data-inbox-fold="assessment-focus"]')){const group=document.createElement('div');question.before(group);group.append(question);const presets=doc.querySelector('.analysis-presets');if(presets)group.append(presets);fold(group,'assessment-focus',t('analysisQuestion'),false);}
 fold(detail.querySelector('.inbox-handoff'),'handoff',t('handoffTitle'),true);
 fold(detail.querySelector('.inbox-rewrite'),'rewrite',t('rewriteTitle'),true);
 fold(detail.querySelector('.desk-files'),'outgoing-files',t('outgoingFiles'),false);
 fold(detail.querySelector('.inbox-context'),'context',t('contextHeading'),false);
 const form=detail.querySelector('#inbox-draft'),cc=form?.querySelector('[name=cc]')?.closest('label'),subject=form?.querySelector('[name=subject]')?.closest('label');
 // Keep composing tools discoverable even when the write section is collapsed.
 const identity=detail.querySelector('[name=reply_persona]'),rewrite=detail.querySelector('[data-inbox-rewrite]');
 if((identity||rewrite)&&!detail.querySelector('[data-inbox-compose-tools]')){
  const tools=document.createElement('div');tools.className='inbox-compose-tools';tools.dataset.inboxComposeTools='';
  detail.querySelector('.inbox-steps')?.before(tools);
  if(identity){identity.setAttribute('form','inbox-draft');tools.append(identity.closest('label'));}
  if(rewrite){const button=document.createElement('button');button.type='button';button.className='secondary';button.dataset.inboxOpenRewrite='';button.textContent=t('rewriteTitle');tools.append(button);}
 }
 if(cc&&subject&&!cc.closest('[data-inbox-fold="copies"]')){const group=document.createElement('div');cc.before(group);let node=cc;while(node&&node!==subject){const next=node.nextSibling;group.append(node);node=next;}fold(group,'copies','CC / BCC',Boolean(form.elements.cc.value||form.elements.bcc.value));}
 if(!detail.querySelector('[data-inbox-fold-controls]')){const controls=document.createElement('div');controls.className='inbox-fold-controls';controls.dataset.inboxFoldControls='';for(const [action,label]of[['expand','expandAll'],['collapse','collapseAll']]){const button=document.createElement('button');button.type='button';button.className='secondary';button.dataset.inboxFoldAction=action;button.textContent=t(label);controls.append(button);}detail.querySelector('.inbox-steps')?.after(controls);}
 if(!detail._inboxFoldEvents){detail._inboxFoldEvents=true;
 detail.addEventListener('toggle',event=>{const box=event.target;if(!box.matches('[data-inbox-fold]'))return;states[box.dataset.inboxFold]=box.open;try{sessionStorage.setItem('nexora-inbox-folds:'+key,JSON.stringify(states))}catch{}},true);
 detail.addEventListener('click',event=>{const button=event.target.closest('[data-inbox-fold-action]');if(!button)return;detail.querySelectorAll('details').forEach(box=>box.open=button.dataset.inboxFoldAction==='expand');});
 detail.addEventListener('click',event=>{if(!event.target.closest('[data-inbox-open-rewrite]'))return;const target=detail.querySelector('.rewrite-instruction');if(!target)return;revealInbox(target);target.scrollIntoView?.({behavior:'smooth',block:'center'});target.focus({preventScroll:true});});
 detail.addEventListener('invalid',event=>revealInbox(event.target),true);
 }
}
