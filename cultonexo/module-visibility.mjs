import {createClient} from 'https://esm.sh/@supabase/supabase-js@2.95.0';
import {CONFIG} from './cafe/config.js';
const tile=document.getElementById('consolidationModule');
const api=createClient(CONFIG.supabaseUrl,CONFIG.supabasePublishableKey,{auth:{storageKey:'cn-consolidation-auth',persistSession:true,autoRefreshToken:true,detectSessionInUrl:false}});
async function refresh(){
 tile.hidden=true;
 const {data,error}=await api.auth.getUser();
 if(error||!data?.user)return;
 const m=await api.from('cn_module_members').select('organization_id').eq('module_key','consolidacao').eq('user_id',data.user.id).eq('active',true);
 if(m.error||!m.data?.length)return;
 const e=await api.from('cn_module_entitlements').select('organization_id').eq('module_key','consolidacao').eq('enabled',true).in('organization_id',m.data.map(x=>x.organization_id));
 if(!e.error&&e.data?.length)tile.hidden=false;
}
refresh().catch(()=>{tile.hidden=true});
document.addEventListener('visibilitychange',()=>{if(document.visibilityState==='visible')refresh().catch(()=>{tile.hidden=true})});
window.addEventListener('pageshow',()=>refresh().catch(()=>{tile.hidden=true}));
