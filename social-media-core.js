// JPEG validation adapted from OCTNE's jpegSize/photoBytes checks; no Node Buffer needed.
export function jpegSize(b){
 if(!(b instanceof Uint8Array)||b.length>4194304||b[0]!==255||b[1]!==216)throw Error('Use a JPEG of at most 4 MB.');
 const word=i=>(b[i]<<8)|b[i+1];
 for(let i=2;i+8<b.length;){if(b[i++]!==255)continue;let m=b[i++];while(m===255)m=b[i++];if(m===217||m===218)break;if(m===1||m>=208&&m<=215)continue;const n=word(i);if(n<2||i+n>b.length)break;if([192,193,194,195,197,198,199,201,202,203,205,206,207].includes(m)){const height=word(i+3),width=word(i+5),ratio=width/height;if(width<320||width>1440||ratio<.8||ratio>1.91)throw Error('Choose a photo between 4:5 and 1.91:1, at least 320 pixels wide.');return{width,height};}i+=n;}
 throw Error('Invalid JPEG.');
}
export function mediaPath(value){const m=String(value).match(/^nexora-media:([a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12})$/);if(!m)throw Error('Invalid media reference');return m[1]+'.jpg';}
export async function boundedBody(req,max=5700000){if(Number(req.headers.get('content-length'))>max)throw Error('Request too large');const reader=req.body?.getReader();if(!reader)throw Error('Missing request');let size=0;const chunks=[];for(;;){const {value,done}=await reader.read();if(done)break;size+=value.length;if(size>max){await reader.cancel();throw Error('Request too large');}chunks.push(value);}const all=new Uint8Array(size);let offset=0;for(const c of chunks){all.set(c,offset);offset+=c.length;}return JSON.parse(new TextDecoder().decode(all));}
