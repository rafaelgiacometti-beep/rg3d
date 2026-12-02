/* CultoNexo Financeiro: interface demonstrativa, sem autenticação ou persistência. */
(function(){
"use strict";
const F=globalThis.CNFinance;
if(!F){document.body.textContent="Não foi possível iniciar o simulador. Atualize a página.";return;}
const $=id=>document.getElementById(id);
const today=F.iso(new Date());
let records=F.seed(new Date());
let seq=records.length;
let reportPeriod="week";
let tab="movimentos";

function text(id,value){const el=$(id);if(el)el.textContent=value;}
function value(id){return $(id).value.trim();}
function label(kind){return kind==="entrada"?"Entrada":kind==="saida"?"Despesa":"Transferência";}
function accountLabel(v){return v==="caixa"?"Caixa":"Banco";}
function fmtDate(s){try{return new Intl.DateTimeFormat("pt-PT",{day:"2-digit",month:"2-digit",year:"numeric"}).format(new Date(s+"T12:00:00"));}catch(_){return s;}}
function node(tag,cls,content){
 const n=document.createElement(tag);if(cls)n.className=cls;
 if(content!==undefined&&content!==null)n.textContent=String(content);return n;
}
function difference(value,balance){
 const raw=String(value||"").trim();
 if(!raw)return null;
 if(/^(?:0+(?:[.,]0{1,2})?)$/.test(raw))return -balance;
 const parsed=F.euros(raw);return parsed===null?NaN:parsed-balance;
}
function todayBalances(){
 return {cash:F.balance(records,"caixa",today),bank:F.balance(records,"banco",today)};
}
function weekTotals(){return F.totals(records,F.monday(new Date()),today);}
function maxDay(){return today;}
function validateFuture(date){if(date>maxDay())throw Error("Nesta simulação, escolha uma data até hoje.");}
function renderMetrics(){
 const bal=todayBalances(),wk=weekTotals();
 text("metricCash",F.money(bal.cash));
 text("metricBank",F.money(bal.bank));
 text("metricIncome",F.money(wk.entries));
 text("metricExpense",F.money(wk.expenses));
}
function selectedType(){
 const type=value("type");
 for(const el of document.querySelectorAll(".transfer-only"))el.hidden=type!=="transferencia";
 for(const el of document.querySelectorAll(".income-only"))el.hidden=type!=="entrada";
 for(const el of document.querySelectorAll(".nontransfer"))el.hidden=type==="transferencia";
 for(const el of document.querySelectorAll(".expense-only"))el.hidden=type!=="saida";
 text("accountLabel",type==="transferencia"?"Conta de origem":type==="saida"?"Conta de pagamento":"Conta de entrada");
 if(type==="transferencia")$("destination").value=$("account").value==="caixa"?"banco":"caixa";
}
function message(s,bad){
 const msg=$("formMessage");msg.textContent=s;
 msg.classList.toggle("error",!!bad);msg.classList.toggle("success",!bad);
}
function getFormTransaction(){
 const kind=value("type"),date=value("date");
 const amount=F.euros(value("amount"));
 if(amount===null)throw Error("Introduza um valor positivo válido, com até duas casas decimais. Ex.: 150,00.");
 validateFuture(date);
 const account=value("account");
 const tr={
  id:"sim"+(++seq),order:seq,kind,date,amount,account,
  destination:kind==="transferencia"?value("destination"):"",
  category:kind==="saida"?value("expenseCategory"):kind==="entrada"?value("category"):"Transferência interna",
  ministry:kind==="saida"?value("ministry"):"",
  merchant:kind==="saida"?value("merchant"):"",
  channel:kind==="transferencia"?"Transferência interna":value("channel"),
  reference:value("reference"),memo:value("memo")
 };
 return F.ensure(tr,records);
}
function submit(e){
 e.preventDefault();
 try{
  const tr=getFormTransaction();
  records.push(tr);
  renderAll();
  $("movementForm").reset();
  $("date").value=today;
  $("type").value="entrada";
  selectedType();
  message(label(tr.kind)+" fictícia registada: "+F.money(tr.amount)+". Os dados serão perdidos ao atualizar.",false);
  setTab("movimentos");
 }catch(error){message(error.message||"Não foi possível simular o lançamento.",true);}
}
function renderTable(){
 const filtered=value("filter");
 const sorted=F.totals(records,null,today).lines.filter(tr=>filtered==="all"||tr.kind===filtered);
 const body=$("ledgerBody");body.replaceChildren();
 if(!sorted.length){
  const tr=node("tr"),td=node("td","empty","Não há movimentos nesta seleção.");td.colSpan=4;tr.appendChild(td);body.appendChild(tr);return;
 }
 for(const item of sorted){
   const tr=node("tr");
   const main=node("td");
   const title=node("strong",null,label(item.kind)+" · "+fmtDate(item.date));
   const subtitle=node("small",null,item.kind==="saida"?item.merchant:item.kind==="transferencia"?"Depósito / movimentação interna":item.memo||item.channel||"Recebimento");
   main.append(title,subtitle);tr.appendChild(main);
   const cat=node("td");cat.appendChild(node("span","tag",item.category||"—"));
   if(item.ministry)cat.appendChild(node("small",null,"Ministério: "+item.ministry));
   tr.appendChild(cat);
   tr.appendChild(node("td",null,item.kind==="transferencia"?accountLabel(item.account)+" → "+accountLabel(item.destination):accountLabel(item.account)));
   const sign=item.kind==="entrada"?"+":item.kind==="saida"?"−":"↔ ";
   tr.appendChild(node("td","end "+(item.kind==="entrada"?"positive":item.kind==="saida"?"negative":"neutral"),sign+F.money(item.amount)));
   body.appendChild(tr);
 }
}
function reconcile(){
 const bal=todayBalances();
 text("expectedCash",F.money(bal.cash));
 text("expectedBank",F.money(bal.bank));
 const checks=[
   ["cashCount","cashDifference",bal.cash],
   ["bankStatement","bankDifference",bal.bank]
 ];
 for(const [field,result,current] of checks){
   const el=$(result),delta=difference($(field).value,current);
   el.classList.remove("match","mismatch");
   if(delta===null)el.textContent="Introduza um valor para comparar.";
   else if(Number.isNaN(delta))el.textContent="Introduza um valor válido, ex.: 50,00.";
   else if(delta===0){el.textContent="✓ Valor confere com o saldo demonstrativo.";el.classList.add("match");}
   else{el.textContent="Diferença de "+(delta>0?"+":"−")+F.money(Math.abs(delta))+" em relação ao registo.";el.classList.add("mismatch");}
 }
}
function activeReport(){
 const from=reportPeriod==="week"?F.monday(new Date()):F.monthStart(new Date());
 return {from,to:today,...F.totals(records,from,today)};
}
function reportText(r){
 return [
  "CultoNexo — RESUMO FINANCEIRO FICTÍCIO / DEMONSTRAÇÃO",
  "Período: "+fmtDate(r.from)+" a "+fmtDate(r.to),
  "Entradas: "+F.money(r.entries),
  "Despesas: "+F.money(r.expenses),
  "Transferências internas (não são receita): "+F.money(r.transfers),
  "Resultado do período: "+F.money(r.entries-r.expenses),
  "Saldo acumulado no Caixa: "+F.money(r.cash),
  "Saldo acumulado no Banco: "+F.money(r.bank),
  "Movimentos no período: "+r.count,
  "SIMULAÇÃO — NÃO UTILIZAR PARA PRESTAÇÃO DE CONTAS"
 ].join("\n");
}
function renderReport(){
 const r=activeReport();
 text("periodLabel",(reportPeriod==="week"?"Semana":"Mês")+" de "+fmtDate(r.from)+" a "+fmtDate(r.to)+" · Dados de demonstração");
 text("reportIncome",F.money(r.entries));
 text("reportExpenses",F.money(r.expenses));
 text("reportTransfers",F.money(r.transfers));
 text("reportCash",F.money(r.cash));
 text("reportBank",F.money(r.bank));
 text("reportNet",F.money(r.entries-r.expenses));
 $("weekly").classList.toggle("selected",reportPeriod==="week");
 $("monthly").classList.toggle("selected",reportPeriod==="month");
 $("weekly").setAttribute("aria-pressed",String(reportPeriod==="week"));
 $("monthly").setAttribute("aria-pressed",String(reportPeriod==="month"));
}
function renderAll(){renderMetrics();renderTable();reconcile();renderReport();}
function setTab(target){
 if(!["movimentos","conferencia","relatorios"].includes(target))return;
 tab=target;
 for(const el of document.querySelectorAll("[role=tab]")){
   const chosen=el.dataset.tab===target;
   el.setAttribute("aria-selected",String(chosen));el.tabIndex=chosen?0:-1;
 }
 for(const key of ["movimentos","conferencia","relatorios"])$("panel-"+key).hidden=key!==target;
 if(target==="conferencia")reconcile();
 if(target==="relatorios")renderReport();
 if(target!== "movimentos")$("details").scrollIntoView({block:"start",behavior:window.matchMedia("(prefers-reduced-motion: reduce)").matches?"auto":"smooth"});
}
async function copyReport(){
 const message=reportText(activeReport());
 try{
   if(!navigator.clipboard?.writeText)throw Error("Área de transferência indisponível.");
   await navigator.clipboard.writeText(message);
   const b=$("copyReport");b.textContent="Resumo copiado ✓";setTimeout(()=>{b.textContent="Copiar resumo";},2700);
 }catch(_){window.prompt("Copie o resumo demonstrativo abaixo:",message);}
}
function exportCSV(){
 const r=activeReport(),data=F.csv(r.lines.slice().reverse());
 const file=new Blob([data],{type:"text/csv;charset=utf-8"});
 const url=URL.createObjectURL(file),a=document.createElement("a");
 a.href=url;a.download="cultonexo-financeiro-DEMO-"+reportPeriod+"-"+today+".csv";
 document.body.appendChild(a);a.click();a.remove();
 setTimeout(()=>URL.revokeObjectURL(url),500);
}
function reset(){
 if(!window.confirm("Repor os exemplos fictícios e apagar os lançamentos da simulação neste separador?"))return;
 records=F.seed(new Date());seq=records.length;
 $("movementForm").reset();$("date").value=today;
 $("cashCount").value="";$("bankStatement").value="";
 selectedType();message("Simulação reiniciada com os valores fictícios.",false);renderAll();
}
function init(){
 $("date").value=today;$("date").max=today;
 $("type").addEventListener("change",selectedType);
 $("account").addEventListener("change",selectedType);
 $("movementForm").addEventListener("submit",submit);
 $("filter").addEventListener("change",renderTable);
 $("cashCount").addEventListener("input",reconcile);
 $("bankStatement").addEventListener("input",reconcile);
 $("weekly").addEventListener("click",()=>{reportPeriod="week";renderReport();});
 $("monthly").addEventListener("click",()=>{reportPeriod="month";renderReport();});
 $("copyReport").addEventListener("click",copyReport);
 $("downloadCSV").addEventListener("click",exportCSV);
 $("resetDemo").addEventListener("click",reset);
 document.querySelectorAll("[data-tab]").forEach(b=>b.addEventListener("click",()=>setTab(b.dataset.tab)));
 selectedType();setTab("movimentos");renderAll();
}
init();
})();