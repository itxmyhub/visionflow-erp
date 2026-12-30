-- =============================================================================
-- Sales module - slice 3 test (delivery challan, outward gate pass, stock
-- posting, GDNI, reversals). ROLLS BACK. Creates a throw-away company and
-- users, runs the real packages and triggers, prints PASS / FAIL lines and
-- keeps nothing.
-- =============================================================================
declare
  l_co number; l_br number; l_wh number; l_cat number; l_svc_cat number; l_cust number; c_reg number; pl number;
  fg1 number; fg2 number; srv number;
  so1 number; so2 number; so3 number; so4 number;
  dc1 number; dc2 number; dc3 number; dc4 number; dc5 number;
  gp1 number; gp2 number; gp3 number; gp4 number;
  l_n number; l_v number; l_w number;
  d  sm_sales_order_det%rowtype;
  c  sm_delivery_challan_mast%rowtype;
  l_pass number := 0;
  l_fail number := 0;

  procedure chk (p_ok in boolean, p_msg in varchar2) is
  begin
    if nvl(p_ok, false) then
      l_pass := l_pass + 1;
      dbms_output.put_line('PASS  ' || p_msg);
    else
      l_fail := l_fail + 1;
      dbms_output.put_line('FAIL  ' || p_msg);
    end if;
  end chk;

  procedure expect_err (p_sql in varchar2, p_like in varchar2, p_msg in varchar2) is
  begin
    savepoint before_expected_error;
    execute immediate p_sql;
    chk(false, p_msg || ' (no error was raised)');
    rollback to before_expected_error;
  exception
    when others then
      rollback to before_expected_error;
      chk(instr(lower(sqlerrm), lower(p_like)) > 0, p_msg || ' -> ' || substr(sqlerrm, 1, 150));
  end expect_err;

  procedure as_user (p_user in varchar2) is
  begin
    erp_util.set_user_override(p_user);
  end as_user;

  function new_item (p_code in varchar2, p_cat in number, p_type in varchar2) return number is
    l number;
  begin
    insert into erp_items (company_id, item_code, item_name, category_id, uom_code, item_type, inspection_required)
    values (l_co, p_code, 'Test ' || p_code, p_cat, 'PCS', p_type, 'N') returning item_id into l;
    return l;
  end new_item;

  -- an approved order of one or two items (and a service) at list prices
  function approved_order (p_item in number, p_qty in number,
                           p_item2 in number default null, p_qty2 in number default null,
                           p_service in number default null) return number is
    l number;
  begin
    as_user('ZZ_EXEC');
    insert into sm_sales_order_mast (company_id, branch_id, order_date, customer_id, warehouse_id)
    values (l_co, l_br, trunc(sysdate), l_cust, l_wh) returning order_id into l;
    insert into sm_sales_order_det (order_id, item_id, qty) values (l, p_item, p_qty);
    if p_item2 is not null then
      insert into sm_sales_order_det (order_id, item_id, qty) values (l, p_item2, p_qty2);
    end if;
    if p_service is not null then
      insert into sm_sales_order_det (order_id, item_id, qty) values (l, p_service, 1);
    end if;
    pkg_sales_order.submit(l);
    as_user('ZZ_MGR');
    pkg_sales_approval.approve('SO', l);
    return l;
  end approved_order;

  function so_status (p_id in number) return varchar2 is
    l varchar2(20);
  begin
    select status into l from sm_sales_order_mast where order_id = p_id;
    return l;
  end so_status;

  function line (p_order in number, p_item in number) return sm_sales_order_det%rowtype is
    l sm_sales_order_det%rowtype;
  begin
    select * into l from sm_sales_order_det where order_id = p_order and item_id = p_item;
    return l;
  end line;

  function challan (p_id in number) return sm_delivery_challan_mast%rowtype is
    l sm_delivery_challan_mast%rowtype;
  begin
    select * into l from sm_delivery_challan_mast where challan_id = p_id;
    return l;
  end challan;

  function stock_value (p_item in number) return number is
    l number;
  begin
    select stock_value into l from erp_item_stock where warehouse_id = l_wh and item_id = p_item;
    return l;
  end stock_value;

  -- net debit of one account key over every voucher of the test company
  function balance (p_key in varchar2) return number is
    l number;
  begin
    select nvl(sum(g.debit - g.credit), 0) into l
      from erp_gl_lines g join erp_gl_vouchers v on v.voucher_id = g.voucher_id
     where v.company_id = l_co and g.account_id = erp_util.account_for(l_co, p_key);
    return l;
  end balance;
begin
  as_user('ZZ_TESTER');
  -- ------------------------------------------------------------------ set up
  l_co := erp_setup.create_company('ZZS', 'ZZ Sales Test Co', 'PKR', 'HO', 'Head Office', 'ZZ_TESTER');
  pkg_sales_setup.init_company(l_co);
  select branch_id into l_br from erp_branches where company_id = l_co;
  select warehouse_id into l_wh from erp_warehouses where company_id = l_co and branch_id = l_br and rownum = 1;
  erp_setup.grant_role('ZZ_EXEC',  'SALES_EXEC',    l_co, l_br);
  erp_setup.grant_role('ZZ_MGR',   'SALES_MANAGER', l_co, l_br);
  erp_setup.grant_role('ZZ_STORE', 'STORE_KEEPER',  l_co, l_br);
  erp_setup.grant_role('ZZ_GATE',  'GATE_KEEPER',   l_co, l_br);

  select category_id into l_cat from erp_item_categories where company_id = l_co and category_code = 'RM';
  select category_id into l_svc_cat from erp_item_categories where company_id = l_co and category_code = 'SERV';
  fg1 := new_item('ZZ-FG1', l_cat, 'STOCK');
  fg2 := new_item('ZZ-FG2', l_cat, 'STOCK');
  srv := new_item('ZZ-SRV', l_svc_cat, 'SERVICE');
  erp_stock.receive(l_co, l_br, l_wh, fg1, sysdate, 100, 6000, 'SO', -1, -1, 'ZZ-OPEN-1');
  erp_stock.receive(l_co, l_br, l_wh, fg2, sysdate, 10, 500, 'SO', -1, -2, 'ZZ-OPEN-2');

  select price_list_id into pl from sm_price_lists where company_id = l_co and list_code = 'STD';
  insert into sm_price_list_items (price_list_id, item_id, uom_code, rate) values (pl, fg1, 'PCS', 100);
  insert into sm_price_list_items (price_list_id, item_id, uom_code, rate) values (pl, fg2, 'PCS', 80);
  insert into sm_price_list_items (price_list_id, item_id, uom_code, rate) values (pl, srv, 'PCS', 500);
  select tax_category_id into c_reg from sm_tax_categories
   where company_id = l_co and applies_to = 'CUSTOMER' and category_code = 'REG';
  insert into sm_customers (company_id, customer_code, customer_name, currency_code, tax_category_id)
  values (l_co, 'ZZ-C1', 'ZZ Customer One', 'PKR', c_reg) returning customer_id into l_cust;
  insert into sm_customer_credit_limits (customer_id, valid_from, credit_limit)
  values (l_cust, trunc(sysdate) - 10, 100000);

  -- ------------------------------------------------------------ the challan
  so1 := approved_order(fg1, 20, fg2, 5, srv);
  as_user('ZZ_EXEC');
  expect_err('declare x number; begin x := pkg_delivery_challan.create_from_order(' || so1 || '); end;',
             'access denied', 'a sales executive cannot make a challan');
  as_user('ZZ_STORE');
  dc1 := pkg_delivery_challan.create_from_order(so1);
  c := challan(dc1);
  select count(*), sum(qty) into l_n, l_v from sm_delivery_challan_det where challan_id = dc1;
  chk(c.challan_no like 'DC-HO-%' and c.status = 'DRAFT' and c.customer_id = l_cust and c.warehouse_id = l_wh
      and l_n = 2 and l_v = 25, 'challan is numbered and copies the open lines of the order');
  chk(line(so1, fg1).dc_qty = 20 and line(so1, fg2).dc_qty = 5, 'the order knows what is on a challan');
  expect_err('declare x number; begin x := pkg_delivery_challan.create_from_order(' || so1 || '); end;',
             'waiting to be delivered', 'the same goods cannot be put on a second challan');
  expect_err('update sm_delivery_challan_det set qty = 21 where challan_id = ' || dc1 || ' and item_id = ' || fg1,
             'left to deliver', 'a challan cannot exceed the order');

  update sm_delivery_challan_det set qty = 12 where challan_id = dc1 and item_id = fg1;
  chk(line(so1, fg1).dc_qty = 12, 'a partial quantity frees the rest of the order');
  dc2 := pkg_delivery_challan.create_from_order(so1);
  select count(*), sum(qty) into l_n, l_v from sm_delivery_challan_det where challan_id = dc2;
  chk(l_n = 1 and l_v = 8, 'the second challan takes only the 8 left');

  as_user('ZZ_GATE');
  expect_err('declare x number; begin x := pkg_outward_gate_pass.create_for_challan(' || dc1 || '); end;',
             'must be posted', 'a draft challan cannot leave');
  as_user('ZZ_STORE');
  pkg_delivery_challan.post(dc1);
  c := challan(dc1);
  chk(c.status = 'POSTED' and c.stock_posted = 'N' and erp_stock.on_hand(l_wh, fg1) = 100
      and pkg_stock_reservation.reserved_qty(l_wh, fg1) = 20,
      'posting the challan keeps the stock reserved until the gate pass');
  expect_err('update sm_delivery_challan_det set qty = 1 where challan_id = ' || dc1,
             'can no longer be changed', 'lines of a posted challan are locked');

  -- ----------------------------------------------- reservation and challans
  pkg_delivery_challan.cancel(dc2, 'Not loading today');
  chk(challan(dc2).status = 'CANCELLED' and line(so1, fg1).dc_qty = 12, 'cancelling a draft gives the quantity back');
  pkg_stock_reservation.release_order(so1, 'Test');
  chk(pkg_stock_reservation.reserved_qty(l_wh, fg1) = 12 and pkg_stock_reservation.reserved_qty(l_wh, fg2) = 5,
      'releasing keeps what is on a posted challan');
  expect_err('begin pkg_stock_reservation.release_line(' || line(so1, fg1).order_det_id || '); end;',
             'no reserved stock to release', 'and says so for one line');
  declare
    l_short varchar2(4000);
  begin
    l_short := pkg_stock_reservation.reserve_order(so1);
    chk(l_short is null and pkg_stock_reservation.reserved_qty(l_wh, fg1) = 20, 'the rest can be reserved again');
  end;
  as_user('ZZ_MGR');
  expect_err('begin pkg_sales_order.short_close(' || so1 || ', ''x''); end;',
             'waiting to go out', 'an order with goods at the gate cannot be closed');
  expect_err('begin pkg_sales_order.cancel(' || so1 || ', ''x''); end;',
             'delivery challans', 'nor cancelled');

  -- ----------------------------------------------------------- the gate pass
  as_user('ZZ_STORE');
  expect_err('declare x number; begin x := pkg_outward_gate_pass.create_for_challan(' || dc1 || '); end;',
             'access denied', 'the store keeper cannot make a gate pass');
  as_user('ZZ_GATE');
  gp1 := pkg_outward_gate_pass.create_for_challan(dc1);
  chk(challan(dc1).gatepass_id = gp1, 'the challan is on the gate pass');
  expect_err('declare x number; begin x := pkg_outward_gate_pass.create_for_challan(' || dc1 || '); end;',
             'already on a gate pass', 'one challan, one gate pass');
  expect_err('begin pkg_outward_gate_pass.post(' || gp1 || '); end;', 'vehicle number', 'a vehicle is required');
  update sm_outward_gate_pass_mast set vehicle_no = 'leb-1234', driver_name = 'Test' where gatepass_id = gp1;
  pkg_outward_gate_pass.post(gp1);
  c := challan(dc1);
  chk(c.stock_posted = 'Y' and erp_stock.on_hand(l_wh, fg1) = 88 and erp_stock.on_hand(l_wh, fg2) = 5,
      'stock leaves when the gate pass is posted');
  chk(stock_value(fg1) = 5280 and stock_value(fg2) = 250, 'at weighted-average cost');
  select sum(cost_amount) into l_v from sm_delivery_challan_det where challan_id = dc1;
  chk(l_v = 970, 'the challan carries the cost: ' || l_v);
  chk(balance('GDNI') = 970 and balance('INVENTORY') = -970, 'debit goods delivered not invoiced, credit inventory');
  chk(line(so1, fg1).delivered_qty = 12 and so_status(so1) = 'PARTIAL', 'the order is partly delivered');
  chk(pkg_stock_reservation.reserved_qty(l_wh, fg1) = 8 and pkg_stock_reservation.reserved_qty(l_wh, fg2) = 0,
      'the reservation is used up by the delivery');

  as_user('ZZ_MGR');
  expect_err('begin pkg_delivery_challan.cancel(' || dc1 || ', ''x''); end;',
             'on a gate pass', 'a challan on a gate pass cannot be cancelled');
  as_user('ZZ_GATE');
  expect_err('begin pkg_outward_gate_pass.cancel(' || gp1 || ', ''x''); end;',
             'access denied', 'reversing a posted gate pass needs the manager');
  as_user('ZZ_MGR');
  expect_err('begin pkg_outward_gate_pass.cancel(' || gp1 || ', null); end;', 'reason', 'and a reason');
  pkg_outward_gate_pass.cancel(gp1, 'Vehicle broke down');
  c := challan(dc1);
  chk(c.status = 'POSTED' and c.stock_posted = 'N' and c.gatepass_id is null
      and erp_stock.on_hand(l_wh, fg1) = 100 and stock_value(fg1) = 6000 and stock_value(fg2) = 500,
      'cancelling the gate pass puts the stock back at its cost');
  chk(balance('GDNI') = 0 and balance('INVENTORY') = 0, 'with a contra voucher');
  chk(line(so1, fg1).delivered_qty = 0 and so_status(so1) = 'APPROVED'
      and pkg_stock_reservation.reserved_qty(l_wh, fg1) = 20 and pkg_stock_reservation.reserved_qty(l_wh, fg2) = 5,
      'and the order is reserved again');

  -- --------------------------------------------------------- out a second time
  as_user('ZZ_GATE');
  gp2 := pkg_outward_gate_pass.create_for_challan(dc1);
  update sm_outward_gate_pass_mast set vehicle_no = 'LEB-9999' where gatepass_id = gp2;
  pkg_outward_gate_pass.post(gp2);
  chk(erp_stock.on_hand(l_wh, fg1) = 88 and balance('GDNI') = 970, 'the same challan can leave on a new gate pass');
  as_user('ZZ_STORE');
  dc3 := pkg_delivery_challan.create_from_order(so1);
  pkg_delivery_challan.post(dc3);
  as_user('ZZ_GATE');
  gp3 := pkg_outward_gate_pass.create_for_challan(dc3);
  update sm_outward_gate_pass_mast set vehicle_no = 'LEB-9999' where gatepass_id = gp3;
  pkg_outward_gate_pass.post(gp3);
  chk(so_status(so1) = 'DELIVERED' and erp_stock.on_hand(l_wh, fg1) = 80
      and pkg_stock_reservation.reserved_qty(l_wh, fg1) = 0, 'the last delivery completes the order');

  -- ------------------------------------------------------------- short stock
  so2 := approved_order(fg2, 20);
  chk(pkg_stock_reservation.reserved_qty(l_wh, fg2) = 5, 'only the 5 on hand are reserved');
  as_user('ZZ_STORE');
  dc4 := pkg_delivery_challan.create_from_order(so2);
  expect_err('begin pkg_delivery_challan.post(' || dc4 || '); end;', 'not enough free stock',
             'a challan cannot be posted for goods that are not there');
  update sm_delivery_challan_det set qty = 5 where challan_id = dc4;
  pkg_delivery_challan.post(dc4);
  chk(challan(dc4).status = 'POSTED', 'the quantity on hand can be delivered');

  -- --------------------------------------------------------------- controls
  so3 := approved_order(fg1, 10);
  as_user('ZZ_TESTER');
  update sm_customers set is_blocked = 'Y', block_reason = 'Test hold' where customer_id = l_cust;
  as_user('ZZ_STORE');
  dc5 := pkg_delivery_challan.create_from_order(so3);
  expect_err('begin pkg_delivery_challan.post(' || dc5 || '); end;', 'is blocked', 'no delivery to a blocked customer');
  as_user('ZZ_TESTER');
  update sm_customers set is_blocked = 'N', block_reason = null where customer_id = l_cust;
  update sm_customer_credit_limits set credit_limit = 100 where customer_id = l_cust;
  as_user('ZZ_STORE');
  expect_err('begin pkg_delivery_challan.post(' || dc5 || '); end;', 'credit limit', 'the credit limit is checked again');
  as_user('ZZ_TESTER');
  update sm_customer_credit_limits set credit_limit = 100000 where customer_id = l_cust;
  expect_err('begin pkg_delivery_challan.post_stock(' || dc4 || ', sysdate, null); end;',
             'through the challan or gate pass only', 'stock cannot be posted directly');
  as_user('ZZ_NOBODY');
  expect_err('insert into sm_delivery_challan_mast (order_id) values (' || so3 || ')', 'access denied',
             'a user without the role cannot enter a challan');

  -- ------------------------------------------- company setting: post at challan
  as_user('ZZ_TESTER');
  update sm_sales_settings set stock_post_event = 'DC' where company_id = l_co;
  as_user('ZZ_STORE');
  l_v := erp_stock.on_hand(l_wh, fg1);
  l_w := balance('GDNI');
  pkg_delivery_challan.post(dc5);
  chk(challan(dc5).stock_posted = 'Y' and erp_stock.on_hand(l_wh, fg1) = l_v - 10
      and so_status(so3) = 'DELIVERED' and balance('GDNI') = l_w + 600,
      'with the setting on the challan, stock leaves at challan posting');
  as_user('ZZ_GATE');
  gp4 := pkg_outward_gate_pass.create_for_challan(dc5);
  update sm_outward_gate_pass_mast set vehicle_no = 'LEB-1' where gatepass_id = gp4;
  pkg_outward_gate_pass.post(gp4);
  chk(erp_stock.on_hand(l_wh, fg1) = l_v - 10, 'the gate pass does not post it twice');
  as_user('ZZ_MGR');
  pkg_outward_gate_pass.cancel(gp4, 'Wrong vehicle');
  chk(challan(dc5).stock_posted = 'Y' and erp_stock.on_hand(l_wh, fg1) = l_v - 10,
      'cancelling that gate pass leaves the stock issued by the challan');
  pkg_delivery_challan.cancel(dc5, 'Customer refused the goods');
  chk(challan(dc5).status = 'CANCELLED' and erp_stock.on_hand(l_wh, fg1) = l_v and balance('GDNI') = l_w
      and so_status(so3) = 'APPROVED' and line(so3, fg1).dc_qty = 0
      and pkg_stock_reservation.line_reserved(line(so3, fg1).order_det_id) = 10,
      'cancelling a posted challan returns the stock and reopens the order');

  -- --------------------------------------------------------------- integrity
  as_user('ZZ_TESTER');
  select sum(total_debit) - sum(total_credit) into l_n from erp_gl_vouchers where company_id = l_co;
  chk(l_n = 0, 'every voucher balances');
  select nvl(sum(cost_amount), 0) into l_v from sm_delivery_posting where company_id = l_co and is_reversed = 'N';
  chk(balance('GDNI') = l_v and balance('INVENTORY') = -l_v, 'the ledger equals the live delivery postings: ' || l_v);
  select sum(stock_value) into l_w from erp_item_stock where company_id = l_co;
  chk(l_w = 6500 - l_v, 'and the stock value fell by the same amount');
  select count(*) into l_n from sm_sales_order_det d
    join sm_sales_order_mast h on h.order_id = d.order_id
   where h.company_id = l_co
     and d.dc_qty <> (select nvl(sum(x.qty), 0) from sm_delivery_challan_det x
                        join sm_delivery_challan_mast m on m.challan_id = x.challan_id
                       where x.order_det_id = d.order_det_id and m.status <> 'CANCELLED');
  chk(l_n = 0, 'order challan quantities match the challans');
  select count(*) into l_n from sm_sales_document_history where doc_type = 'SDC' and doc_id = dc1;
  chk(l_n >= 4, 'the challan timeline has ' || l_n || ' entries');
  chk(not erp_util.in_api, 'API mode is off at the end');

  dbms_output.put_line('----- ' || l_pass || ' passed, ' || l_fail || ' failed -----');
  erp_util.set_user_override(null);
  rollback;
exception
  when others then
    dbms_output.put_line('ABORTED after ' || l_pass || ' passed: ' || sqlerrm || ' ' || dbms_utility.format_error_backtrace);
    erp_util.set_user_override(null);
    erp_util.api_reset;
    rollback;
end;
/
