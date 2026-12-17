/* CultoNexo Financeiro: access restricted by Supabase Auth + PostgreSQL RLS.
   No service_role key and no self-registration. */
(function(){
"use strict";
const CONFIG={
 url:"https://ivqcdpavtqwquwlntvkv.supabase.co",
 publishableKey:"sb_publishable_jveI2Me4914roWUHzO5Ifg_PyNntzuB"
};
const $=id=>document.getElementById(id);
const EUR=new Intl.NumberFormat("pt-PT",{style:"currency",currency:"EUR"});
const ROW_PAGE=500;
let api=null,user=null,members=[],selectedOrg=null,accounts=[],entries=[],checks=[],busy=false;
const fmt=cents=>EUR.format(Number(cents||0)/100);
const day=()=>{
 const parts=new Intl.DateTimeFormat("en-GB",{timeZone:"Europe/Lisbon",year:"numeric",month:"2-digit",day:"2-digit"}).formatToParts(new Date());
 const get=type=>parts.find(p=>p.type===type)?.value;
 return get("year")+"-"+get("month")+"-"+get("day");
};
const currentDay=day();
const monthStart=currentDay.slice(0,7)+"-01";
const monday=()=>{
 const [y,m,d]=currentDay.split("-").map(Number),date=new Date(Date.UTC(y,m-1,d));
 date.setUTCDate(date.getUTCDate()-((date.getUTCDay()+6)%7));
 return date.toISOString().slice(0,10);
};
const moneyInput=(raw,allowZero=false)=>{
 const s=String(raw||"").replace(/\s|€/g,"").replace(",",".");
 if(!/^\d+(?:\.\d{1,2})?$/.test(s))return null;
 const [whole,dec=""]=s.split(".");
 const cents=Number(whole)*100+Number(dec.padEnd(2,"0"));
 return Number.isSafeInteger(cents)&&(allowZero?cents>=0:cents>0)&&cents<=100000000000?cents:null;
};
const show=which=>{
 for(const id of ["loadingView","loginView","pendingView","appView"])$(id).hidden=id!==which;
};
const message=(id,text,bad=false)=>{
 const node=$(id);node.textContent=text;node.classList.toggle("error",bad);node.classList.toggle("success",!bad&&!!text);
};
const escapeTxt=(value)=>String(value??"");
const accountForKind=kind=>accounts.find(a=>a.kind===kind);
function errorOr(result){if(result.error)throw result.error;return result.data;}
async function getMemberships(){
 const response=await api.from("cn_memberships").select("organization_id,role,active").eq("user_id",user.id).eq("active",true);
 const data=errorOr(response)||[];
 let filtered=data.filter(m=>m.role==="financeiro"||m.role==="pastor");
 if(filtered.length){const flags=errorOr(await api.from("cn_module_entitlements").select("organization_id").eq("module_key","financeiro").eq("enabled",true).in("organization_id",filtered.map(m=>m.organization_id)))||[];filtered=filtered.filter(m=>flags.some(f=>f.organization_id===m.organization_id));}
 if(!filtered.length)return[];
 const orgs=errorOr(await api.from("cn_organizations").select("id,name").in("id",filtered.map(m=>m.organization_id)))||[];
 return filtered.flatMap(m=>{
   const org=orgs.find(o=>o.id===m.organization_id);
   return org?[{...m,name:org.name}]:[];
 });
}
async function afterLogin(){
 show("loadingView");
 try{
   members=await getMemberships();
   if(!members.length){show("pendingView");return;}
   selectedOrg=members.find(x=>x.organization_id===(selectedOrg?.organization_id||new URLSearchParams(location.search).get('igreja')))||members[0];
   const select=$("orgSelect");select.replaceChildren();
   for(const m of members){const opt=document.createElement("option");opt.value=m.organization_id;opt.textContent=m.name;select.appendChild(opt);}
   select.value=selectedOrg.organization_id;
   $("userEmail").textContent=user.email||"Utilizador autorizado";
   $("roleLabel").textContent=selectedOrg.role==="pastor"?"Perfil: Pastor":"Perfil: Financeiro";
   show("appView");await loadData();
 }catch(err){
   console.error("Financeiro login authorization failed:",err?.code||"unknown");
   show("pendingView");
   message("pendingMessage","Não foi possível verificar as permissões. Confirme a ligação e tente novamente.",true);
 }
}
async function init(){
 $("entryDate").value=currentDay;$("entryDate").max=currentDay;
 updateFormKind();
 show("loadingView");
 try{
   const lib=await import("https://esm.sh/@supabase/supabase-js@2.95.0");
   api=lib.createClient(CONFIG.url,CONFIG.publishableKey,{auth:{persistSession:true,autoRefreshToken:true,detectSessionInUrl:false}});
   const {data:{user:identity},error}=await api.auth.getUser();
   if(error && !identity && error.name!=="AuthSessionMissingError")throw error;
   if(!identity){show("loginView");return;}
   user=identity;await afterLogin();
 }catch(err){
   console.error("Financeiro initialization failed:",err?.code||"unknown");
   show("loginView");
   message("loginMessage","Não foi possível iniciar a sessão. Verifique a ligação à internet e tente novamente.",true);
 }
}
async function login(e){
 e.preventDefault();if(!api){message("loginMessage","Serviço de autenticação indisponível. Atualize a página.",true);return;}
 const email=$("loginEmail").value.trim(),password=$("loginPassword").value;
 if(!email||!password)return;
 $("loginSubmit").disabled=true;
 message("loginMessage","A verificar credenciais...");
 try{
   const {data,error}=await api.auth.signInWithPassword({email,password});
   if(error||!data?.user)throw error||Error("Sem sessão");
   $("loginPassword").value="";
   user=data.user;message("loginMessage","");await afterLogin();
 }catch(_){message("loginMessage","Não foi possível entrar. Verifique o email, palavra-passe e autorização.",true);}
 finally{$("loginSubmit").disabled=false;}
}
async function signOut(){
 if(!api)return;
 await api.auth.signOut({scope:"local"});
 user=null;selectedOrg=null;members=[];entries=[];accounts=[];checks=[];
 $("loginPassword").value="";
 message("loginMessage","Sessão terminada.");
 show("loginView");
}
async function fetchAll(table,columns){
 const list=[];
 for(let i=0;i<100;i++){
   const {data,error}=await api.from(table).select(columns).eq("organization_id",selectedOrg.organization_id)
     .order(table==="cn_entries"?"occurred_on":"checked_on",{ascending:true})
     .order("created_at",{ascending:true})
     .range(i*ROW_PAGE,(i+1)*ROW_PAGE-1);
   if(error)throw error;
   list.push(...(data||[]));
   if((data||[]).length<ROW_PAGE)return list;
 }
 throw Error("Limite de consulta excedido: solicite um relatório otimizado.");
}
async function loadData(){
 if(busy||!selectedOrg)return;
 busy=true;
 $("orgSelect").disabled=true;
 message("historyMessage","A atualizar movimentos...");
 try{
   const accountReply=await api.from("cn_accounts").select("id,organization_id,kind,name,opening_balance_cents")
    .eq("organization_id",selectedOrg.organization_id);
   accounts=errorOr(accountReply)||[];
   if(!accountForKind("caixa")||!accountForKind("banco"))throw Error("Contas iniciais não configuradas.");
   [entries,checks]=await Promise.all([
     fetchAll("cn_entries","id,organization_id,occurred_on,kind,amount_cents,from_account,to_account,category,ministry,merchant,channel,reference,notes,created_at"),
     fetchAll("cn_cash_checks","id,organization_id,account_id,checked_on,counted_cents,note,created_at")
   ]);
   populateAccounts();render();
   message("historyMessage",entries.length+" movimentos visíveis nesta igreja.");
 }catch(err){
   console.error("Financeiro read failed:",err?.code||"unknown");
   accounts=[];entries=[];checks=[];
   show("pendingView");message("pendingMessage","Não foi possível consultar os dados. Confirme a autorização e a ativação do módulo.",true);
 }finally{busy=false;$("orgSelect").disabled=false;}
}
function populateAccounts(){
 const src=$("entrySource"),dest=$("entryDestination"),selected=src.value;
 src.replaceChildren();dest.replaceChildren();
 for(const a of accounts){
   const opt=document.createElement("option");opt.value=a.id;opt.textContent=a.name;src.appendChild(opt);
   const other=document.createElement("option");other.value=a.id;other.textContent=a.name;dest.appendChild(other);
 }
 if(accounts.some(a=>a.id===selected))src.value=selected;
 updateFormKind();
}
function updateFormKind(){
 const kind=$("entryKind").value;
 for(const e of document.querySelectorAll(".transfer-only"))e.hidden=kind!=="transferencia";
 for(const e of document.querySelectorAll(".expense-only"))e.hidden=kind!=="saida";
 for(const e of document.querySelectorAll(".income-only"))e.hidden=kind!=="entrada";
 for(const e of document.querySelectorAll(".nontransfer"))e.hidden=kind==="transferencia";
 if(kind==="transferencia"){
   const source=$("entrySource").value;
   const dest=accounts.find(a=>a.id!==source);
   if(dest)$("entryDestination").value=dest.id;
 }
}
function balances(through=currentDay){
 const map=new Map(accounts.map(a=>[a.id,Number(a.opening_balance_cents)]));
 for(const e of entries){
   if(e.occurred_on>through)continue;
   if(e.kind==="entrada")map.set(e.from_account,(map.get(e.from_account)||0)+Number(e.amount_cents));
   if(e.kind==="saida")map.set(e.from_account,(map.get(e.from_account)||0)-Number(e.amount_cents));
   if(e.kind==="transferencia"){
     map.set(e.from_account,(map.get(e.from_account)||0)-Number(e.amount_cents));
     map.set(e.to_account,(map.get(e.to_account)||0)+Number(e.amount_cents));
   }
 }
 return map;
}
function currentBalances(){
 const b=balances();return {cash:b.get(accountForKind("caixa")?.id)||0,bank:b.get(accountForKind("banco")?.id)||0};
}
function periodRecords(){
 let start=null;
 if($("reportPeriod").value==="week")start=monday();
 if($("reportPeriod").value==="month")start=monthStart;
 return entries.filter(e=>e.occurred_on<=currentDay&&(!start||e.occurred_on>=start));
}
function report(){
 const list=periodRecords();
 const totals={income:0,expense:0,transfer:0};
 for(const e of list){
   if(e.kind==="entrada")totals.income+=Number(e.amount_cents);
   if(e.kind==="saida")totals.expense+=Number(e.amount_cents);
   if(e.kind==="transferencia")totals.transfer+=Number(e.amount_cents);
 }
 return {...totals,list};
}
function render(){
 const b=currentBalances(),m=entries.filter(e=>e.occurred_on>=monthStart&&e.occurred_on<=currentDay);
 $("cashBalance").textContent=fmt(b.cash);$("bankBalance").textContent=fmt(b.bank);
 $("monthIncome").textContent=fmt(m.filter(e=>e.kind==="entrada").reduce((n,e)=>n+Number(e.amount_cents),0));
 $("monthExpenses").textContent=fmt(m.filter(e=>e.kind==="saida").reduce((n,e)=>n+Number(e.amount_cents),0));
 const r=report();
 $("rIncome").textContent=fmt(r.income);$("rExpense").textContent=fmt(r.expense);$("rTransfer").textContent=fmt(r.transfer);
 $("reportRange").textContent=$("reportPeriod").value==="week"?"Esta semana":$("reportPeriod").value==="month"?"Este mês":"Histórico completo";
 const tbody=$("entriesBody");tbody.replaceChildren();
 const sorted=r.list.slice().sort((x,y)=>y.occurred_on.localeCompare(x.occurred_on)||y.created_at.localeCompare(x.created_at));
 if(!sorted.length){const tr=document.createElement("tr"),td=document.createElement("td");td.colSpan=5;td.textContent="Ainda não existem movimentos neste período.";tr.appendChild(td);tbody.appendChild(tr);}
 for(const e of sorted.slice(0,120)){
   const tr=document.createElement("tr");
   const cell=(content,cls)=>{const td=document.createElement("td");td.textContent=escapeTxt(content);if(cls)td.className=cls;tr.appendChild(td);return td;};
   cell(e.occurred_on);
   cell(e.kind==="entrada"?"Entrada":e.kind==="saida"?"Despesa":"Transferência");
   const description=e.kind==="transferencia"?"Movimento interno":(e.category||"")+" — "+(e.merchant||e.ministry||e.channel||"");
   cell(description);
   cell((accounts.find(a=>a.id===e.from_account)?.name||"Conta")+(e.to_account?" → "+(accounts.find(a=>a.id===e.to_account)?.name||"Conta"):""));
   cell((e.kind==="entrada"?"+":e.kind==="saida"?"−":"↔ ")+fmt(e.amount_cents),"amount "+(e.kind==="entrada"?"positive":e.kind==="saida"?"negative":"neutral"));
   tbody.appendChild(tr);
 }
 updateDifference();
}
function updateDifference(){
 const raw=$("countedAmount").value.trim(),target=$("cashDifference");
 if(!raw){target.textContent="Indique um valor para comparar.";target.className="check-delta";return;}
 const amount=moneyInput(raw,true);
 if(amount===null){target.textContent="Introduza um valor válido, ex.: 50,00.";target.className="check-delta bad";return;}
 const diff=amount-currentBalances().cash;
 target.textContent=diff===0?"✓ Sem diferença":(diff>0?"+":"−")+fmt(Math.abs(diff))+" de diferença perante o saldo calculado";
 target.className="check-delta "+(diff===0?"good":"bad");
}
async function saveEntry(e){
 e.preventDefault();if(busy)return;
 const org=selectedOrg?.organization_id;
 if(!org){message("entryMessage","Acesso não autorizado.",true);return;}
 const amount=moneyInput($("entryAmount").value);
 if(amount===null){message("entryMessage","Valor inválido. Use euros e até duas casas decimais.",true);return;}
 const kind=$("entryKind").value,from=$("entrySource").value;
 const occurred=$("entryDate").value;
 if(occurred>currentDay){message("entryMessage","A data não pode estar no futuro.",true);return;}
 const payload={
   organization_id:org,occurred_on:occurred,kind,amount_cents:amount,
   from_account:from,to_account:kind==="transferencia"?$("entryDestination").value:null,
   category:kind==="saida"?$("entryExpenseCategory").value:kind==="entrada"?$("entryCategory").value:null,
   ministry:kind==="saida"?$("entryMinistry").value:null,
   merchant:kind==="saida"?$("entryMerchant").value.trim():null,
   channel:kind==="transferencia"?"Movimentação interna":$("entryChannel").value,
   reference:$("entryReference").value.trim(),notes:$("entryNotes").value.trim(),
   created_by:user.id
 };
 if(kind==="saida"&&(!payload.ministry||!payload.merchant)){message("entryMessage","Informe ministério e estabelecimento da despesa.",true);return;}
 if(kind==="transferencia"&&from===payload.to_account){message("entryMessage","Escolha duas contas diferentes.",true);return;}
 if(!window.confirm("Guardar este lançamento na base do CultoNexo? Ainda é fase piloto e não existe anulação automática."))return;
 $("saveEntry").disabled=true;message("entryMessage","A guardar...");
 try{
   errorOr(await api.from("cn_entries").insert(payload));
   $("entryForm").reset();$("entryDate").value=currentDay;updateFormKind();
   message("entryMessage","Movimento guardado com sucesso.",false);
   await loadData();
 }catch(err){
   console.error("Financeiro write failed:",err?.code||"unknown");
   message("entryMessage",err?.message?.includes("Saldo insuficiente")?"Saldo insuficiente para realizar a operação.":"Não foi possível guardar. Confirme os campos, saldo e permissões.",true);
 }finally{$("saveEntry").disabled=false;}
}
async function saveCheck(e){
 e.preventDefault();if(busy)return;
 const count=moneyInput($("countedAmount").value,true);
 if(count===null){message("checkMessage","Informe um valor válido, mesmo que seja zero.",true);return;}
 if(!window.confirm("Guardar este valor contado no histórico de conferências?"))return;
 $("saveCheck").disabled=true;
 try{
   errorOr(await api.from("cn_cash_checks").insert({
     organization_id:selectedOrg.organization_id,account_id:accountForKind("caixa").id,
     checked_on:currentDay,counted_cents:count,note:$("checkNote").value.trim(),created_by:user.id
   }));
   message("checkMessage","Conferência guardada. A contagem não altera o saldo.",false);
   await loadData();
 }catch(err){message("checkMessage","Não foi possível guardar a conferência. Confirme a autorização.",true);}
 finally{$("saveCheck").disabled=false;}
}
function csvEscape(v){
 let s=String(v??"").replace(/\r?\n/g," ");
 if(/^[=+\-@\t\r]/.test(s.trim()))s="'"+s;
 return '"'+s.replace(/"/g,'""')+'"';
}
function exportCSV(){
 const cols=["Data","Tipo","Valor EUR","Conta","Destino","Categoria","Ministério","Estabelecimento","Meio","Referência","Observações"];
 const rows=report().list.map(e=>[
  e.occurred_on,e.kind,(e.amount_cents/100).toFixed(2).replace(".",","),
  accounts.find(a=>a.id===e.from_account)?.name||"",accounts.find(a=>a.id===e.to_account)?.name||"",
  e.category||"",e.ministry||"",e.merchant||"",e.channel||"",e.reference||"",e.notes||""
 ]);
 const output="\uFEFF"+[cols,...rows].map(r=>r.map(csvEscape).join(";")).join("\r\n");
 const blob=new Blob([output],{type:"text/csv;charset=utf-8"}),url=URL.createObjectURL(blob),a=document.createElement("a");
 a.href=url;a.download="cultonexo-financeiro-"+currentDay+".csv";document.body.appendChild(a);a.click();a.remove();
 setTimeout(()=>URL.revokeObjectURL(url),1200);
}
async function copySummary(){
 const r=report(),b=currentBalances();
 const lines=["CultoNexo — Resumo financeiro","Igreja: "+selectedOrg.name,
 "Período: "+$("reportRange").textContent,"Entradas: "+fmt(r.income),
 "Despesas: "+fmt(r.expense),"Transferências internas: "+fmt(r.transfer),
 "Caixa: "+fmt(b.cash),"Banco: "+fmt(b.bank),
 "Registos: "+r.list.length,"Fase piloto — conferir com documentos originais"];
 try{await navigator.clipboard.writeText(lines.join("\n"));message("historyMessage","Resumo copiado com sucesso.");}
 catch(_){message("historyMessage","Não foi possível copiar. Utilize o CSV.",true);}
}
$("loginForm").addEventListener("submit",login);
$("signout").addEventListener("click",signOut);
$("pendingSignout").addEventListener("click",signOut);
$("pendingReload").addEventListener("click",afterLogin);
$("refreshBtn").addEventListener("click",afterLogin);
$("orgSelect").addEventListener("change",async e=>{
 selectedOrg=members.find(m=>m.organization_id===e.target.value)||null;
 if(!selectedOrg)return;
 $("roleLabel").textContent=selectedOrg.role==="pastor"?"Perfil: Pastor":"Perfil: Financeiro";
 await loadData();
});
$("entryKind").addEventListener("change",updateFormKind);
$("entrySource").addEventListener("change",updateFormKind);
$("entryForm").addEventListener("submit",saveEntry);
$("checkForm").addEventListener("submit",saveCheck);
$("countedAmount").addEventListener("input",updateDifference);
$("reportPeriod").addEventListener("change",render);
$("exportBtn").addEventListener("click",exportCSV);
$("copyBtn").addEventListener("click",copySummary);
init();
})();