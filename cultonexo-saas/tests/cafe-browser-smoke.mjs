// Real Chromium UI test with entirely synthetic, intercepted backend responses.
// No Supabase credentials, production URLs, or real user data are used.
import { chromium } from "playwright";
import assert from "node:assert/strict";
const browser=await chromium.launch({headless:true});
const ctx=await browser.newContext({serviceWorkers:"block"});
const page=await ctx.newPage();
const errors=[];
page.on("pageerror",e=>errors.push(String(e)));
const base="http://127.0.0.1:8765/cultonexo-saas/";
const mock=`
export function createClient(){
 const user={id:"mock-user",email:"tester@example.invalid"};
 const A="mock-org-a",B="mock-org-b";
 const memberships=[{organization_id:A,user_id:user.id,role:"admin",active:true},{organization_id:B,user_id:user.id,role:"admin",active:true}];
 const orgs=[{id:A,slug:"mock-a",name:"Igreja A",status:"active"},{id:B,slug:"mock-b",name:"Igreja B",status:"active"}];
 const products=[{id:"item-a",organization_id:A,name:"Produto exclusivo A",category:"food",price_cents:250,active:true,stock_tracked:true,combo_eligible:true,sort_order:0},{id:"item-b",organization_id:B,name:"Produto exclusivo B",category:"food",price_cents:350,active:true,stock_tracked:true,combo_eligible:true,sort_order:0}];
 let orders=[];
 const db={cnx_memberships:memberships,cnx_organizations:orgs,cnx_org_modules:[{organization_id:A,module_code:"cafe",enabled:true},{organization_id:A,module_code:"financeiro",enabled:true},{organization_id:B,module_code:"cafe",enabled:false}],cnx_member_modules:[{organization_id:A,user_id:user.id,module_code:"cafe",access_level:"manage"},{organization_id:A,user_id:user.id,module_code:"financeiro",access_level:"manage"}],cnx_cafe_products:products,cnx_cafe_stock:[{organization_id:A,product_id:"item-a",quantity:20}],cnx_cafe_combos:[],cnx_cafe_staff_roles:[],cnx_mx_weeks:[],cnx_mx_items:[],cnx_attendance_events:[]};
 function from(table){
  let filters=[],op="read",payload;
  const q={select(){return q},eq(k,v){filters.push(r=>r[k]===v);return q},in(k,vs){filters.push(r=>vs.includes(r[k]));return q},order(){return q},limit(){return q},insert(v){op="insert";payload=v;return q},update(v){op="update";payload=v;return q},delete(){op="delete";return q},then(resolve,reject){
   try{let data=db[table]||[];if(op==="insert"){let x={id:"new-"+data.length,...payload};data.push(x);data=[x]}else{data=data.filter(r=>filters.every(f=>f(r)));if(op==="update")data.forEach(r=>Object.assign(r,payload));}return Promise.resolve({data,error:null}).then(resolve,reject)}catch(e){return Promise.reject(e).then(resolve,reject)}
  }};return q;
 }
 function rpc(name,p){
  if(name==="cnx_cafe_queue")return Promise.resolve({data:orders.filter(o=>p.p_role==="cashier"?o.status==="registered":["paid","preparing","ready"].includes(o.status)),error:null});
  if(name==="cnx_cafe_register_order"){const item=products.find(x=>x.id===p.p_items[0].product_id);const qty=p.p_items[0].quantity;const o={id:"mock-order-1",status:"registered",total_cents:item.price_cents*qty,items:[{name:item.name,quantity:qty}]};orders.push(o);return Promise.resolve({data:o.id,error:null});}
  if(name==="cnx_cafe_transition"){const o=orders.find(o=>o.id===p.p_order);o.status={pay:"paid",start:"preparing",ready:"ready",deliver:"delivered"}[p.p_action];return Promise.resolve({data:o.status,error:null});}
  if(name==="cnx_cafe_finance_summary")return Promise.resolve({data:{receipts:[{source:"cafe",origin:"native",cents:500,receipts:1}],legacy_expenses_cents:0,legacy_receipts_without_paid_at:0},error:null});
  if(name==="cnx_mx_queue")return Promise.resolve({data:[],error:null});
  return Promise.resolve({data:null,error:{message:"Unknown mock RPC"}});
 }
 return {from,rpc,auth:{onAuthStateChange(){},getUser:async()=>({data:{user},error:null}),signOut:async()=>({error:null})}};
}
`;
const click=selector=>page.locator(selector).click();
const visible=selector=>page.locator(selector).waitFor({state:"visible",timeout:10000});
const hidden=selector=>page.locator(selector).waitFor({state:"hidden",timeout:10000});
try {
 await ctx.route("**/config.js",r=>r.fulfill({contentType:"text/javascript",body:'export const CONFIG={supabaseUrl:"https://synthetic.supabase.co",supabasePublishableKey:"sb_publishable_test_only"};'}));
 await ctx.route("https://esm.sh/**",r=>r.fulfill({contentType:"text/javascript",headers:{"access-control-allow-origin":"*"},body:mock}));
 await ctx.route(/^https?:\/\/(?!127\.0\.0\.1:8765\/|esm\.sh\/).*/,r=>r.abort());
 await page.goto(base+"?demo=1");
 await visible("#dashboardView");
 await click('[data-screen="cafe"]');
 await visible("#cafeContent");
 assert.match(await page.locator("#cafeRows").innerText(),/Produto de exemplo/);
 await hidden("#cafeOperations");
 await hidden("#mxPanel");
 await page.locator("#orgSwitcher").selectOption("preview-a");
 await click('[data-screen="cafe"]');
 await hidden("#cafeContent");
 assert.equal(await page.locator("#cafeRows").innerText(),"");
 await page.goto(base);
 await visible("#dashboardView");
 await page.waitForFunction(()=>document.querySelector("#statModules").textContent!=="0");
 await click('[data-screen="cafe"]');
 await visible("#cafeOperations");
 await visible("#mxPanel");
 assert.match(await page.locator("#cafeRows").innerText(),/Produto exclusivo A/);
 assert.doesNotMatch(await page.locator("#cafeRows").innerText(),/Produto exclusivo B/);
 await page.locator("#cafeOrderProduct").selectOption("item-a");
 await page.locator("#cafeOrderQty").fill("2");
 await click("#cafeOrderItemForm button");
 assert.match(await page.locator("#cafeCartRows").innerText(),/Produto exclusivo A/);
 await click("#cafeSubmitOrder");
 await page.getByText("Pedido mock-order-1".slice(0,0)+"Pedido order-1",{exact:false}).count(); // queue labels are shortened; assert the action instead.
 const pay=page.getByRole("button",{name:"Confirmar valor recebido",exact:true});
 await pay.waitFor({state:"visible"});
 page.once("dialog",d=>d.accept());
 await pay.click();
 await page.getByRole("button",{name:"Iniciar preparação",exact:true}).click();
 await page.getByRole("button",{name:"Marcar pronto",exact:true}).click();
 await page.getByRole("button",{name:"Confirmar entrega",exact:true}).click();
 await page.waitForFunction(()=>document.querySelector("#cafeKitchenQueue").textContent.includes("Sem pedidos"));
 await page.locator("#orgSwitcher").selectOption("mock-org-b");
 await click('[data-screen="cafe"]');
 await hidden("#cafeContent");await hidden("#cafeOperations");await hidden("#mxPanel");
 assert.equal(await page.locator("#cafeRows").innerText(),"");
 assert.equal(await page.locator("#cafeCartRows").innerText(),"");
 assert.equal(await page.locator("#cafeCashierQueue").innerText(),"");
 await click("#logoutButton");
 await visible("#welcomeView");
 assert.deepEqual(errors,[]);
 console.log("BROWSER_OK: demo, synthetic login, cashier, kitchen, tenant switching and logout");
}finally{await browser.close();}
