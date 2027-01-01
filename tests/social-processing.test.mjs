import assert from 'node:assert/strict';
import {publishSocial} from '../social-core.js';
const post={channel:'instagram',caption:'fixture',image_url:'https://nexint.eu/assets/fixture.jpg',rights_confirmed:true};
const config={accountId:'123',username:'nexora_int',token:'fixture'};
async function scenario(statuses){
 let polls=0,creates=0,publishes=0,waits=0;
 const operation=publishSocial(post,config,{wait:async ms=>{assert.equal(ms,2000);waits++;},fetcher:async(url,init)=>{
  if(url.includes('fields=id'))return Response.json({id:'123',username:'nexora_int'});
  if(url.includes('fields=status'))return Response.json({status_code:statuses[Math.min(polls++,statuses.length-1)]});
  if(url.endsWith('/media')){creates++;return Response.json({id:'456'});}
  if(url.endsWith('/media_publish')){publishes++;assert.equal(init.body.get('creation_id'),'456');return Response.json({id:'789'});}
  throw Error('Unexpected request');
 }});
 return {operation,counts:()=>({polls,creates,publishes,waits})};
}
let run=await scenario(['IN_PROGRESS','IN_PROGRESS','FINISHED']);assert.equal((await run.operation).provider_id,'789');assert.deepEqual(run.counts(),{polls:3,creates:1,publishes:1,waits:2});
run=await scenario(['FINISHED']);await run.operation;assert.deepEqual(run.counts(),{polls:1,creates:1,publishes:1,waits:0});
for(const state of ['ERROR','EXPIRED','PUBLISHED','UNKNOWN',undefined]){run=await scenario([state]);await assert.rejects(run.operation,/preparation failed/);assert.equal(run.counts().publishes,0);assert.equal(run.counts().polls,1);}
run=await scenario(['IN_PROGRESS']);await assert.rejects(run.operation,/timed out/);assert.deepEqual(run.counts(),{polls:12,creates:1,publishes:0,waits:11});
console.log('PASS delayed processing, single container/publication, terminal states, bounded timeout, no publish before FINISHED. No real publishing.');
