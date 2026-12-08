import {workspaceCopy} from './workspace-copy.js?v=20261208-documents-menu1';
import {catalog} from './portal-language-catalog.js?v=20261029-whatsapp1';
export const workspaceLanguageCodes=['nl','en','de','es','ar'];
const dictionary=new Map(workspaceCopy.map(row=>[row[0],row]));
const variants=new Map(workspaceCopy.flatMap(row=>row.map(text=>[text,row])));
const legacyDutch=new Map(Object.entries(catalog).map(([en,values])=>[values.nl,{en,...values}]));
export function workspaceTranslation(source,language){
 const index=workspaceLanguageCodes.indexOf(language);if(index<0)return source;
 const row=dictionary.get(source)||variants.get(source);if(row)return row[index];
 const profile=source.match(/^(approved|pending) · Version (\d+)$/);if(profile)return workspaceTranslation(profile[1]==='approved'?'Goedgekeurd':'Ter beoordeling',language)+' · '+['Versie','Version','Version','Versión','الإصدار'][index]+' '+profile[2];
 if(/^\d+ MCNDA requests/.test(source)){const counts=[...source.matchAll(/\d+/g)].map(x=>x[0]);if(counts.length===5)return ['MCNDA','Commissie','SPA','JVA','FCO'].map((name,i)=>workspaceTranslation(name,language)+' '+counts[i]).join(' · ');}
 const match=source.match(/^(\s*)(.*?)(\s*)$/s),core=match?.[2]||source,exact=dictionary.get(core)||variants.get(core);
 if(exact)return match[1]+exact[index]+match[3];
 if(index===0&&legacyDutch.has(core))return source;
 if(legacyDutch.has(core)){const found=legacyDutch.get(core)[language];if(found)return match[1]+found+match[3]}
 if(catalog[core])return match[1]+(language==='en'?core:catalog[core][language]||core)+match[3];
 if(['Niet alle bronnen konden worden geladen: ','Indicatie Standard fee: ','Indicatieve Standard fee: ','Provider-ID: '].some(prefix=>source.startsWith(prefix))){
  let value=source;for(const row of workspaceCopy.filter(r=>r[0].endsWith(': ')||r[0].startsWith('. ')||r[0].startsWith('; ')||r[0].startsWith(' · ')))value=value.split(row[0]).join(row[index]);return value;
 }
 return source;
}
