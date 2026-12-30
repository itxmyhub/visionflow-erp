-- =============================================================================
-- Sales module - slice 1 test (masters, pricing, discount, tax). ROLLS BACK.
-- Creates a throw-away company, runs the real packages and triggers against
-- it, prints PASS / FAIL lines and keeps nothing.
-- =============================================================================
declare
  l_co     number; l_other number; l_cat number; l_n number; l_n2 number;
  l_cust   number; l_cust2 number;
  c_reg    number; c_unreg number; c_exempt number; i_std number;
  l_item   number; l_item2 number; l_item_cat number;
  pl_std   number; pl_cat number; pl_grp number; pl_cust number;
  l_ccat   number; l_cgrp number; l_fur number;
  l_rate   number; l_incl varchar2(1); l_src varchar2(30);
  l_tax    number; l_pct number; l_ftax number; l_fpct number;
  g number; d number; n number; t number; f number; tot number;
  l_bases  pkg_sales_pricing.t_amounts;
  l_share  pkg_sales_pricing.t_amounts;
  l_limit  number; l_days number;
  l_pass   number := 0;
  l_fail   number := 0;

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
    execute immediate p_sql;
    chk(false, p_msg || ' (no error was raised)');
  exception
    when others then
      chk(instr(lower(sqlerrm), lower(p_like)) > 0, p_msg || ' -> ' || substr(sqlerrm, 1, 140));
  end expect_err;

  procedure price (p_qty in number, p_uom in varchar2 default null, p_date in date default sysdate) is
  begin
    pkg_sales_pricing.get_price(l_co, l_cust, l_item, p_uom, p_qty, p_date, null, null, l_rate, l_incl, l_src);
  end price;
begin
  erp_util.set_user_override('ZZ_TESTER');
  l_co := erp_setup.create_company('ZZS', 'ZZ Sales Test Co', 'PKR', 'HO', 'Head Office', 'ZZ_TESTER');

  -- ------------------------------------------------------------------ setup
  pkg_sales_setup.init_company(l_co);
  select count(*) into l_n from erp_account_setup where company_id = l_co;
  chk(l_n = 30, 'posting keys: 11 purchase + 19 sales = ' || l_n);
  select count(*) into l_n from erp_taxes where company_id = l_co and tax_type = 'SALES';
  chk(l_n = 2, 'two sales tax codes created');
  select count(*) into l_n from sm_tax_rules where company_id = l_co;
  chk(l_n = 6, 'six tax rules created');
  select count(*) into l_n from erp_gl_accounts where company_id = l_co;
  pkg_sales_setup.init_company(l_co);
  select count(*) into l_n2 from erp_gl_accounts where company_id = l_co;
  chk(l_n2 = l_n, 'running setup again adds no accounts');
  chk(not erp_util.in_api, 'setup leaves API mode off');

  -- ---------------------------------------------------------------- masters
  select tax_category_id into c_reg from sm_tax_categories where company_id = l_co and applies_to = 'CUSTOMER' and category_code = 'REG';
  select tax_category_id into c_unreg from sm_tax_categories where company_id = l_co and applies_to = 'CUSTOMER' and category_code = 'UNREG';
  select tax_category_id into c_exempt from sm_tax_categories where company_id = l_co and applies_to = 'CUSTOMER' and category_code = 'EXEMPT';
  select tax_category_id into i_std from sm_tax_categories where company_id = l_co and applies_to = 'ITEM' and category_code = 'STD';
  select category_id into l_item_cat from erp_item_categories where company_id = l_co and category_code = 'RM';

  insert into erp_items (company_id, item_code, item_name, category_id, uom_code, item_type, inspection_required)
  values (l_co, 'ZZ-FG1', 'Finished good one', l_item_cat, 'PCS', 'STOCK', 'N') returning item_id into l_item;
  insert into erp_items (company_id, item_code, item_name, category_id, uom_code, item_type, inspection_required)
  values (l_co, 'ZZ-FG2', 'Finished good two', l_item_cat, 'PCS', 'STOCK', 'N') returning item_id into l_item2;

  select price_list_id into pl_std from sm_price_lists where company_id = l_co and list_code = 'STD';
  insert into sm_price_lists (company_id, list_code, list_name, currency_code) values (l_co, 'CAT', 'Category list', 'PKR') returning price_list_id into pl_cat;
  insert into sm_price_lists (company_id, list_code, list_name, currency_code) values (l_co, 'GRP', 'Group list', 'PKR') returning price_list_id into pl_grp;
  insert into sm_price_lists (company_id, list_code, list_name, currency_code, tax_inclusive) values (l_co, 'OWN', 'Own list', 'PKR', 'Y') returning price_list_id into pl_cust;

  insert into sm_customer_categories (company_id, category_code, category_name, price_list_id)
  values (l_co, 'DIST', 'Distributor', pl_cat) returning category_id into l_ccat;
  insert into sm_customer_groups (company_id, group_code, group_name, price_list_id)
  values (l_co, 'KEY', 'Key accounts', pl_grp) returning group_id into l_cgrp;
  insert into sm_customers (company_id, customer_code, customer_name, category_id, group_id, currency_code,
                            price_list_id, tax_category_id, tax_reg_no)
  values (l_co, ' zz-c1 ', 'ZZ Customer One', l_ccat, l_cgrp, 'PKR', pl_cust, c_reg, '1234567-8')
  returning customer_id into l_cust;
  select count(*) into l_n from sm_customers where customer_id = l_cust and customer_code = 'ZZ-C1'
     and created_by = 'ZZ_TESTER' and row_version = 1;
  chk(l_n = 1, 'customer code is normalised and who-columns are filled');
  select count(*) into l_n from erp_audit_log where table_name = 'SM_CUSTOMERS' and pk_value = to_char(l_cust);
  chk(l_n = 1, 'customer insert is in the audit log');

  -- ---------------------------------------------------------------- pricing
  insert into sm_price_list_items (price_list_id, item_id, uom_code, rate) values (pl_std, l_item, 'PCS', 100);
  insert into sm_price_list_items (price_list_id, item_id, uom_code, rate) values (pl_cat, l_item, 'PCS', 95);
  insert into sm_price_list_items (price_list_id, item_id, uom_code, rate) values (pl_grp, l_item, 'PCS', 90);
  insert into sm_price_list_items (price_list_id, item_id, uom_code, rate) values (pl_cust, l_item, 'PCS', 85);
  insert into sm_customer_prices (customer_id, item_id, uom_code, rate) values (l_cust, l_item, 'PCS', 80);
  insert into sm_customer_prices (customer_id, item_id, uom_code, min_qty, rate) values (l_cust, l_item, 'PCS', 10, 75);

  price(1);
  chk(l_rate = 80 and l_src = 'CUSTOMER_PRICE', 'customer special price wins: ' || l_rate || ' ' || l_src);
  price(10);
  chk(l_rate = 75, 'quantity break from 10: ' || l_rate);
  delete from sm_customer_prices where customer_id = l_cust;
  price(1);
  chk(l_rate = 85 and l_src = 'CUSTOMER_LIST' and l_incl = 'Y', 'then customer list (tax inclusive): ' || l_rate || ' ' || l_src);
  update sm_customers set price_list_id = null where customer_id = l_cust;
  price(1);
  chk(l_rate = 90 and l_src = 'GROUP_LIST', 'then group list: ' || l_rate || ' ' || l_src);
  update sm_customers set group_id = null where customer_id = l_cust;
  price(1);
  chk(l_rate = 95 and l_src = 'CATEGORY_LIST', 'then category list: ' || l_rate || ' ' || l_src);
  update sm_customers set category_id = null where customer_id = l_cust;
  price(1);
  chk(l_rate = 100 and l_src = 'DEFAULT_LIST', 'then company default list: ' || l_rate || ' ' || l_src);
  insert into sm_price_list_items (price_list_id, item_id, uom_code, rate, valid_from)
  values (pl_std, l_item, 'PCS', 120, trunc(sysdate) + 30);
  price(1);
  chk(l_rate = 100, 'a future-dated rate is not used yet');
  price(1, p_date => sysdate + 31);
  chk(l_rate = 120, 'and applies from its date');
  insert into sm_item_uom (item_id, uom_code, factor) values (l_item, 'BOX', 12);
  price(1, 'BOX');
  chk(l_rate = 1200, 'box price derived from the piece price: ' || l_rate);
  pkg_sales_pricing.get_price(l_co, l_cust, l_item2, null, 1, sysdate, null, null, l_rate, l_incl, l_src);
  chk(l_rate is null and l_src = 'NONE', 'an unpriced item returns no rate');

  -- --------------------------------------------------------------- discount
  update sm_customers set category_id = l_ccat where customer_id = l_cust;
  chk(pkg_sales_pricing.max_discount_pct(l_co, l_cust, l_item, sysdate) = 0, 'no policy: company default 0%');
  insert into sm_discount_policies (company_id, policy_name, max_discount_pct) values (l_co, 'All', 2);
  insert into sm_discount_policies (company_id, policy_name, customer_category_id, max_discount_pct) values (l_co, 'Distributors', l_ccat, 5);
  chk(pkg_sales_pricing.max_discount_pct(l_co, l_cust, l_item, sysdate) = 5, 'customer category policy beats the general one');
  insert into sm_discount_policies (company_id, policy_name, item_id, max_discount_pct) values (l_co, 'Item one', l_item, 10);
  chk(pkg_sales_pricing.max_discount_pct(l_co, l_cust, l_item, sysdate) = 10, 'item policy is more specific');
  chk(pkg_sales_pricing.max_discount_pct(l_co, l_cust, l_item2, sysdate) = 5, 'other items keep the category policy');

  -- -------------------------------------------------------------------- tax
  pkg_sales_pricing.get_tax(l_co, l_cust, l_item, sysdate, l_tax, l_pct, l_ftax, l_fpct);
  chk(l_pct = 18 and l_fpct = 0, 'registered customer, default item category: 18%');
  update sm_customers set tax_category_id = c_exempt where customer_id = l_cust;
  pkg_sales_pricing.get_tax(l_co, l_cust, l_item, sysdate, l_tax, l_pct, l_ftax, l_fpct);
  chk(l_pct = 0, 'exempt customer: 0%');
  insert into erp_taxes (company_id, tax_code, tax_name, tax_type, rate_pct, account_id)
  values (l_co, 'ZZFUR', 'Test further tax', 'SALES', 4, erp_util.account_for(l_co, 'FURTHER_TAX'))
  returning tax_id into l_fur;
  update sm_tax_rules set further_tax_id = l_fur
   where company_id = l_co and customer_tax_cat_id = c_unreg and item_tax_cat_id = i_std;
  update sm_customers set tax_category_id = c_unreg where customer_id = l_cust;
  pkg_sales_pricing.get_tax(l_co, l_cust, l_item, sysdate, l_tax, l_pct, l_ftax, l_fpct);
  chk(l_pct = 18 and l_fpct = 4 and l_ftax = l_fur, 'unregistered customer adds further tax');

  pkg_sales_pricing.calc_line(100, 1000, 5, 0, 18, 0, 'N', g, d, n, t, f, tot);
  chk(g = 100000 and d = 5000 and n = 95000 and t = 17100 and tot = 112100,
      'exclusive: gross ' || g || ', discount ' || d || ', net ' || n || ', tax ' || t || ', total ' || tot);
  pkg_sales_pricing.calc_line(1, 118, 0, 0, 18, 0, 'Y', g, d, n, t, f, tot);
  chk(n = 100 and t = 18 and tot = 118, 'inclusive: 118 is 100 plus 18 tax');
  pkg_sales_pricing.calc_line(1, 1000, 0, 0, 18, 4, 'N', g, d, n, t, f, tot);
  chk(t = 180 and f = 40 and tot = 1220, 'further tax is calculated on the net');
  pkg_sales_pricing.calc_line(3, 33.33, 0, 0, 18, 4, 'Y', g, d, n, t, f, tot);
  chk(n + t + f = tot and tot = g, 'inclusive parts always add back to the total');

  l_bases(1) := 100; l_bases(2) := 100; l_bases(3) := 100;
  l_share := pkg_sales_pricing.spread(100, l_bases);
  chk(l_share(1) = 33.33 and l_share(2) = 33.33 and l_share(3) = 33.34, 'order discount spreads with the remainder on the last line');
  l_bases(3) := 0;
  l_share := pkg_sales_pricing.spread(10.01, l_bases);
  chk(l_share(1) + l_share(2) = 10.01 and l_share(3) = 0, 'a zero line takes no share');

  -- ------------------------------------------------------------ credit limit
  insert into sm_customer_credit_limits (customer_id, valid_from, credit_limit, overdue_days_allowed)
  values (l_cust, trunc(sysdate) - 100, 50000, 7);
  insert into sm_customer_credit_limits (customer_id, valid_from, credit_limit) values (l_cust, trunc(sysdate) + 10, 90000);
  pkg_sales_pricing.get_credit_limit(l_cust, sysdate, l_limit, l_days);
  chk(l_limit = 50000 and l_days = 7, 'the limit in force today is used');

  -- --------------------------------------------------------------- controls
  l_other := erp_setup.create_company('ZZO', 'ZZ Other Co', 'PKR', 'HO', 'Head Office', 'ZZ_TESTER');
  pkg_sales_setup.init_company(l_other);
  expect_err('insert into sm_customers (company_id, customer_code, customer_name, currency_code, tax_category_id) values ('
             || l_other || ', ''X1'', ''Wrong company'', ''PKR'', ' || c_reg || ')',
             'tax category', 'a tax category of another company is refused');
  expect_err('update sm_customers set price_list_id = (select price_list_id from sm_price_lists where company_id = '
             || l_other || ') where customer_id = ' || l_cust,
             'does not belong', 'a price list of another company is refused');
  expect_err('insert into sm_customers (company_id, customer_code, customer_name, currency_code, tax_category_id) values ('
             || l_co || ', ''ZZ-C1'', ''Another name'', ''PKR'', ' || c_reg || ')',
             'unique', 'a duplicate customer code is refused');
  expect_err('insert into sm_price_list_items (price_list_id, item_id, uom_code, rate) values ('
             || pl_std || ', ' || l_item2 || ', ''KG'', 1)',
             'conversion factor', 'a price in a unit without a factor is refused');
  expect_err('insert into sm_item_uom (item_id, uom_code, factor) values (' || l_item || ', ''PCS'', 2)',
             'stock unit', 'the stock unit cannot get a factor');
  expect_err('update sm_customers set is_blocked = ''Y'' where customer_id = ' || l_cust,
             'reason for blocking', 'blocking needs a reason');
  update sm_customers set is_blocked = 'Y', block_reason = 'Test' where customer_id = l_cust;
  expect_err('begin pkg_sales_validation.check_customer(' || l_co || ', ' || l_cust || '); end;',
             'is blocked', 'a blocked customer is refused for transactions');

  erp_util.set_user_override('ZZ_NOBODY');
  expect_err('insert into sm_customer_credit_limits (customer_id, valid_from, credit_limit) values ('
             || l_cust || ', date ''2001-01-01'', 1)', 'access denied', 'credit limits need the credit controller role');
  expect_err('delete from sm_customer_credit_limits where customer_id = ' || l_cust,
             'access denied', 'so does removing one');
  expect_err('insert into sm_discount_policies (company_id, policy_name, max_discount_pct) values (' || l_co || ', ''x'', 50)',
             'access denied', 'discount policies need the sales manager role');
  expect_err('update sm_customers set is_blocked = ''N'' where customer_id = ' || l_cust,
             'access denied', 'unblocking needs the credit controller role');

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
