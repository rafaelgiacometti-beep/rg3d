// Staging-only native café UI. The database, not the UI, enforces permissions.
export function createCafeOps({state, can, activeOrg, isAdmin, report}) {
 const $=id=>document.getElementById(id);
 const money=cents=>new Intl.NumberFormat("pt-PT",{style:"currency",currency:"EUR"}).format(Number(cents)/100);
 const checked=r=>{if(r.error)throw r.error;return r.data;};
 const drafts=new Map();
 let seq=0, ctx=null, data=null, busy=false;
 const alive=c=>!!c&&c.epoch===state.fetchEpoch&&c.org===activeOrg()&&c.uid===state.user?.id&&!state.demo;
 const context=()=>({epoch:state.fetchEpoch,org:activeOrg(),uid:state.user?.id,api:state.api});
 const draft=()=>{
  if(!ctx)return null;
  const key=ctx.org+":"+ctx.uid;
  if(!drafts.has(key))drafts.set(key,{items:[],request:null,stock:null,actions:new Map()});
  return drafts.get(key);
 };
 const empty=el=>el.replaceChildren();
 function node(tag,value){const n=document.createElement(tag);if(value!==undefined)n.textContent=String(value);return n;}
 function button(label,fn,disabled=false){const n=node("button",label);n.type="button";n.disabled=disabled;n.addEventListener("click",fn);return n;}
 function optionList(el,items){
  const before=el.value;empty(el);
  for(const [id,label] of items){const o=node("option",label);o.value=id;el.append(o);}
  if(items.some(([id])=>id===before))el.value=before;
 }
 function row(root,values,last){const tr=node("tr");for(const v of values)tr.append(node("td",v));if(last){const td=node("td");td.append(last);tr.append(td);}root.append(tr);}
 function show(id,visible){$(id).hidden=!visible;}
 function say(msg,failed=false){report("cafeOpsStatus",msg,failed);}
 function reset(clearDrafts=false){
  seq++;ctx=null;data=null;busy=false;
  if(clearDrafts)drafts.clear();
  for(const id of ["cafeStockRows","cafeCartRows","cafeCashierQueue","cafeKitchenQueue","cafeStaffRoles"])empty($(id));
  for(const id of ["cafeStockProduct","cafeOrderProduct","cafeOrderCombo","cafeOrderFood","cafeOrderDrink","cafeStaffMember"])empty($(id));
  for(const id of ["cafeStockForm","cafeOrderItemForm","cafeRoleForm"])$(id).reset();
  show("cafeOperations",false);say("");
 }
 function render(){
  const allowed=alive(ctx)&&can("cafe","edit")&&!!data;
  show("cafeOperations",allowed);
  if(!allowed)return;
  const {products,combos,stock,roles,cashier,kitchen,manage,cashQueue,kitchenQueue}=data;
  const d=draft();
  show("cafeStockArea",true);show("cafeStockForm",manage);
  show("cafeCashierArea",cashier);show("cafeKitchenArea",kitchen);
  show("cafeRoleArea",manage&&isAdmin());
  $("cafeOpsRefresh").disabled=busy;
  empty($("cafeStockRows"));const stocks=new Map(stock.map(s=>[s.product_id,s.quantity]));
  for(const p of products)row($("cafeStockRows"),[p.name,p.stock_tracked?String(stocks.get(p.id)??0):"Sem limite"]);
  optionList($("cafeStockProduct"),products.filter(p=>p.stock_tracked).map(p=>[p.id,p.name]));
  if(d.stock){$("cafeStockProduct").value=d.stock.product;$("cafeStockDelta").value=d.stock.delta;$("cafeStockReason").value=d.stock.reason;}
  for(const el of $("cafeStockForm").querySelectorAll("input,select"))el.disabled=busy||!!d.stock;
  $("cafeStockForm").querySelector("button").disabled=busy||!manage||(!d.stock&&!$("cafeStockProduct").value);
  optionList($("cafeOrderProduct"),products.filter(p=>p.active&&p.price_cents!==null).map(p=>[p.id,p.name+" — "+money(p.price_cents)]));
  optionList($("cafeOrderCombo"),combos.filter(p=>p.active).map(p=>[p.id,p.name+" — "+money(p.price_cents)]));
  optionList($("cafeOrderFood"),products.filter(p=>p.active&&p.combo_eligible&&p.category==="food").map(p=>[p.id,p.name]));
  optionList($("cafeOrderDrink"),products.filter(p=>p.active&&p.combo_eligible&&p.category==="drink").map(p=>[p.id,p.name]));
  show("cafeOrderProductLabel",$("cafeOrderKind").value!=="combo");show("cafeOrderComboFields",$("cafeOrderKind").value==="combo");
  for(const el of $("cafeOrderItemForm").querySelectorAll("input,select,button"))el.disabled=busy||!!d.request;
  empty($("cafeCartRows"));
  for(let i=0;i<d.items.length;i++){const item=d.items[i];row($("cafeCartRows"),[item.label,item.quantity],button("Remover",()=>{if(!busy&&!d.request){d.items.splice(i,1);render();}},busy||!!d.request));}
  $("cafeSubmitOrder").disabled=busy||!cashier||!d.items.length;
  $("cafeSubmitOrder").textContent=d.request?"Repetir confirmação do pedido":"Registar pedido";
  renderQueue($("cafeCashierQueue"),cashQueue||[],"cashier");
  renderQueue($("cafeKitchenQueue"),kitchenQueue||[],"kitchen");
  const eligible=(state.members||[]).filter(m=>m.active&&(state.grants||[]).some(g=>g.user_id===m.user_id&&g.module_code==="cafe"&&["edit","manage"].includes(g.access_level)));
  optionList($("cafeStaffMember"),eligible.map(m=>[m.user_id,m.user_id.slice(0,8)+" · "+m.role]));
  $("cafeRoleForm").querySelector("button").disabled=busy||!eligible.length;
  empty($("cafeStaffRoles"));
  for(const r of roles){const line=node("p");line.append(node("span",r.user_id.slice(0,8)+" — "+(r.role==="cashier"?"Caixa":"Cozinha")+" "),button("Retirar",()=>removeRole(r),busy));$("cafeStaffRoles").append(line);}
 }
 function renderQueue(root,orders,role){
  empty(root);if(!orders.length){root.append(node("p","Sem pedidos nesta fila."));return;}
  for(const order of orders){
   const card=node("article");card.className="panel";
   card.append(node("h4","Pedido "+order.id.slice(-8)),node("p",({registered:"A receber",paid:"Pago",preparing:"Em preparação",ready:"Pronto"})[order.status]||order.status));
   const list=node("ul");for(const item of order.items||[])list.append(node("li",item.quantity+" × "+item.name));card.append(list);
   if(role==="cashier"){
    card.append(node("p","Total: "+money(order.total_cents)));
    const method=node("select");optionList(method,[["cash","Dinheiro"],["card","Cartão (já recebido)"],["other","Outro meio (já recebido)"]]);
    const pending=draft().actions.get(order.id+":pay");if(pending)method.value=pending.method;
    method.disabled=busy||!!pending;
    card.append(method,button(pending?"Repetir confirmação":"Confirmar valor recebido",()=>transition(order,"pay",method.value),busy));
   }else{
    const action=({paid:"start",preparing:"ready",ready:"deliver"})[order.status];
    if(action)card.append(button(({start:"Iniciar preparação",ready:"Marcar pronto",deliver:"Confirmar entrega"})[action],()=>transition(order,action),busy));
   }
   root.append(card);
  }
 }
 async function load(){
  const c=context(),ticket=++seq;ctx=c;
  if(!alive(c)||!c.api||!can("cafe","edit")){data=null;show("cafeOperations",false);return;}
  try{
   const [roleRes,prodRes,comboRes,stockRes]=await Promise.all([
    c.api.from("cnx_cafe_staff_roles").select("user_id,role").eq("organization_id",c.org),
    c.api.from("cnx_cafe_products").select("id,name,category,price_cents,active,stock_tracked,combo_eligible").eq("organization_id",c.org).order("name").limit(500),
    c.api.from("cnx_cafe_combos").select("id,name,price_cents,active").eq("organization_id",c.org).order("name").limit(500),
    c.api.from("cnx_cafe_stock").select("product_id,quantity").eq("organization_id",c.org).limit(500)
   ]);
   if(ticket!==seq||!alive(c))return;
   const roles=checked(roleRes)||[],manage=can("cafe","manage");
   const cashier=manage||roles.some(r=>r.user_id===c.uid&&r.role==="cashier"),kitchen=manage||roles.some(r=>r.user_id===c.uid&&r.role==="kitchen");
   const [cash,kitch]=await Promise.all([
    cashier?c.api.rpc("cnx_cafe_queue",{p_org:c.org,p_role:"cashier"}):Promise.resolve({data:[]}),
    kitchen?c.api.rpc("cnx_cafe_queue",{p_org:c.org,p_role:"kitchen"}):Promise.resolve({data:[]})
   ]);
   if(ticket!==seq||!alive(c))return;
   data={roles,products:checked(prodRes)||[],combos:checked(comboRes)||[],stock:checked(stockRes)||[],cashier,kitchen,manage,cashQueue:checked(cash)||[],kitchenQueue:checked(kitch)||[]};
   render();say("Operação atualizada.");
  }catch(_){if(ticket===seq&&alive(c)){data=null;show("cafeOperations",false);report("cafeStatus","Operação indisponível neste ambiente ou sem permissão.",true);}}
 }
 async function execute(fn,success){
  if(busy||!alive(ctx)||!data)return;
  const c=ctx;busy=true;render();
  try{const r=await fn(c);if(!alive(c))return;checked(r);success?.(r.data);await load();if(alive(c))say("Operação confirmada.");}
  catch(_){if(alive(c))say("Não foi possível confirmar. Atualize ou repita a mesma operação; não registe em duplicado.",true);}
  finally{if(alive(c)){busy=false;render();}}
 }
 function addItem(e){
  e.preventDefault();if(!data?.cashier||busy||!alive(ctx))return;
  const d=draft();if(d.request)return;
  const qty=Number($("cafeOrderQty").value);if(!Number.isInteger(qty)||qty<1||qty>100){say("Quantidade inválida.",true);return;}
  let item;
  if($("cafeOrderKind").value==="combo"){
   const c=data.combos.find(x=>x.id===$("cafeOrderCombo").value&&x.active);
   const f=data.products.find(x=>x.id===$("cafeOrderFood").value&&x.active&&x.combo_eligible&&x.category==="food");
   const dr=data.products.find(x=>x.id===$("cafeOrderDrink").value&&x.active&&x.combo_eligible&&x.category==="drink");
   if(!c||!f||!dr){say("Selecione um combo válido.",true);return;}
   item={kind:"combo",combo_id:c.id,food_id:f.id,drink_id:dr.id,quantity:qty,label:c.name+" — "+f.name+" + "+dr.name};
  }else{
   const p=data.products.find(x=>x.id===$("cafeOrderProduct").value&&x.active&&x.price_cents!==null);
   if(!p){say("Selecione um produto válido.",true);return;}
   item={kind:"unit",product_id:p.id,quantity:qty,label:p.name};
  }
  const same=d.items.find(x=>x.kind===item.kind&&x.product_id===item.product_id&&x.combo_id===item.combo_id&&x.food_id===item.food_id&&x.drink_id===item.drink_id);
  if(same){if(same.quantity+qty>100){say("Limite de 100 unidades por item.",true);return;}same.quantity+=qty;}
  else{if(d.items.length>=50){say("Limite de 50 linhas.",true);return;}d.items.push(item);}
  render();
 }
 async function submitOrder(){
  if(!data?.cashier||busy||!alive(ctx))return;
  const d=draft();if(!d.items.length)return;
  if(!d.request)d.request=crypto.randomUUID();
  const items=d.items.map(({label,...rest})=>rest);
  await execute(c=>c.api.rpc("cnx_cafe_register_order",{p_org:c.org,p_request:d.request,p_items:items}),()=>{d.request=null;d.items=[];});
 }
 async function adjustStock(e){
  e.preventDefault();if(!data?.manage||busy||!alive(ctx))return;
  const d=draft();
  if(!d.stock){const product=$("cafeStockProduct").value,delta=Number($("cafeStockDelta").value),reason=$("cafeStockReason").value.trim();
   if(!product||!Number.isInteger(delta)||!delta||Math.abs(delta)>10000000||reason.length<2||reason.length>200){say("Movimento inválido.",true);return;}
   d.stock={product,delta,reason,request:crypto.randomUUID()};}
  const p=d.stock;
  await execute(c=>c.api.rpc("cnx_cafe_adjust_stock",{p_org:c.org,p_product:p.product,p_delta:p.delta,p_reason:p.reason,p_request:p.request}),()=>{d.stock=null;$("cafeStockForm").reset();});
 }
 async function transition(order,action,method=null){
  if(busy||!alive(ctx)||!data)return;
  const d=draft(),key=order.id+":"+action;let pending=d.actions.get(key);
  if(!pending){
   if(action==="pay"&&!window.confirm("Confirma que recebeu "+money(order.total_cents)+"? Esta ação apenas regista o pagamento."))return;
   pending={request:crypto.randomUUID(),method,amount:action==="pay"?order.total_cents:null};d.actions.set(key,pending);
  }
  await execute(c=>c.api.rpc("cnx_cafe_transition",{p_org:c.org,p_order:order.id,p_request:pending.request,p_action:action,p_amount:pending.amount,p_method:pending.method}),()=>d.actions.delete(key));
 }
 async function addRole(e){
  e.preventDefault();if(!data?.manage||!isAdmin()||busy||!alive(ctx))return;
  const user_id=$("cafeStaffMember").value,role=$("cafeStaffRole").value;
  if(!user_id||!["cashier","kitchen"].includes(role))return;
  await execute(c=>c.api.from("cnx_cafe_staff_roles").insert({organization_id:c.org,user_id,role}));
 }
 async function removeRole(r){
  if(!data?.manage||!isAdmin()||busy||!alive(ctx))return;
  await execute(c=>c.api.from("cnx_cafe_staff_roles").delete().eq("organization_id",c.org).eq("user_id",r.user_id).eq("role",r.role));
 }
 function bind(){
  $("cafeOpsRefresh").addEventListener("click",load);
  $("cafeOrderItemForm").addEventListener("submit",addItem);
  $("cafeOrderKind").addEventListener("change",render);
  $("cafeSubmitOrder").addEventListener("click",submitOrder);
  $("cafeStockForm").addEventListener("submit",adjustStock);
  $("cafeRoleForm").addEventListener("submit",addRole);
 }
 return {reset,load,bind};
}
