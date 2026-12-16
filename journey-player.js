/* One continuous media timeline per journey. Never restart playback from a render loop. */
window.NexoraJourney = function ({steps, starts, source, mobileSource, stageId, videoId, earthId, label}) {
 const stage=document.getElementById(stageId),film=document.getElementById(videoId),earth=earthId?document.getElementById(earthId):null;
 const play=document.getElementById('journey-play'),status=document.getElementById('journey-status'),loading=document.getElementById('journey-loading'),progress=document.getElementById('journey-progress'),timeline=document.getElementById('journey-timeline');
 const reduced=matchMedia('(prefers-reduced-motion: reduce)'),mobile=matchMedia('(max-width:767px)');
 let index=-1,wantsPlay=false,complete=false,opening=!!earth,pendingSeek=null;
 film.loop=false;film.preload='auto';film.src=mobile.matches&&mobileSource?mobileSource:source;
 if(earth){earth.loop=false;earth.preload='auto';earth.src=mobile.matches?earth.dataset.mobile:earth.dataset.desktop;earth.pause();}
 function active(){return opening?earth:film;}
 function controls(){play.textContent=(wantsPlay?'Pause ':'Play ')+label;play.setAttribute('aria-pressed',String(wantsPlay));status.textContent=complete?'JOURNEY COMPLETE · LET’S CONNECT':wantsPlay?(label==='journey'?'THE ENERGY JOURNEY':'THE CHARTERING JOURNEY'):'EXPLORE AT YOUR PACE';}
 function playActive(){if(!wantsPlay||document.hidden)return;const v=active();if(!v||v.ended)return;const attempt=v.play();if(attempt?.catch)attempt.catch(error=>{if(error.name==='AbortError'||!wantsPlay||v!==active()||document.hidden)return;wantsPlay=false;controls();loading.textContent='Press play to continue.';});}
 function copy(i){if(index===i)return;index=i;const s=steps[i];document.getElementById('journey-step-count').textContent=String(i+1).padStart(2,'0')+' / '+String(steps.length).padStart(2,'0')+' · '+s[1];document.getElementById('journey-step-title').textContent=s[0];document.getElementById('journey-step-copy').textContent=s[2];document.getElementById('journey-from').textContent=s[3];document.getElementById('journey-to').textContent=s[4];timeline?.querySelectorAll('button').forEach((b,n)=>b.setAttribute('aria-pressed',String(n===i)));}
 function sync(){if(opening)return;let i=0;while(i+1<starts.length&&film.currentTime>=starts[i+1])i++;copy(i);if(Number.isFinite(film.duration)&&film.duration>0)progress.style.width=(100*film.currentTime/film.duration)+'%';}
 function finishOpening(){if(!opening)return;opening=false;earth.pause();stage.classList.add('scene');sync();playActive();}
 function seek(t){if(film.readyState>=1){film.currentTime=t;pendingSeek=null;}else pendingSeek=t;}
 function select(i,autoplay=true){opening=false;earth?.pause();stage.classList.add('scene');complete=false;wantsPlay=autoplay;seek(starts[i]);copy(i);loading.textContent='';controls();if(wantsPlay)playActive();else film.pause();}
 function restart(){complete=false;opening=!!earth;seek(0);copy(0);progress.style.width='0%';film.pause();if(earth){earth.pause();earth.currentTime=0;stage.classList.remove('scene');}else stage.classList.add('scene');controls();playActive();}
 film.addEventListener('loadedmetadata',()=>{if(pendingSeek!==null){film.currentTime=pendingSeek;pendingSeek=null;}});
 film.addEventListener('timeupdate',sync);
 film.addEventListener('ended',()=>{if(opening)return;wantsPlay=false;complete=true;copy(steps.length-1);progress.style.width='100%';controls();});
 film.addEventListener('canplay',()=>{loading.textContent='';});
 film.addEventListener('playing',()=>{loading.textContent='';});
 film.addEventListener('waiting',()=>{if(wantsPlay&&!opening)loading.textContent='Loading video…';});
 film.addEventListener('error',()=>{wantsPlay=false;controls();loading.textContent='The video could not load. Please reload the page.';});
 if(earth){earth.addEventListener('timeupdate',()=>{if(opening&&earth.currentTime>=3.5)finishOpening();});earth.addEventListener('ended',finishOpening);earth.addEventListener('error',finishOpening);}
 play.addEventListener('click',()=>{if(complete){wantsPlay=true;restart();return;}wantsPlay=!wantsPlay;controls();if(wantsPlay)playActive();else{film.pause();earth?.pause();}});
 document.getElementById('journey-restart').addEventListener('click',()=>{wantsPlay=true;restart();});
 if(timeline)steps.forEach((s,i)=>{const b=document.createElement('button');b.type='button';b.innerHTML='<small>'+String(i+1).padStart(2,'0')+' / '+s[1]+'</small><strong>'+s[0]+'</strong>';b.addEventListener('click',()=>select(i,!reduced.matches));timeline.append(b);});
 document.querySelectorAll('[data-branch]').forEach(b=>b.addEventListener('click',()=>{select(Number(b.dataset.branch));stage.scrollIntoView({behavior:reduced.matches?'auto':'smooth',block:'start'});}));
 document.addEventListener('visibilitychange',()=>{if(document.hidden){film.pause();earth?.pause();}else playActive();});
 reduced.addEventListener('change',()=>{if(reduced.matches){wantsPlay=false;film.pause();earth?.pause();controls();}});
 if(film.requestVideoFrameCallback){const frame=()=>{sync();film.requestVideoFrameCallback(frame);};film.requestVideoFrameCallback(frame);}
 copy(0);controls();stage.classList.toggle('scene',!opening);
};

import('/request-source.js?v=20261216-source1').then(m=>m.decorateSourceLinks()).catch(()=>{});
