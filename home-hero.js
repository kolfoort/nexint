const hero=document.querySelector('.hero-film'),video=hero?.querySelector('video'),button=hero?.querySelector('.hero-film-toggle');
if(video&&button){
 const lang=document.documentElement.lang.split('-')[0],labels={en:['Pause video','Play video'],nl:['Video pauzeren','Video afspelen'],de:['Video pausieren','Video abspielen'],es:['Pausar vídeo','Reproducir vídeo'],ar:['إيقاف الفيديو مؤقتًا','تشغيل الفيديو']}[lang]||['Pause video','Play video'];
 const reduced=matchMedia('(prefers-reduced-motion: reduce)'),mobile=matchMedia('(max-width: 767px)');
 const autoAllowed=!navigator.connection?.saveData;
 let userPaused=false;
 function update(){button.textContent=video.paused?'▶ '+labels[1]:'Ⅱ '+labels[0];button.setAttribute('aria-label',video.paused?labels[1]:labels[0]);}
 async function play(){if(!video.src){video.src=mobile.matches?video.dataset.mobile:video.dataset.desktop;video.load();}video.muted=true;try{await video.play();}catch{update();}}
 button.hidden=false;button.addEventListener('click',()=>{userPaused=!video.paused;if(video.paused)void play();else video.pause();});
 video.addEventListener('play',update);video.addEventListener('pause',update);video.addEventListener('error',()=>{button.hidden=true});
 document.addEventListener('visibilitychange',()=>{if(document.hidden)video.pause();else if(autoAllowed&&!userPaused&&!reduced.matches)void play();});
 reduced.addEventListener('change',()=>{if(reduced.matches)video.pause();else if(!userPaused)void play();});
 if(!reduced.matches&&autoAllowed)void play();
 update();
}
