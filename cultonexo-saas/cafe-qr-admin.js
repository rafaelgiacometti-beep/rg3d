import {CONFIG} from "./config.js";
export function createCafeQr({state,can,activeOrg,report,onResolved}){
 const $=id=>document.getElementById(id);
 const node=(t,v)=>{const n=document.createElement(t);if(v!==undefined)n.textContent=String(v);return n;};
 const money=c=>new Intl.NumberFormat("pt-PT",{style:"currency",currency:"EUR"}).format(Number(c)/100);
 let data=null,ctx=null,seq=0,busy=false;
 const scope=()=>({org:activeOrg(),epoch:state.fetchEpoch,uid:state.user?.id,api:state.api});
 const valid=c=>!!c&&c.org===activeOrg()&&c.epoch===state.fetchEpoch&&c.uid===state.user?.id&&!state.demo&&!!c.org&&!!c.api;
 const checked=r=>{if(r.error)throw r.error;return r.data;};
 const say=(m,b=false)=>report("cafeQrStatus",m,b);
 function clearQr(){
  $("cafeQrResult").hidden=true;$("cafeQrLink").value="";
  $("cafeQrCanvas").width=1;$("cafeQrCanvas").height=1;
 }
 function reset(){
  seq++;data=null;ctx=null;busy=false;clearQr();$("cafeQrPanel").hidden=true;
  $("cafeQrName").value="";$("cafeQrQueue").replaceChildren();say("");
 }
 function configured(){
  try{const u=new URL(CONFIG.cafePublicEndpoint),s=new URL(CONFIG.supabaseUrl);return CONFIG.cafePublicEnabled===true&&!!CONFIG.cafeTurnstileSiteKey&&u.origin===s.origin&&u.protocol==="https:"&&u.pathname.endsWith("/functions/v1/cultonexo-cafe-public")&&location.protocol==="https:";}catch(_){return false;}
 }
 function resolveLabel(x){
  if(x.kind==="combo"){
   const c=data.combos.find(p=>p.id===x.combo_id),f=data.products.find(p=>p.id===x.food_id),d=data.products.find(p=>p.id===x.drink_id);
   return {name:(c?.name||"Combo indisponível")+" — "+(f?.name||"Alimento indisponível")+" + "+(d?.name||"Bebida indisponível"),price:c?.price_cents};
  }
  const p=x.item_id?data.mx.find(p=>p.id===x.item_id):data.products.find(p=>p.id===x.product_id);
  return {name:p?.name||"Item indisponível",price:p?.price_cents};
 }
 function render(){
  const show=valid(ctx)&&!!data&&data.cashier&&can("cafe","edit");$("cafeQrPanel").hidden=!show;
  if(!show){clearQr();return;}
  $("cafeQrManagement").hidden=!data.manage;
  for(const id of ["cafeQrNameSave","cafeQrClose","cafeQrRefresh"])$(id).disabled=busy;
  $("cafeQrOpen").disabled=busy||!configured()||!data.settings;
  const root=$("cafeQrQueue");root.replaceChildren();
  if(!data.queue.length)root.append(node("p","Nenhuma solicitação pendente."));
  for(const r of data.queue){
   const card=node("article");card.className="panel";
   card.append(node("h4",r.customer_name),node("p",(r.channel==="marmitex"?"Marmitex":"Café")+" · "+r.id.slice(-8)));
   let total=0,unknown=false;const list=node("ul");
   for(const x of r.items){const p=resolveLabel(x);if(p.price===undefined||p.price===null)unknown=true;else total+=p.price*x.quantity;list.append(node("li",x.quantity+" × "+p.name));}
   card.append(list,node("p",unknown?"Preço ou produto precisa de revisão.":"Estimativa atual: "+money(total)));
   for(const [label,accept] of [["Aceitar pedido",true],["Recusar pedido",false]]){const b=node("button",label);b.type="button";b.disabled=busy||(accept&&unknown);b.addEventListener("click",()=>resolve(r,accept));card.append(b);}
   root.append(card);
  }
 }
 async function load(){
  const c=scope(),ticket=++seq;ctx=c;
  if(!valid(c)||!can("cafe","edit")){data=null;$("cafeQrPanel").hidden=true;return;}
  try{
   const roles=checked(await c.api.from("cnx_cafe_staff_roles").select("user_id,role").eq("organization_id",c.org))||[];
   if(ticket!==seq||!valid(c))return;
   const manage=can("cafe","manage"),cashier=manage||roles.some(x=>x.user_id===c.uid&&x.role==="cashier");
   if(!cashier){data=null;$("cafeQrPanel").hidden=true;return;}
   const [q,p,co,m,s]=await Promise.all([
    c.api.rpc("cnx_cafe_qr_queue",{p_org:c.org}),
    c.api.from("cnx_cafe_products").select("id,name,price_cents").eq("organization_id",c.org).limit(500),
    c.api.from("cnx_cafe_combos").select("id,name,price_cents").eq("organization_id",c.org).limit(500),
    c.api.from("cnx_mx_items").select("id,name,price_cents").eq("organization_id",c.org).limit(500),
    c.api.from("cnx_cafe_settings").select("display_name").eq("organization_id",c.org)
   ]);
   if(ticket!==seq||!valid(c))return;
   data={cashier,manage,queue:checked(q)||[],products:checked(p)||[],combos:checked(co)||[],mx:checked(m)||[],settings:(checked(s)||[])[0]||null};
   $("cafeQrName").value=data.settings?.display_name||"";
   render();say(configured()?"Solicitações atualizadas.":"Gateway público ainda não configurado. Emissão de QR desativada.");
  }catch(_){if(ticket===seq&&valid(c)){data=null;clearQr();$("cafeQrPanel").hidden=true;}}
 }
 async function run(fn,done){
  if(busy||!valid(ctx)||!data)return;
  const c=ctx;busy=true;render();
  try{const r=checked(await fn(c));if(!valid(c))return;done?.(r);await load();if(valid(c))say("Operação confirmada.");}
  catch(_){if(valid(c))say("Não foi possível confirmar a operação. Atualize antes de repetir.",true);}
  finally{if(valid(c)){busy=false;render();}}
 }
 function resolve(r,accept){
  if(!data?.cashier||!window.confirm(accept?"Aceitar e validar o stock disponível?":"Recusar esta solicitação?"))return;
  run(c=>c.api.rpc("cnx_cafe_qr_resolve",{p_org:c.org,p_id:r.id,p_accept:accept}),()=>onResolved?.());
 }
 function saveName(){
  if(!data?.manage)return;
  const display_name=$("cafeQrName").value.trim();if(display_name.length<2||display_name.length>120){say("Nome inválido.",true);return;}
  run(c=>data.settings?c.api.from("cnx_cafe_settings").update({display_name}).eq("organization_id",c.org):c.api.from("cnx_cafe_settings").insert({organization_id:c.org,display_name}));
 }
 function draw(token){
  if(!/^[a-f0-9]{64}$/.test(token)||typeof window.qrcode!=="function")throw Error("QR unavailable");
  const url=new URL("./public-cafe.html",location.href);url.search="";url.hash="qr="+token;
  const q=window.qrcode(0,"M");q.addData(url.href);q.make();
  const n=q.getModuleCount(),pad=4,scale=8,size=(n+pad*2)*scale,c=$("cafeQrCanvas");
  c.width=size;c.height=size;const g=c.getContext("2d");g.fillStyle="#fff";g.fillRect(0,0,size,size);g.fillStyle="#000";
  for(let r=0;r<n;r++)for(let col=0;col<n;col++)if(q.isDark(r,col))g.fillRect((col+pad)*scale,(r+pad)*scale,scale,scale);
  $("cafeQrLink").value=url.href;$("cafeQrResult").hidden=false;
 }
 function rotate(open){
  if(!data?.manage||(open&&!configured())||!window.confirm(open?"Emitir um QR válido por 12 horas? O QR anterior será invalidado.":"Fechar o menu público?"))return;
  clearQr();run(c=>c.api.rpc("cnx_cafe_qr_rotate",{p_org:c.org,p_open:open}),t=>{if(open)draw(t);});
 }
 function bind(){
  $("cafeQrRefresh").addEventListener("click",load);
  $("cafeQrNameSave").addEventListener("click",saveName);
  $("cafeQrOpen").addEventListener("click",()=>rotate(true));$("cafeQrClose").addEventListener("click",()=>rotate(false));
  $("cafeQrDownload").addEventListener("click",()=>{if(!valid(ctx)||$("cafeQrResult").hidden)return;const a=node("a");a.href=$("cafeQrCanvas").toDataURL("image/png");a.download="cafe-qr-temporario.png";a.click();});
 }
 return {reset,load,bind};
}
