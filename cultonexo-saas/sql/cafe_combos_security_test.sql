-- Disposable staging only. Synthetic rows, rolled back.
begin;
insert into auth.users(id,aud,role,email,email_confirmed_at) values
 ('d1280000-0000-4000-8000-000000000001','authenticated','authenticated','cafe-combo-admin@example.invalid',now());
insert into public.cnx_organizations(id,slug,name) values
 ('d1280000-0000-4000-8000-000000000011','rss-combo-a','Test A'),
 ('d1280000-0000-4000-8000-000000000012','rss-combo-b','Test B');
insert into public.cnx_memberships(organization_id,user_id,role) values
 ('d1280000-0000-4000-8000-000000000011','d1280000-0000-4000-8000-000000000001','admin');
insert into public.cnx_org_modules(organization_id,module_code,enabled) values
 ('d1280000-0000-4000-8000-000000000011','cafe',true),
 ('d1280000-0000-4000-8000-000000000012','cafe',true);
insert into public.cnx_member_modules(organization_id,user_id,module_code,access_level) values
 ('d1280000-0000-4000-8000-000000000011','d1280000-0000-4000-8000-000000000001','cafe','manage');
insert into public.cnx_cafe_products(organization_id,id,name,category,price_cents,active,stock_tracked,combo_eligible) values
 ('d1280000-0000-4000-8000-000000000011','d1280000-0000-4000-8000-000000000021','Food','food',200,true,true,true),
 ('d1280000-0000-4000-8000-000000000011','d1280000-0000-4000-8000-000000000022','Drink','drink',null,true,false,true),
 ('d1280000-0000-4000-8000-000000000012','d1280000-0000-4000-8000-000000000023','Other drink','drink',100,true,false,true);
insert into public.cnx_cafe_combos(organization_id,id,name,price_cents,active,stock_qty) values
 ('d1280000-0000-4000-8000-000000000011','d1280000-0000-4000-8000-000000000031','Combo',300,true,2);
set local role authenticated;
select set_config('request.jwt.claim.sub','d1280000-0000-4000-8000-000000000001',true);
do $test$
declare a uuid:='d1280000-0000-4000-8000-000000000011'; f uuid:='d1280000-0000-4000-8000-000000000021'; d uuid:='d1280000-0000-4000-8000-000000000022'; c uuid:='d1280000-0000-4000-8000-000000000031'; req uuid:=gen_random_uuid(); o uuid; unit_line jsonb; combo_line jsonb;
begin
 perform public.cnx_cafe_adjust_stock(a,f,10,'Initial stock',gen_random_uuid());
 begin perform public.cnx_cafe_adjust_stock(a,d,1,'Forbidden',gen_random_uuid());raise exception 'untracked stock write';exception when invalid_parameter_value then null;end;
 unit_line:=jsonb_build_object('kind','unit','product_id',f,'quantity',1,'unit_price_cents',1);
 combo_line:=jsonb_build_object('kind','combo','combo_id',c,'food_id',f,'drink_id',d,'quantity',2,'unit_price_cents',1);
 o:=public.cnx_cafe_register_order(a,req,jsonb_build_array(unit_line,combo_line));
 if public.cnx_cafe_register_order(a,req,jsonb_build_array(combo_line,unit_line))<>o then raise exception 'idempotency order';end if;
 if (select total_cents from public.cnx_cafe_orders where organization_id=a and id=o)<>800 then raise exception 'server price';end if;
 if (select quantity from public.cnx_cafe_stock where organization_id=a and product_id=f)<>7 then raise exception 'shared stock consumption';end if;
 if exists(select 1 from public.cnx_cafe_stock where organization_id=a and product_id=d) then raise exception 'untracked product decremented';end if;
 if (select stock_qty from public.cnx_cafe_combos where organization_id=a and id=c)<>0 then raise exception 'combo stock';end if;
 if (select quantity from public.cnx_cafe_order_combo_lines where organization_id=a and order_id=o)<>2 then raise exception 'combo lines';end if;
 begin perform public.cnx_cafe_register_order(a,gen_random_uuid(),jsonb_build_array(jsonb_build_object('product_id',d,'quantity',1)));raise exception 'combo-only product sold individually';exception when invalid_parameter_value then null;end;
 begin perform public.cnx_cafe_register_order(a,gen_random_uuid(),jsonb_build_array(combo_line||jsonb_build_object('drink_id','d1280000-0000-4000-8000-000000000023')));raise exception 'cross tenant combo ingredient';exception when invalid_parameter_value then null;end;
 begin perform public.cnx_cafe_register_order(a,gen_random_uuid(),jsonb_build_array(combo_line));raise exception 'negative combo stock';exception when invalid_parameter_value then null;end;
 if (select quantity from public.cnx_cafe_stock where organization_id=a and product_id=f)<>7 or (select count(*) from public.cnx_cafe_orders where organization_id=a)<>1 then raise exception 'partial order after rejected combo';end if;
 if has_function_privilege('authenticated','cnx_private.cafe_adjust_tracked_stock_internal(uuid,uuid,integer,text,uuid)','execute') then raise exception 'unprotected helper';end if;
end $test$;
reset role;
select 'cafe_combos_security_passed' as result;
rollback;
