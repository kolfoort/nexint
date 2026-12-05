// Authenticated download: no public object, no token-bearing links added to the page.
export async function downloadHRDocument(db,doc,{document:page=document,createURL=URL.createObjectURL,revokeURL=URL.revokeObjectURL}={}){
 if(!doc?.storage_path||!doc?.title)throw Error('Document unavailable');
 const result=await db.storage.from('nexora-hr').download(doc.storage_path);if(result.error)throw result.error;if(!result.data)throw Error('Document unavailable');
 const url=createURL(result.data),link=page.createElement('a'),ext=doc.storage_path.match(/\.(pdf|jpg|jpeg|png)$/i)?.[0]||'';link.href=url;link.download=String(doc.title).replace(/[<>:"/\\|?*\x00-\x1f]/g,'-').slice(0,180)+(String(doc.title).toLowerCase().endsWith(ext.toLowerCase())?'':ext);link.hidden=true;page.body.append(link);link.click();link.remove();setTimeout(()=>revokeURL(url),1000);
}
