import {inboxBodyHTML} from './inbox-core.js?v=20261215-editor2';

const copy={
 nl:{toolbar:'Tekstopmaak',bold:'Vet',italic:'Cursief',underline:'Onderstrepen',bullets:'Opsomming',numbers:'Nummering',undo:'Ongedaan maken',redo:'Opnieuw',clear:'Opmaak wissen',help:'Selecteer tekst en kies opmaak. Vet en de aanhef krijgen automatisch de huisstijlkleur.',limit:'De tekst met opmaak mag maximaal 12.000 tekens bevatten.'},
 en:{toolbar:'Text formatting',bold:'Bold',italic:'Italic',underline:'Underline',bullets:'Bullet list',numbers:'Numbered list',undo:'Undo',redo:'Redo',clear:'Clear formatting',help:'Select text and choose formatting. Bold text and the greeting use the brand colour automatically.',limit:'The formatted text may contain no more than 12,000 characters.'},
 de:{toolbar:'Textformatierung',bold:'Fett',italic:'Kursiv',underline:'Unterstreichen',bullets:'Aufzählung',numbers:'Nummerierung',undo:'Rückgängig',redo:'Wiederholen',clear:'Formatierung entfernen',help:'Text markieren und formatieren. Fettdruck und Anrede erhalten automatisch die Markenfarbe.',limit:'Der formatierte Text darf höchstens 12.000 Zeichen enthalten.'},
 es:{toolbar:'Formato de texto',bold:'Negrita',italic:'Cursiva',underline:'Subrayado',bullets:'Viñetas',numbers:'Numeración',undo:'Deshacer',redo:'Rehacer',clear:'Borrar formato',help:'Selecciona el texto y aplica el formato. La negrita y el saludo usan el color de la marca.',limit:'El texto con formato no puede superar los 12.000 caracteres.'},
 ar:{toolbar:'تنسيق النص',bold:'عريض',italic:'مائل',underline:'تسطير',bullets:'قائمة نقطية',numbers:'قائمة مرقمة',undo:'تراجع',redo:'إعادة',clear:'مسح التنسيق',help:'حدد النص واختر التنسيق. يستخدم النص العريض والتحية لون العلامة تلقائياً.',limit:'الحد الأقصى للنص المنسق هو 12000 حرف.'}
};
const escaped=s=>s.replace(/\\/g,'\\\\').replace(/\*/g,'\\*').replace(/\+\+/g,'\\+\\+');

// Store only the supported text marks. Clipboard HTML is never persisted or rendered as supplied.
export function inboxEditorSource(root){
 function children(node){let text='';for(const child of node.childNodes){if(child.nodeType===1&&/^(P|DIV|UL|OL|BLOCKQUOTE|H[1-6])$/.test(child.tagName)&&text&&!text.endsWith('\n'))text+='\n';text+=walk(child);}return text;}
 function walk(node){
  if(node.nodeType===3)return escaped(node.nodeValue.replace(/\u00a0/g,' '));
  if(node.nodeType!==1)return '';
  const tag=node.tagName.toLowerCase();if(['script','style','iframe','object','embed','svg','math','template','img'].includes(tag))return '';
  if(tag==='br')return '\n';
  if(tag==='ul'||tag==='ol')return Array.from(node.children).filter(n=>n.tagName==='LI').map((li,i)=>{
   const body=Array.from(li.childNodes).map(walk).join('').replace(/\n+$/,'');return (tag==='ol'?String((Number(node.getAttribute('start'))||1)+i)+'. ':'- ')+body;
  }).join('\n')+'\n';
  let text=children(node);
  const bold=['b','strong'].includes(tag)||/^(bold|bolder|[6-9]00)$/.test(node.style.fontWeight),italic=['i','em'].includes(tag)||node.style.fontStyle==='italic',underline=tag==='u'||node.style.textDecoration.includes('underline');
  const wrap=mark=>{text=text.split('\n').map(line=>{const parts=line.match(/^(\s*)([\s\S]*?)(\s*)$/);return parts[2]?parts[1]+mark+parts[2]+mark+parts[3]:line;}).join('\n');};
  if(italic)wrap('*');if(bold)wrap('**');if(underline)wrap('++');
  if(/^h[1-6]$/.test(tag)&&!bold)wrap('**');
  if(['p','div','li','blockquote','h1','h2','h3','h4','h5','h6'].includes(tag))return text.replace(/\n$/,'')+'\n';
  return text;
 }
 return children(root).replace(/\n$/,'');
}

export function mountInboxEditor(field,{signal,color='#002040'}={}){
 if(!field||field._mailEditor)return field?._mailEditor;
 const doc=field.ownerDocument,words=copy[(doc.documentElement.lang||'en').split('-')[0]]||copy.en;
 const shell=doc.createElement('div');shell.className='mail-editor';shell.style.setProperty('--mail-ink',color);
 const toolbar=doc.createElement('div');toolbar.className='mail-editor-toolbar';toolbar.setAttribute('role','toolbar');toolbar.setAttribute('aria-label',words.toolbar);
 const edit=doc.createElement('div');edit.className='mail-editor-content';edit.contentEditable=String(!field.disabled);edit.setAttribute('role','textbox');edit.setAttribute('aria-multiline','true');edit.setAttribute('aria-label',field.labels?.[0]?.firstChild?.textContent?.trim()||'Reply');edit.spellcheck=true;edit.dir='auto';
 const help=doc.createElement('small');help.className='mail-editor-help';help.textContent=words.help;
 const status=doc.createElement('small');status.className='mail-editor-status';status.setAttribute('role','status');
 let range=null,writing=false;
 const setValue=value=>{edit.innerHTML=inboxBodyHTML(value,color,'',true);};setValue(field.value);
 field.hidden=true;(field.closest('label')||field).after(shell);shell.append(toolbar,edit,help,status);
 const selection=()=>{const sel=doc.getSelection();return sel?.rangeCount&&edit.contains(sel.anchorNode)&&edit.contains(sel.focusNode)?sel:null;};
 const remember=()=>{const sel=selection();if(sel)range=sel.getRangeAt(0).cloneRange();};
 const restore=()=>{edit.focus();if(range&&edit.contains(range.commonAncestorContainer)){const sel=doc.getSelection();sel.removeAllRanges();sel.addRange(range);}else{const r=doc.createRange();r.selectNodeContents(edit);r.collapse(false);const sel=doc.getSelection();sel.removeAllRanges();sel.addRange(r);}};
 const sync=()=>{const value=inboxEditorSource(edit);if(value.length>(field.maxLength>0?field.maxLength:12000)){setValue(field.value);status.textContent=words.limit;range=null;return false;}status.textContent='';edit.removeAttribute('aria-invalid');if(value!==field.value){field.value=value;writing=true;field.dispatchEvent(new Event('input',{bubbles:true}));writing=false;}return true;};
 const labels=[['bold','B'],['italic','I'],['underline','U'],['insertUnorderedList','•'],['insertOrderedList','1.'],['undo','↶'],['redo','↷'],['removeFormat','Tx']];
 const keys={insertUnorderedList:'bullets',insertOrderedList:'numbers',removeFormat:'clear'};
 const buttons=[];
 function update(){for(const [button,cmd]of buttons){if(['bold','italic','underline','insertUnorderedList','insertOrderedList'].includes(cmd))button.setAttribute('aria-pressed',String(!!selection()&&doc.queryCommandState?.(cmd)===true));}}
 for(const [cmd,label]of labels){const b=doc.createElement('button');b.type='button';b.className='secondary mail-format-'+cmd;b.textContent=label;b.title=words[keys[cmd]||cmd];b.setAttribute('aria-label',b.title);b.disabled=field.disabled;buttons.push([b,cmd]);toolbar.append(b);
  b.addEventListener('mousedown',ev=>{ev.preventDefault();remember();},{signal});
  b.addEventListener('click',()=>{if(field.disabled)return;restore();if(cmd==='removeFormat'){doc.execCommand('removeFormat',false);for(const list of Array.from(edit.querySelectorAll('ul,ol'))){if(list.contains(doc.getSelection()?.anchorNode))doc.execCommand(list.tagName==='UL'?'insertUnorderedList':'insertOrderedList',false);}}else doc.execCommand(cmd,false);sync();remember();update();},{signal});
 }
 edit.addEventListener('input',event=>{event.stopPropagation();sync();remember();update();},{signal});
 edit.addEventListener('keyup',()=>{remember();update();},{signal});edit.addEventListener('mouseup',()=>{remember();update();},{signal});
 edit.addEventListener('keydown',event=>{if((event.ctrlKey||event.metaKey)&&!event.altKey&&['b','i','u'].includes(event.key.toLowerCase())){event.preventDefault();const cmd={b:'bold',i:'italic',u:'underline'}[event.key.toLowerCase()];doc.execCommand(cmd,false);sync();remember();update();}},{signal});
 edit.addEventListener('paste',event=>{event.preventDefault();if(field.disabled)return;const html=event.clipboardData?.getData('text/html');let source=event.clipboardData?.getData('text/plain')||'';if(html){const template=doc.createElement('template');template.innerHTML=html;source=inboxEditorSource(template.content);}if(source){doc.execCommand('insertHTML',false,inboxBodyHTML(source,color,'',true));sync();remember();update();}},{signal});
 edit.addEventListener('drop',event=>event.preventDefault(),{signal});
 field.addEventListener('input',()=>{if(!writing)setValue(field.value);},{signal});
 field.addEventListener('invalid',event=>{event.preventDefault();edit.setAttribute('aria-invalid','true');edit.focus();},{signal});
 const api={setValue:value=>{field.value=value;setValue(value);},sync,element:edit};field._mailEditor=api;return api;
}
