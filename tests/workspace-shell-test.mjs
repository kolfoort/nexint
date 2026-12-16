import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import vm from 'node:vm';
import {JSDOM} from 'jsdom';
import {workspaceModules,resolveWorkspaceModule,workspaceModuleHref,moduleFromHash} from '../workspace-routes.js';
const base='https://nexint.eu/workspace.html';
for(const name of Object.keys(workspaceModules)){
 const path='/'+name+'?client=abc&agreement=xyz#documents';
 const hash=workspaceModuleHref(path,base);assert.equal(moduleFromHash(hash,base).path,path);
 const html=await fs.readFile(new URL('../'+name,import.meta.url),'utf8');assert.ok(html.includes('workspace-entry.js?v=20261205-languagefix1'),name+' missing bridge');
}
for(const bad of ['https://evil.example/spa-agreements.html','//evil.example/client-files.html','/not-a-module.html','/spa-agreements.html?access_token=secret','/spa-agreements.html#access_token=secret','https://user:pass@nexint.eu/spa-agreements.html'])assert.equal(resolveWorkspaceModule(bad,base),null);
assert.equal(moduleFromHash('#module/%ZZ',base),null);
// Browser language module has its own integration test; this VM exercises routing.
const entry=(await fs.readFile(new URL('../workspace-entry.js',import.meta.url),'utf8')).replace(/import\(new URL\('workspace-embedded-language[^;]+;/,'');
function direct(path){let next;const loc=new URL('https://nexint.eu'+path);loc.replace=value=>next=value;const w={};w.self=w;w.top=w;vm.runInNewContext(entry,{window:w,location:loc,document:{currentScript:null},URL});return next}
assert.equal(direct('/client-files.html?client=abc'),'/workspace.html#module/%2Fclient-files.html%3Fclient%3Dabc');
assert.equal(direct('/account-security.html?return=%2Fworkspace.html'),undefined,'MFA must not redirect-loop');
assert.equal(direct('/performance-fluids-quote.html'),undefined,'Public enquiries must stay public');
assert.equal(direct('/documents.html#access_token=secret'),undefined,'Never copy auth callback');
const dom=new JSDOM('<head></head><body><header>Old header</header><main><a id="next" href="spa-agreements.html?agreement=abc">Open SPA</a></main></body>',{url:'https://nexint.eu/client-files.html?client=xyz'});
const sent=[],parent={location:new URL(base),postMessage:(data,origin)=>sent.push({data,origin})};
const w={self:{},top:parent,addEventListener:dom.window.addEventListener.bind(dom.window)};
vm.runInNewContext(entry,{window:w,parent,location:dom.window.location,document:dom.window.document,URL});
assert.ok(dom.window.document.documentElement.classList.contains('workspace-embedded'));
assert.ok(dom.window.document.querySelector('link[href^="https://nexint.eu/workspace-embedded.css"]'));
dom.window.document.getElementById('next').dispatchEvent(new dom.window.MouseEvent('click',{button:0,bubbles:true,cancelable:true}));
assert.equal(sent.at(-1).data.type,'nexora-workspace:navigate');assert.equal(sent.at(-1).data.path,'/spa-agreements.html?agreement=abc');assert.equal(sent.at(-1).origin,'https://nexint.eu');
dom.window.close();
console.log('PASS: every module keeps shell route and exact dossier context, old links redirect, internal links stay inside, MFA/public forms avoid loops, untrusted origins and auth callbacks are rejected.');
