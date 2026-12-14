// Public café endpoint. Never deploy before staging acceptance.
// No caller-controlled RPC names, prices, org IDs or privileged credentials.
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const capability=/^[a-f0-9]{64}$/;
class ClientError extends Error{constructor(status){super("Request rejected");this.status=status;}}
async function readJson(req){
 const max=24000;
 if(!req.body)throw new ClientError(400);
 const reader=req.body.getReader(),chunks=[];let size=0;
 try{while(true){const {done,value}=await reader.read();if(done)break;size+=value.byteLength;if(size>max){await reader.cancel();throw new ClientError(413);}chunks.push(value);}}
 finally{reader.releaseLock();}
 const buf=new Uint8Array(size);let offset=0;for(const x of chunks){buf.set(x,offset);offset+=x.length;}
 try{const x=JSON.parse(new TextDecoder("utf-8",{fatal:true}).decode(buf));if(!x||typeof x!=="object"||Array.isArray(x))throw Error();return x;}catch(_){throw new ClientError(400);}
}
function parseItems(x,channel){
 if(!Array.isArray(x)||x.length<1||x.length>20)throw new ClientError(400);
 return x.map(i=>{
  if(!i||typeof i!=="object"||!Number.isInteger(i.quantity)||i.quantity<1||i.quantity>20)throw new ClientError(400);
  const id=k=>{if(typeof i[k]!=="string"||!uuid.test(i[k]))throw new ClientError(400);return i[k];};
  if(channel==="marmitex")return {item_id:id("item_id"),quantity:i.quantity};
  if(i.kind==="combo")return {kind:"combo",combo_id:id("combo_id"),food_id:id("food_id"),drink_id:id("drink_id"),quantity:i.quantity};
  if(i.kind!==undefined&&i.kind!=="unit")throw new ClientError(400);
  return {kind:"unit",product_id:id("product_id"),quantity:i.quantity};
 });
}
export function createHandler(config,fetcher=fetch){
 const {enabled,origin,supabaseUrl,secretKey,turnstileSecret}=config;
 let valid=false,hostname="";
 try{const o=new URL(origin),s=new URL(supabaseUrl);hostname=o.hostname;valid=enabled===true&&o.protocol==="https:"&&o.origin===origin&&s.protocol==="https:"&&/^[a-z0-9-]+\.supabase\.co$/.test(s.hostname)&&s.origin===supabaseUrl&&typeof secretKey==="string"&&secretKey.startsWith("sb_secret_")&&!!turnstileSecret;}catch(_){}
 const reply=(status,data,cors=false)=>new Response(status===204?null:JSON.stringify(data),{status,headers:{
  "Content-Type":"application/json; charset=utf-8","Cache-Control":"no-store","X-Content-Type-Options":"nosniff","Referrer-Policy":"no-referrer","Vary":"Origin",
  ...(cors?{"Access-Control-Allow-Origin":origin,"Access-Control-Allow-Methods":"POST, OPTIONS","Access-Control-Allow-Headers":"content-type","Access-Control-Max-Age":"300"}:{})
 }});
 async function rpc(name,args){
  const res=await fetcher(supabaseUrl+"/rest/v1/rpc/"+name,{method:"POST",headers:{apikey:secretKey,"Content-Type":"application/json"},body:JSON.stringify(args),signal:AbortSignal.timeout(8000),redirect:"error"});
  if(!res.ok)throw new ClientError(res.status>=500?503:409);
  return res.json();
 }
 return async req=>{
  if(!valid)return reply(503,{error:"Serviço indisponível."});
  if(req.headers.get("Origin")!==origin)return reply(403,{error:"Acesso recusado."});
  if(req.method==="OPTIONS")return reply(204,null,true);
  if(req.method!=="POST")return reply(405,{error:"Método inválido."},true);
  if(!(req.headers.get("Content-Type")||"").toLowerCase().startsWith("application/json"))return reply(415,{error:"Formato inválido."},true);
  try{
   const body=await readJson(req);
   if(typeof body.token!=="string"||!capability.test(body.token))throw new ClientError(400);
   if(body.action==="menu"){
    const menu=await rpc("cnx_cafe_qr_menu",{p_token:body.token});
    return reply(200,{menu},true);
   }
   if(body.action!=="submit"||typeof body.request_id!=="string"||!uuid.test(body.request_id)||!["cafe","marmitex"].includes(body.channel)||typeof body.customer_name!=="string"||body.customer_name.trim().length<2||body.customer_name.trim().length>100)throw new ClientError(400);
   if(body.channel==="marmitex"?(typeof body.week_id!=="string"||!uuid.test(body.week_id)):body.week_id!=null)throw new ClientError(400);
   const items=parseItems(body.items,body.channel);
   if(typeof body.challenge!=="string"||body.challenge.length<1||body.challenge.length>2048)throw new ClientError(400);
   const challenge=await fetcher("https://challenges.cloudflare.com/turnstile/v0/siteverify",{method:"POST",headers:{"Content-Type":"application/x-www-form-urlencoded"},body:new URLSearchParams({secret:turnstileSecret,response:body.challenge}),signal:AbortSignal.timeout(8000),redirect:"error"});
   if(!challenge.ok)throw new ClientError(503);
   const v=await challenge.json();
   if(v.success!==true||v.hostname!==hostname||v.action!=="cafe_order")throw new ClientError(403);
   const id=await rpc("cnx_cafe_qr_submit",{p_token:body.token,p_request:body.request_id,p_channel:body.channel,p_week:body.week_id??null,p_name:body.customer_name.trim(),p_items:items});
   if(typeof id!=="string"||!uuid.test(id))throw new ClientError(503);
   return reply(202,{request_id:id,status:"pending_confirmation"},true);
  }catch(e){const status=e instanceof ClientError?e.status:503;return reply(status,{error:status===409?"Pedido ou menu indisponível. Confirme com o caixa.":status===503?"Serviço indisponível. Tente novamente.":"Não foi possível validar o pedido."},true);}
 };
}
