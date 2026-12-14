import {CONFIG} from "./config.js";
const $=id=>document.getElementById(id);
const token=location.hash.match(/^#qr=([a-f0-9]{64})$/)?.[1]||"";
history.replaceState(null,"",location.pathname);
let menu=null,cart=[],pending=null,busy=false,challenge="",widget=null,done=false;
const euro=v=>new Intl.NumberFormat("pt-PT",{style:"currency",currency:"EUR"}).format(v/100);
const msg=s=>{$("publicStatus").textContent=s;};
const el=(tag,s)=>{const n=document.createElement(tag);if(s!==undefined)n.textContent=String(s);return n;};
function options(id,rows){const x=$(id),old=x.value;x.replaceChildren();for(const [v,label] of rows){const o=el("option",label);o.value=v;x.append(o);}if(rows.some(r=>r[0]===old))x.value=old;}
function selectedWeek(){return menu?.weeks.find(w=>w.id===$("publicWeek").value);}
function render(){
 if(!menu)return;
 const mx=$("publicChannel").value==="marmitex",combo=!mx&&$("publicKind").value==="combo";
 $("publicWeekLabel").hidden=!mx;$("publicKindLabel").hidden=mx;$("publicProductLabel").hidden=combo;$("publicComboFields").hidden=!combo;
 options("publicWeek",menu.weeks.map(w=>[w.id,w.pickup_date]));
 options("publicProduct",(mx?(selectedWeek()?.items||[]):menu.products.filter(p=>p.price_cents!==null)).map(x=>[x.id,x.name+" — "+euro(x.price_cents)]));
 options("publicCombo",menu.combos.map(x=>[x.id,x.name+" — "+euro(x.price_cents)]));
 options("publicFood",menu.products.filter(x=>x.category==="food"&&x.combo_eligible).map(x=>[x.id,x.name]));
 options("publicDrink",menu.products.filter(x=>x.category==="drink"&&x.combo_eligible).map(x=>[x.id,x.name]));
 const root=$("publicCart");root.replaceChildren();
 for(const [i,x] of cart.entries()){const li=el("li",x.quantity+" × "+x.label+" — "+euro(x.quantity*x.price));const b=el("button","Remover");b.type="button";b.disabled=busy||!!pending||done;b.addEventListener("click",()=>{cart.splice(i,1);render();});li.append(" ",b);root.append(li);}
 $("publicTotal").textContent="Estimativa: "+euro(cart.reduce((s,x)=>s+x.price*x.quantity,0))+". Valor confirmado pelo caixa.";
 for(const x of document.querySelectorAll("#publicMenu select,#publicItemForm input,#publicItemForm button,#publicName"))x.disabled=busy||!!pending||done;
 $("publicSubmit").disabled=busy||done||!cart.length||!challenge;
 $("publicSubmit").textContent=pending?"Repetir confirmação":"Enviar pedido";
 $("publicRetry").hidden=!done;
}
function add(e){
 e.preventDefault();if(!menu||pending||busy||done)return;
 const mx=$("publicChannel").value==="marmitex",q=Number($("publicQty").value);
 if(!Number.isInteger(q)||q<1||q>20)return;
 let x;
 if(mx){const p=selectedWeek()?.items.find(p=>p.id===$("publicProduct").value);if(p)x={item_id:p.id,quantity:q,label:p.name,price:p.price_cents};}
 else if($("publicKind").value==="combo"){
  const c=menu.combos.find(p=>p.id===$("publicCombo").value),f=menu.products.find(p=>p.id===$("publicFood").value),d=menu.products.find(p=>p.id===$("publicDrink").value);
  if(c&&f&&d)x={kind:"combo",combo_id:c.id,food_id:f.id,drink_id:d.id,quantity:q,label:c.name+" — "+f.name+" + "+d.name,price:c.price_cents};
 }else{const p=menu.products.find(p=>p.id===$("publicProduct").value&&p.price_cents!==null);if(p)x={kind:"unit",product_id:p.id,quantity:q,label:p.name,price:p.price_cents};}
 if(!x){msg("Selecione um item disponível.");return;}
 const old=cart.find(a=>a.kind===x.kind&&a.item_id===x.item_id&&a.product_id===x.product_id&&a.combo_id===x.combo_id&&a.food_id===x.food_id&&a.drink_id===x.drink_id);
 if(old){if(old.quantity+q>20){msg("Limite de 20 unidades por item.");return;}old.quantity+=q;}
 else if(cart.length<20)cart.push(x);else{msg("Limite de 20 linhas.");return;}
 render();
}
async function request(data){
 const r=await fetch(CONFIG.cafePublicEndpoint,{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({token,...data}),cache:"no-store",credentials:"omit",redirect:"error",signal:AbortSignal.timeout(15000)});
 if(!r.ok)throw Error("Request rejected");return r.json();
}
async function submit(){
 if(!menu||busy||done||!challenge||!cart.length)return;
 if(!pending){
  const name=$("publicName").value.trim();if(name.length<2||name.length>100){msg("Indique o nome para recolha.");return;}
  pending={action:"submit",request_id:crypto.randomUUID(),channel:$("publicChannel").value,week_id:$("publicChannel").value==="marmitex"?selectedWeek()?.id:null,customer_name:name,items:cart.map(({label,price,...x})=>x)};
 }
 busy=true;render();
 try{const r=await request({...pending,challenge});if(r.status!=="pending_confirmation"||!r.request_id)throw Error();done=true;pending=null;cart=[];$("publicReceipt").textContent="Pedido recebido, a aguardar confirmação. Referência: "+r.request_id.slice(-8)+". Dirija-se ao caixa.";msg("Solicitação enviada. Ainda não é uma reserva confirmada.");}
 catch(_){msg("Não foi possível confirmar o envio. Repita o mesmo pedido depois de validar o desafio, sem criar outro pedido.");}
 finally{busy=false;challenge="";if(widget!==null)window.turnstile?.reset(widget);render();}
}
function loadChallenge(){
 return new Promise((resolve,reject)=>{
  const s=document.createElement("script");s.src="https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit";s.async=true;s.defer=true;s.referrerPolicy="no-referrer";
  s.onerror=reject;s.onload=()=>{try{window.turnstile.ready(()=>{widget=window.turnstile.render("#publicChallenge",{sitekey:CONFIG.cafeTurnstileSiteKey,action:"cafe_order",callback:t=>{challenge=t;render();},"expired-callback":()=>{challenge="";render();},"error-callback":()=>{challenge="";msg("Não foi possível validar o desafio.");render();}});resolve();});}catch(e){reject(e);}};document.head.append(s);
 });
}
async function start(){
 try{
  const u=new URL(CONFIG.cafePublicEndpoint),base=new URL(CONFIG.supabaseUrl);
  if(CONFIG.cafePublicEnabled!==true||!token||!CONFIG.cafeTurnstileSiteKey||u.origin!==base.origin||u.protocol!=="https:"||!/^\/[a-z0-9/_-]+$/.test(u.pathname)||!u.pathname.endsWith("/functions/v1/cultonexo-cafe-public")||u.search||u.hash)throw Error();
  menu=(await request({action:"menu"})).menu;
  if(!menu||!Array.isArray(menu.products)||!Array.isArray(menu.combos)||!Array.isArray(menu.weeks))throw Error();
  $("publicTitle").textContent=menu.name;$("publicMenu").hidden=false;render();
  await loadChallenge();msg("Escolha os itens e confirme com o caixa.");
 }catch(_){$("publicMenu").hidden=true;msg("Menu indisponível. Utilize o QR Code atual da igreja ou contacte o caixa.");}
}
for(const id of ["publicChannel","publicWeek"]){$(id).addEventListener("change",()=>{if(!pending&&!busy&&!done){cart=[];render();}});}
$("publicKind").addEventListener("change",render);$("publicItemForm").addEventListener("submit",add);$("publicSubmit").addEventListener("click",submit);
$("publicRetry").addEventListener("click",()=>{done=false;pending=null;cart=[];$("publicName").value="";$("publicReceipt").textContent="";render();});
start();
