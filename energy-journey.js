const steps=[
 ['Oil field','UPSTREAM','Crude oil is produced and gathered for its journey through the supply chain.','Production wells','Gathering system'],
 ['Pipeline','CRUDE TRANSPORT','The gathering network feeds pipelines that connect production with terminal storage.','Oil field','Crude terminal'],
 ['Crude storage','ORIGIN TERMINAL','Crude is received into shore tanks and scheduled for export loading.','Pipeline receipt','Export storage'],
 ['Vessel loading','MARINE LOGISTICS','Loading arms connect shore storage with the tanker’s cargo tanks.','Shore tanks','Crude tanker'],
 ['Sea voyage','MARINE TRANSPORT','The loaded vessel connects the export terminal with the next receiving operation.','Export terminal','Receiving terminal'],
 ['Ship-to-ship transfer','OFFSHORE LOGISTICS','Two tankers lie alongside with fenders and cargo hoses connecting their manifolds.','Delivering vessel','Receiving vessel'],
 ['Refinery','PROCESSING','Distillation, conversion and treating transform crude into fuel streams for road transport, aviation and industry.','Crude receipt','Refined products'],
 ['Product storage','PRODUCT LOGISTICS','Finished fuels are stored in dedicated tanks, ready for allocation and dispatch.','Refinery','Distribution terminal'],
 ['Road distribution','ROAD FUELS','The allocated fuel leaves the loading terminal in a road tanker for onward delivery.','Loading rack','Retail destination'],
 ['Retail delivery','ROAD FUELS','The delivery hose connects the tanker to the filling station’s underground storage.','Fuel tanker','Filling station'],
 ['Aviation refuelling','AVIATION','A second pathway takes Jet A-1 to the airport, where a hydrant dispenser connects the apron fuel system to the aircraft.','Airport fuel system','Aircraft wing tanks']
];
window.NexoraJourney({steps,starts:Array.from({length:11},(_,i)=>i===0?0:i*4.45+.15),source:'/media/nexora-energy-journey-full.mp4',mobileSource:'/media/nexora-energy-journey-mobile.mp4',stageId:'journey-stage',videoId:'journey-operation',earthId:'journey-earth',label:'journey'});

// Route atlas uses actual port coordinates and sea waypoints, independently of the cinematic globe.
const ports={Dubai:[55.27,25.2],Egypt:[32.3,31.3],Rotterdam:[4.1,51.95],'St. Petersburg':[29.9,59.9],Houston:[-95.1,29.7],Genoa:[8.93,44.4],Tarragona:[1.22,41.1]};
const routes=[
 {name:'Dubai to Egypt',copy:'Through the Strait of Hormuz, the Arabian Sea and the Red Sea towards Egypt.',stops:['Dubai','Egypt'],points:[[55.27,25.2],[56.5,26.5],[57,24],[60,21],[53,13],[44,12],[42,15],[38,22],[34.5,27],[32.6,29.9],[32.3,31.3]]},
 {name:'Egypt to Rotterdam',copy:'Across the Mediterranean, with calls at Genoa and Tarragona, then through Gibraltar and the English Channel to Rotterdam.',stops:['Egypt','Genoa','Tarragona','Rotterdam'],points:[[32.3,31.3],[28,33],[20,35],[16,35],[12,37],[10,39],[10,42],[9,43.8],[8.93,44.4],[8,42],[5,41],[1.22,41.1],[0,38],[-3,36],[-5.7,35.9],[-10,37],[-11,44],[-6,48],[0,50.4],[3,51.4],[4.1,51.95]]},
 {name:'St. Petersburg to Rotterdam',copy:'From the Baltic Sea through the Danish straits and into the North Sea.',stops:['St. Petersburg','Rotterdam'],points:[[29.9,59.9],[25,59.5],[20,58],[19,55.8],[15.2,55.1],[12.7,55.8],[11,57.8],[8,58],[5,56],[3.5,53],[4.1,51.95]]},
 {name:'Houston to Rotterdam',copy:'From the Gulf of Mexico through the Florida Straits, across the Atlantic and through the English Channel.',stops:['Houston','Rotterdam'],points:[[-95.1,29.7],[-94,26],[-85,24],[-80,24],[-75,28],[-50,38],[-25,44],[-12,47],[-7,49],[0,50.4],[3,51.4],[4.1,51.95]]}
];
const canvas=document.querySelector('#route-atlas'),ctx=canvas.getContext('2d');let selected=0,w=0,h=0;
function project([lon,lat]){const minLat=5,maxLat=68;const merc=y=>Math.log(Math.tan(Math.PI/4+y*Math.PI/360));return[(lon+110)/180*w,(merc(maxLat)-merc(Math.max(minLat,Math.min(maxLat,lat))))/(merc(maxLat)-merc(minLat))*h];}
function path(points){points.forEach((p,i)=>{const [x,y]=project(p);i?ctx.lineTo(x,y):ctx.moveTo(x,y);});}
function drawAtlas(){const dpr=Math.min(devicePixelRatio||1,2),box=canvas.getBoundingClientRect();w=box.width;h=box.height;canvas.width=w*dpr;canvas.height=h*dpr;ctx.scale(dpr,dpr);ctx.clearRect(0,0,w,h);ctx.save();ctx.beginPath();ctx.rect(0,0,w,h);ctx.clip();ctx.strokeStyle='#92b1bf12';ctx.lineWidth=.6;for(let lon=-100;lon<=70;lon+=20){ctx.beginPath();path([[lon,5],[lon,68]]);ctx.stroke();}for(let lat=10;lat<=60;lat+=10){ctx.beginPath();path([[-110,lat],[70,lat]]);ctx.stroke();}
 for(const f of window.NEXORA_LAND?.features||[]){const polygons=f.geometry.type==='Polygon'?[f.geometry.coordinates]:f.geometry.coordinates;for(const poly of polygons){ctx.beginPath();for(const ring of poly)path(ring);ctx.fillStyle='#15364a';ctx.strokeStyle='#7597a83b';ctx.lineWidth=.7;ctx.fill('evenodd');ctx.stroke();}}
 routes.forEach((r,i)=>{ctx.beginPath();path(r.points);ctx.strokeStyle=i===selected?'#e7c56e':'#c9a22738';ctx.lineWidth=i===selected?2.5:1.2;ctx.lineJoin='round';ctx.lineCap='round';ctx.shadowBlur=i===selected?12:0;ctx.shadowColor='#d9b85d';ctx.stroke();});ctx.shadowBlur=0;
 for(const name of routes[selected].stops){const [x,y]=project(ports[name]);ctx.fillStyle='#edcf87';ctx.beginPath();ctx.arc(x,y,4,0,Math.PI*2);ctx.fill();ctx.strokeStyle='#e7c56e55';ctx.beginPath();ctx.arc(x,y,9,0,Math.PI*2);ctx.stroke();ctx.font='bold '+(w<500?10:12)+'px Arial';const right=name==='Rotterdam'||name==='Genoa';ctx.textAlign=right?'right':'left';const tx=x+(right?-12:12),ty=y+(name==='Tarragona'?20:-12);ctx.lineWidth=4;ctx.strokeStyle='#041323';ctx.strokeText(name,tx,ty);ctx.fillText(name,tx,ty);}
 ctx.restore();}
function selectRoute(i){selected=i;document.querySelector('#route-name').textContent=routes[i].name;document.querySelector('#route-copy').textContent=routes[i].copy;document.querySelector('#route-stops').replaceChildren(...routes[i].stops.map(s=>{const el=document.createElement('span');el.textContent=s;return el;}));document.querySelectorAll('.route-tabs button').forEach((b,n)=>b.setAttribute('aria-pressed',String(n===i)));drawAtlas();}
routes.forEach((r,i)=>{const b=document.createElement('button');b.type='button';b.textContent=r.name;b.addEventListener('click',()=>selectRoute(i));document.querySelector('.route-tabs').append(b);});new ResizeObserver(drawAtlas).observe(canvas);selectRoute(0);
