// Real Chromium with fully intercepted backend and CAPTCHA; no production traffic.
import {chromium} from "playwright";
import assert from "node:assert/strict";
const browser=await chromium.launch({headless:true});
const ctx=await browser.newContext({serviceWorkers:"block"});
const page=await ctx.newPage(),errors=[];
page.on("pageerror",e=>errors.push(String(e)));
const base="http://127.0.0.1:8765/cultonexo-saas/";
const endpoint="https://synthetic.supabase.co/functions/v1/cultonexo-cafe-public",token="a".repeat(64),pid="d1350000-0000-4000-8000-000000000021",rid="d1350000-0000-4000-8000-000000000099";
let enabled=true,calls=[],submits=0;
try{
 await ctx.route("**/config.js",r=>r.fulfill({contentType:"text/javascript",body:'export const CONFIG='+JSON.stringify({supabaseUrl:"https://synthetic.supabase.co",cafePublicEnabled:enabled,cafePublicEndpoint:endpoint,cafeTurnstileSiteKey:"test"})+';'}));
 await ctx.route("https://challenges.cloudflare.com/**",r=>r.fulfill({contentType:"text/javascript",body:'window.turnstile={ready:fn=>fn(),render:(sel,o)=>{window.__testChallenge=o;queueMicrotask(()=>o.callback("test-token"));return 1},reset:()=>queueMicrotask(()=>window.__testChallenge.callback("test-token-2"))};'}));
 await ctx.route(endpoint,async route=>{
  const req=route.request(),headers={"access-control-allow-origin":"http://127.0.0.1:8765","access-control-allow-methods":"POST, OPTIONS","access-control-allow-headers":"content-type","content-type":"application/json"};
  if(req.method()==="OPTIONS")return route.fulfill({status:204,headers});
  const body=req.postDataJSON();calls.push(body);
  if(body.action==="menu")return route.fulfill({status:200,headers,body:JSON.stringify({menu:{name:"Café Teste",products:[{id:pid,name:"Produto QR Teste",category:"food",price_cents:250,combo_eligible:false}],combos:[],weeks:[]}})});
  submits++;
  return route.fulfill({status:submits===1?503:202,headers,body:JSON.stringify(submits===1?{error:"retry"}:{request_id:rid,status:"pending_confirmation"})});
 });
 await page.goto(base+"public-cafe.html#qr="+token);
 await page.locator("#publicMenu").waitFor({state:"visible"});
 assert.equal(await page.locator("#publicTitle").innerText(),"Café Teste");
 assert.equal(new URL(page.url()).hash,"");
 await page.locator("#publicProduct").selectOption(pid);
 await page.locator("#publicQty").fill("2");
 await page.locator("#publicItemForm button").click();
 assert.match(await page.locator("#publicCart").innerText(),/2 × Produto QR Teste/);
 await page.locator("#publicName").fill("Teste");
 await page.locator("#publicSubmit").click();
 await page.waitForFunction(()=>document.querySelector("#publicStatus").textContent.includes("Repita o mesmo pedido"));
 await page.locator("#publicSubmit").click();
 await page.waitForFunction(()=>document.querySelector("#publicReceipt").textContent.includes("a aguardar confirmação"));
 const orders=calls.filter(x=>x.action==="submit");
 assert.equal(orders.length,2);assert.equal(orders[0].request_id,orders[1].request_id);
 assert.deepEqual(orders[1].items,[{kind:"unit",product_id:pid,quantity:2}]);
 assert.equal(orders[1].token,token);
 enabled=false;const before=calls.length;
 await page.goto(base+"public-cafe.html#qr="+token);
 await page.waitForFunction(()=>document.querySelector("#publicStatus").textContent.includes("Menu indisponível"));
 assert.equal(calls.length,before);
 assert.deepEqual(errors,[]);
 console.log("PUBLIC_QR_BROWSER_OK");
}finally{await browser.close();}
