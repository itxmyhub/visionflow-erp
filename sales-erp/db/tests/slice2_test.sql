-- =============================================================================
-- Sales module - slice 2 test (inquiry, quotation, order, approvals,
-- reservation). ROLLS BACK. Creates throw-away companies and users, runs the
-- real packages and triggers, prints PASS / FAIL lines and keeps nothing.
-- =============================================================================
declare
  l_co number; l_other number; l_br number; l_br2 number; l_wh number; l_wh_o number;
  l_cat number; l_svc_cat number; l_cust number; c_reg number; pl number;
  fg1 number; fg2 number; fg3 number; srv number;
  l_inq number; l_inq2 number; l_sq number; l_sq2 number; l_sq3 number;
  so1 number; so1b number; so2 number; so3 number; so4 number;
  l_n number; l_v number; l_s varchar2(4000); l_status varchar2(20);
  h  sm_sales_order_mast%rowtype;
  q  sm_sales_quotation_mast%rowtype;
  d  sm_sales_order_det%rowtype;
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

  function sq_status (p_id in number) return varchar2 is
    l varchar2(20);
  begin
    select status into l from sm_sales_quotation_mast where quotation_id = p_id;
    return l;
  end sq_status;

  function so_status (p_id in number) return varchar2 is
    l varchar2(20);
  begin
    select status into l from sm_sales_order_mast where order_id = p_id;
    return l;
  end so_status;

  function new_item (p_code in varchar2, p_cat in number, p_type in varchar2) return number is
    l number;
  begin
    insert into erp_items (company_id, item_code, item_name, category_id, uom_code, item_type, inspection_required)
    values (l_co, p_code, 'Test ' || p_code, p_cat, 'PCS', p_type, 'N') returning item_id into l;
    return l;
  end new_item;

  function new_order (p_item in number, p_qty in number, p_rate in number default null,
                      p_disc in number default 0) return number is
    l number;
  begin
    insert into sm_sales_order_mast (company_id, branch_id, order_date, customer_id, warehouse_id)
    values (l_co, l_br, trunc(sysdate), l_cust, l_wh) returning order_id into l;
    insert into sm_sales_order_det (order_id, item_id, qty, rate, disc_pct)
    values (l, p_item, p_qty, p_rate, p_disc);
    pkg_sales_order.recalc(l);
    return l;
  end new_order;

  function pending (p_id in number) return number is
    l number;
  begin
    select count(*) into l from erp_approval_requests
     where doc_id = p_id and doc_type in ('SO', 'SDISC', 'SCRED') and status = 'PENDING' and company_id = l_co;
    return l;
  end pending;
begin
  as_user('ZZ_TESTER');
  -- ------------------------------------------------------------------ set up
  l_co := erp_setup.create_company('ZZS', 'ZZ Sales Test Co', 'PKR', 'HO', 'Head Office', 'ZZ_TESTER');
  pkg_sales_setup.init_company(l_co);
  select branch_id into l_br from erp_branches where company_id = l_co;
  l_br2 := erp_setup.add_branch(l_co, 'B2', 'Second branch');
  select warehouse_id into l_wh from erp_warehouses where company_id = l_co and branch_id = l_br and rownum = 1;
  erp_setup.grant_role('ZZ_EXEC',  'SALES_EXEC',      l_co, l_br);
  erp_setup.grant_role('ZZ_MGR',   'SALES_MANAGER',   l_co, l_br);
  erp_setup.grant_role('ZZ_MGR2',  'SALES_MANAGER',   l_co, l_br2);
  erp_setup.grant_role('ZZ_FIN',   'FINANCE_MANAGER', l_co);
  erp_setup.grant_role('ZZ_STORE', 'STORE_KEEPER',    l_co, l_br);

  select category_id into l_cat from erp_item_categories where company_id = l_co and category_code = 'RM';
  select category_id into l_svc_cat from erp_item_categories where company_id = l_co and category_code = 'SERV';
  fg1 := new_item('ZZ-FG1', l_cat, 'STOCK');
  fg2 := new_item('ZZ-FG2', l_cat, 'STOCK');
  fg3 := new_item('ZZ-FG3', l_cat, 'STOCK');
  srv := new_item('ZZ-SRV', l_svc_cat, 'SERVICE');
  erp_stock.receive(l_co, l_br, l_wh, fg1, sysdate, 100, 6000, 'SO', -1, -1, 'ZZ-OPEN-1');
  erp_stock.receive(l_co, l_br, l_wh, fg2, sysdate, 10, 500, 'SO', -1, -2, 'ZZ-OPEN-2');

  select price_list_id into pl from sm_price_lists where company_id = l_co and list_code = 'STD';
  insert into sm_price_list_items (price_list_id, item_id, uom_code, rate) values (pl, fg1, 'PCS', 100);
  insert into sm_price_list_items (price_list_id, item_id, uom_code, rate) values (pl, fg2, 'PCS', 80);
  insert into sm_price_list_items (price_list_id, item_id, uom_code, rate) values (pl, srv, 'PCS', 500);
  update sm_sales_settings set default_max_discount_pct = 5 where company_id = l_co;
  select tax_category_id into c_reg from sm_tax_categories
   where company_id = l_co and applies_to = 'CUSTOMER' and category_code = 'REG';
  insert into sm_customers (company_id, customer_code, customer_name, currency_code, tax_category_id)
  values (l_co, 'ZZ-C1', 'ZZ Customer One', 'PKR', c_reg) returning customer_id into l_cust;
  insert into sm_customer_credit_limits (customer_id, valid_from, credit_limit)
  values (l_cust, trunc(sysdate) - 10, 100000);

  -- ------------------------------------------------------------------ inquiry
  as_user('ZZ_EXEC');
  insert into sm_sales_inquiry_mast (company_id, branch_id, prospect_name)
  values (l_co, l_br, 'ZZ Prospect') returning inquiry_id into l_inq2;
  insert into sm_sales_inquiry_det (inquiry_id, item_id, qty) values (l_inq2, fg1, 5);
  pkg_sales_inquiry.open_inquiry(l_inq2);
  expect_err('declare x number; begin x := pkg_sales_inquiry.create_quotation(' || l_inq2 || '); end;',
             'as a customer', 'a prospect cannot be quoted before registration');
  expect_err('begin pkg_sales_inquiry.mark_lost(' || l_inq2 || ', null); end;', 'why', 'a lost inquiry needs a reason');
  pkg_sales_inquiry.mark_lost(l_inq2, 'No budget');

  insert into sm_sales_inquiry_mast (company_id, branch_id, customer_id)
  values (l_co, l_br, l_cust) returning inquiry_id into l_inq;
  insert into sm_sales_inquiry_det (inquiry_id, item_id, qty) values (l_inq, fg1, 20);
  insert into sm_sales_inquiry_det (inquiry_id, item_id, qty) values (l_inq, fg2, 5);
  select count(*) into l_n from sm_sales_inquiry_mast
   where inquiry_id = l_inq and inquiry_no like 'INQ-HO-%' and status = 'DRAFT';
  chk(l_n = 1, 'inquiry is numbered and starts as draft');
  pkg_sales_inquiry.open_inquiry(l_inq);
  l_sq := pkg_sales_inquiry.create_quotation(l_inq);
  select count(*) into l_n from sm_sales_inquiry_mast where inquiry_id = l_inq and status = 'QUOTED';
  chk(l_n = 1, 'the inquiry is marked quoted');

  -- ---------------------------------------------------------------- quotation
  update sm_sales_quotation_mast set order_disc_type = 'PCT', order_disc_value = 3 where quotation_id = l_sq;
  pkg_sales_quotation.recalc(l_sq);
  select * into q from sm_sales_quotation_mast where quotation_id = l_sq;
  chk(q.quotation_no like 'SQ-HO-%' and q.revision_no = 0 and q.currency_code = 'PKR' and q.exch_rate = 1
      and q.tax_inclusive = 'N' and q.valid_until > q.quotation_date, 'header defaults are filled');
  chk(q.gross_amount = 2400 and q.order_disc_amount = 72 and q.net_amount = 2328
      and q.tax_amount = 419.04 and q.total_amount = 2747.04,
      'priced from the list with 3% order discount: total ' || q.total_amount);
  select count(*) into l_n from sm_sales_quotation_det
   where quotation_id = l_sq and price_source = 'DEFAULT_LIST' and order_disc_share in (60, 12);
  chk(l_n = 2, 'the order discount is spread over the lines by value');
  chk(pkg_sales_quotation.discount_breach(l_sq) is null, '3% is inside the 5% policy');

  pkg_sales_quotation.submit(l_sq);
  chk(sq_status(l_sq) = 'SUBMITTED', 'submitted quotation waits for approval');
  chk(pkg_sales_approval.pending_text('SQ', l_sq) = 'Sales Manager', 'waiting for the sales manager');
  expect_err('update sm_sales_quotation_det set qty = 1 where quotation_id = ' || l_sq,
             'can no longer be changed', 'lines of a submitted quotation are locked');
  expect_err('update sm_sales_quotation_mast set remarks = ''x'' where quotation_id = ' || l_sq,
             'can no longer be changed', 'and so is its header');
  expect_err('begin pkg_sales_approval.approve(''SQ'', ' || l_sq || '); end;',
             'cannot decide', 'the executive cannot approve');
  as_user('ZZ_MGR2');
  chk(pkg_sales_approval.can_act_yn('SQ', l_sq) = 'N', 'a manager of another branch cannot act');
  expect_err('begin pkg_sales_approval.approve(''SQ'', ' || l_sq || '); end;',
             'cannot decide', 'nor approve');
  as_user('ZZ_MGR');
  chk(pkg_sales_approval.can_act_yn('SQ', l_sq) = 'Y', 'the branch sales manager can act');
  pkg_sales_approval.approve('SQ', l_sq, 'ok');
  chk(sq_status(l_sq) = 'APPROVED', 'quotation approved');

  as_user('ZZ_EXEC');
  pkg_sales_quotation.mark_sent(l_sq);
  l_sq2 := pkg_sales_quotation.revise(l_sq, 'Customer asked for terms');
  select * into q from sm_sales_quotation_mast where quotation_id = l_sq2;
  chk(q.revision_no = 1 and q.status = 'DRAFT' and q.is_current = 'Y' and q.total_amount = 2747.04,
      'revision 1 is a draft copy with the same amounts');
  chk(sq_status(l_sq) = 'SUPERSEDED', 'revision 0 is superseded');
  select count(distinct quotation_no) into l_n from sm_sales_quotation_mast where quotation_id in (l_sq, l_sq2);
  chk(l_n = 1, 'both revisions keep one number');
  expect_err('declare x number; begin x := pkg_sales_quotation.revise(' || l_sq || ', ''x''); end;',
             'cannot be revised', 'an old revision cannot be revised again');
  pkg_sales_quotation.submit(l_sq2);
  as_user('ZZ_MGR');
  pkg_sales_approval.approve('SQ', l_sq2);
  as_user('ZZ_EXEC');
  expect_err('declare x number; begin x := pkg_sales_order.create_from_quotation(' || l_sq2 || '); end;',
             'accepted', 'no order before the customer accepts');
  pkg_sales_quotation.accept(l_sq2);

  l_sq3 := null;
  insert into sm_sales_quotation_mast (company_id, branch_id, customer_id)
  values (l_co, l_br, l_cust) returning quotation_id into l_sq3;
  insert into sm_sales_quotation_det (quotation_id, item_id, qty) values (l_sq3, fg1, 1);
  pkg_sales_quotation.submit(l_sq3);
  as_user('ZZ_MGR');
  pkg_sales_approval.approve('SQ', l_sq3);
  erp_util.api_begin;
  update sm_sales_quotation_mast set quotation_date = trunc(sysdate) - 40, valid_until = trunc(sysdate) - 1
   where quotation_id = l_sq3;
  erp_util.api_end;
  as_user('ZZ_EXEC');
  expect_err('begin pkg_sales_quotation.accept(' || l_sq3 || '); end;', 'expired', 'an expired quotation cannot be accepted');
  l_n := pkg_sales_quotation.expire_overdue(l_co);
  chk(l_n = 1 and sq_status(l_sq3) = 'EXPIRED', 'expiry marks it');

  -- ------------------------------------------------------- order from quotation
  as_user('ZZ_TESTER');
  update sm_price_list_items set rate = 110 where price_list_id = pl and item_id = fg1;
  as_user('ZZ_EXEC');
  so1 := pkg_sales_order.create_from_quotation(l_sq2);
  select * into h from sm_sales_order_mast where order_id = so1;
  chk(h.order_no like 'SO-HO-%' and h.total_amount = 2747.04 and h.warehouse_id = l_wh,
      'order keeps the quoted prices after the list changed: ' || h.total_amount);
  chk(sq_status(l_sq2) = 'CONVERTED', 'quotation is converted');
  expect_err('declare x number; begin x := pkg_sales_order.create_from_quotation(' || l_sq2 || '); end;',
             'accepted', 'one quotation gives one order');
  pkg_sales_order.submit(so1);
  select * into h from sm_sales_order_mast where order_id = so1;
  chk(h.status = 'SUBMITTED' and h.disc_approval_pct is null and h.credit_excess is null and pending(so1) = 1,
      'only the order approval is needed');
  as_user('ZZ_MGR');
  pkg_sales_approval.approve('SO', so1);
  chk(so_status(so1) = 'APPROVED', 'order approved');
  chk(pkg_stock_reservation.reserved_qty(l_wh, fg1) = 20 and pkg_stock_reservation.reserved_qty(l_wh, fg2) = 5,
      'stock is reserved on approval');
  chk(pkg_stock_reservation.available_qty(l_wh, fg1) = 80, 'available = on hand - reserved');

  -- ----------------------------------------------------- reserved stock is safe
  expect_err('declare x number; begin x := erp_stock.issue(' || l_co || ', ' || l_br || ', ' || l_wh || ', ' || fg1
             || ', sysdate, 90, ''RETURN_OUT'', ''PRTN'', -1, -11, ''ZZ''); end;',
             'reserved for sales orders', 'a purchase return cannot take reserved stock');
  savepoint free_issue;
  l_v := erp_stock.issue(l_co, l_br, l_wh, fg1, sysdate, 80, 'RETURN_OUT', 'PRTN', -1, -12, 'ZZ');
  chk(l_v = 4800, 'free stock can still be issued, at average cost');
  rollback to free_issue;

  -- -------------------------------------------- direct order: discount, shortage
  as_user('ZZ_EXEC');
  so2 := new_order(fg2, 20, null, 15);
  insert into sm_sales_order_det (order_id, item_id, qty) values (so2, srv, 1);
  pkg_sales_order.recalc(so2);
  select * into d from sm_sales_order_det where order_id = so2 and item_id = srv;
  chk(d.warehouse_id is null and d.rate = 500 and d.line_no = 2, 'a service line is priced and has no warehouse');
  chk(pkg_sales_order.discount_breach(so2) = 15, 'a 15% discount is outside policy');
  pkg_sales_order.submit(so2);
  select count(*) into l_n from erp_approval_requests
   where doc_id = so2 and company_id = l_co and doc_type = 'SDISC' and doc_amount = 15 and status = 'PENDING';
  chk(l_n = 1 and pending(so2) = 2, 'order and discount approvals are both requested');
  as_user('ZZ_MGR');
  pkg_sales_approval.approve('SO', so2);
  chk(so_status(so2) = 'APPROVED', 'one approval by the manager decides both');
  select * into d from sm_sales_order_det where order_id = so2 and item_id = fg2;
  chk(pkg_stock_reservation.line_reserved(d.order_det_id) = 5, 'only the free 5 units are reserved');
  select count(*) into l_n from sm_sales_document_history
   where doc_type = 'SO' and doc_id = so2 and event = 'RESERVED' and remarks like '%short 15';
  chk(l_n = 1, 'the shortfall of 15 is recorded');
  erp_stock.receive(l_co, l_br, l_wh, fg2, sysdate, 30, 1500, 'SO', -1, -3, 'ZZ-OPEN-3');
  as_user('ZZ_EXEC');
  expect_err('declare x varchar2(4000); begin x := pkg_stock_reservation.reserve_order(' || so2 || '); end;',
             'access denied', 'reserving by hand needs store keeper or manager');
  as_user('ZZ_STORE');
  l_s := pkg_stock_reservation.reserve_order(so2);
  chk(l_s is null and pkg_stock_reservation.line_reserved(d.order_det_id) = 20, 'the rest is reserved after the receipt');
  select count(*) into l_n from sm_stock_reservation where order_det_id = d.order_det_id;
  chk(l_n = 1, 'on the same reservation row');

  -- ------------------------------------------------- below cost, reject, resubmit
  as_user('ZZ_MGR');
  so3 := new_order(fg1, 1, 40);
  select * into d from sm_sales_order_det where order_id = so3;
  chk(d.price_source = 'MANUAL' and d.list_rate = 110, 'a typed rate is kept and marked manual');
  chk(pkg_sales_order.discount_breach(so3) > 60, 'a price far below the list needs approval');
  pkg_sales_order.submit(so3);
  expect_err('begin pkg_sales_approval.approve(''SO'', ' || so3 || '); end;',
             'your own submission', 'nobody approves their own order');
  as_user('ZZ_TESTER');
  expect_err('begin pkg_sales_approval.reject(''SO'', ' || so3 || ', null); end;',
             'reason', 'rejection needs a reason');
  pkg_sales_approval.reject('SO', so3, 'Price too low');
  chk(so_status(so3) = 'REJECTED' and pending(so3) = 0, 'one rejection closes every request');
  as_user('ZZ_EXEC');
  update sm_sales_order_det set rate = 110 where order_id = so3;
  pkg_sales_order.recalc(so3);
  chk(pkg_sales_order.discount_breach(so3) is null, 'at the list price nothing is left to approve but the order');
  pkg_sales_order.submit(so3);
  chk(so_status(so3) = 'SUBMITTED' and pending(so3) = 1, 'a rejected order can be corrected and resubmitted');
  pkg_sales_order.cancel(so3, 'Test');
  chk(so_status(so3) = 'CANCELLED' and pending(so3) = 0, 'cancelling withdraws the pending approval');

  -- ------------------------------------------------------- price with no rule
  so3 := new_order(fg3, 1, 70);
  chk(pkg_sales_order.discount_breach(so3) = 0, 'a typed price with no price rule needs the manager');
  as_user('ZZ_MGR');
  chk(pkg_sales_order.discount_breach(so3) is null, 'unless the manager enters it');
  as_user('ZZ_EXEC');
  so3 := new_order(fg3, 1);
  expect_err('begin pkg_sales_order.submit(' || so3 || '); end;', 'no price', 'an unpriced line cannot be submitted');

  -- ------------------------------------------------------------- credit limit
  so4 := new_order(fg1, 1000);
  l_v := pkg_sales_order.credit_excess(so4);
  chk(l_v = 2747.04 + 2194.80 + 129800 - 100000, 'credit excess counts approved open orders: ' || l_v);
  pkg_sales_order.submit(so4);
  chk(pending(so4) = 2 and pkg_sales_approval.pending_text('SO', so4) like '%Finance Manager (credit limit)%',
      'order and credit override approvals are requested');
  as_user('ZZ_MGR');
  pkg_sales_approval.approve('SO', so4);
  chk(so_status(so4) = 'SUBMITTED' and pending(so4) = 1 and pkg_sales_approval.can_act_yn('SO', so4) = 'N',
      'the manager cannot grant the credit override');
  as_user('ZZ_FIN');
  pkg_sales_approval.approve('SO', so4, 'Cheque received');
  chk(so_status(so4) = 'APPROVED', 'approved after the finance manager');
  chk(pkg_stock_reservation.available_qty(l_wh, fg1) = 0, 'reservation takes only what is free');
  select count(*) into l_n from sm_sales_order_approval where order_id = so4 and company_id = l_co and action = 'APPROVE';
  chk(l_n = 2, 'approval view shows both approvals');

  -- ----------------------------------------------------------- cancel / close
  as_user('ZZ_EXEC');
  expect_err('begin pkg_sales_order.cancel(' || so1 || ', ''x''); end;',
             'access denied', 'cancelling an approved order needs the manager');
  as_user('ZZ_MGR');
  pkg_sales_order.cancel(so1, 'Customer withdrew');
  select count(*) into l_n from sm_stock_reservation
   where order_id = so1 and reserved_qty - consumed_qty - released_qty > 0;
  chk(so_status(so1) = 'CANCELLED' and l_n = 0, 'cancel releases the reservation');
  chk(sq_status(l_sq2) = 'ACCEPTED', 'the quotation can be ordered again');
  so1b := pkg_sales_order.create_from_quotation(l_sq2);
  chk(so_status(so1b) = 'DRAFT', 'and is');
  pkg_sales_order.short_close(so4, 'Rest not needed');
  chk(so_status(so4) = 'CLOSED' and pkg_stock_reservation.reserved_qty(l_wh, fg1) = 0,
      'short close releases the rest');
  chk(pkg_sales_order.exposure(l_co, l_cust, null) = 2194.80, 'a closed, undelivered order no longer counts');

  -- ----------------------------------------------------------------- controls
  as_user('ZZ_TESTER');
  update sm_customers set is_blocked = 'Y', block_reason = 'Test hold' where customer_id = l_cust;
  as_user('ZZ_EXEC');
  expect_err('begin pkg_sales_order.submit(' || so1b || '); end;', 'is blocked', 'a blocked customer cannot be ordered for');
  as_user('ZZ_TESTER');
  update sm_customers set is_blocked = 'N', block_reason = null where customer_id = l_cust;
  l_other := erp_setup.create_company('ZZO', 'ZZ Other Co', 'PKR', 'HO', 'Head Office', 'ZZ_TESTER');
  select warehouse_id into l_wh_o from erp_warehouses where company_id = l_other and rownum = 1;
  expect_err('update sm_sales_order_mast set warehouse_id = ' || l_wh_o || ' where order_id = ' || so1b,
             'warehouse of this branch', 'another company''s warehouse is refused');
  as_user('ZZ_NOBODY');
  expect_err('insert into sm_sales_order_mast (company_id, branch_id, customer_id) values ('
             || l_co || ', ' || l_br || ', ' || l_cust || ')', 'access denied', 'a user without a sales role cannot enter orders');
  as_user('ZZ_TESTER');
  select count(*) into l_n from sm_sales_document_history where doc_type = 'SO' and doc_id = so1;
  chk(l_n >= 5, 'order timeline has ' || l_n || ' entries');
  expect_err('delete from sm_sales_document_history where company_id = ' || l_co,
             'cannot be changed', 'history cannot be deleted');
  select count(*) into l_n from sm_sales_audit_log where table_name = 'SM_SALES_ORDER_MAST' and pk_value = to_char(so1);
  chk(l_n > 0, 'changes are in the sales audit log');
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
