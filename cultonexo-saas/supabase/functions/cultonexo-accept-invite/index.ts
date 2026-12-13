// CultoNexo / Supabase Edge Function / cultonexo-accept-invite
// Must be deployed only in the dedicated CultoNexo Supabase project.
// Requires an authenticated, verified email and an invitation token with 256 bits entropy.
// Supabase's built-in JWT verification must remain enabled for this function.

import { createClient } from "npm:@supabase/supabase-js@2.95.0";

const siteUrl = Deno.env.get("SUPABASE_URL") ?? "";
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const allowList = (Deno.env.get("CULTONEXO_ALLOWED_ORIGINS") ?? "")
  .split(",").map((s) => s.trim()).filter(Boolean);

const response = (origin:string, status:number, payload:unknown) => {
  const headers:Record<string,string> = {
    "Content-Type":"application/json; charset=utf-8",
    "Cache-Control":"no-store", "Vary":"Origin",
    "Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods":"POST, OPTIONS"
  };
  if (allowList.includes(origin)) headers["Access-Control-Allow-Origin"] = origin;
  return new Response(JSON.stringify(payload),{status,headers});
};
Deno.serve(async(req:Request)=>{
  const origin=req.headers.get("origin")??"";
  if(!allowList.includes(origin))return response(origin,403,{ok:false,error:"Origem não autorizada"});
  if(req.method==="OPTIONS")return response(origin,200,{ok:true});
  if(req.method!=="POST")return response(origin,405,{ok:false,error:"Método inválido"});
  if(!siteUrl||!serviceKey)return response(origin,503,{ok:false,error:"Serviço não configurado"});
  const authorization=req.headers.get("authorization")??"";
  if(!authorization.startsWith("Bearer "))return response(origin,401,{ok:false,error:"Sessão necessária"});
  const bearer=authorization.slice(7).trim();
  if(!bearer||bearer.length>10000)return response(origin,401,{ok:false,error:"Sessão inválida"});
  let input;
  try{
    if(Number(req.headers.get("content-length")||"0")>2048)return response(origin,413,{ok:false,error:"Pedido demasiado grande"});
    input=await req.json();
  }catch(_){return response(origin,400,{ok:false,error:"Pedido inválido"});}
  const token=typeof input?.token==="string"?input.token:"";
  if(!/^[A-Za-z0-9_-]{43}$/.test(token))return response(origin,400,{ok:false,error:"Convite inválido"});
  try{
    const service=createClient(siteUrl,serviceKey,{
      auth:{autoRefreshToken:false,persistSession:false}
    });
    const {data:{user},error:userError}=await service.auth.getUser(bearer);
    if(userError||!user||!user.email_confirmed_at)
      return response(origin,401,{ok:false,error:"Confirme o seu email e entre novamente"});
    const bytes=await crypto.subtle.digest("SHA-256",new TextEncoder().encode(token));
    const hash=Array.from(new Uint8Array(bytes)).map(x=>x.toString(16).padStart(2,"0")).join("");
    const {data,error}=await service.rpc("cnx_accept_invite",{
      p_token_hash:hash,p_user:user.id
    });
    if(error){
      console.error("invite acceptance failed:",error.code||"db");
      return response(origin,400,{ok:false,error:"Convite expirado, já utilizado ou destinado a outro email"});
    }
    return response(origin,200,{ok:true,organization_id:data});
  }catch(_){
    return response(origin,500,{ok:false,error:"Não foi possível concluir o convite"});
  }
});