// Read-only live deployment checks. No login, orders, stock changes or payments.
import {chromium} from "playwright";
import assert from "node:assert/strict";
const root="https://rafaelgiacometti-beep.github.io/rg3d/cultonexo/";
const browser=await chromium.launch();
const context=await browser.newContext({serviceWorkers:"block"});
const page=await context.newPage();const failures=[];
page.on("pageerror",()=>failures.push("page_error"));
try{
 const res=await page.goto(root+"?verify=cafe-transition");
 assert.ok(res?.ok(),"portal HTTP");
 await page.locator("#cafeBtn").click();
 assert.equal(await page.locator('#cafeDialog a[href^="./cafe/"]').count(),6);
 const cafe=await page.goto(root+"cafe/#/cliente");
 assert.ok(cafe?.ok(),"Cafe HTTP");
 await page.locator(".main-header").waitFor({state:"visible",timeout:25000});
 assert.ok(await page.locator(".unit-card").count()>0,"real catalog contains active items");
 await page.locator('a[href="../"]').first().waitFor({state:"visible"});
 await page.goto(root+"cafe/#/caixa");
 await page.locator("#login").waitFor({state:"visible"});
 await page.goto(root+"cafe/#/cozinha");
 await page.locator("#login").waitFor({state:"visible"});
 await page.goto(root+"cafe/#/admin");
 await page.locator("#login").waitFor({state:"visible"});
 const mx=await page.goto(root+"cafe/marmitex.html#/marmitex");
 assert.ok(mx?.ok(),"Marmitex HTTP");
 await page.locator(".mxt-header").waitFor({state:"visible",timeout:25000});
 await page.goto(root+"cafe/marmitex.html#/marmitex-caixa");
 await page.locator("#mx-login").waitFor({state:"visible"});
 assert.deepEqual(failures,[]);
 console.log("LIVE_PUBLIC_CATALOG_AND_PROTECTED_ROUTES_OK");
}finally{await browser.close();}
