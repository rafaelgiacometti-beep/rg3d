import "jsr:@supabase/functions-js/edge-runtime.d.ts";
const SITE_URL = "https://rafaelgiacometti-beep.github.io/rg3d/lagoinha-contagem/";
const BASE = Deno.env.get("SUPABASE_URL") || "";
const SERVICE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
const jsonHeaders = {"Access-Control-Allow-Origin":"https://rafaelgiacometti-beep.github.io","Access-Control-Allow-Headers":"authorization,content-type,apikey","Access-Control-Allow-Methods":"GET,POST,OPTIONS","Vary":"Origin","Content-Type":"application/json; charset=utf-8","Cache-Control":"no-store","X-Content-Type-Options":"nosniff"};
function reply(obj,status=200){return new Response(JSON.stringify(obj),{status,headers:jsonHeaders})}
function fail(msg,status=400){return reply({error:msg},status)}
function string(v){return typeof v==="string"?v.trim():""}
function validName(v,max=100){return typeof v==="string" && v.trim().length>=2 && v.trim().length<=max}
async function sha(v){const b=await crypto.subtle.digest("SHA-256",new TextEncoder().encode(v));return [...new Uint8Array(b)].map(x=>x.toString(16).padStart(2,"0")).join("")}
function randomToken(bytes=32){const b=new Uint8Array(bytes);crypto.getRandomValues(b);return [...b].map(x=>x.toString(16).padStart(2,"0")).join("")}
async function query(table,method="GET",params="",body=null){
 if(!BASE||!SERVICE)throw new Error("Configuração do servidor incompleta.");
 const headers={"apikey":SERVICE,"Authorization":"Bearer "+SERVICE,"Content-Type":"application/json","Prefer":"return=representation"};
 const res=await fetch(BASE+"/rest/v1/"+table+params,{method,headers,body:body===null?undefined:JSON.stringify(body)});
 const raw=await res.text();let val;try{val=raw?JSON.parse(raw):[]}catch{val=[]}
 if(!res.ok){const e=new Error(val.message||"Erro ao aceder à base de dados");e.status=res.status;e.code=val.code;throw e}
 return val;
}
async function session(req){
 const header=req.headers.get("Authorization")||"";
 const token=header.startsWith("Bearer ")?header.slice(7):"";
 if(!/^[a-f0-9]{64}$/.test(token))return null;
 const hash=await sha(token);
 const rows=await query("igreja_contagem_sessoes","GET","?select=id,acesso_id,utilizador_nome,expira_em&hash_token=eq."+hash+"&expira_em=gt."+encodeURIComponent(new Date().toISOString())+"&limit=1");
 if(!rows.length)return null;
 const keys=await query("igreja_contagem_acessos","GET","?select=id,papel,ativo&ativo=eq.true&id=eq."+rows[0].acesso_id+"&limit=1");
 if(!keys.length)return null;
 return {id:rows[0].id,acesso_id:rows[0].acesso_id,nome:rows[0].utilizador_nome,papel:keys[0].papel};
}
function validated(b){
 const date=string(b.culto_data),hour=string(b.horario),type=string(b.tipo_culto),name=string(b.responsavel),note=string(b.observacoes);
 if(!/^\d{4}-\d{2}-\d{2}$/.test(date)||Number.isNaN(Date.parse(date+"T12:00:00Z")))throw new Error("Data do culto inválida.");
 if(!/^(?:[01]\d|2[0-3]):[0-5]\d$/.test(hour))throw new Error("Horário inválido.");
 if(!validName(type,90)||!validName(name,100)||note.length>1000)throw new Error("Preencha corretamente os dados do culto.");
 const o={culto_data:date,tipo_culto:type,horario:hour,responsavel:name,observacoes:note};
 for(const k of ["links","criancas","visitantes","adultos","voluntarios"]){const v=Number(b[k]);if(!Number.isInteger(v)||v<0||v>50000)throw new Error("Contagem inválida: "+k);o[k]=v}
 return o;
}
function validId(id){return typeof id==="string"&&/^[0-9a-f]{8}-[0-9a-f-]{27,40}$/.test(id)}
Deno.serve(async(req)=>{
 try{
  if(req.method==="OPTIONS")return new Response(null,{status:204,headers:jsonHeaders});
  if(req.method==="GET")return new Response(null,{status:302,headers:{"Location":SITE_URL,"Cache-Control":"no-store"}});
  if(req.method!=="POST")return fail("Método não permitido",405);
  const len=Number(req.headers.get("content-length")||"0");if(len>12000)return fail("Pedido demasiado grande",413);
  let b;try{b=await req.json()}catch{return fail("JSON inválido")}
  const action=string(b.action);
  // All legacy requests are bound to the existing church; never accept an organization from the client.
  const scope=await query("cn_module_catalog","GET","?select=legacy_organization_id&module_key=eq.contagem&limit=1");
  const org=scope[0]?.legacy_organization_id;
  if(!validId(org))return fail("Módulo indisponível.",403);
  const flag=await query("cn_module_entitlements","GET","?select=enabled&module_key=eq.contagem&organization_id=eq."+org+"&limit=1");
  if(flag[0]?.enabled!==true)return fail("Módulo desativado para esta igreja.",403);
  if(action==="login"){
   const code=string(b.codigo).toUpperCase(),name=string(b.nome);
   if(!validName(name)||code.length<4||code.length>60)return fail("Indique o nome e um código válido.");
   const hash=await sha(code);
   const keys=await query("igreja_contagem_acessos","GET","?select=id,papel&hash_codigo=eq."+hash+"&ativo=eq.true&limit=1");
   if(!keys.length)return fail("Código não reconhecido ou revogado.",401);
   const token=randomToken();
   await query("igreja_contagem_sessoes","POST","",{acesso_id:keys[0].id,hash_token:await sha(token),utilizador_nome:name});
   return reply({token,nome:name,papel:keys[0].papel});
  }
  const user=await session(req);if(!user)return fail("Sessão expirada. Entre novamente.",401);
  if(action==="session")return reply({nome:user.nome,papel:user.papel});
  if(action==="logout"){await query("igreja_contagem_sessoes","DELETE","?id=eq."+user.id);return reply({ok:true})}
  if(action==="save"){
   const record=validated(b);
   const result=await query("igreja_contagens","POST","",record);
   return reply({ok:true,record:result[0]});
  }
  if(user.papel!=="admin")return fail("Esta operação é exclusiva da administração.",403);
  if(action==="list"){
   const rows=await query("igreja_contagens","GET","?select=*&order=culto_data.desc,horario.desc&limit=2000");
   return reply({records:rows});
  }
  if(action==="edit"){
   if(!validId(b.id))return fail("Identificação inválida");
   const result=await query("igreja_contagens","PATCH","?id=eq."+b.id,{...validated(b),atualizado_em:new Date().toISOString()});
   if(!result.length)return fail("Registo não encontrado",404);
   return reply({ok:true,record:result[0]});
  }
  if(action==="delete"){
   if(!validId(b.id))return fail("Identificação inválida");
   await query("igreja_contagens","DELETE","?id=eq."+b.id);
   return reply({ok:true});
  }
  if(action==="keys"){
   const rows=await query("igreja_contagem_acessos","GET","?select=id,nome,papel,ativo,criado_em&order=criado_em.desc&limit=100");
   return reply({keys:rows});
  }
  if(action==="new_key"){
   const name=string(b.nome),role=string(b.papel);
   if(!validName(name,80)||!["admin","diacono"].includes(role))return fail("Dados do novo código inválidos");
   const alphabet="ABCDEFGHJKLMNPQRSTUVWXYZ23456789";const random=new Uint8Array(16);crypto.getRandomValues(random);
   const parts=[0,4,8,12].map(i=>[...random.slice(i,i+4)].map(x=>alphabet[x%alphabet.length]).join(""));
   const code=(role==="admin"?"ADM-":"DIA-")+parts.join("-");
   await query("igreja_contagem_acessos","POST","",{nome:name,papel:role,hash_codigo:await sha(code)});
   return reply({codigo:code});
  }
  if(action==="revoke_key"){
   if(!validId(b.id)||b.id===user.acesso_id)return fail("Não pode revogar o código usado nesta sessão.");
   const r=await query("igreja_contagem_acessos","PATCH","?id=eq."+b.id,{ativo:false});
   if(!r.length)return fail("Código não encontrado",404);
   return reply({ok:true});
  }
  return fail("Operação desconhecida",404);
 }catch(e){
  console.error("igreja_contagem_error",String(e.code||e.message));
  if(e.code==="23505")return fail("Já existe uma contagem para este culto, data e horário. Peça à administração para corrigir.",409);
  if(e.message&&e.message.startsWith("Contagem inválida"))return fail(e.message,400);
  if(e.message&&(/inválid|Preencha|preencha/.test(e.message)))return fail(e.message,400);
  return fail("Não foi possível concluir o pedido. Tente novamente.",500);
 }
});