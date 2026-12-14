// Staging-only Marmitex and finance interfaces. Backend enforces all authorization.
export function createCafeExtras({state,can,activeOrg,report}) {
 const $=id=>document.getElementById(id);
 const node=(tag,value)=>{const n=document.createElement(tag);if(value!==undefined)n.textContent=String(value);return n;};
 const show=(id,v)=>{$(id).hidden=!v;};
 const money=c=>new Intl.NumberFormat("pt-PT",{style:"currency",currency:"EUR"}).format(Number(c)/100);
 const checked=r=>{if(r.error)throw r.error;return r.data;};
 const scope=()=>({org:activeOrg(),epoch:state.fetchEpoch,uid:state.user?.id,api:state.api});
 const valid=c=>!!c&&c.org===activeOrg()&&c.epoch===state.fetchEpoch&&c.uid===state.user?.id&&!state.demo&&!!c.org&&!!c.api;
 const say=(m,b=false)=>report("mxStatus",m,b);
 const drafts=new Map();
 let data=null,ctx=null,seq=0,busy=false,weekId="",financeSeq=0;
 const draft=()=>{
  const k=ctx.org+":"+ctx.uid;
  if(!drafts.has(k))drafts.set(k,{week:"",name:"",items:[],request:null,actions:new Map()});
  return drafts.get(k);
 };
 function options(id,rows,placeholder){
  const el=$(id),old=el.value;el.replaceChildren();
  if(placeholder!==undefined){const o=node("option",placeholder);o.value="";el.append(o);}
  for(const [v,label] of rows){const o=node("option",label);o.value=v;el.append(o);}
  if([...el.options].some(o=>o.value===old))el.value=old;
 }
 function btn(label,fn,disabled=false){const b=node("button",label);b.type="button";b.disabled=disabled;b.addEventListener("click",fn);return b;}
 function row(id,vals,last){const tr=node("tr");for(const v of vals)tr.append(node("td",v));if(last){const td=node("td");td.append(last);tr.append(td);}$(id).append(tr);}
 const week=()=>data?.weeks.find(w=>w.id===weekId);
 function reset(clear=false){
  seq++;financeSeq++;ctx=null;data=null;busy=false;weekId="";
  if(clear)drafts.clear();
  for(const id of ["mxPanel","cafeFinancePanel","financeCafePanel"])show(id,false);
  for(const id of ["mxCashQueue","mxPickupQueue","mxMenuRows","mxCartRows","cafeFinanceResults","financeCafeResults"])$(id).replaceChildren();
  for(const id of ["mxWeek","mxEditItem","mxLinkedProduct","mxReserveItem"])$(id).replaceChildren();
  for(const id of ["mxWeekForm","mxMenuForm","mxReserveItemForm"])$(id).reset();
  $("mxCustomer").value="";say("");
 }
 function financeVisibility(){
  const c=scope();
  show("cafeFinancePanel",valid(c)&&can("cafe","manage"));
  show("financeCafePanel",valid(c)&&can("financeiro")&&state.licenses.some(x=>x.module_code==="cafe"&&x.enabled));
  const now=new Date(),date=now.toLocaleDateString("sv-SE",{timeZone:"Europe/Lisbon"});
  for(const p of ["cafeFinance","financeCafe"]){if(!$(p+"From").value)$(p+"From").value=date.slice(0,8)+"01";if(!$(p+"To").value)$(p+"To").value=date;}
 }
 async function finance(e,prefix){
  e.preventDefault();const c=scope(),ticket=++financeSeq;
  const from=$(prefix+"From").value,to=$(prefix+"To").value;
  if(!valid(c)||!from||!to||from>to)return;
  $(prefix+"Results").replaceChildren();report(prefix+"Status","A consultar...");
  try{
   const r=checked(await c.api.rpc("cnx_cafe_finance_summary",{p_org:c.org,p_start:from,p_end:to}));
   if(!valid(c)||ticket!==financeSeq)return;
   const root=$(prefix+"Results");const list=node("ul");let total=0;
   for(const x of r.receipts||[]){total+=Number(x.cents);list.append(node("li",(x.source==="marmitex"?"Marmitex":"Café")+" · "+(x.origin==="legacy"?"Histórico":"Novo")+" — "+x.receipts+" recebimentos · "+money(x.cents)));}
   root.append(node("h4","Receitas: "+money(total)),list,node("p","Despesas históricas: "+money(r.legacy_expenses_cents)));
   if(r.legacy_receipts_without_paid_at)root.append(node("p","Existem "+r.legacy_receipts_without_paid_at+" recebimentos históricos sem data de pagamento; foi usada a data do pedido."));
   report(prefix+"Status","Resumo atualizado. Sem lançamentos contabilísticos.");
  }catch(_){if(valid(c)&&ticket===financeSeq)report(prefix+"Status","Não foi possível consultar o resumo.",true);}
 }
 function render(){
  const ready=valid(ctx)&&!!data&&can("cafe","edit");show("mxPanel",ready);
  if(!ready)return;
  const w=week(),d=draft();
  options("mxWeek",data.weeks.map(x=>[x.id,x.pickup_date+" · "+(x.orders_open?"Aberta":"Fechada")]),"Selecione");
  $("mxWeek").value=weekId;$("mxWeek").disabled=busy||!!d.request;
  show("mxManagement",data.manage);show("mxCashArea",data.cashier&&!!w);show("mxPickupArea",data.kitchen&&!!w);
  $("mxRefresh").disabled=busy;$("mxToggleWeek").disabled=busy||!w;$("mxToggleWeek").textContent=w?.orders_open?"Fechar reservas":"Abrir reservas";
  const oldItem=$("mxEditItem").value;options("mxEditItem",data.items.map(x=>[x.id,x.name]),"Novo item");
  if(oldItem&&data.items.some(x=>x.id===oldItem))$("mxEditItem").value=oldItem;
  options("mxLinkedProduct",data.products.map(x=>[x.id,x.name]),"Selecione");
  $("mxLinkedProduct").disabled=busy||!!$("mxEditItem").value;
  for(const el of $("mxMenuForm").querySelectorAll("button,input,select"))if(el.id!=="mxLinkedProduct")el.disabled=busy||!w;
  $("mxWeekForm").querySelector("button").disabled=busy;
  $("mxMenuRows").replaceChildren();
  for(const x of data.items)row("mxMenuRows",[x.name,money(x.price_cents),x.reserved_qty,x.capacity??"Sem limite"]);
  options("mxReserveItem",data.items.filter(x=>x.active).map(x=>[x.id,x.name+" — "+money(x.price_cents)]),"Selecione");
  if(d.request)$("mxCustomer").value=d.name;
  $("mxCustomer").disabled=busy||!!d.request;
  for(const el of $("mxReserveItemForm").querySelectorAll("input,select,button"))el.disabled=busy||!!d.request||!w?.orders_open;
  $("mxCartRows").replaceChildren();
  for(let i=0;i<d.items.length;i++){const x=d.items[i];row("mxCartRows",[x.label,x.quantity],btn("Remover",()=>{if(!busy&&!d.request){d.items.splice(i,1);render();}},busy||!!d.request));}
  $("mxReserve").disabled=busy||!d.items.length||(!w?.orders_open&&!d.request);$("mxReserve").textContent=d.request?"Repetir confirmação":"Registar reserva";
  queue("mxCashQueue",data.cashQueue,"cashier");queue("mxPickupQueue",data.pickupQueue,"kitchen");
 }
 function queue(id,rows,role){
  const root=$(id);root.replaceChildren();
  if(!rows.length){root.append(node("p","Sem pedidos nesta fila."));return;}
  for(const o of rows){const card=node("article");card.className="panel";card.append(node("h4",o.customer_name),node("p","Pedido "+o.id.slice(-8)));
   const list=node("ul");for(const x of o.items||[])list.append(node("li",x.quantity+" × "+x.name));card.append(list);
   if(role==="cashier"){
    card.append(node("p","Total: "+money(o.total_cents)));
    const method=node("select");for(const [v,l] of [["cash","Dinheiro"],["card","Cartão (recebido)"],["other","Outro meio"]]){const opt=node("option",l);opt.value=v;method.append(opt);}
    const p=draft().actions.get(o.id+":pay");if(p)method.value=p.method;method.disabled=busy||!!p;
    card.append(method,btn("Confirmar recebimento",()=>act(o,"pay",method.value),busy),btn("Cancelar reserva",()=>act(o,"cancel"),busy));
   }else card.append(btn("Confirmar retirada",()=>act(o,"deliver"),busy));
   root.append(card);
  }
 }
 async function load(){
  financeVisibility();
  const c=scope(),ticket=++seq;ctx=c;
  if(!valid(c)||!can("cafe","edit")){data=null;show("mxPanel",false);return;}
  try{
   const [roles,weeks,products]=await Promise.all([
    c.api.from("cnx_cafe_staff_roles").select("user_id,role").eq("organization_id",c.org),
    c.api.from("cnx_mx_weeks").select("id,pickup_date,orders_open,order_cutoff,pickup_note").eq("organization_id",c.org).order("pickup_date",{ascending:false}).limit(100),
    c.api.from("cnx_cafe_products").select("id,name,active").eq("organization_id",c.org).order("name").limit(500)
   ]);
   if(ticket!==seq||!valid(c))return;
   const rs=checked(roles)||[],ws=checked(weeks)||[],manage=can("cafe","manage"),cashier=manage||rs.some(x=>x.user_id===c.uid&&x.role==="cashier"),kitchen=manage||rs.some(x=>x.user_id===c.uid&&x.role==="kitchen");
   const d=draft();
   if(d.request)weekId=d.week;
   else if(!ws.some(x=>x.id===weekId)){weekId=ws[0]?.id||"";d.items=[];d.name="";}
   const selected=weekId;
   const [items,cash,pickup]=await Promise.all([
    selected?c.api.from("cnx_mx_items").select("id,product_id,name,description,price_cents,capacity,reserved_qty,active").eq("organization_id",c.org).eq("week_id",selected).order("name").limit(500):Promise.resolve({data:[]}),
    selected&&cashier?c.api.rpc("cnx_mx_queue",{p_org:c.org,p_week:selected,p_role:"cashier"}):Promise.resolve({data:[]}),
    selected&&kitchen?c.api.rpc("cnx_mx_queue",{p_org:c.org,p_week:selected,p_role:"kitchen"}):Promise.resolve({data:[]})
   ]);
   if(ticket!==seq||!valid(c)||selected!==weekId)return;
   data={weeks:ws,products:checked(products)||[],items:checked(items)||[],cashQueue:checked(cash)||[],pickupQueue:checked(pickup)||[],manage,cashier,kitchen};
   render();say("Marmitex atualizado.");
  }catch(_){if(ticket===seq&&valid(c)){data=null;show("mxPanel",false);report("cafeStatus","Marmitex indisponível neste ambiente.",true);}}
 }
 async function execute(fn,done){
  if(busy||!valid(ctx)||!data)return;
  const c=ctx;busy=true;render();
  try{const r=await fn(c);if(!valid(c))return;checked(r);done?.(r.data);await load();if(valid(c))say("Operação confirmada.");}
  catch(_){if(valid(c))say("Não foi possível confirmar. Atualize ou repita a mesma operação; não duplique o pedido.",true);}
  finally{if(valid(c)){busy=false;render();}}
 }
 function changeWeek(){
  if(!data||busy||draft().request)return;
  const d=draft();weekId=$("mxWeek").value;d.items=[];d.name="";$("mxCustomer").value="";$("mxMenuForm").reset();load();
 }
 async function addWeek(e){
  e.preventDefault();if(!data?.manage||busy)return;
  const date=$("mxPickupDate").value,raw=$("mxCutoff").value,cutoff=new Date(raw);
  if(!date||!raw||!Number.isFinite(cutoff.getTime())){say("Data inválida.",true);return;}
  await execute(c=>c.api.from("cnx_mx_weeks").insert({organization_id:c.org,pickup_date:date,order_cutoff:cutoff.toISOString(),pickup_note:$("mxNote").value.trim(),orders_open:false}).select("id"),rows=>{weekId=rows?.[0]?.id||weekId;$("mxWeekForm").reset();});
 }
 async function toggleWeek(){
  const w=week();if(!data?.manage||!w||busy)return;
  await execute(c=>c.api.from("cnx_mx_weeks").update({orders_open:!w.orders_open}).eq("organization_id",c.org).eq("id",w.id));
 }
 function editItem(){
  const x=data?.items.find(i=>i.id===$("mxEditItem").value);
  $("mxLinkedProduct").value=x?.product_id||"";$("mxItemName").value=x?.name||"";$("mxItemDescription").value=x?.description||"";$("mxItemPrice").value=x?String(x.price_cents/100).replace(".",","):"";$("mxItemCapacity").value=x?.capacity??"";$("mxItemActive").checked=!!x?.active;render();
 }
 async function saveItem(e){
  e.preventDefault();if(!data?.manage||!week()||busy)return;
  const name=$("mxItemName").value.trim(),price=$("mxItemPrice").value.trim().replace(",","."),cap=$("mxItemCapacity").value.trim(),id=$("mxEditItem").value,product=$("mxLinkedProduct").value;
  const cents=Math.round(Number(price)*100),capacity=cap===""?null:Number(cap);
  if(!name||name.length>120||!/^\d{1,6}(\.\d{1,2})?$/.test(price)||!Number.isSafeInteger(cents)||cents<0||cents>10000000||(capacity!==null&&(!Number.isInteger(capacity)||capacity<1||capacity>10000000))||(!id&&!product)){say("Verifique os dados do item.",true);return;}
  const values={name,description:$("mxItemDescription").value.trim(),price_cents:cents,capacity,active:$("mxItemActive").checked};
  await execute(c=>id?c.api.from("cnx_mx_items").update(values).eq("organization_id",c.org).eq("week_id",weekId).eq("id",id):c.api.from("cnx_mx_items").insert({...values,organization_id:c.org,week_id:weekId,product_id:product}),()=>{$("mxMenuForm").reset();$("mxEditItem").value="";});
 }
 function addReservationItem(e){
  e.preventDefault();if(!data?.cashier||busy||!week()?.orders_open)return;
  const d=draft();if(d.request)return;
  const x=data.items.find(i=>i.id===$("mxReserveItem").value&&i.active),qty=Number($("mxReserveQty").value);
  if(!x||!Number.isInteger(qty)||qty<1||qty>100){say("Item ou quantidade inválida.",true);return;}
  const old=d.items.find(i=>i.item_id===x.id);
  if(old){if(old.quantity+qty>100){say("Limite de 100 unidades.",true);return;}old.quantity+=qty;}else{if(d.items.length>=50)return;d.items.push({item_id:x.id,quantity:qty,label:x.name});}
  render();
 }
 async function reserve(){
  if(!data?.cashier||busy||!week())return;
  const d=draft();if(!d.items.length)return;
  if(!d.request){d.name=$("mxCustomer").value.trim();if(d.name.length<2||d.name.length>100){say("Indique o nome do cliente.",true);return;}d.week=weekId;d.request=crypto.randomUUID();}
  await execute(c=>c.api.rpc("cnx_mx_reserve",{p_org:c.org,p_week:d.week,p_request:d.request,p_name:d.name,p_items:d.items.map(({label,...r})=>r)}),()=>{d.request=null;d.name="";d.items=[];$("mxCustomer").value="";});
 }
 async function act(order,action,method=null){
  if(!data||busy||!valid(ctx))return;
  const d=draft(),key=order.id+":"+action;let p=d.actions.get(key);
  if(!p){
   if(action==="pay"&&!window.confirm("Confirma o recebimento de "+money(order.total_cents)+"?"))return;
   if(action==="cancel"&&!window.confirm("Cancelar esta reserva e devolver o stock?"))return;
   p={request:crypto.randomUUID(),amount:action==="pay"?order.total_cents:null,method};d.actions.set(key,p);
  }
  await execute(c=>c.api.rpc("cnx_mx_action",{p_org:c.org,p_order:order.id,p_request:p.request,p_action:action,p_amount:p.amount,p_method:p.method}),()=>d.actions.delete(key));
 }
 function bind(){
  $("mxRefresh").addEventListener("click",load);$("mxWeek").addEventListener("change",changeWeek);
  $("mxWeekForm").addEventListener("submit",addWeek);$("mxToggleWeek").addEventListener("click",toggleWeek);
  $("mxEditItem").addEventListener("change",editItem);$("mxMenuForm").addEventListener("submit",saveItem);
  $("mxReserveItemForm").addEventListener("submit",addReservationItem);$("mxReserve").addEventListener("click",reserve);
  $("cafeFinanceForm").addEventListener("submit",e=>finance(e,"cafeFinance"));$("financeCafeForm").addEventListener("submit",e=>finance(e,"financeCafe"));
 }
 return {reset,load,bind,financeVisibility};
}
