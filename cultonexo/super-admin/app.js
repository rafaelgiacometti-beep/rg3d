import {createClient} from 'https://esm.sh/@supabase/supabase-js@2.95.0';
import {CONFIG} from '../cafe/config.js';
const api=createClient(CONFIG.supabaseUrl,CONFIG.supabasePublishableKey,{auth:{storageKey:'cn-super-admin-auth',persistSession:true,autoRefreshToken:true,detectSessionInUrl:false}});
const $=id=>document.getElementById(id);
let orgs=[],catalog=[],busy=false,epoch=0;
const msg=s=>{$('message').textContent=s};
function check(result){if(result.error)throw result.error;return result.data}
function hidePanel(){epoch++;$('panel').hidden=true;$('history').hidden=true;$('modules').replaceChildren();$('audit').replaceChildren();$('org').replaceChildren();$('orgName').textContent='';$('count').textContent='';orgs=[];catalog=[]}
async function authz(){
 hidePanel();
 const {data:{user},error}=await api.auth.getUser();
 if(error||!user){$('login').hidden=false;$('logout').hidden=true;return}
 $('login').hidden=true;$('logout').hidden=false;
 const admins=check(await api.from('cn_platform_admins').select('user_id').eq('user_id',user.id).limit(1));
 if(!admins.length){msg('Acesso negado. A sua conta não está autorizada como Super Admin.');return}
 orgs=check(await api.from('cn_organizations').select('id,name').order('name'));
 catalog=check(await api.from('cn_module_catalog').select('module_key,name,enforcement_ready').order('name'));
 $('org').replaceChildren(...orgs.map(o=>new Option(o.name,o.id)));
 $('panel').hidden=false;$('history').hidden=false;
 if(orgs.length)await load();else msg('Nenhuma igreja cadastrada.');
}
async function load(){
 const id=$('org').value, token=++epoch;
 $('modules').replaceChildren();$('audit').replaceChildren();
 $('orgName').textContent=orgs.find(o=>o.id===id)?.name||'';
 $('count').textContent='A carregar…';
 const [ent,logs]=await Promise.all([
 api.from('cn_module_entitlements').select('module_key,enabled').eq('organization_id',id),
 api.from('cn_module_audit').select('module_key,previous_enabled,enabled,actor_id,changed_at').eq('organization_id',id).order('changed_at',{ascending:false}).order('id',{ascending:false}).limit(30)
 ]);
 const rows=check(ent), events=check(logs);if(token!==epoch)return;
 const flags=new Map(rows.map(r=>[r.module_key,r.enabled]));
 $('count').textContent=catalog.filter(m=>flags.get(m.module_key)).length+' de '+catalog.length+' módulos autorizados';
 for(const m of catalog){
 const label=document.createElement('label'), desc=document.createElement('div'), title=document.createElement('strong'), detail=document.createElement('small'), toggle=document.createElement('input');
 title.textContent=m.name;
 detail.textContent=m.enforcement_ready?'Controlo de acesso no banco disponível · integração da aplicação em validação':'Integração de segurança pendente';
 desc.append(title,detail);toggle.type='checkbox';toggle.checked=flags.get(m.module_key)===true;toggle.disabled=!m.enforcement_ready||busy;
 toggle.setAttribute('aria-label',m.name);
 toggle.addEventListener('change',()=>save(id,m.module_key,toggle.checked,flags.has(m.module_key)));
 label.append(desc,toggle);$('modules').append(label);
 }
 if(!events.length){const li=document.createElement('li');li.textContent='Nenhuma alteração registada.';$('audit').append(li)}
 for(const e of events){const li=document.createElement('li');li.textContent=(catalog.find(m=>m.module_key===e.module_key)?.name||e.module_key)+' · '+(e.enabled?'Ativado':'Desativado')+' · '+new Date(e.changed_at).toLocaleString('pt-PT')+' · Responsável: '+(e.actor_id||'manutenção');$('audit').append(li)}
}
async function save(id,key,enabled,exists){
 if(busy||id!==$('org').value)return;
 busy=true;$('org').disabled=true;$('logout').disabled=true;$('modules').querySelectorAll('input').forEach(t=>t.disabled=true);
 try{
 const result=exists?await api.from('cn_module_entitlements').update({enabled}).eq('organization_id',id).eq('module_key',key).select('enabled').single():await api.from('cn_module_entitlements').insert({organization_id:id,module_key:key,enabled}).select('enabled').single();
 if(check(result).enabled!==enabled)throw new Error('Alteração não confirmada');
 msg('Alteração guardada.');
 }catch(e){msg('Não foi possível guardar: '+e.message)}
 finally{busy=false;$('org').disabled=false;$('logout').disabled=false;try{await load()}catch(e){hidePanel();msg('Não foi possível atualizar o painel: '+e.message)}}
}
$('org').addEventListener('change',()=>load().catch(e=>{hidePanel();msg(e.message)}));
$('loginForm').addEventListener('submit',async e=>{e.preventDefault();$('submit').disabled=true;try{check(await api.auth.signInWithPassword({email:$('email').value.trim(),password:$('password').value}));$('password').value='';msg('');await authz()}catch(err){msg('Não foi possível entrar: '+err.message)}finally{$('submit').disabled=false}});
$('logout').addEventListener('click',async()=>{hidePanel();try{check(await api.auth.signOut({scope:'local'}));msg('');await authz()}catch(e){msg(e.message)}});
authz().catch(e=>{hidePanel();msg('Não foi possível carregar: '+e.message)});
