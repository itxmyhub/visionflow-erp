-- =============================================================================
-- Production cycle test: its own throw-away company, ROLLS BACK everything.
-- BOM -> order -> issue -> part receipt -> final receipt -> cancel -> close,
-- reconciling stock and ledger. Results go to ERP_SCRIPT_LOG.
-- =============================================================================
declare
  l_co number; l_br number; l_wh number; l_cat number; l_fgc number;
  l_rm1 number; l_rm2 number; l_fg number; l_bom number; l_ord number;
  l_iss number; l_out1 number; l_out2 number; l_ord2 number; l_iss2 number;
  l_num number; l_num2 number; l_txt varchar2(400);
  l_pass pls_integer := 0; l_fail pls_integer := 0;
  l_log  varchar2(32767);
  l_html clob;

  procedure chk (p_ok in boolean, p_msg in varchar2) is
  begin
    if nvl(p_ok, false) then
      l_pass := l_pass + 1;
    else
      l_fail := l_fail + 1;
      l_log := l_log || 'FAIL ' || p_msg || chr(10);
    end if;
  end chk;

  procedure expect_err (p_block in varchar2, p_like in varchar2, p_msg in varchar2) is
  begin
    execute immediate p_block;
    chk(false, p_msg || ' (no error)');
  exception
    when others then
      erp_util.api_reset;
      erp_gl.reset;
      chk(instr(lower(sqlerrm), lower(p_like)) > 0, p_msg || ' -> ' || substr(sqlerrm, 1, 200));
  end expect_err;

  function stock (p_item in number, p_value in varchar2 default 'N') return number is
    l number;
  begin
    select nvl(sum(case when p_value = 'Y' then stock_value else qty_on_hand end), 0) into l
      from erp_item_stock where company_id = l_co and item_id = p_item;
    return l;
  end stock;

  function acc (p_code in varchar2) return number is  -- debit - credit
    l number;
  begin
    select nvl(sum(l.debit - l.credit), 0) into l
      from erp_gl_lines l join erp_gl_vouchers v on v.voucher_id = l.voucher_id
      join erp_gl_accounts a on a.account_id = l.account_id
     where v.company_id = l_co and a.account_code = p_code;
    return l;
  end acc;

  procedure say (p in varchar2) is
    pragma autonomous_transaction;
  begin
    insert into erp_script_log (line) values (substr(p, 1, 3900));
    commit;
  end say;
begin
  savepoint start_test;
  erp_util.set_user_override('ZZ_TESTER');
  l_co := erp_setup.create_company('ZZP', 'ZZ Production Test Co', 'PKR', 'HO', 'Head Office', 'ZZ_TESTER');
  pkg_production.install_company(l_co);
  select branch_id into l_br from erp_branches where company_id = l_co;
  select warehouse_id into l_wh from erp_warehouses where company_id = l_co and wh_code = 'MAIN';
  select category_id into l_cat from erp_item_categories where company_id = l_co and category_code = 'RM';
  select category_id into l_fgc from erp_item_categories where company_id = l_co and category_code = 'FG';

  insert into erp_items (company_id, item_code, item_name, category_id, uom_code) values (l_co, 'ZZ-R1', 'Sheet', l_cat, 'KG') returning item_id into l_rm1;
  insert into erp_items (company_id, item_code, item_name, category_id, uom_code) values (l_co, 'ZZ-R2', 'Bearing', l_cat, 'PCS') returning item_id into l_rm2;
  insert into erp_items (company_id, item_code, item_name, category_id, uom_code) values (l_co, 'ZZ-FG', 'Wheel', l_fgc, 'PCS') returning item_id into l_fg;
  erp_stock.receive(l_co, l_br, l_wh, l_rm1, trunc(sysdate), 100, 10000, 'PREV', 0, -1, 'ZZ-OPEN');
  erp_stock.receive(l_co, l_br, l_wh, l_rm2, trunc(sysdate), 50, 2500, 'PREV', 0, -2, 'ZZ-OPEN');

  -- bill of materials: 10 wheels need 20 KG sheet (5% scrap) and 10 bearings
  insert into pm_bom (company_id, branch_id, item_id, output_qty, labour_cost, overhead_cost)
  values (l_co, l_br, l_fg, 10, 300, 200) returning bom_id into l_bom;
  expect_err('begin pkg_production.bom_activate(' || l_bom || '); end;', 'at least one component', 'empty BOM cannot be activated');
  insert into pm_bom_line (bom_id, item_id, qty, scrap_pct) values (l_bom, l_rm1, 20, 5);
  insert into pm_bom_line (bom_id, item_id, qty) values (l_bom, l_rm2, 10);
  pkg_production.bom_activate(l_bom);
  select bom_no, status into l_txt, l_num from (select bom_no, case status when 'ACTIVE' then 1 else 0 end status from pm_bom where bom_id = l_bom);
  chk(l_num = 1 and l_txt like 'BOM-HO-%', 'BOM activated and numbered ' || l_txt);
  expect_err('begin update pm_bom_line set qty = 1 where bom_id = ' || l_bom || '; end;', 'can no longer be changed', 'active BOM lines are locked');

  -- order for 20 wheels
  l_ord := pkg_production.order_create(l_bom, 20, l_wh, l_wh);
  select sum(case item_id when l_rm1 then required_qty end), sum(case item_id when l_rm2 then required_qty end)
    into l_num, l_num2 from pm_order_material where order_id = l_ord;
  chk(l_num = 42 and l_num2 = 20, 'materials exploded with scrap: ' || l_num || ' / ' || l_num2);
  expect_err('declare n number; begin n := pkg_production.issue_create(' || l_ord || '); end;', 'release the order', 'no issue before release');
  pkg_production.order_release(l_ord);

  l_iss := pkg_production.issue_create(l_ord);
  pkg_production.txn_post(l_iss);
  chk(stock(l_rm1) = 58 and stock(l_rm2) = 30, 'material left stock: ' || stock(l_rm1) || ' / ' || stock(l_rm2));
  chk(pkg_production.wip_balance(l_ord) = 5200 and acc('1220') = 5200, 'WIP 5200 in books and order: ' || acc('1220'));
  expect_err('begin update pm_txn set remarks = ''x'' where txn_id = ' || l_iss || '; end;', 'can no longer be changed', 'posted issue is locked');
  expect_err('begin pkg_production.txn_post(' || l_iss || '); end;', 'only a draft', 'cannot post twice');
  expect_err('declare n number; begin n := pkg_production.issue_create(' || l_ord || '); end;', 'has been issued', 'nothing left to issue');

  -- part receipt 5 of 20: a quarter of WIP plus its labour and overhead
  l_out1 := pkg_production.output_create(l_ord, 5);
  pkg_production.txn_post(l_out1);
  chk(stock(l_fg) = 5 and stock(l_fg, 'Y') = 1300 + 150 + 100, 'part receipt value ' || stock(l_fg, 'Y'));
  chk(pkg_production.wip_balance(l_ord) = 3900, 'WIP after part receipt ' || pkg_production.wip_balance(l_ord));
  expect_err('begin pkg_production.txn_cancel(' || l_iss || ', ''x''); end;', 'cancel the finished goods receipt first', 'issue used by output cannot be cancelled');

  -- final receipt takes the rest
  l_out2 := pkg_production.output_create(l_ord);
  pkg_production.txn_post(l_out2);
  select status, qty_produced into l_txt, l_num from pm_order where order_id = l_ord;
  chk(l_txt = 'COMPLETED' and l_num = 20, 'order completed ' || l_txt || ' ' || l_num);
  chk(stock(l_fg) = 20 and stock(l_fg, 'Y') = 6200, 'finished stock value ' || stock(l_fg, 'Y'));
  chk(pkg_production.wip_balance(l_ord) = 0 and acc('1220') = 0, 'WIP is empty: ' || acc('1220'));
  chk(acc('1230') = 6200 and acc('5500') = -600 and acc('5510') = -400, 'ledger: FG, labour and overhead absorbed');
  select unit_cost into l_num from pm_order_status_v where order_id = l_ord;
  chk(l_num = 310, 'unit cost 310: ' || l_num);

  -- the four printouts render with the document number and their lines
  for d in (select 'BOM' k, l_bom id, bom_no no from pm_bom where bom_id = l_bom
            union all select 'PRD', l_ord, order_no from pm_order where order_id = l_ord
            union all select 'PMI', l_iss, txn_no from pm_txn where txn_id = l_iss
            union all select 'PFG', l_out2, txn_no from pm_txn where txn_id = l_out2) loop
    l_html := erp_print.document(d.k, d.id, l_co);
    chk(instr(l_html, d.no) > 0 and instr(l_html, 'xp-t') > 0 and instr(l_html, 'xp-sign') > 0, 'printout ' || d.k);
  end loop;
  -- cancel the final receipt, then the part receipt and the issue: everything returns
  pkg_production.txn_cancel(l_out2, 'test');
  chk(stock(l_fg) = 5 and pkg_production.wip_balance(l_ord) = 3900, 'receipt cancelled, WIP back ' || pkg_production.wip_balance(l_ord));
  pkg_production.txn_cancel(l_out1, 'test');
  pkg_production.txn_cancel(l_iss, 'test');
  chk(stock(l_rm1) = 100 and stock(l_rm1, 'Y') = 10000 and stock(l_rm2) = 50 and stock(l_fg) = 0, 'all stock returned at cost');
  chk(acc('1220') = 0 and acc('1230') = 0 and acc('5500') = 0 and acc('5510') = 0, 'all accounts back to zero');
  select status into l_txt from pm_order where order_id = l_ord;
  chk(l_txt = 'RELEASED', 'order back to released ' || l_txt);
  pkg_production.order_cancel(l_ord, 'test');

  -- close short: unused material in WIP is written off to variance
  l_ord2 := pkg_production.order_create(l_bom, 10, l_wh, l_wh);
  pkg_production.order_release(l_ord2);
  l_iss2 := pkg_production.issue_create(l_ord2);
  pkg_production.txn_post(l_iss2);
  select count(*) into l_num from pm_material_requirement_v where company_id = l_co and pending_qty = 0;
  chk(l_num = 2, 'requirement view shows nothing pending ' || l_num);
  pkg_production.order_close(l_ord2, 'test');
  chk(pkg_production.wip_balance(l_ord2) = 0 and acc('5520') = 2600 and acc('1220') = 0, 'variance written off ' || acc('5520'));
  expect_err('begin pkg_production.txn_cancel(' || l_iss2 || ', ''x''); end;', 'closed with a variance', 'closed order keeps its documents');

  -- the whole ledger still balances
  select sum(total_debit - total_credit) into l_num from erp_gl_vouchers where company_id = l_co;
  chk(l_num = 0, 'vouchers balance');

  rollback to start_test;
  erp_util.set_user_override(null);
  say(l_log);
  say('statements production checks passed ' || l_pass || ' failed ' || l_fail);
exception
  when others then
    rollback to start_test;
    erp_util.api_reset;
    erp_util.set_user_override(null);
    say(l_log);
    say('FAILED crashed after ' || l_pass || ' checks: ' || substr(sqlerrm || ' ' || dbms_utility.format_error_backtrace, 1, 900));
end;
/
