import { createHandler } from "./handler.js";
let secretKey="";
try{const keys=JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS")||"{}");secretKey=keys[Deno.env.get("CAFE_SECRET_KEY_NAME")||"cafe-gateway"]||"";}catch(_){}
Deno.serve(createHandler({
 enabled:Deno.env.get("CAFE_PUBLIC_ENABLED")==="true",
 origin:Deno.env.get("CAFE_PUBLIC_ORIGIN")||"",
 supabaseUrl:Deno.env.get("SUPABASE_URL")||"",
 secretKey,
 turnstileSecret:Deno.env.get("CAFE_TURNSTILE_SECRET")||""
}));
