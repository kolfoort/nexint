import {config} from './portal-config.js';
import {portalStorage} from './portal-session.js?v=20261203';
// End the separate central-administration session when the Nexora user signs out.
export async function signOutCentralBilling(){
 try{const {createClient}=await import('https://esm.sh/@supabase/supabase-js@2.102.0');
 const db=createClient(config.url,config.publishableKey,{auth:{storage:portalStorage,persistSession:true,autoRefreshToken:false,detectSessionInUrl:false}});
 const result=await db.auth.signOut({scope:'local'});if(result.error)throw result.error;}finally{portalStorage.removeItem('sb-'+new URL(config.url).hostname.split('.')[0]+'-auth-token');}
}
