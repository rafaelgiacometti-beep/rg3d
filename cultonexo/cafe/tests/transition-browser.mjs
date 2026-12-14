// Real browser checks with synthetic legacy API. Never writes to production.
import {chromium} from "playwright";
import assert from "node:assert/strict";
const browser=await chromium.launch();
const context=await browser.newContext({serviceWorkers:"block"});
const page=await context.newPage();const errors=[];page.on("pageerror",e=>errors.push(String(e)));
const mock=`
export function createClient(){
 const data={products:[{id:"synthetic-food",name:"Produto teste",category:"food",price_cents:250,active:true,stock_qty:10,combo_eligible:true,icon:"🍞"}],cafe_combos:[],cafe_settings:{id:1,orders_open:true},staff_roles:null};
 return {from(t){const q={select(){return q},order(){return q},eq(){return q},single(){return q},maybeSingle(){return q},then(resolve,reject){return Promise.resolve({data:data[t]??[],error:null}).then(resolve,reject)}};return q;},auth:{getUser:async()=>({data:{user:null},error:null}),onAuthStateChange(){return {data:{subscription:{unsubscribe(){}}}}}},rpc:async(name)=>({data:name==="mx_catalog"||name==="get_cafe_ready_names_v1"?[]:null,error:null})};
}
`;
const base="http://127.0.0.1:8765/cultonexo/cafe/";
try {
 await context.route("https://esm.sh/**",r=>r.fulfill({contentType:"text/javascript",headers:{"access-control-allow-origin":"*"},body:mock}));
 await context.route(/^https?:\/\/(?!127\.0\.0\.1:8765\/|esm\.sh\/).*/,r=>r.abort());
 await page.goto(base+"#/cliente");
 await page.getByText("Produto teste",{exact:true}).first().waitFor({state:"visible"});
 assert.equal(await page.locator('a[href="../"]').first().innerText(),"CultoNexo");
 await page.goto(base+"#/caixa");await page.locator("#login").waitFor({state:"visible"});
 await page.goto(base+"#/cozinha");await page.locator("#login").waitFor({state:"visible"});
 await page.goto(base+"#/admin");await page.locator("#login").waitFor({state:"visible"});
 await page.goto(base+"marmitex.html#/marmitex");await page.locator(".mxt-header").waitFor({state:"visible"});
 await page.goto(base+"marmitex.html#/marmitex-caixa");await page.locator("#mx-login").waitFor({state:"visible"});
 await page.goto(base+"#/retirada");await page.locator(".pickup").waitFor({state:"visible"});
 assert.deepEqual(errors,[]);
 console.log("CAFE_TRANSITION_BROWSER_OK");
}finally{await browser.close();}
