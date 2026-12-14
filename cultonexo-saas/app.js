import { CONFIG } from "./config.js";
import { createCafeOps } from "./cafe-ops.js";
import { createCafeExtras } from "./cafe-extras.js";
import { createCafeQr } from "./cafe-qr-admin.js";

const $ = id => document.getElementById(id);
const modules = [
  {code:"contagem",title:"Contagem de Cultos",symbol:"♙",intro:"Registos de cultos, visitantes, crianças e equipas.",operational:true},
  {code:"cafe",title:"Gestão de Café",symbol:"☕",intro:"Atendimento, caixa, cozinha e produtos.",operational:false},
  {code:"financeiro",title:"Financeiro e Dízimos",symbol:"▤",intro:"Entradas, despesas, caixa e banco com acesso restrito.",operational:false},
  {code:"escalas",title:"Escalas e Equipas",symbol:"▦",intro:"Ministérios, voluntários, confirmações e substituições.",operational:false}
];
const S={api:null,user:null,organizations:[],selected:null,members:[],grants:[],licenses:[],attendance:[],
  cafe:[],cafeSeq:0,cafeBusy:false,demo:false,loaded:false,screen:"inicio",inviteToken:null,toastTimer:null,fetchEpoch:0,passwordRecovery:false};
const configured=!!(CONFIG.supabaseUrl && CONFIG.supabasePublishableKey &&
 /^https:\/\/[a-z0-9-]+\.supabase\.co$/.test(CONFIG.supabaseUrl) &&
 /^(sb_publishable_|eyJ)/.test(CONFIG.supabasePublishableKey));
const ROLES={owner:"Proprietário",admin:"Administrador",pastor:"Pastor",financeiro:"Financeiro",member:"Membro"};
const rank={view:1,edit:2,manage:3};
const trim=id=>$(id).value.trim();
const clean=val=>String(val??"");
const text=(id,value)=>{const el=$(id);if(el)el.textContent=clean(value);};
const timeLocal=()=>{
 const parts=new Intl.DateTimeFormat("en-GB",{timeZone:"Europe/Lisbon",year:"numeric",month:"2-digit",day:"2-digit"}).formatToParts(new Date());
 const p=type=>parts.find(x=>x.type===type)?.value;
 return [p("year"),p("month"),p("day")].join("-");
};
const dateDisplay=date=>{
 if(!date)return"—";
 try{return new Intl.DateTimeFormat("pt-PT",{day:"2-digit",month:"2-digit",year:"numeric"}).format(new Date(date+"T12:00:00Z"));}
 catch(_){return date;}
};
function notify(message){
 const n=$("notification");n.textContent=message;n.classList.add("visible");
 clearTimeout(S.toastTimer);S.toastTimer=setTimeout(()=>n.classList.remove("visible"),3600);
}
function report(id,message,failed=false){
 const el=$(id);el.textContent=clean(message);el.classList.toggle("error",failed);el.classList.toggle("success",!failed&&!!message);
}
function showView(name){
 for(const view of ["loadingView","welcomeView","signupView","passwordView","pendingView","dashboardView"])$(view).hidden=view!==name;
}
function isAdmin(){return S.selected&&["owner","admin"].includes(S.selected.role);}
function roleName(){return ROLES[S.selected?.role]||"Membro";}
function license(code){return S.licenses.find(m=>m.module_code===code)?.enabled===true;}
function permission(code){return S.grants.find(m=>m.module_code===code&&m.user_id===S.user?.id)?.access_level||null;}
function can(code,need="view"){return license(code)&&(rank[permission(code)]||0)>=(rank[need]||1);}
function activeOrg(){return S.selected?.organization_id;}
function safeResult(result){
 if(result.error)throw result.error;
 return result.data;
}
const cafeOps=createCafeOps({state:S,can,activeOrg,isAdmin,report});
const cafeExtras=createCafeExtras({state:S,can,activeOrg,report});
const cafeQr=createCafeQr({state:S,can,activeOrg,report,onResolved:()=>{cafeOps.load();cafeExtras.load();}});
function getInvite(){
 const hash=location.hash||"";
 if(/^#invite=[A-Za-z0-9_-]{32,128}$/.test(hash)){
   const raw=hash.slice(8);
   try{sessionStorage.setItem("cnx_invite_token",raw);}catch(_){}
   history.replaceState(null,"",location.pathname+location.search);
   return raw;
 }
 try{return sessionStorage.getItem("cnx_invite_token");}catch(_){return null;}
}
function clearInvite(){
 S.inviteToken=null;try{sessionStorage.removeItem("cnx_invite_token");}catch(_){}
}
function applyDemoOrg(){
 const available=S.selected?.slug==="lagoinha-pombal"?["contagem","cafe"]:
   S.selected?.slug==="igreja-exemplo-a"?["contagem"]:S.selected?.slug==="igreja-exemplo-c"?["contagem"]:[];
 S.licenses=modules.map(m=>({module_code:m.code,enabled:available.includes(m.code)}));
 S.grants=available.map(m=>({module_code:m,user_id:S.user.id,access_level:m==="contagem"?"manage":"view"}));
 S.members=[];S.attendance=[];
}
function preview(){
 S.demo=true;S.user={id:"preview-user",email:"visitante@exemplo.invalid"};
 S.organizations=[
  {id:"preview-lagoinha",organization_id:"preview-lagoinha",name:"Lagoinha Pombal",slug:"lagoinha-pombal",role:"owner",status:"pilot"},
  {id:"preview-a",organization_id:"preview-a",name:"Igreja Exemplo A",slug:"igreja-exemplo-a",role:"admin",status:"pilot"},
  {id:"preview-b",organization_id:"preview-b",name:"Igreja Exemplo B",slug:"igreja-exemplo-b",role:"member",status:"pilot"},
  {id:"preview-c",organization_id:"preview-c",name:"Igreja Exemplo C",slug:"igreja-exemplo-c",role:"member",status:"pilot"}
 ];
 S.selected=S.organizations[0];
 applyDemoOrg();
 $("previewBanner").hidden=false;
 $("appNotice").hidden=false;
 $("appNotice").textContent="Demonstração de interface. Nenhuma destas igrejas de exemplo foi cadastrada como cliente, e nenhum registo será guardado.";
 showView("dashboardView");
 prepareSelected();
}
function leavePreview(){
 cafeOps.reset(true);cafeExtras.reset(true);cafeQr.reset();
 S.fetchEpoch++;S.cafeSeq++;S.cafe=[];S.cafeBusy=false;
 S.demo=false;S.user=null;S.organizations=[];S.selected=null;S.licenses=[];S.grants=[];S.members=[];
 $("previewBanner").hidden=true;
 history.replaceState(null,"",location.pathname);
 showView("welcomeView");
}
async function initialize(){
 S.inviteToken=getInvite();
 if(new URLSearchParams(location.search).get("demo")==="1"){
   preview();return;
 }
 if(!configured){
   text("configWarning","");$("configWarning").hidden=false;
   $("loginButton").disabled=true;
   $("forgotButton").disabled=true;
   $("loginEmail").disabled=true;
   $("loginPassword").disabled=true;
   if(S.inviteToken){$("inviteLoginHint").hidden=false;$("signupToggle").hidden=true;}
   showView("welcomeView");return;
 }
 try{
   const lib=await import("https://esm.sh/@supabase/supabase-js@2.95.0");
   S.api=lib.createClient(CONFIG.supabaseUrl,CONFIG.supabasePublishableKey,{
     auth:{persistSession:true,autoRefreshToken:true,detectSessionInUrl:true}
   });
   S.api.auth.onAuthStateChange((event)=>{
     if(event==="PASSWORD_RECOVERY"){S.passwordRecovery=true;showView("passwordView");}
   });
   const {data,error}=await S.api.auth.getUser();
   if(error&&error.name!=="AuthSessionMissingError"&&error.status!==400)throw error;
   if(S.passwordRecovery)return;
   if(data?.user){
     S.user=data.user;await loadOrganizations();
     if(S.organizations.length){await selectOrganization(S.organizations[0].organization_id);}
     else await afterLoginNoOrg();
   } else {
     showWelcome();
   }
 }catch(err){
   console.error("CultoNexo boot error:",err?.code||"unknown");
   showWelcome();
   report("authMessage","Não foi possível iniciar o serviço. Verifique a ligação à internet e tente novamente.",true);
 }
}
function showWelcome(){
 showView("welcomeView");
 $("inviteLoginHint").hidden=!S.inviteToken;
 $("signupToggle").hidden=!S.inviteToken;
}
async function authenticate(event){
 event.preventDefault();if(!S.api)return;
 const btn=$("loginButton");btn.disabled=true;report("authMessage","A autenticar...");
 try{
   const {data,error}=await S.api.auth.signInWithPassword({email:trim("loginEmail"),password:$("loginPassword").value});
   if(error||!data?.user)throw error||Error("Login failed");
   $("loginPassword").value="";
   S.user=data.user;
   if(S.inviteToken)await acceptInvite();
   await loadOrganizations();
   if(S.organizations.length)await selectOrganization(S.organizations[0].organization_id);
   else await afterLoginNoOrg();
 }catch(err){
   report("authMessage","Não foi possível entrar. Verifique credenciais e confirmação do email.",true);
   console.error("CultoNexo login:",err?.code||"unknown");
 }finally{btn.disabled=false;}
}
async function signUp(event){
 event.preventDefault();
 if(!S.inviteToken||!S.api)return;
 const email=trim("signupEmail").toLowerCase(),password=$("signupPassword").value;
 report("signupMessage","A criar conta...");
 try{
   const {error}=await S.api.auth.signUp({
     email,password,options:{emailRedirectTo:location.origin+location.pathname}
   });
   if(error)throw error;
   $("signupPassword").value="";
   report("signupMessage","Verifique o seu email para confirmar a conta. Depois volte a esta ligação de convite e entre com a palavra-passe.");
 }catch(err){
   console.error("CultoNexo registration:",err?.code||"unknown");
   report("signupMessage","Não foi possível completar o registo. Verifique o email e a palavra-passe.",true);
 }
}
async function requestPassword(){
 if(!S.api)return;
 const email=trim("loginEmail");
 if(!email){report("authMessage","Introduza primeiro o seu email para recuperar a palavra-passe.",true);return;}
 try{
   const {error}=await S.api.auth.resetPasswordForEmail(email,{redirectTo:location.origin+location.pathname});
   if(error)throw error;
   report("authMessage","Se o email estiver registado, receberá uma mensagem com instruções.");
 }catch(_){report("authMessage","Não foi possível solicitar a recuperação agora.",true);}
}
async function newPassword(event){
 event.preventDefault();
 if(!S.api)return;
 try{
   const {error}=await S.api.auth.updateUser({password:$("newPassword").value});
   if(error)throw error;
   await S.api.auth.signOut({scope:"local"});
   S.user=null;clearInvite();showWelcome();
   notify("Palavra-passe atualizada. Entre novamente.");
 }catch(_){report("passwordMessage","Não foi possível atualizar a palavra-passe.",true);}
}
async function logout(){
 cafeOps.reset(true);cafeExtras.reset(true);cafeQr.reset();
 S.fetchEpoch++;S.cafeSeq++;S.cafe=[];S.cafeBusy=false;renderCafe();
 if(S.demo){leavePreview();return;}
 if(S.api)await S.api.auth.signOut({scope:"local"});
 S.user=null;S.organizations=[];S.selected=null;S.members=[];S.licenses=[];S.grants=[];S.attendance=[];
 clearInvite();showWelcome();notify("Sessão terminada.");
}
async function acceptInvite(){
 if(!S.api||!S.inviteToken||!S.user)return false;
 const token=S.inviteToken;
 try{
   const {data,error}=await S.api.functions.invoke(CONFIG.acceptanceFunction||"cultonexo-accept-invite",{
     body:{token}
   });
   if(error||!data?.ok)throw error||Error("Invite not accepted");
   clearInvite();notify("Convite aceite! O acesso à igreja foi ativado.");
   return true;
 }catch(err){
   console.error("CultoNexo invitation acceptance:",err?.code||"unknown");
   report("pendingMessage","O convite não pôde ser aceite. Confirme se o email está verificado e se a ligação ainda é válida.",true);
   return false;
 }
}
async function afterLoginNoOrg(){
 showView("pendingView");
 $("tryInvite").hidden=!S.inviteToken;
 if(S.inviteToken){
   const accepted=await acceptInvite();
   if(accepted){
     await loadOrganizations();
     if(S.organizations.length){await selectOrganization(S.organizations[0].organization_id);return;}
   }
 }
}
async function loadOrganizations(){
 const data=safeResult(await S.api.from("cnx_memberships").select("organization_id,role,active").eq("user_id",S.user.id).eq("active",true))||[];
 if(!data.length){S.organizations=[];return;}
 const orgs=safeResult(await S.api.from("cnx_organizations").select("id,slug,name,status,logo_url").in("id",data.map(x=>x.organization_id)))||[];
 S.organizations=data.flatMap(m=>{
   const org=orgs.find(o=>o.id===m.organization_id);
   return org?[{...org,role:m.role,organization_id:org.id}]:[];
 }).sort((a,b)=>a.name.localeCompare(b.name,"pt"));
}
async function selectOrganization(id){
 const selected=S.organizations.find(o=>o.organization_id===id);
 if(!selected)return;
 cafeOps.reset();cafeExtras.reset();cafeQr.reset();S.selected=selected;S.fetchEpoch++;S.cafeSeq++;S.cafe=[];S.cafeBusy=false;
 S.grants=[];S.licenses=[];S.members=[];S.attendance=[];
 if(S.demo)applyDemoOrg();
 prepareSelected();showView("dashboardView");
 if(!S.demo)await loadOrgData();
}
function prepareSelected(){
 const select=$("orgSwitcher");select.replaceChildren();
 for(const org of S.organizations){
   const option=document.createElement("option");option.value=org.organization_id;option.textContent=org.name;
   select.appendChild(option);
 }
 select.value=S.selected.organization_id;
 text("sideOrgName",S.selected.name);text("sideOrgSlug",S.selected.slug);
 text("currentEmail",S.user.email||"Conta autorizada");
 text("currentRole",roleName());text("statChurch",S.selected.name);
 text("statRole",roleName());
 text("orgDisplayName",S.selected.name);
 text("orgDisplaySlug","Identificador: "+S.selected.slug);
 $("orgNameInput").value=S.selected.name;
 $("orgNameInput").disabled=!isAdmin()||S.demo;
 $("orgForm").querySelector("button").disabled=!isAdmin()||S.demo;
 $("attendanceDate").value=timeLocal();$("attendanceDate").max=timeLocal();
 $("appNotice").hidden=!S.demo;
 renderAll();setScreen("inicio");
}
async function loadOrgData(){
 const epoch=S.fetchEpoch;const org=activeOrg();
 try{
   const [licenseResult,grantResult]=await Promise.all([
     S.api.from("cnx_org_modules").select("organization_id,module_code,enabled,pilot_until").eq("organization_id",org),
     S.api.from("cnx_member_modules").select("organization_id,user_id,module_code,access_level").eq("organization_id",org)
   ]);
   if(epoch!==S.fetchEpoch)return;
   S.licenses=safeResult(licenseResult)||[];
   S.grants=safeResult(grantResult)||[];
   if(isAdmin()){
     const membersResult=await S.api.from("cnx_memberships").select("organization_id,user_id,role,active,joined_at").eq("organization_id",org);
     if(epoch!==S.fetchEpoch)return;
     S.members=safeResult(membersResult)||[];
   } else S.members=[];
   if(can("contagem")){
     const rows=await S.api.from("cnx_attendance_events").select("id,event_date,title,adults,children,visitors,volunteers,notes,created_at").eq("organization_id",org).order("event_date",{ascending:false}).limit(500);
     if(epoch!==S.fetchEpoch)return;
     S.attendance=safeResult(rows)||[];
   } else S.attendance=[];
   renderAll();
 }catch(err){
   console.error("CultoNexo org load failed:",err?.code||"unknown");
   $("appNotice").hidden=false;
   $("appNotice").textContent="Não foi possível carregar todos os dados da igreja. Verifique a ligação e as permissões.";
 }
}
function renderAll(){
 renderCards();renderAttendance();renderTeam();renderCafe();
 text("statModules",modules.filter(m=>can(m.code)&&m.operational).length);
 text("cafePermissionText",can("cafe")?"Catálogo nativo em validação.":license("cafe")?"Não tem permissão para este módulo.":"Este módulo não está ativo para a sua igreja.");
 text("financePermissionText",license("financeiro")?"A licença está preparada, mas a migração de dados e o fecho de segurança ainda são necessários.":"Este módulo não está ativo para a sua igreja.");
}
function renderCards(){
 const root=$("moduleCards");root.replaceChildren();
 for(const m of modules){
   const isLicensed=license(m.code),allow=can(m.code),ready=allow&&m.operational;
   const card=document.createElement("article");card.className="module-card";
   const head=document.createElement("div");head.className="module-card-head";
   const icon=document.createElement("span");icon.className="module-icon";icon.textContent=m.symbol;
   const status=document.createElement("span");status.className="module-status"+(ready?"":" off");
   status.textContent=S.demo?"SIMULAÇÃO":ready?"ACESSO ATIVO":isLicensed?"EM INTEGRAÇÃO / PERMISSÃO":"NÃO ATIVADO";
   head.append(icon,status);
   const name=document.createElement("h3");name.textContent=m.title;
   const summary=document.createElement("p");summary.textContent=m.intro;
   const button=document.createElement("button");button.type="button";button.textContent=ready?"Abrir módulo →":"Ver detalhes →";
   button.addEventListener("click",()=>setScreen(m.code));
   card.append(head,name,summary,button);root.appendChild(card);
 }
}
function setScreen(id){
 if(!["inicio","contagem","cafe","financeiro","escalas","equipa","igreja"].includes(id))return;
 S.screen=id;
 for(const node of document.querySelectorAll(".screen"))node.hidden=node.id!=="screen-"+id;
 for(const button of document.querySelectorAll("[data-screen]"))button.classList.toggle("active",button.dataset.screen===id);
 if(id==="contagem")renderAttendance();
  if(id==="cafe"){loadCafe();cafeOps.load();cafeExtras.load();cafeQr.load();}
 if(id==="financeiro")cafeExtras.financeVisibility();
 if(id==="equipa")renderTeam();
 document.getElementById("main").scrollIntoView({block:"start",behavior:"auto"});
}
function renderCafe(){
 const allowed=!!S.selected&&can("cafe"),manage=allowed&&can("cafe","manage")&&!S.demo;
 $("cafeContent").hidden=!allowed;
 $("cafeProductForm").hidden=!manage;
 $("cafeSave").disabled=!manage||S.cafeBusy;
 $("cafeRefresh").disabled=!allowed||S.cafeBusy;
 const root=$("cafeRows");root.replaceChildren();
 if(!allowed)return;
 const rows=S.demo?[{name:"Produto de exemplo",category:"Demonstração",price_cents:150,active:false}]:S.cafe;
 for(const row of rows){
   const tr=document.createElement("tr");
   for(const v of [row.name,row.category,row.price_cents===null?"Apenas combo":new Intl.NumberFormat("pt-PT",{style:"currency",currency:"EUR"}).format(row.price_cents/100),row.active?"Ativo":"Inativo"]){
     const td=document.createElement("td");td.textContent=String(v??"");tr.append(td);
   }
   const td=document.createElement("td");
   if(manage){
     const btn=document.createElement("button");btn.type="button";btn.textContent=row.active?"Desativar":"Ativar";btn.disabled=S.cafeBusy;
     btn.addEventListener("click",()=>toggleCafeProduct(row.id,!row.active));td.append(btn);
   }else td.textContent="—";
   tr.append(td);root.append(tr);
 }
}
async function loadCafe(){
 const seq=++S.cafeSeq,epoch=S.fetchEpoch,org=activeOrg();
 S.cafe=[];renderCafe();report("cafeStatus","");
 if(!can("cafe")||S.demo||!S.api||!org)return;
 try{
   const r=await S.api.from("cnx_cafe_products").select("id,name,category,price_cents,active,sort_order").eq("organization_id",org).order("sort_order").order("name").limit(500);
   if(seq!==S.cafeSeq||epoch!==S.fetchEpoch||org!==activeOrg()||!can("cafe"))return;
   S.cafe=safeResult(r)||[];renderCafe();
   report("cafeStatus",S.cafe.length?"Catálogo atualizado.":"Nenhum produto registado.");
 }catch(_){if(seq===S.cafeSeq&&epoch===S.fetchEpoch){S.cafe=[];renderCafe();report("cafeStatus","Não foi possível carregar o catálogo.",true);}}
}
async function cafeWrite(operation){
 if(S.demo||!can("cafe","manage")||S.cafeBusy||!S.api||!activeOrg())return;
 const org=activeOrg(),epoch=S.fetchEpoch;S.cafeBusy=true;renderCafe();
 try{
   const r=await operation(org);
   if(epoch!==S.fetchEpoch||org!==activeOrg())return;
   safeResult(r);
   if(!Array.isArray(r.data)||r.data.length!==1)throw Error("Not permitted");
   $("cafeProductForm").reset();await loadCafe();await cafeOps.load();await cafeExtras.load();await cafeQr.load();
 }catch(_){if(epoch===S.fetchEpoch)report("cafeStatus","Não foi possível guardar. Confirme a permissão.",true);}
 finally{if(epoch===S.fetchEpoch){S.cafeBusy=false;renderCafe();}}
}
async function addCafeProduct(e){
 e.preventDefault();
 const name=trim("cafeName"),category=trim("cafeCategory"),price=trim("cafePrice").replace(",",".");
 if(!name||name.length>120||!category||category.length>80||!/^\d{1,6}(\.\d{1,2})?$/.test(price)){report("cafeStatus","Verifique o nome, a categoria e o preço.",true);return;}
 const cents=Math.round(Number(price)*100);
 if(!Number.isSafeInteger(cents)||cents<0||cents>10000000){report("cafeStatus","Preço inválido.",true);return;}
 await cafeWrite(org=>S.api.from("cnx_cafe_products").insert({organization_id:org,name,category,price_cents:cents,active:false}).select("id"));
}
async function toggleCafeProduct(id,active){
 if(!S.cafe.some(row=>row.id===id))return;
 await cafeWrite(org=>S.api.from("cnx_cafe_products").update({active}).eq("organization_id",org).eq("id",id).select("id"));
}
function renderAttendance(){
 const eligible=can("contagem"),editable=can("contagem","edit")&&!S.demo;
 $("attendanceGate").hidden=eligible;
 $("attendanceContent").hidden=!eligible;
 const button=$("attendanceSave");button.disabled=!editable;
 for(const input of $("attendanceForm").querySelectorAll("input,textarea"))input.disabled=!editable;
 text("countEvents",S.demo?"—":S.attendance.length);
 for(const [id,key] of [["countAdults","adults"],["countChildren","children"],["countVisitors","visitors"]]){
   text(id,S.demo?"—":S.attendance.reduce((sum,row)=>sum+Number(row[key]||0),0).toLocaleString("pt-PT"));
 }
 const table=$("attendanceBody");table.replaceChildren();
 if(!S.attendance.length){
   const tr=document.createElement("tr"),td=document.createElement("td");
   td.colSpan=6;td.textContent=S.demo?"Prévia — sem dados reais.":"Ainda não há contagens nesta igreja.";
   tr.appendChild(td);table.appendChild(tr);return;
 }
 for(const item of S.attendance){
   const tr=document.createElement("tr");
   for(const v of [dateDisplay(item.event_date),item.title,item.adults,item.children,item.visitors,item.volunteers]){
     const td=document.createElement("td");td.textContent=clean(v);tr.appendChild(td);
   }
   table.appendChild(tr);
 }
}
async function addAttendance(event){
 event.preventDefault();
 if(S.demo||!can("contagem","edit"))return;
 const date=trim("attendanceDate"),title=trim("attendanceTitle");
 const nums=["adults","children","visitors","volunteers"].map(id=>Number(trim(id)));
 if(!date||date>timeLocal()||title.length<2||nums.some(v=>!Number.isInteger(v)||v<0||v>100000)){
   report("attendanceMessage","Verifique a data, o nome e os valores inteiros não negativos.",true);return;
 }
 const button=$("attendanceSave");button.disabled=true;
 try{
   safeResult(await S.api.from("cnx_attendance_events").insert({
     organization_id:activeOrg(),event_date:date,title,adults:nums[0],children:nums[1],visitors:nums[2],volunteers:nums[3],
     notes:trim("attendanceNotes"),created_by:S.user.id
   }));
   report("attendanceMessage","Contagem guardada para esta igreja.");
   $("attendanceForm").reset();$("attendanceDate").value=timeLocal();
   await loadOrgData();
 }catch(err){
   console.error("CultoNexo attendance:",err?.code||"unknown");
   report("attendanceMessage","Falha ao guardar. Confirme as permissões e os dados.",true);
 }finally{button.disabled=!can("contagem","edit");}
}
function renderTeam(){
 $("teamGate").hidden=isAdmin();
 $("teamContent").hidden=!isAdmin();
 if(!isAdmin())return;
 const root=$("teamMembers");root.replaceChildren();
 if(S.demo){
   root.textContent="Demonstração: equipa não cadastrada.";
   for(const el of $("inviteForm").querySelectorAll("input,select,button"))el.disabled=true;
   $("permissionEditor").textContent="Permissões de demonstração — não editáveis.";
   return;
 }
 if(!S.members.length){root.textContent="Não há utilizadores visíveis.";return;}
 for(const m of S.members){
   const row=document.createElement("div");row.className="member-row";
   const info=document.createElement("div");
   const title=document.createElement("strong");title.textContent=m.user_id===S.user.id?"A sua conta":"Utilizador "+m.user_id.slice(0,8);
   const meta=document.createElement("small");meta.textContent=ROLES[m.role]||m.role;
   info.append(title,meta);
   const pill=document.createElement("span");pill.className="pill";pill.textContent=m.active?"Ativo":"Inativo";
   row.append(info,pill);root.appendChild(row);
 }
 const options=$("inviteModule");options.replaceChildren();
 const empty=document.createElement("option");empty.value="";empty.textContent="Sem acesso inicial";options.appendChild(empty);
 for(const mod of modules.filter(x=>license(x.code))){
   const opt=document.createElement("option");opt.value=mod.code;opt.textContent=mod.title;options.appendChild(opt);
 }
 $("inviteForm").querySelector("button").disabled=S.demo;
 for(const el of $("inviteForm").querySelectorAll("input,select"))el.disabled=S.demo;
 $("inviteRole").querySelector('option[value="admin"]').disabled=S.selected.role!=="owner";
 renderPermissions();
}
function renderPermissions(){
 const root=$("permissionEditor");root.replaceChildren();
 if(S.demo||!isAdmin()){root.textContent="Sem alterações disponíveis nesta pré-visualização.";return;}
 const eligible=modules.filter(m=>license(m.code));
 if(!eligible.length){root.textContent="Nenhum módulo está ativado para esta igreja.";return;}
 for(const m of S.members){
   const row=document.createElement("div");row.className="grant-entry";
   const header=document.createElement("strong");
   header.textContent=(m.user_id===S.user.id?"A sua conta":"Utilizador "+m.user_id.slice(0,8))+" · "+(ROLES[m.role]||m.role);
   row.appendChild(header);
   const grid=document.createElement("div");grid.className="grant-grid";
   for(const mod of eligible){
     const label=document.createElement("label");label.textContent=mod.title;label.className="small-muted";
     const select=document.createElement("select");
     select.setAttribute("aria-label","Permissão de "+mod.title+" para "+m.user_id.slice(0,8));
     for(const [value,name] of [["","Sem acesso"],["view","Consultar"],["edit","Registar/editar"],["manage","Gerir"]]){
       const opt=document.createElement("option");opt.value=value;opt.textContent=name;select.appendChild(opt);
     }
     select.value=S.grants.find(x=>x.user_id===m.user_id&&x.module_code===mod.code)?.access_level||"";
     select.addEventListener("change",()=>savePermission(m.user_id,mod.code,select));
     label.appendChild(select);grid.appendChild(label);
   }
   row.appendChild(grid);root.appendChild(row);
 }
}
async function savePermission(userId,modCode,select){
 if(S.demo||!isAdmin())return;
 const level=select.value;
 if(!window.confirm("Guardar esta alteração de permissões?")){await loadOrgData();return;}
 select.disabled=true;
 try{
   if(level){
     safeResult(await S.api.from("cnx_member_modules").upsert({
       organization_id:activeOrg(),user_id:userId,module_code:modCode,access_level:level
     },{onConflict:"organization_id,user_id,module_code"}));
   }else{
     safeResult(await S.api.from("cnx_member_modules").delete()
       .eq("organization_id",activeOrg()).eq("user_id",userId).eq("module_code",modCode));
   }
   notify("Permissões atualizadas.");await loadOrgData();
 }catch(err){
   console.error("CultoNexo grant:",err?.code||"unknown");
   report("permissionsMessage","Não foi possível alterar a permissão.",true);
   await loadOrgData();
 }finally{select.disabled=false;}
}
async function tokenForInvite(){
 const bytes=new Uint8Array(32);crypto.getRandomValues(bytes);
 const raw=btoa(String.fromCharCode(...bytes)).replace(/\+/g,"-").replace(/\//g,"_").replace(/=+$/g,"");
 const hashBytes=await crypto.subtle.digest("SHA-256",new TextEncoder().encode(raw));
 const hash=[...new Uint8Array(hashBytes)].map(b=>b.toString(16).padStart(2,"0")).join("");
 return {raw,hash};
}
async function createInvite(e){
 e.preventDefault();if(!isAdmin()||S.demo)return;
 const email=trim("inviteEmail").toLowerCase(),role=$("inviteRole").value,
   requested_module=$("inviteModule").value||null,requested_access=$("inviteLevel").value;
 if(!email||!["member","pastor","financeiro","admin"].includes(role))return;
 if(role==="admin"&&S.selected.role!=="owner")return;
 if(requested_module&&!license(requested_module)){report("inviteMessage","Módulo não ativo.",true);return;}
 try{
   const token=await tokenForInvite();
   safeResult(await S.api.from("cnx_invites").insert({
     organization_id:activeOrg(),email,token_hash:token.hash,invite_role:role,
     requested_module,requested_access,created_by:S.user.id
   }));
   const url=new URL(location.href);url.search="";url.hash="invite="+token.raw;
   $("inviteUrl").value=url.href;$("inviteOutput").hidden=false;
   report("inviteMessage","Convite criado. Partilhe a ligação de forma privada. O convite expira após sete dias.");
 }catch(err){
   console.error("CultoNexo invite:",err?.code||"unknown");
   report("inviteMessage","Não foi possível gerar convite. Confirme o email e as permissões.",true);
 }
}
async function saveOrganization(e){
 e.preventDefault();if(!isAdmin()||S.demo)return;
 const name=trim("orgNameInput");
 if(name.length<2||name.length>140)return;
 try{
   safeResult(await S.api.from("cnx_organizations").update({name}).eq("id",activeOrg()));
   S.selected.name=name;
   const org=S.organizations.find(o=>o.organization_id===activeOrg());if(org)org.name=name;
   prepareSelected();
   report("orgMessage","Nome atualizado.");
 }catch(err){
   report("orgMessage","Não foi possível alterar o nome desta igreja.",true);
 }
}
async function retryPending(){
 if(!S.api||!S.user)return;
 await loadOrganizations();
 if(S.organizations.length)await selectOrganization(S.organizations[0].organization_id);
 else await afterLoginNoOrg();
}
function bind(){
 $("openPreview").addEventListener("click",preview);
 $("leavePreview").addEventListener("click",leavePreview);
 $("loginForm").addEventListener("submit",authenticate);
 $("signupForm").addEventListener("submit",signUp);
 $("passwordForm").addEventListener("submit",newPassword);
 $("forgotButton").addEventListener("click",requestPassword);
 $("signupToggle").addEventListener("click",()=>{
   $("signupEmail").value=trim("loginEmail");
   showView("signupView");
 });
 $("backLogin").addEventListener("click",showWelcome);
 $("logoutButton").addEventListener("click",logout);
 $("pendingLogout").addEventListener("click",logout);
 $("pendingRefresh").addEventListener("click",retryPending);
 $("tryInvite").addEventListener("click",retryPending);
 $("orgSwitcher").addEventListener("change",e=>selectOrganization(e.target.value));
 for(const btn of document.querySelectorAll("[data-screen]"))btn.addEventListener("click",()=>setScreen(btn.dataset.screen));
 $("attendanceForm").addEventListener("submit",addAttendance);
 $("cafeProductForm").addEventListener("submit",addCafeProduct);
 $("cafeRefresh").addEventListener("click",()=>{loadCafe();cafeOps.load();cafeExtras.load();cafeQr.load();});
 cafeOps.bind();cafeExtras.bind();cafeQr.bind();
 $("attendanceRefresh").addEventListener("click",loadOrgData);
 $("inviteForm").addEventListener("submit",createInvite);
 $("copyInvite").addEventListener("click",async()=>{
   try{await navigator.clipboard.writeText($("inviteUrl").value);notify("Ligação de convite copiada.");}
   catch(_){$("inviteUrl").select();notify("Selecione e copie a ligação.");}
 });
 $("orgForm").addEventListener("submit",saveOrganization);
}
bind();
if("serviceWorker" in navigator && location.protocol==="https:"){
  window.addEventListener("load",()=>navigator.serviceWorker.register("./sw.js").catch(()=>{}));
}
initialize();