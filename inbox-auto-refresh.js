// Poll only while this inbox is mounted; never reload the message editor.
export function startInboxAutoRefresh({signal,connected,visible,refresh,onError=()=>{},interval=300000,clock=globalThis}){
 let timer=null,flight=null,stopped=false;
 const stop=()=>{stopped=true;if(timer!==null)clock.clearTimeout(timer);timer=null;};
 const schedule=()=>{if(!stopped&&!signal.aborted)timer=clock.setTimeout(tick,interval);};
 async function tick(){
  timer=null;
  if(stopped||signal.aborted||!connected()){stop();return;}
  if(!visible()){schedule();return;}
  if(flight)return flight;
  flight=(async()=>{try{await refresh();}catch(error){if(!stopped&&!signal.aborted)onError(error);}finally{flight=null;schedule();}})();
  return flight;
 }
 signal.addEventListener('abort',stop,{once:true});
 schedule();
 return {stop,tick};
}
