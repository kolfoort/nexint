(() => {
const steps=[
 ['LOI / BCL','YOUR REQUEST','Emma receives your LOI / BCL and forwards the documents to JP for assessment.','Your enquiry','JP’s assessment'],
 ['Cargo requirements','COMMERCIAL REVIEW','Product, quantity, ports and timing shape a clear requirement for your voyage.','Cargo details','Voyage requirement'],
 ['Vessel selection','THE RIGHT FIT','Vessel type, capacity and availability are considered against the needs of your cargo and route.','Voyage requirement','Vessel proposal'],
 ['BIMCO CPA','PERSONAL DISCUSSION','You receive the proposed BIMCO Charter Party Agreement. We discuss the commercial and operational terms together at the office.','Client receives CPA','Office discussion'],
 ['Freight payment','AGREED TERMS','Freight payment follows the agreed charter terms before vessel positioning. We do not use Letters of Credit (LCs).','Agreed charter terms','Freight payment'],
 ['Vessel positioning','TO THE LOADING PORT','With the agreed payment stage completed, the vessel proceeds towards the loading port.','Vessel instructed','Loading port'],
 ['Loading','SHORE TO SHIP','Vessel, terminal and cargo come together for loading under the agreed arrangements.','Shore storage','Vessel cargo tanks'],
 ['Sea voyage','TOWARDS DESTINATION','The loaded vessel sails towards the discharge port, with arrival planning focused on the receiving terminal.','Loading port','Destination port'],
 ['Discharge & delivery','THE RECEIVING TERMINAL','Cargo is discharged into the receiving terminal, completing the voyage and the agreed delivery arrangements.','Vessel cargo tanks','Receiving terminal']
];
const stage=document.querySelector('#charter-stage'),film=document.querySelector('#charter-operation'),play=document.querySelector('#journey-play');
if(!stage||!film)return;
let index=0,playing=false,complete=false;
const status=document.querySelector('#journey-status'),loading=document.querySelector('#journey-loading');
const hold=document.createElement('canvas');hold.className='journey-transition';hold.setAttribute('aria-hidden','true');film.after(hold);
let revealTimer;
function freeze(){if(film.readyState<2)return;hold.width=film.videoWidth;hold.height=film.videoHeight;hold.getContext('2d').drawImage(film,0,0);clearTimeout(revealTimer);hold.classList.add('visible');}
function safePlay(){const p=film.play();if(p?.catch)p.catch(()=>{playing=false;updateControls();loading.textContent='Press play to continue.';});}
function updateControls(){play.textContent=playing?'Pause chartering':'Play chartering';play.setAttribute('aria-pressed',String(playing));status.textContent=complete?'JOURNEY COMPLETE · LET’S CONNECT':playing?'THE CHARTERING JOURNEY':'EXPLORE AT YOUR PACE';}
function show(i){freeze();index=Math.max(0,Math.min(steps.length-1,i));complete=false;const s=steps[index];document.querySelector('#journey-step-count').textContent=String(index+1).padStart(2,'0')+' / 09 · '+s[1];document.querySelector('#journey-step-title').textContent=s[0];document.querySelector('#journey-step-copy').textContent=s[2];document.querySelector('#journey-from').textContent=s[3];document.querySelector('#journey-to').textContent=s[4];loading.textContent='';film.src='/media/chartering/'+String(index+1).padStart(2,'0')+'.mp4';film.load();updateControls();}
film.addEventListener('loadeddata',()=>{revealTimer=setTimeout(()=>hold.classList.remove('visible'),100);if(playing)safePlay();});
film.addEventListener('ended',()=>{if(!playing)return;if(index<steps.length-1)show(index+1);else{playing=false;complete=true;updateControls();}});
film.addEventListener('error',()=>{playing=false;updateControls();loading.textContent='The film could not load. Select Next to continue.';hold.classList.remove('visible');});
play.addEventListener('click',()=>{if(complete)show(0);playing=!playing;updateControls();if(playing)safePlay();else film.pause();});
document.querySelector('#journey-previous').addEventListener('click',()=>show(index-1));
document.querySelector('#journey-next').addEventListener('click',()=>show(index+1));
document.querySelector('#journey-restart').addEventListener('click',()=>show(0));
film.addEventListener('timeupdate',()=>{const portion=Number.isFinite(film.duration)&&film.duration>0?film.currentTime/film.duration:0;document.querySelector('#journey-progress').style.width=((index+portion)/steps.length*100)+'%';});
show(0);
})();
