/* CultoNexo Financeiro: funções puras para a demonstração, sem dados reais. */
(function (root) {
  "use strict";
  const ACCOUNTS = ["caixa","banco"];
  const KINDS = ["entrada","saida","transferencia"];

  function euros(input) {
    if (typeof input === "number") {
      if (!Number.isFinite(input)) return null;
      const n = Math.round(input * 100);
      return n > 0 && n <= 100000000000 ? n : null;
    }
    const s = String(input ?? "").trim().replace(/\s/g,"").replace(/€/g,"");
    if (!s || !/^\d+(?:[.,]\d{1,2})?$/.test(s)) return null;
    const [int,dec=""] = s.replace(",",".").split(".");
    const n = Number(int)*100+Number(dec.padEnd(2,"0"));
    return Number.isSafeInteger(n) && n > 0 && n <= 100000000000 ? n : null;
  }

  const formatter=new Intl.NumberFormat("pt-PT",{style:"currency",currency:"EUR"});
  function money(cents) {return formatter.format(Number(cents || 0)/100);}
  function iso(date) {
    const d = new Date(date.getTime()-date.getTimezoneOffset()*60000);
    return d.toISOString().slice(0,10);
  }
  function validDate(s) {return /^\d{4}-\d{2}-\d{2}$/.test(s) && !Number.isNaN(Date.parse(s)) && new Date(s+"T12:00:00").toISOString().slice(0,10)===s;}
  function monday(input=new Date()) {
    const d=new Date(input.getFullYear(),input.getMonth(),input.getDate());
    const dow=(d.getDay()+6)%7;d.setDate(d.getDate()-dow);
    return iso(d);
  }
  function dayAfter(date,delta) {const d=new Date(date+"T12:00:00");d.setDate(d.getDate()+delta);return iso(d);}
  function monthStart(input=new Date()){const d=new Date(input.getFullYear(),input.getMonth(),1);return iso(d);}

  function balance(records,account,through) {
    return records.reduce((sum,t)=>{
      if (through && t.date>through)return sum;
      if(t.kind==="entrada" && t.account===account)return sum+t.amount;
      if(t.kind==="saida" && t.account===account)return sum-t.amount;
      if(t.kind==="transferencia"){
        if(t.account===account)return sum-t.amount;
        if(t.destination===account)return sum+t.amount;
      }
      return sum;
    },0);
  }
  function totals(records,from,to) {
    const included=records.filter(t=> (!from || t.date>=from) && (!to || t.date<=to));
    return {
      entries:included.filter(t=>t.kind==="entrada").reduce((v,t)=>v+t.amount,0),
      expenses:included.filter(t=>t.kind==="saida").reduce((v,t)=>v+t.amount,0),
      transfers:included.filter(t=>t.kind==="transferencia").reduce((v,t)=>v+t.amount,0),
      cash:balance(records,"caixa",to),
      bank:balance(records,"banco",to),
      count:included.length,
      lines:included.slice().sort((a,b)=>b.date.localeCompare(a.date)||b.order-a.order)
    };
  }
  function ensure(transaction, records) {
    const t={...transaction};
    if (!KINDS.includes(t.kind))throw Error("Tipo de lançamento inválido.");
    if (!ACCOUNTS.includes(t.account))throw Error("Escolha Caixa ou Banco.");
    if (!validDate(t.date))throw Error("Informe uma data válida.");
    if (!Number.isSafeInteger(t.amount)||t.amount<=0)throw Error("Informe um valor válido, maior do que zero.");
    if(t.kind==="transferencia"){
      if(!ACCOUNTS.includes(t.destination)||t.destination===t.account)throw Error("Escolha duas contas diferentes para a transferência.");
    } else {
      t.destination="";
      if(!String(t.category||"").trim())throw Error("Escolha uma categoria.");
      if(t.kind==="saida"){
        if(!String(t.merchant||"").trim())throw Error("Indique o estabelecimento ou destino da despesa.");
        if(!String(t.ministry||"").trim())throw Error("Escolha o ministério responsável.");
      }
    }
    if(t.kind!=="entrada"){
      const available=balance(records,t.account,t.date);
      if(available<t.amount)throw Error("Saldo insuficiente em "+(t.account==="caixa"?"Caixa":"Banco")+" nesta data para simular a operação.");
    }
    return t;
  }
  function balanceBefore(records,account,date){
    const previous=dayAfter(date,-1);
    return balance(records,account,previous);
  }
  function seed(now=new Date()){
    const mondayDate=monday(now);
    const tuesday=dayAfter(mondayDate,Math.min(1,(now.getDay()+6)%7));
    const thursday=dayAfter(mondayDate,Math.min(2,(now.getDay()+6)%7));
    const samples=[
      {id:"ex1",order:1,date:mondayDate,kind:"entrada",amount:30000,account:"caixa",category:"Ofertas",ministry:"",merchant:"",memo:"Exemplo fictício: ofertas recolhidas no culto",channel:"Dinheiro",reference:"Ata demonstrativa"},
      {id:"ex2",order:2,date:mondayDate,kind:"saida",amount:5000,account:"caixa",category:"Suprimentos",ministry:"Apoio / Logística",merchant:"Mercado de exemplo",memo:"Exemplo fictício: compra de suprimentos",channel:"Dinheiro",reference:"Nota demonstrativa"},
      {id:"ex3",order:3,date:tuesday,kind:"transferencia",amount:20000,account:"caixa",destination:"banco",category:"Transferência interna",ministry:"",merchant:"",memo:"Exemplo fictício: depósito de numerário",channel:"Depósito",reference:""},
      {id:"ex4",order:4,date:tuesday,kind:"entrada",amount:12000,account:"banco",category:"Dízimos",ministry:"",merchant:"",memo:"Exemplo fictício: transferência recebida, sem identificar contribuinte",channel:"Transferência bancária",reference:""},
      {id:"ex5",order:5,date:thursday,kind:"saida",amount:3500,account:"banco",category:"Manutenção",ministry:"Instalações",merchant:"Fornecedor de exemplo",memo:"Exemplo fictício: manutenção",channel:"Transferência bancária",reference:"Fatura demonstrativa"}
    ];
    // Todos os exemplos desta semana têm data não posterior a hoje.
    return samples;
  }
  function safeCell(v){
    const text=String(v??"").replace(/\r?\n/g," ");
    const safe=/^[=+\-@\t\r]/.test(text.trim())?"'"+text:text;
    return '"'+safe.replace(/"/g,'""')+'"';
  }
  function csv(rows){
    const header=["Data","Tipo","Conta","Destino","Valor EUR","Categoria","Ministério","Estabelecimento","Forma","Referência","Observações"];
    const array=rows.map(t=>[t.date,t.kind,t.account,t.destination||"", (t.amount/100).toFixed(2).replace(".",","),t.category||"",t.ministry||"",t.merchant||"",t.channel||"",t.reference||"",t.memo||""]);
    return "\uFEFF"+[header,...array].map(row=>row.map(safeCell).join(";")).join("\r\n");
  }
  root.CNFinance={euros,money,iso,validDate,monday,dayAfter,monthStart,balance,balanceBefore,totals,ensure,seed,csv};
})(typeof globalThis!=="undefined"?globalThis:this);