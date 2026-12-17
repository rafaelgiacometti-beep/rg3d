import {createClient} from 'https://esm.sh/@supabase/supabase-js@2.95.0';
import {CONFIG} from '../cafe/config.js';
const $=id=>document.getElementById(id);
const api=createClient(CONFIG.supabaseUrl,CONFIG.supabasePublishableKey,{auth:{persistSession:true,autoRefreshToken:true,detectSessionInUrl:false}});
const intakeToken=new URLSearchParams(location.hash.slice(1)).get('cadastro');
const statuses={new:'Novo',waiting:'Aguardando resposta',following:'Em acompanhamento',meeting:'Encontro agendado',integrated:'Integrado',no_contact:'Não deseja contacto'};
const reasons={first_visit:'Primeira visita',accepted_jesus:'Aceitou Jesus',reconciliation:'Reconciliação',wants_church:'Deseja congregar',wants_followup:'Deseja acompanhamento'};
const results={spoke:'Conversou',no_answer:'Sem resposta',waiting:'Aguarda retorno',meeting:'Agendou encontro',declined:'Não deseja contacto'};
const channels={whatsapp:'WhatsApp',phone:'Ligação',in_person:'Presencial',management:'Gestão'};
let memberships=[],orgs=[],people=[],roster=[],events=[],selected=null,epoch=0,detailEpoch=0,user=null,current=null,qr=null,notice=null,busy=false;
const fmt=v=>v?new Date(v).toLocaleString('pt-PT',{dateStyle:'short',timeStyle:'short'}):'—';
const msg=s=>{$('feedback').textContent=s};
function check(r){if(r.error)throw new Error(r.error.message);return r.data}
function el(tag,text,cls){const n=document.createElement(tag);if(text!==undefined)n.textContent=text;if(cls)n.className=cls;return n}
function button(txt,fn,cls){const n=el('button',txt,cls);n.type='button';n.onclick=()=>run(fn);return n}
function field(name,control){const n=el('label',name);n.append(control);return n}
function select(values,value){const s=el('select');for(const [v,t] of Object.entries(values))s.add(new Option(t,v));s.value=value??'';return s}
function phone(v){const n=String(v).replace(/[\s()-]/g,'');if(!/^\+[1-9]\d{7,14}$/.test(n))throw new Error('Use um número internacional válido, por exemplo +351 seguido de nove dígitos.');return n}
function nullableBool(v){return !v?null:v==='true'}
function error(e){msg('Não foi possível concluir a operação. '+(e.message||'Tente novamente.'))}
async function run(fn){if(busy)return;busy=true;try{msg('');await fn()}catch(e){error(e)}finally{busy=false}}
async function allRows(build){
 const out=[];for(let start=0;;start+=500){
  const page=check(await build().range(start,start+499));out.push(...page);if(page.length<500)return out;
 }
}
let page=0,dirty=false;
const optional=['address','baptism','other_church'];
function showPage(n){
 if(!current||([1,4,5,6].includes(n)&&current.role!=='coordinator'))n=0;
 page=n;
 document.querySelectorAll('[data-view]').forEach(x=>x.hidden=!x.dataset.view.split(',').includes(String(n)));
 document.querySelectorAll('[data-page]').forEach(x=>{
 x.hidden=x.hasAttribute('data-admin')&&current?.role!=='coordinator';
 x.setAttribute('aria-current',+x.dataset.page===n?'page':'false')
 });
 $('listTitle').textContent=n===3?'Acompanhamentos':'Pessoas';
 if(n===2||n===3){$('filter').value='';$('search').value='';selected=null;detailEpoch++;$('detail').replaceChildren();renderList()}
}
document.querySelectorAll('[data-page],[data-go]').forEach(b=>b.onclick=()=>{if(current&&!busy){msg('');showPage(Number(b.dataset.page??b.dataset.go))}});
function drawHome(){
 const pending=people.filter(p=>p.contact_allowed&&!['integrated','no_contact'].includes(p.status));
 const due=p=>p.next_contact_at?Date.parse(p.next_contact_at):!first(p)?Date.parse(p.created_at)+current.hours*3600000:Infinity;
 const queue=pending.filter(p=>Number.isFinite(due(p))).sort((a,b)=>due(a)-due(b)).slice(0,6);
 $('next').replaceChildren(...queue.map(p=>button(p.name+' · '+(p.next_contact_at?'Agendado':'Primeiro contacto até')+' · '+fmt(due(p)),async()=>{showPage(3);await detail(p.id);$('detail').scrollIntoView({block:'start'})},'person')));
 if(!queue.length)$('next').append(el('p','Sem contactos pendentes com prazo.'));
 $('team').replaceChildren(...roster.map(m=>el('p',m.display_name+' · '+(m.role==='coordinator'?'Coordenação':'Equipa')+' · '+people.filter(p=>p.assigned_to===m.user_id).length+' fichas')));
 $('hours').value=current.hours;
}
function draft(name){return name+' — A entidade responsável é [nome legal e contacto]. Com o seu consentimento, utilizamos os dados fornecidos, incluindo informações religiosas, para o acolhimento e acompanhamento pela equipa autorizada. Os dados são conservados por [prazo de conservação]. Para retirar o consentimento ou solicitar acesso, retificação ou eliminação, contacte [e-mail da igreja].'}
$('timing').onsubmit=e=>{e.preventDefault();run(async()=>{
 if(current?.role!=='coordinator')return;
 current.hours=check(await api.rpc('cn_set_first_contact',{p_org:current.organization_id,p_hours:Number($('hours').value)}));
 renderList();drawHome();msg('Prazo de primeiro contacto guardado.')
})};
$('qrForm').oninput=()=>{dirty=true};
function showIntake(){
 const on=!!qr?.active;
 $('qrState').textContent=on?'Cadastro público ativo.':'O cadastro público está desativado.';
 $('newNote').textContent=on?'Abra a ficha para o visitante preencher e confirmar o consentimento.':'Ative a ficha de visitante nas configurações para receber cadastros.';
 $('setupNew').hidden=on;$('openNew').hidden=!on;
 if(!on)$('openNew').removeAttribute('href');
}
function clearData(){dirty=false;$('team').replaceChildren();$('next').replaceChildren();$('openNew').removeAttribute('href');$('openNew').hidden=true;$('identity').textContent='';$('orgName').textContent='';$('hours').value='';epoch++;detailEpoch++;current=null;selected=null;people=[];events=[];roster=[];qr=null;$('people').replaceChildren();$('stats').replaceChildren();$('detail').replaceChildren();$('qrResult').hidden=true;$('qrPanel').hidden=true;$('notice').value='';$('qrEnabled').checked=false;$('intakeLink').removeAttribute('href');$('qrCanvas').getContext('2d').clearRect(0,0,240,240)}
async function startIntake(){
 $('home').hidden=true;
 if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(intakeToken)){msg('Link inválido.');return}
 const info=check(await api.rpc('cn_intake_info',{p_token:intakeToken}));
 if(!info){msg('Este balcão não está disponível.');return}
 for(const key of optional){const input=$('intakeForm').elements.namedItem(key);input.closest('label').hidden=info['show_'+key]===false;input.disabled=info['show_'+key]===false}
 $('church').textContent=info.church;notice=info.privacy_notice;$('privacy').textContent=notice;$('intake').hidden=false;
 $('intakeForm').onsubmit=e=>{e.preventDefault();run(async()=>{
  $('submitIntake').disabled=true;try{
   const f=new FormData(e.target);
   const ok=check(await api.rpc('cn_intake_submit',{p_token:intakeToken,p_name:String(f.get('name')).trim(),p_phone:phone(f.get('phone')),p_address:String(f.get('address')||'').trim(),p_reason:f.get('reason'),p_baptism:nullableBool(f.get('baptism')),p_other_church:nullableBool(f.get('other_church')),p_consent:f.has('consent'),p_notice:notice}));
   if(!ok)throw new Error('Ficha indisponível ou limite temporário atingido. Atualize a página e tente novamente.');
   e.target.reset();e.target.hidden=true;$('intakeDone').hidden=false;
  }finally{$('submitIntake').disabled=false}
 })};
}
async function authorize(){
 clearData();$('dashboard').hidden=true;$('login').hidden=true;$('logout').hidden=true;
 const {data,error:err}=await api.auth.getUser();user=data?.user;
 if(err||!user){$('login').hidden=false;return}
 $('logout').hidden=false;
 memberships=check(await api.from('cn_module_members').select('organization_id,role,display_name').eq('module_key','consolidacao').eq('user_id',user.id).eq('active',true));
 const ent=check(await api.from('cn_module_entitlements').select('organization_id,first_contact_hours').eq('module_key','consolidacao').eq('enabled',true));
 memberships=memberships.filter(m=>ent.some(a=>a.organization_id===m.organization_id)).map(m=>({...m,hours:ent.find(a=>a.organization_id===m.organization_id).first_contact_hours}));
 if(!memberships.length){msg('Sem acesso a um módulo ativo. Peça autorização ao administrador.');return}
 orgs=check(await api.from('cn_organizations').select('id,name').in('id',memberships.map(m=>m.organization_id)));
 $('org').replaceChildren(...orgs.map(o=>new Option(o.name,o.id)));
 const chosen=new URLSearchParams(location.search).get('igreja');if(orgs.some(o=>o.id===chosen))$('org').value=chosen;
 if(!orgs.length){msg('Nenhuma igreja autorizada.');return}
 $('orgChoice').hidden=orgs.length<2;page=0;await loadOrg();$('dashboard').hidden=false;
}
async function loadOrg(){
 const id=$('org').value;clearData();$('dashboard').hidden=true;const ticket=epoch;
 const member=check(await api.from('cn_module_members').select('organization_id,role,display_name').eq('module_key','consolidacao').eq('organization_id',id).eq('user_id',user.id).eq('active',true).maybeSingle());
 if(ticket!==epoch)return;
 if(!member){clearData();throw new Error('Igreja não autorizada.');}
 current=member;$('orgName').textContent=orgs.find(o=>o.id===id)?.name||'';$('identity').textContent=member.display_name+' · '+(member.role==='coordinator'?'Coordenação':'Equipa');
 // Recheck the entitlement on every refresh; row-level security also checks every data request.
 const flag=check(await api.from('cn_module_entitlements').select('enabled,first_contact_hours').eq('organization_id',id).eq('module_key','consolidacao').maybeSingle());
 if(ticket!==epoch)return;
 if(!flag?.enabled){clearData();throw new Error('Módulo desativado.')}
 current.hours=flag.first_contact_hours;
 const response=await Promise.all([
 allRows(()=>api.from('cn_consolidation_people').select('*').eq('organization_id',id).order('created_at',{ascending:false}).order('id',{ascending:false})),
 allRows(()=>api.from('cn_consolidation_events').select('person_id,kind,channel,result,created_at').eq('organization_id',id).order('created_at',{ascending:false}).order('id',{ascending:false})),
 allRows(()=>api.from('cn_module_members').select('user_id,display_name,role,active').eq('organization_id',id).eq('module_key','consolidacao').eq('active',true).order('user_id'))
 ]);
 if(ticket!==epoch)return;
 [people,events,roster]=response;renderList();drawHome();showPage(page);
 if(member.role==='coordinator'){const data=check(await api.from('cn_consolidation_intake').select('organization_id,token,privacy_notice,active,show_address,show_baptism,show_other_church').eq('organization_id',id).maybeSingle());if(ticket!==epoch)return;qr=data;optional.forEach((key,i)=>$('opt'+i).checked=qr?.['show_'+key]!==false);$('notice').value=qr?.privacy_notice||draft($('orgName').textContent);$('qrEnabled').checked=!!qr?.active;await renderQR()}
 $('dashboard').hidden=false;
}
function first(p){return events.find(e=>e.person_id===p.id&&(e.kind==='attempt'||(e.kind==='declared_result'&&e.channel!=='management')))}
function overdue(p){return p.contact_allowed&&!['integrated','no_contact'].includes(p.status)&&!first(p)&&Date.now()-new Date(p.created_at)>current.hours*3600000}
function renderList(){
 if(!current)return;
 $('stats').replaceChildren(...[['Pessoas',people.length],['Novas',people.filter(p=>p.status==='new').length],['Sem primeiro contacto',people.filter(overdue).length],['Integradas',people.filter(p=>p.status==='integrated').length]].map(([t,v])=>{const c=el('div',undefined,'card');c.append(el('strong',v),el('small',t));return c}));
 const q=$('search').value.toLocaleLowerCase('pt-PT'),f=$('filter').value;
 const list=people.filter(p=>(page!==3||(p.contact_allowed&&!['integrated','no_contact'].includes(p.status)))&&p.name.toLocaleLowerCase('pt-PT').includes(q)&&(!f||p.status===f));
 $('people').replaceChildren(...list.map(p=>button(p.name+' · '+statuses[p.status]+(overdue(p)?' · Atrasado':''),async()=>{await detail(p.id);if(matchMedia('(max-width:650px)').matches)$('detail').scrollIntoView()},'person'+(selected===p.id?' active':''))));
 if(!list.length)$('people').append(el('p','Nenhum registo.'));
}
async function encodePortrait(file){
 if(!file||!['image/jpeg','image/png','image/webp'].includes(file.type)||file.size>8*1024*1024)throw new Error('Selecione uma fotografia JPG, PNG ou WEBP até 8 MB.');
 const url=URL.createObjectURL(file);
 try{
  const img=new Image();img.src=url;await img.decode();
  if(!img.naturalWidth||!img.naturalHeight)throw new Error('Fotografia inválida.');
  const canvas=document.createElement('canvas'),ratio=Math.min(1,360/Math.max(img.naturalWidth,img.naturalHeight));
  canvas.width=Math.max(1,Math.round(img.naturalWidth*ratio));canvas.height=Math.max(1,Math.round(img.naturalHeight*ratio));
  const ctx=canvas.getContext('2d');ctx.fillStyle='#fff';ctx.fillRect(0,0,canvas.width,canvas.height);ctx.drawImage(img,0,0,canvas.width,canvas.height);
  for(const quality of [.82,.68,.5,.35]){
   const encoded=canvas.toDataURL('image/jpeg',quality).split(',')[1];
   if(encoded&&encoded.length<=160000)return encoded;
  }
  throw new Error('Não foi possível reduzir a fotografia.');
 }finally{URL.revokeObjectURL(url)}
}
async function renderPortrait(p,d,ticket){
 const row=el('div',undefined,'portrait');
 const photo=check(await api.from('cn_consolidation_portraits').select('jpeg_base64,consent_at').eq('organization_id',p.organization_id).eq('person_id',p.id).maybeSingle());
 if(ticket!==detailEpoch)return;
 if(photo){const img=el('img');img.src='data:image/jpeg;base64,'+photo.jpeg_base64;img.alt='Fotografia autorizada';img.width=110;img.height=110;img.style.objectFit='cover';img.style.borderRadius='12px';row.append(img)}
 if(current.role==='coordinator'&&p.contact_allowed){
  const upload=el('input');upload.type='file';upload.accept='image/jpeg,image/png,image/webp';
  const consent=el('input');consent.type='checkbox';
  const details=el('details');details.append(el('summary',photo?'Alterar fotografia opcional':'Adicionar fotografia opcional'),field('Fotografia',upload),field('A pessoa deu autorização explícita e separada para guardar esta fotografia',consent),button('Guardar fotografia',async()=>{
   if(!consent.checked)throw new Error('É necessário registar a autorização explícita da pessoa.');
   const jpeg=await encodePortrait(upload.files[0]);
   const response=photo?await api.from('cn_consolidation_portraits').update({jpeg_base64:jpeg}).eq('organization_id',p.organization_id).eq('person_id',p.id).select('person_id').single():await api.from('cn_consolidation_portraits').insert({organization_id:p.organization_id,person_id:p.id,jpeg_base64:jpeg}).select('person_id').single();
   check(response);
   await refreshDetail(p.id);msg('Fotografia guardada.');
  }));
  if(photo)details.append(button('Remover fotografia',async()=>{if(!confirm('Remover a fotografia deste registo?'))return;check(await api.from('cn_consolidation_portraits').delete().eq('organization_id',p.organization_id).eq('person_id',p.id));await refreshDetail(p.id);msg('Fotografia removida.')}));
  row.append(details)
 }
 if(row.childNodes.length)d.prepend(row)
}

async function detail(id){
 const p=people.find(x=>x.id===id);if(!p||!current)return;selected=id;renderList();
 const token=++detailEpoch,d=$('detail');d.replaceChildren(el('p','A carregar…'));
 const history=await allRows(()=>api.from('cn_consolidation_events').select('actor_name,channel,kind,result,note,created_at').eq('organization_id',p.organization_id).eq('person_id',id).order('created_at',{ascending:false}).order('id',{ascending:false}));
 if(token!==detailEpoch)return;
 d.replaceChildren(el('h2',p.name),el('p',reasons[p.reason]+' · '+fmt(p.created_at)),el('p','Contacto: '+p.phone),el('p','Morada: '+(p.address||'—')),el('p','Batismo: '+(p.baptism===null?'Não indicado':p.baptism?'Sim':'Não')+' · Outra igreja: '+(p.other_church===null?'Não indicada':p.other_church?'Sim':'Não')),el('p','Estado: '+statuses[p.status]),el('p','Última tentativa: '+(history.find(h=>h.kind==='attempt')?fmt(history.find(h=>h.kind==='attempt').created_at)+' · '+channels[history.find(h=>h.kind==='attempt').channel]:'Sem registo')),el('p','Último contacto declarado: '+(history.find(h=>h.kind==='declared_result'&&h.result==='spoke')?fmt(history.find(h=>h.kind==='declared_result'&&h.result==='spoke').created_at):'Sem confirmação')));
 try{await renderPortrait(p,d,token)}catch(e){if(token===detailEpoch)d.append(el('p','Fotografia indisponível.'))}
 if(token!==detailEpoch)return;
 if(current.role==='coordinator'){
  const assignee=select(Object.fromEntries([['','Sem responsável'],...roster.map(m=>[m.user_id,m.display_name])]),p.assigned_to||'');
  const status=select(statuses,p.status),next=el('input');next.type='datetime-local';if(p.next_contact_at){const n=new Date(p.next_contact_at);n.setMinutes(n.getMinutes()-n.getTimezoneOffset());next.value=n.toISOString().slice(0,16)}
  const allowed=el('input');allowed.type='checkbox';allowed.checked=p.contact_allowed;
  d.append(field('Responsável',assignee),field('Estado',status),field('Próximo acompanhamento',next),field('Contacto autorizado',allowed),button('Guardar acompanhamento',async()=>{
   const updated=check(await api.from('cn_consolidation_people').update({assigned_to:assignee.value||null,status:status.value,contact_allowed:allowed.checked&&status.value!=='no_contact',next_contact_at:next.value?new Date(next.value).toISOString():null}).eq('id',p.id).eq('organization_id',p.organization_id).select('id').single());
   if(!updated)throw new Error('Atualização não confirmada.');await refreshDetail(p.id)
  },'primary'));
 }
 const contact=el('div',undefined,'row');
 for(const [ch,txt] of [['whatsapp','WhatsApp'],['phone','Ligar']]){
  const b=button(txt,async()=>{
   const number=phone(p.phone);
   check(await api.from('cn_consolidation_events').insert({organization_id:p.organization_id,person_id:p.id,channel:ch,kind:'attempt'}));
   // Only navigate after the database acknowledges the attempt; this does not prove a conversation.
   location.assign(ch==='whatsapp'?'https://wa.me/'+number.slice(1):'tel:'+number);
   await refreshDetail(p.id)
  },ch==='whatsapp'?'wa':'');b.disabled=!p.contact_allowed||p.status==='no_contact';contact.append(b)
 }
 d.append(contact,el('h2','Registar resultado'));
 const ch=select({whatsapp:'WhatsApp',phone:'Ligação',in_person:'Presencial'},'whatsapp'),res=select(results,'spoke'),note=el('textarea');note.maxLength=1000;note.placeholder='Apenas informação necessária ao acompanhamento.';
 const save=button('Guardar resultado',async()=>{
  check(await api.from('cn_consolidation_events').insert({organization_id:p.organization_id,person_id:p.id,channel:ch.value,kind:'declared_result',result:res.value,note:note.value.trim()||null}));
  if(res.value==='declined')msg('Pedido de não contacto registado. Novos contactos foram bloqueados.');
  await refreshDetail(p.id)
 },'primary');save.disabled=!p.contact_allowed||p.status==='no_contact';
 d.append(field('Canal',ch),field('Resultado',res),field('Observação',note),save,el('h2','Histórico'));
 for(const h of history){const box=el('div',undefined,'event');box.append(el('strong',channels[h.channel]+' · '+(h.kind==='attempt'?'Tentativa de contacto':results[h.result]||'Resultado')),el('p',h.actor_name+' · '+fmt(h.created_at)));if(h.note)box.append(el('p',h.note));d.append(box)}
 if(!history.length)d.append(el('p','Nenhuma interação registada.'));
 if(current.role==='coordinator'){
  const erase=el('details');erase.append(el('summary','Privacidade e eliminação de dados'),el('p','Utilize apenas após verificar um pedido válido de eliminação ou uma obrigação de retenção. Esta operação elimina a ficha, fotografia e histórico da base ativa e não pode ser desfeita.'));
  erase.append(button('Eliminar definitivamente a ficha',async()=>{
   if(prompt('Para confirmar a eliminação definitiva, escreva ELIMINAR.')!=='ELIMINAR')return;
   const ok=check(await api.rpc('cn_erase_consolidation_person',{p_org:p.organization_id,p_person:p.id}));
   if(!ok)throw new Error('Ficha indisponível.');
   await loadOrg();msg('Ficha eliminada da base ativa.');
  }));
  d.append(erase)
 }
}
async function refreshDetail(id){await loadOrg();if(people.some(p=>p.id===id))await detail(id)}
async function renderQR(){showIntake();
 $('qrResult').hidden=!qr?.active;if(!qr?.active)return;
 const link=new URL('./operacional.html',location.href);link.hash='cadastro='+qr.token;
 $('intakeLink').href=link.href;$('openNew').href=link.href;
 try{const QR=await import('https://esm.sh/qrcode@1.5.4');await QR.default.toCanvas($('qrCanvas'),link.href,{width:240,margin:4});$('printQr').disabled=false}catch(e){$('printQr').disabled=true;msg('Não foi possível desenhar o QR. O link continua disponível.')}
}
$('qrForm').onsubmit=e=>{e.preventDefault();run(async()=>{
 if(!current||current.role!=='coordinator')return;
 const payload={privacy_notice:$('notice').value.trim(),active:$('qrEnabled').checked};
 optional.forEach((key,i)=>payload['show_'+key]=$('opt'+i).checked);
 if(payload.active&&/\[[^\]]+\]/.test(payload.privacy_notice))throw Error('Preencha os campos entre colchetes do aviso de privacidade antes de ativar.');
 const data=qr?await api.from('cn_consolidation_intake').update(payload).eq('organization_id',current.organization_id).select('organization_id,token,privacy_notice,active,show_address,show_baptism,show_other_church').single():await api.from('cn_consolidation_intake').insert({...payload,organization_id:current.organization_id}).select('organization_id,token,privacy_notice,active,show_address,show_baptism,show_other_church').single();
 qr=check(data);dirty=false;await renderQR();msg(qr.active?'Ficha guardada. Consulte o menu QR Code.':'Ficha guardada. O cadastro público está desativado.')
})};
$('copyLink').onclick=()=>run(async()=>{await navigator.clipboard.writeText($('intakeLink').href);msg('Link copiado.')});
$('printQr').onclick=()=>window.print();
$('rotateQr').onclick=()=>run(async()=>{
 if(!current||current.role!=='coordinator'||!qr)return;
 if(!confirm('O QR Code anterior deixará de funcionar imediatamente. Gerar novo link?'))return;
 const token=check(await api.rpc('cn_rotate_intake',{p_org:current.organization_id}));
 if(!token)throw new Error('Não foi possível renovar o link.');
 qr.token=token;await renderQR();msg('Novo QR Code gerado. Substitua as impressões antigas.');
});
$('loginForm').onsubmit=e=>{e.preventDefault();run(async()=>{check(await api.auth.signInWithPassword({email:$('email').value.trim(),password:$('password').value}));$('password').value='';await authorize()})};
$('logout').onclick=()=>run(async()=>{clearData();$('dashboard').hidden=true;check(await api.auth.signOut({scope:'local'}));await authorize()});
$('refresh').onclick=()=>{if(!dirty||confirm('Descartar alterações não guardadas?'))run(loadOrg)};$('org').onchange=()=>{if(busy||(dirty&&!confirm('Descartar alterações não guardadas?'))){$('org').value=current?.organization_id||'';return}page=0;run(loadOrg)};
$('search').oninput=renderList;$('filter').onchange=renderList;
for(const [k,v] of Object.entries(statuses))$('filter').add(new Option(v,k));
if(intakeToken)run(startIntake);else{run(authorize);window.addEventListener('pageshow',e=>{if(e.persisted)run(authorize)});document.addEventListener('visibilitychange',()=>{if(document.visibilityState==='visible'&&current&&!busy&&!dirty&&[0,1].includes(page))run(loadOrg)})}
