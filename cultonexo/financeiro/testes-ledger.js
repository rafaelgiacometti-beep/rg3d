/* Executar com: node -e "require('./ledger.js'); require('./testes-ledger.js')" */
(function(){
"use strict";
const F=globalThis.CNFinance;
if(!F)throw Error("Execute ledger.js antes dos testes.");
let passed=0;
function test(name,actual,expected){
 if(actual!==expected)throw Error(name+": esperado "+expected+"; encontrado "+actual);
 passed++;
}
const rows=F.seed(new Date(2026,11,2));
const t=F.totals(rows,"2026-11-30","2026-12-02");
test("Conversão com vírgula",F.euros("10,50"),1050);
test("Conversão com ponto",F.euros("10.50"),1050);
test("Rejeita valor com três casas",F.euros("10,555"),null);
test("Rejeita valor zero",F.euros("0"),null);
test("Rejeita código",F.euros("=1+1"),null);
test("Caixa",t.cash,5000);
test("Banco",t.bank,28500);
test("Total de entradas",t.entries,42000);
test("Total de despesas",t.expenses,8500);
test("Total de transferências",t.transfers,20000);
test("Resultado do período",t.entries-t.expenses,33500);
test("Número de movimentos",t.count,5);
test("Saldo antes de depósito",F.balance(rows.slice(0,2),"caixa"),25000);
test("Saldo após depósito",F.balance(rows.slice(0,3),"caixa"),5000);
test("Sem acréscimo por depósito",F.totals(rows.slice(0,3),null,"2026-12-02").entries,30000);
test("Data impossível",F.validDate("2026-02-31"),false);
test("Data válida",F.validDate("2026-12-02"),true);
test("Mês",F.monthStart(new Date(2026,11,2)),"2026-12-01");
test("Semana",F.monday(new Date(2026,11,2)),"2026-11-30");
test("Dados nunca no futuro",rows.every(r=>r.date<="2026-12-02"),true);
let blocked=false;
try{F.ensure({kind:"saida",amount:8000,account:"caixa",date:"2026-12-02",category:"Outros",ministry:"Geral",merchant:"Teste"},rows)}catch(e){blocked=/insuficiente/.test(e.message);}
test("Impede descoberto",blocked,true);
blocked=false;
try{F.ensure({kind:"transferencia",amount:100,account:"caixa",destination:"caixa",date:"2026-12-02"},rows)}catch(e){blocked=/duas contas diferentes/.test(e.message);}
test("Impede transferência para si",blocked,true);
const csv=F.csv([{date:"2026-12-02",kind:"entrada",amount:100,account:"caixa",category:"=HYPERLINK()",memo:"+SUM(2)"}]);
test("Evita fórmula CSV na categoria",csv.includes("'=HYPERLINK()"),true);
test("Evita fórmula CSV na observação",csv.includes("'+SUM(2)"),true);
test("CSV contém BOM UTF-8",csv.charCodeAt(0),0xFEFF);
if(typeof console!=="undefined")console.log("CultoNexo Financeiro: "+passed+" testes passaram.");
})();