// Reorganise existing controls without replacing draft fields or their handlers.
export function revealInbox(target){
 for(let node=target;node;node=node.parentElement){if(node.tagName==='DETAILS')node.open=true;if(node.dataset?.inboxPane){node.closest('.inbox-detail')?._inboxShowPanel?.(node.dataset.inboxPane);}}
}
export function decorateInbox(root,{t,key='',attachments=0,draft=false,locked=false,status='',owner=false,stage='read',onStage=()=>{}}={}){
 const detail=root.querySelector('.inbox-detail');if(!detail)return;
 const panes={read:detail.querySelector('[data-workflow-stage=read]'),write:detail.querySelector('[data-workflow-stage=write]'),review:detail.querySelector('[data-workflow-stage=review]'),context:detail.querySelector('.inbox-context')};
 for(const [name,node]of Object.entries(panes)){if(!node)continue;node.dataset.inboxPane=name;node.querySelector(':scope > h3')?.setAttribute('hidden','');node.querySelector(':scope > .inbox-stage-help')?.setAttribute('hidden','');}
 function fold(node,id,title,open=false){if(!node||node.parentElement?.matches('[data-inbox-fold]'))return;const box=document.createElement('details');box.className='inbox-fold';box.dataset.inboxFold=id;box.open=open;const summary=document.createElement('summary');summary.textContent=title;node.before(box);box.append(summary,node);node.classList.add('inbox-fold-body');node.querySelector(':scope > h3,:scope > h4')?.setAttribute('hidden','');return box;}
 if(!detail.dataset.mailLayout){
  detail.dataset.mailLayout='2';root.classList.add('inbox-redesign');root.classList.toggle('inbox-message-open',root.dataset.inboxList!=='true');
  const back=document.createElement('button');back.type='button';back.className='secondary inbox-back';back.textContent=t('backInbox');back.onclick=()=>{root.dataset.inboxList='true';root.classList.remove('inbox-message-open');detail._inboxShowPanel('read');root.querySelector('.inbox-list')?.scrollIntoView?.({block:'start'});};detail.prepend(back);
  const nav=detail.querySelector('.inbox-steps');nav.replaceChildren();nav.className='inbox-tabs';nav.setAttribute('role','tablist');
  for(const [name,label]of [['read','conversationTab'],['write','answerTab'],['context','dossierTab']]){const button=document.createElement('button');button.type='button';button.className='secondary';button.dataset.mailTab=name;button.setAttribute('role','tab');button.id='inbox-tab-'+name;button.textContent=t(label);button.onclick=()=>{if(name==='write'&&locked){detail.querySelector('[data-inbox=answer]')?.click();return;}detail._inboxShowPanel(name);};nav.append(button);}
  const actions=document.createElement('div');actions.className='inbox-reader-actions';
  const note=document.createElement('p');note.className='inbox-note';note.textContent=locked?t(['sending','delivery_uncertain'].includes(status)?'replyDeliveryPending':'replyLockedExplanation'):t('replyStartHelp');actions.append(note);
  if(owner){const button=document.createElement('button');button.type='button';button.className='inbox-answer-primary';button.dataset.inbox='answer';button.textContent=t('answerAction');button.disabled=['sending','delivery_uncertain'].includes(status);actions.append(button);}
  panes.read?.append(actions);
  const original=detail.querySelector('.inbox-original');if(original?.textContent.trim()&&panes.write){const source=document.createElement('details');source.className='inbox-reply-source';const summary=document.createElement('summary');summary.textContent=t('viewReceived');const text=original.cloneNode(true);text.classList.remove('inbox-original');text.className='inbox-reply-source-text';source.append(summary,text);panes.write.prepend(source);}
  const form=detail.querySelector('#inbox-draft'),identity=form?.querySelector('[name=reply_persona]')?.closest('label');
  if(identity)form.prepend(identity);
  const cc=form?.querySelector('[name=cc]')?.closest('label'),subject=form?.querySelector('[name=subject]')?.closest('label');
  if(cc&&subject){const group=document.createElement('div');cc.before(group);let node=cc;while(node&&node!==subject){const next=node.nextSibling;group.append(node);node=next;}const copies=fold(group,'copies','CC / BCC',Boolean(form.elements.cc.value||form.elements.bcc.value));const assigned=form.querySelector('[name=assigned]')?.closest('label');if(assigned)group.append(assigned);}
  const tools=document.createElement('div');tools.className='inbox-compose-toolbar';
  const body=form?.querySelector('.mail-editor')||form?.querySelector('[name=body]')?.closest('label');
  const rewrite=detail.querySelector('[data-inbox-rewrite]');
  if(rewrite){const b=document.createElement('button');b.type='button';b.className='secondary inbox-nexa-entry';b.textContent=t('rewriteTitle');b.dataset.inboxOpenRewrite='';tools.append(b);}
  if(body){body.before(tools);const language=form.querySelector('[name=language]')?.closest('label');if(language)tools.append(language);}
  const nexabox=fold(rewrite,'rewrite',t('rewriteTitle'),false);if(nexabox)nexabox.classList.add('inbox-nexa-panel');
  const outgoing=detail.querySelector('[data-inbox-outgoing]');if(outgoing)fold(outgoing,'outgoing-files',t('outgoingFiles'),false);
  if(owner&&!locked){const footer=document.createElement('div');footer.className='inbox-compose-next';const button=document.createElement('button');button.type='button';button.dataset.inbox='open-review';button.textContent=t('reviewStepAction');footer.append(button);panes.write?.append(footer);}
  const reviewBack=document.createElement('button');reviewBack.type='button';reviewBack.className='secondary inbox-review-back';reviewBack.textContent=t('backToReply');reviewBack.onclick=()=>detail._inboxShowPanel('write');if(!locked)panes.review?.prepend(reviewBack);
  const history=detail.querySelector('.inbox-history');if(history)panes.context?.append(history);
  const close=detail.querySelector('[data-inbox=close]'),relation=detail.querySelector('[data-inbox=relation]');if(close)panes.context?.prepend(close);if(relation)panes.context?.prepend(relation);
  detail.addEventListener('click',event=>{if(!event.target.closest('[data-inbox-open-rewrite]'))return;const target=detail.querySelector('.rewrite-instruction');if(!target)return;revealInbox(target);target.focus({preventScroll:true});target.scrollIntoView?.({behavior:'smooth',block:'center'});});
  detail.addEventListener('invalid',event=>revealInbox(event.target),true);
  const source=detail.querySelector('.inbox-intake-grid>section:first-child');source?.querySelector(':scope>h3')?.setAttribute('hidden','');
  const summary=detail.querySelector('.inbox-summary');if(summary)fold(summary,'summary',t('summary'),false);
 }
 detail._inboxShowPanel=name=>{
  if(name==='write'&&locked)name='read';
  for(const [id,pane]of Object.entries(panes)){if(pane){pane.hidden=id!==name;pane.setAttribute('role','tabpanel');}}
  detail.querySelectorAll('[data-mail-tab]').forEach(button=>{const selected=button.dataset.mailTab===(name==='review'?'write':name);button.classList.toggle('active',selected);button.setAttribute('aria-selected',String(selected));});
  detail.dataset.mailStage=name;onStage(name);
 };
 // Secondary panels arrive asynchronously. Keep empty attachments out of the reading path.
 const docs=detail.querySelector('.inbox-document-review');if(docs)fold(docs,'documents',t('documentsHeading')+' · '+attachments,false);
 const thread=detail.querySelector('[data-thread]');if(thread&&detail.querySelector('[data-inbox-desk]')?.dataset.deskReady==='true'&&!thread.closest('[data-inbox-fold=thread]')){const box=thread.closest('.desk-panel')||thread.parentElement;panes.read?.querySelector('.inbox-reader-actions')?.before(box);if(box.tagName==='DETAILS'){box.classList.add('inbox-fold');box.dataset.inboxFold='thread';box.open=false;}else fold(box,'thread',t('history'),false);}
 if(status==='sent'&&!detail.querySelector('.inbox-sent-message')){
  const desk=detail.querySelector('[data-inbox-desk]'),rows=desk?._inboxThread;
  if(rows){const sent=rows.filter(r=>r.direction==='outgoing'&&r.status==='sent'&&String(r.message_id)===String(key.split(':').pop())).sort((a,b)=>new Date(b.at)-new Date(a.at))[0];
   if(sent){const source=detail.querySelector('.inbox-intake-grid>section:first-child');
    const card=document.createElement('section');card.className='inbox-sent-message';
    const heading=document.createElement('h3');heading.textContent=t('sentFolder');
    const meta=document.createElement('p');meta.className='inbox-meta';meta.textContent=[sent.sender,new Date(sent.at).toLocaleString(document.documentElement.lang||'en'),t('to')+': '+(sent.recipients?.to||'—'),'CC: '+(sent.recipients?.cc||[]).join(', ')].join(' · ');
    const body=document.createElement('pre');body.className='inbox-original';body.textContent=sent.body||'';body.dataset.originalMessage=sent.message_id;body.dataset.originalSent=sent.key;body.dataset.originalSender=sent.sender;card.append(heading,meta,body);
    source?.before(card);if(source?.querySelector('.inbox-original')?.textContent.trim())fold(source,'received-source',t('viewReceived'),false);else source?.remove();
   }
  }
 }
 detail._inboxShowPanel(stage);
}
