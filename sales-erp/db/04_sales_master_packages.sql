-- =============================================================================
-- Sales module - 04: master-data packages (slice 1)
--   PKG_SALES_VALIDATION  reference, company and customer checks
--   PKG_SALES_PRICING     price, discount limit, tax code and line arithmetic,
--                         shared by quotation, order and invoice
--   PKG_SALES_SETUP       per-company accounts, posting keys, tax rules, defaults
-- No package commits.
-- =============================================================================
create or replace package pkg_sales_validation as
  -- raises unless row p_id of p_table belongs to the company (null id is accepted)
  procedure same_company (p_table in varchar2, p_pk in varchar2, p_id in number,
                          p_company_id in number, p_label in varchar2);
  procedure check_account (p_company_id in number, p_account_id in number, p_label in varchar2);
  -- active output (SALES) tax of the company
  procedure check_sales_tax (p_company_id in number, p_tax_id in number);
  procedure check_tax_category (p_company_id in number, p_tax_category_id in number, p_applies_to in varchar2);
  -- the unit is the item's stock unit or has a conversion factor
  procedure check_item_uom (p_item_id in number, p_uom_code in varchar2);
  -- customer exists in the company, is active and is not blocked
  procedure check_customer (p_company_id in number, p_customer_id in number);
  -- role check for master-data triggers; skipped while a package is in API mode
  procedure require_role (p_role in varchar2, p_company_id in number);
end pkg_sales_validation;
/

create or replace package body pkg_sales_validation as
  procedure same_company (p_table in varchar2, p_pk in varchar2, p_id in number,
                          p_company_id in number, p_label in varchar2) is
    l_count number;
  begin
    if p_id is null then
      return;
    end if;
    -- table and column names come only from code, never from user input
    execute immediate 'select count(*) from ' || dbms_assert.simple_sql_name(p_table) ||
                      ' where ' || dbms_assert.simple_sql_name(p_pk) || ' = :1 and company_id = :2'
       into l_count using p_id, p_company_id;
    erp_util.assert(l_count = 1, 'The selected ' || p_label || ' does not belong to this company.');
  end same_company;

  procedure check_account (p_company_id in number, p_account_id in number, p_label in varchar2) is
    l_count number;
  begin
    if p_account_id is null then
      return;
    end if;
    select count(*) into l_count from erp_gl_accounts
     where account_id = p_account_id and company_id = p_company_id
       and is_postable = 'Y' and is_active = 'Y';
    erp_util.assert(l_count = 1, 'The ' || p_label || ' must be an active postable account of this company.');
  end check_account;

  procedure check_sales_tax (p_company_id in number, p_tax_id in number) is
    l_count number;
  begin
    if p_tax_id is null then
      return;
    end if;
    select count(*) into l_count from erp_taxes
     where tax_id = p_tax_id and company_id = p_company_id and tax_type = 'SALES' and is_active = 'Y';
    erp_util.assert(l_count = 1, 'Choose an active sales tax code (tax type SALES) of this company.');
  end check_sales_tax;

  procedure check_tax_category (p_company_id in number, p_tax_category_id in number, p_applies_to in varchar2) is
    l_count number;
  begin
    if p_tax_category_id is null then
      return;
    end if;
    select count(*) into l_count from sm_tax_categories
     where tax_category_id = p_tax_category_id and company_id = p_company_id and applies_to = p_applies_to;
    erp_util.assert(l_count = 1, 'Choose a ' || lower(p_applies_to) || ' tax category of this company.');
  end check_tax_category;

  procedure check_item_uom (p_item_id in number, p_uom_code in varchar2) is
    l_count number;
  begin
    if p_uom_code is null then
      return;
    end if;
    select count(*) into l_count
      from (select uom_code from erp_items where item_id = p_item_id
            union all
            select uom_code from sm_item_uom where item_id = p_item_id)
     where uom_code = p_uom_code;
    erp_util.assert(l_count > 0, 'Unit ' || p_uom_code || ' has no conversion factor for this item.');
  end check_item_uom;

  procedure check_customer (p_company_id in number, p_customer_id in number) is
    c sm_customers%rowtype;
  begin
    begin
      select * into c from sm_customers where customer_id = p_customer_id and company_id = p_company_id;
    exception
      when no_data_found then erp_util.err('Customer not found in this company.');
    end;
    erp_util.assert(c.is_active = 'Y', 'Customer ' || c.customer_code || ' is inactive.');
    erp_util.assert(c.is_blocked = 'N', 'Customer ' || c.customer_code || ' is blocked: ' || c.block_reason);
  end check_customer;

  procedure require_role (p_role in varchar2, p_company_id in number) is
  begin
    if not erp_util.in_api then
      erp_sec.require_role(p_role, p_company_id);
    end if;
  end require_role;
end pkg_sales_validation;
/

create or replace package pkg_sales_pricing as
  type t_amounts is table of number index by pls_integer;

  -- stock units in one p_uom_code (1 for the stock unit)
  function uom_factor (p_item_id in number, p_uom_code in varchar2) return number;

  -- first match: customer price, customer list, group list, category list,
  -- company default list. p_source is NONE and p_rate null when nothing applies.
  procedure get_price (p_company_id in number, p_customer_id in number, p_item_id in number,
                       p_uom_code in varchar2, p_qty in number, p_date in date,
                       p_currency in varchar2, p_sales_type_id in number,
                       p_rate out number, p_tax_inclusive out varchar2, p_source out varchar2);

  -- highest discount allowed without a discount approval
  function max_discount_pct (p_company_id in number, p_customer_id in number,
                             p_item_id in number, p_date in date) return number;

  procedure get_tax (p_company_id in number, p_customer_id in number, p_item_id in number, p_date in date,
                     p_tax_id out number, p_tax_pct out number,
                     p_further_tax_id out number, p_further_pct out number);

  -- p_header_disc is this line's share of the order-wise discount
  procedure calc_line (p_qty in number, p_rate in number, p_disc_pct in number, p_header_disc in number,
                       p_tax_pct in number, p_further_pct in number, p_inclusive in varchar2,
                       p_gross out number, p_line_disc out number, p_net out number,
                       p_tax out number, p_further out number, p_total out number);

  -- splits p_total in proportion to p_bases; the last non-zero line takes the rounding
  function spread (p_total in number, p_bases in t_amounts) return t_amounts;

  -- limit in force on the date; p_limit is null when none is defined
  procedure get_credit_limit (p_customer_id in number, p_date in date,
                              p_limit out number, p_overdue_days out number);
end pkg_sales_pricing;
/

create or replace package body pkg_sales_pricing as
  function stock_uom (p_item_id in number) return varchar2 is
    l_uom erp_items.uom_code%type;
  begin
    select uom_code into l_uom from erp_items where item_id = p_item_id;
    return l_uom;
  exception
    when no_data_found then
      erp_util.err('Item not found.');
      return null;
  end stock_uom;

  function uom_factor (p_item_id in number, p_uom_code in varchar2) return number is
    l_factor number;
  begin
    if p_uom_code is null or p_uom_code = stock_uom(p_item_id) then
      return 1;
    end if;
    select factor into l_factor from sm_item_uom where item_id = p_item_id and uom_code = p_uom_code;
    return l_factor;
  exception
    when no_data_found then
      erp_util.err('Unit ' || p_uom_code || ' has no conversion factor for this item.');
      return null;
  end uom_factor;

  -- rate of one price list for the unit and quantity, falling back to the stock
  -- unit price multiplied by the conversion factor
  function list_rate (p_list_id in number, p_item_id in number, p_uom in varchar2,
                      p_qty in number, p_date in date) return number is
    l_factor number := uom_factor(p_item_id, p_uom);
    l_base   varchar2(10) := stock_uom(p_item_id);
  begin
    for r in (select uom_code, rate, min_qty, valid_from
                from sm_price_list_items
               where price_list_id = p_list_id and item_id = p_item_id
                 and uom_code in (p_uom, l_base)
                 and trunc(p_date) between valid_from and nvl(valid_to, date '9999-12-31')
                 and min_qty <= case when uom_code = p_uom then p_qty else p_qty * l_factor end
               order by case when uom_code = p_uom then 0 else 1 end, min_qty desc, valid_from desc) loop
      return case when r.uom_code = p_uom then r.rate else round(r.rate * l_factor, 6) end;
    end loop;
    return null;
  end list_rate;

  procedure get_price (p_company_id in number, p_customer_id in number, p_item_id in number,
                       p_uom_code in varchar2, p_qty in number, p_date in date,
                       p_currency in varchar2, p_sales_type_id in number,
                       p_rate out number, p_tax_inclusive out varchar2, p_source out varchar2) is
    c        sm_customers%rowtype;
    l_uom    varchar2(10);
    l_base   varchar2(10);
    l_factor number;
    l_curr   varchar2(3);
    l_group  number;
    l_catg   number;

    function try_list (p_list_id in number, p_name in varchar2) return boolean is
      l_incl varchar2(1);
      l_rate number;
    begin
      if p_list_id is null then
        return false;
      end if;
      begin
        select tax_inclusive into l_incl from sm_price_lists
         where price_list_id = p_list_id and company_id = p_company_id and is_active = 'Y'
           and currency_code = l_curr
           and trunc(p_date) between valid_from and nvl(valid_to, date '9999-12-31')
           and (sales_type_id is null or sales_type_id = p_sales_type_id);
      exception
        when no_data_found then return false;
      end;
      l_rate := list_rate(p_list_id, p_item_id, l_uom, p_qty, p_date);
      if l_rate is null then
        return false;
      end if;
      p_rate := l_rate;
      p_tax_inclusive := l_incl;
      p_source := p_name;
      return true;
    end try_list;
  begin
    begin
      select * into c from sm_customers where customer_id = p_customer_id and company_id = p_company_id;
    exception
      when no_data_found then erp_util.err('Customer not found in this company.');
    end;
    pkg_sales_validation.same_company('erp_items', 'item_id', p_item_id, p_company_id, 'item');
    l_base   := stock_uom(p_item_id);
    l_uom    := nvl(p_uom_code, l_base);
    l_factor := uom_factor(p_item_id, l_uom);
    l_curr   := nvl(p_currency, c.currency_code);
    p_rate := null;
    p_tax_inclusive := null;
    p_source := 'NONE';

    -- customer special prices are kept in the customer's currency
    if l_curr = c.currency_code then
      for r in (select uom_code, rate, tax_inclusive from sm_customer_prices
                 where customer_id = p_customer_id and item_id = p_item_id
                   and uom_code in (l_uom, l_base)
                   and trunc(p_date) between valid_from and nvl(valid_to, date '9999-12-31')
                   and min_qty <= case when uom_code = l_uom then p_qty else p_qty * l_factor end
                 order by case when uom_code = l_uom then 0 else 1 end, min_qty desc, valid_from desc) loop
        p_rate := case when r.uom_code = l_uom then r.rate else round(r.rate * l_factor, 6) end;
        p_tax_inclusive := r.tax_inclusive;
        p_source := 'CUSTOMER_PRICE';
        return;
      end loop;
    end if;

    if try_list(c.price_list_id, 'CUSTOMER_LIST') then
      return;
    end if;
    select max(price_list_id) into l_group from sm_customer_groups where group_id = c.group_id;
    if try_list(l_group, 'GROUP_LIST') then
      return;
    end if;
    select max(price_list_id) into l_catg from sm_customer_categories where category_id = c.category_id;
    if try_list(l_catg, 'CATEGORY_LIST') then
      return;
    end if;
    for d in (select price_list_id from sm_price_lists
               where company_id = p_company_id and is_default = 'Y' and is_active = 'Y'
                 and currency_code = l_curr
                 and (sales_type_id is null or sales_type_id = p_sales_type_id)
               order by sales_type_id nulls last) loop
      if try_list(d.price_list_id, 'DEFAULT_LIST') then
        return;
      end if;
    end loop;
  end get_price;

  function max_discount_pct (p_company_id in number, p_customer_id in number,
                             p_item_id in number, p_date in date) return number is
    l_cust_cat number;
    l_item_cat number;
    l_pct      number;
  begin
    select max(category_id) into l_cust_cat from sm_customers
     where customer_id = p_customer_id and company_id = p_company_id;
    select max(category_id) into l_item_cat from erp_items
     where item_id = p_item_id and company_id = p_company_id;

    for r in (select max_discount_pct from sm_discount_policies
               where company_id = p_company_id and is_active = 'Y'
                 and trunc(p_date) between valid_from and nvl(valid_to, date '9999-12-31')
                 and (customer_category_id is null or customer_category_id = l_cust_cat)
                 and (item_category_id is null or item_category_id = l_item_cat)
                 and (item_id is null or item_id = p_item_id)
               order by nvl2(item_id, 4, 0) + nvl2(item_category_id, 2, 0) + nvl2(customer_category_id, 1, 0) desc,
                        valid_from desc, max_discount_pct) loop
      return r.max_discount_pct;
    end loop;

    select max(default_max_discount_pct) into l_pct from sm_sales_settings where company_id = p_company_id;
    return nvl(l_pct, 0);
  end max_discount_pct;

  procedure get_tax (p_company_id in number, p_customer_id in number, p_item_id in number, p_date in date,
                     p_tax_id out number, p_tax_pct out number,
                     p_further_tax_id out number, p_further_pct out number) is
    l_cust_cat number;
    l_item_cat number;
  begin
    begin
      select tax_category_id into l_cust_cat from sm_customers
       where customer_id = p_customer_id and company_id = p_company_id;
    exception
      when no_data_found then erp_util.err('Customer not found in this company.');
    end;
    select max(tax_category_id) into l_item_cat from sm_item_sales
     where item_id = p_item_id and company_id = p_company_id;
    if l_item_cat is null then
      select max(default_item_tax_cat) into l_item_cat from sm_sales_settings where company_id = p_company_id;
    end if;
    erp_util.assert(l_item_cat is not null, 'Set the sales tax category of the item (or a company default).');

    begin
      select tax_id, further_tax_id into p_tax_id, p_further_tax_id
        from (select tax_id, further_tax_id from sm_tax_rules
               where company_id = p_company_id and customer_tax_cat_id = l_cust_cat
                 and item_tax_cat_id = l_item_cat and valid_from <= trunc(p_date)
               order by valid_from desc)
       where rownum = 1;
    exception
      when no_data_found then
        erp_util.err('No sales tax rule covers this customer and item tax category (Tax Categories and Rules).');
    end;

    select rate_pct into p_tax_pct from erp_taxes where tax_id = p_tax_id;
    p_further_pct := 0;
    if p_further_tax_id is not null then
      select rate_pct into p_further_pct from erp_taxes where tax_id = p_further_tax_id;
    end if;
  end get_tax;

  procedure calc_line (p_qty in number, p_rate in number, p_disc_pct in number, p_header_disc in number,
                       p_tax_pct in number, p_further_pct in number, p_inclusive in varchar2,
                       p_gross out number, p_line_disc out number, p_net out number,
                       p_tax out number, p_further out number, p_total out number) is
    l_base    number;
    l_tax     number := nvl(p_tax_pct, 0);
    l_further number := nvl(p_further_pct, 0);
  begin
    erp_util.assert(p_qty > 0 and p_rate >= 0, 'Quantity must be positive and the rate cannot be negative.');
    erp_util.assert(nvl(p_disc_pct, 0) between 0 and 100, 'Discount must be between 0 and 100 percent.');
    p_gross     := round(p_qty * p_rate, 2);
    p_line_disc := round(p_gross * nvl(p_disc_pct, 0) / 100, 2);
    l_base      := p_gross - p_line_disc - nvl(p_header_disc, 0);
    erp_util.assert(l_base >= 0, 'The discount is larger than the line amount.');
    if p_inclusive = 'Y' then
      -- gross and discounts include tax; net is the value without tax
      p_total   := l_base;
      p_tax     := round(l_base * l_tax / (100 + l_tax + l_further), 2);
      p_further := round(l_base * l_further / (100 + l_tax + l_further), 2);
      p_net     := l_base - p_tax - p_further;
    else
      p_net     := l_base;
      p_tax     := round(l_base * l_tax / 100, 2);
      p_further := round(l_base * l_further / 100, 2);
      p_total   := p_net + p_tax + p_further;
    end if;
  end calc_line;

  function spread (p_total in number, p_bases in t_amounts) return t_amounts is
    l_out  t_amounts;
    l_sum  number := 0;
    l_used number := 0;
    l_last pls_integer;
    i      pls_integer := p_bases.first;
  begin
    while i is not null loop
      erp_util.assert(p_bases(i) >= 0, 'An amount cannot be spread over negative values.');
      l_sum := l_sum + p_bases(i);
      if p_bases(i) > 0 then
        l_last := i;
      end if;
      l_out(i) := 0;
      i := p_bases.next(i);
    end loop;
    if nvl(p_total, 0) = 0 then
      return l_out;
    end if;
    erp_util.assert(l_sum > 0, 'There are no line values to spread the amount over.');
    i := p_bases.first;
    while i is not null loop
      if i <> l_last then
        l_out(i) := round(p_total * p_bases(i) / l_sum, 2);
        l_used := l_used + l_out(i);
      end if;
      i := p_bases.next(i);
    end loop;
    l_out(l_last) := round(p_total, 2) - l_used;
    return l_out;
  end spread;

  procedure get_credit_limit (p_customer_id in number, p_date in date,
                              p_limit out number, p_overdue_days out number) is
  begin
    p_limit := null;
    p_overdue_days := 0;
    for r in (select credit_limit, overdue_days_allowed from sm_customer_credit_limits
               where customer_id = p_customer_id and valid_from <= trunc(p_date)
               order by valid_from desc) loop
      p_limit := r.credit_limit;
      p_overdue_days := r.overdue_days_allowed;
      exit;
    end loop;
  end get_credit_limit;
end pkg_sales_pricing;
/

create or replace package pkg_sales_setup as
  -- adds what the company is missing for Sales; safe to run again
  procedure init_company (p_company_id in number);
end pkg_sales_setup;
/

create or replace package body pkg_sales_setup as
  -- account with this name and type, or a new one at the first free code
  function account (p_company_id in number, p_code in varchar2, p_name in varchar2, p_type in varchar2,
                    p_parent in number, p_postable in varchar2 default 'Y') return number is
    l_id    number;
    l_code  number := to_number(p_code);
    l_count number;
  begin
    select max(account_id) into l_id from erp_gl_accounts
     where company_id = p_company_id and upper(account_name) = upper(p_name)
       and account_type = p_type and is_postable = p_postable;
    if l_id is not null then
      return l_id;
    end if;
    loop
      select count(*) into l_count from erp_gl_accounts
       where company_id = p_company_id and account_code = to_char(l_code);
      exit when l_count = 0;
      l_code := l_code + 1;
    end loop;
    insert into erp_gl_accounts (company_id, account_code, account_name, account_type, parent_id, is_postable)
    values (p_company_id, to_char(l_code), p_name, p_type, p_parent, p_postable)
    returning account_id into l_id;
    return l_id;
  end account;

  -- an existing mapping is never changed
  procedure map_key (p_company_id in number, p_key in varchar2, p_code in varchar2, p_name in varchar2,
                     p_type in varchar2, p_parent in number) is
    l_count   number;
    l_account number;
  begin
    select count(*) into l_count from erp_account_setup
     where company_id = p_company_id and setup_key = p_key;
    if l_count = 0 then
      l_account := account(p_company_id, p_code, p_name, p_type, p_parent);
      insert into erp_account_setup (company_id, setup_key, account_id)
      values (p_company_id, p_key, l_account);
    end if;
  end map_key;

  procedure add_tax (p_company_id in number, p_code in varchar2, p_name in varchar2, p_rate in number) is
  begin
    insert into erp_taxes (company_id, tax_code, tax_name, tax_type, rate_pct, is_recoverable, account_id)
    select p_company_id, p_code, p_name, 'SALES', p_rate, 'Y', erp_util.account_for(p_company_id, 'OUTPUT_TAX')
      from dual
     where not exists (select 1 from erp_taxes where company_id = p_company_id and tax_code = p_code);
  end add_tax;

  function tax_category (p_company_id in number, p_applies in varchar2, p_code in varchar2,
                         p_name in varchar2) return number is
    l_id number;
  begin
    select max(tax_category_id) into l_id from sm_tax_categories
     where company_id = p_company_id and applies_to = p_applies and category_code = p_code;
    if l_id is null then
      insert into sm_tax_categories (company_id, category_code, category_name, applies_to)
      values (p_company_id, p_code, p_name, p_applies)
      returning tax_category_id into l_id;
    end if;
    return l_id;
  end tax_category;

  procedure add_rule (p_company_id in number, p_cust in number, p_item in number, p_tax_code in varchar2) is
  begin
    insert into sm_tax_rules (company_id, customer_tax_cat_id, item_tax_cat_id, tax_id)
    select p_company_id, p_cust, p_item, t.tax_id
      from erp_taxes t
     where t.company_id = p_company_id and t.tax_code = p_tax_code
       and not exists (select 1 from sm_tax_rules r
                        where r.company_id = p_company_id and r.customer_tax_cat_id = p_cust
                          and r.item_tax_cat_id = p_item);
  end add_rule;

  procedure add_level (p_company_id in number, p_doc_type in varchar2, p_level in number,
                       p_role in varchar2, p_min in number default 0) is
  begin
    insert into erp_approval_levels (company_id, doc_type, level_no, role_code, min_amount)
    select p_company_id, p_doc_type, p_level, p_role, p_min
      from dual
     where not exists (select 1 from erp_approval_levels
                        where company_id = p_company_id and doc_type = p_doc_type and level_no = p_level);
  end add_level;

  procedure init_company (p_company_id in number) is
    l_base   varchar2(3) := erp_util.base_currency(p_company_id);
    l_assets number;
    l_liab   number;
    l_income number;
    l_exp    number;
    c_reg    number;
    c_unreg  number;
    c_exempt number;
    i_std    number;
    i_exempt number;
  begin
    -- setup writes master rows on behalf of the administrator
    erp_util.api_begin;
    l_assets := account(p_company_id, '1000', 'Assets', 'ASSET', null, 'N');
    l_liab   := account(p_company_id, '2000', 'Liabilities', 'LIABILITY', null, 'N');
    l_income := account(p_company_id, '4000', 'Income', 'INCOME', null, 'N');
    l_exp    := account(p_company_id, '5000', 'Expenses', 'EXPENSE', null, 'N');

    map_key(p_company_id, 'AR',               '1400', 'Trade Receivables',            'ASSET',     l_assets);
    map_key(p_company_id, 'GDNI',             '1410', 'Goods Delivered Not Invoiced', 'ASSET',     l_assets);
    map_key(p_company_id, 'WHT_RECEIVABLE',   '1420', 'Tax Withheld by Customers',    'ASSET',     l_assets);
    map_key(p_company_id, 'OUTPUT_TAX',       '2200', 'Output Sales Tax Payable',     'LIABILITY', l_liab);
    map_key(p_company_id, 'FURTHER_TAX',      '2210', 'Further Tax Payable',          'LIABILITY', l_liab);
    map_key(p_company_id, 'CUSTOMER_ADVANCE', '2220', 'Customer Advances',            'LIABILITY', l_liab);
    map_key(p_company_id, 'SALES_REVENUE',    '4100', 'Sales Revenue',                'INCOME',    l_income);
    map_key(p_company_id, 'SALES_DISCOUNT',   '4110', 'Sales Discounts',              'INCOME',    l_income);
    map_key(p_company_id, 'SALES_RETURNS',    '4120', 'Sales Returns',                'INCOME',    l_income);
    map_key(p_company_id, 'FREIGHT_INCOME',   '4200', 'Freight Income',               'INCOME',    l_income);
    map_key(p_company_id, 'FINANCE_INCOME',   '4210', 'Finance Income',               'INCOME',    l_income);
    map_key(p_company_id, 'OTHER_INCOME',     '4220', 'Other Sales Income',           'INCOME',    l_income);
    map_key(p_company_id, 'FX_GAIN_LOSS',     '4300', 'Exchange Gain or Loss',        'INCOME',    l_income);
    map_key(p_company_id, 'COGS',             '5400', 'Cost of Goods Sold',           'EXPENSE',   l_exp);
    map_key(p_company_id, 'FREIGHT_OUT',      '5410', 'Freight Outward',              'EXPENSE',   l_exp);
    map_key(p_company_id, 'FINANCE_EXPENSE',  '5420', 'Sales Finance Cost',           'EXPENSE',   l_exp);
    map_key(p_company_id, 'OVERHEAD_EXPENSE', '5430', 'Selling Overheads',            'EXPENSE',   l_exp);
    map_key(p_company_id, 'OTHER_EXPENSE',    '5440', 'Other Selling Expenses',       'EXPENSE',   l_exp);
    map_key(p_company_id, 'BANK_CHARGES',     '5450', 'Bank Charges',                 'EXPENSE',   l_exp);

    add_tax(p_company_id, 'OGST18', 'Output Sales Tax 18%', 18);
    add_tax(p_company_id, 'OEXEMPT', 'Exempt sales', 0);

    c_reg    := tax_category(p_company_id, 'CUSTOMER', 'REG', 'Sales tax registered');
    c_unreg  := tax_category(p_company_id, 'CUSTOMER', 'UNREG', 'Unregistered');
    c_exempt := tax_category(p_company_id, 'CUSTOMER', 'EXEMPT', 'Exempt / export customer');
    i_std    := tax_category(p_company_id, 'ITEM', 'STD', 'Standard rated');
    i_exempt := tax_category(p_company_id, 'ITEM', 'EXEMPT', 'Exempt item');
    add_rule(p_company_id, c_reg, i_std, 'OGST18');
    add_rule(p_company_id, c_reg, i_exempt, 'OEXEMPT');
    add_rule(p_company_id, c_unreg, i_std, 'OGST18');
    add_rule(p_company_id, c_unreg, i_exempt, 'OEXEMPT');
    add_rule(p_company_id, c_exempt, i_std, 'OEXEMPT');
    add_rule(p_company_id, c_exempt, i_exempt, 'OEXEMPT');

    merge into sm_sales_types t
    using (select 'LOCAL' c, 'Local sales' n, 'N' e from dual union all
           select 'EXPORT', 'Export sales', 'Y' from dual) s
       on (t.company_id = p_company_id and t.type_code = s.c)
     when not matched then insert (company_id, type_code, type_name, is_export) values (p_company_id, s.c, s.n, s.e);

    merge into sm_delivery_terms t
    using (select 'EXW' c, 'Ex-works' n from dual union all
           select 'DLVD', 'Delivered to customer' from dual) s
       on (t.company_id = p_company_id and t.term_code = s.c)
     when not matched then insert (company_id, term_code, term_name) values (p_company_id, s.c, s.n);

    merge into sm_shipping_methods t
    using (select 'ROAD' c, 'By road' n from dual union all
           select 'PICKUP', 'Customer pickup' from dual) s
       on (t.company_id = p_company_id and t.method_code = s.c)
     when not matched then insert (company_id, method_code, method_name) values (p_company_id, s.c, s.n);

    merge into sm_charge_types t
    using (select 'FREIGHT' c, 'Freight' n, 'FREIGHT' k, 'BILLED' tr from dual union all
           select 'FINANCE',  'Finance charges', 'FINANCE',   'BILLED'   from dual union all
           select 'OVERHEAD', 'Overhead',        'OVERHEAD',  'ABSORBED' from dual union all
           select 'OTHER',    'Other charges',   'OTHER',     'BILLED'   from dual union all
           select 'DEDUCT',   'Deduction',       'DEDUCTION', 'BILLED'   from dual) s
       on (t.company_id = p_company_id and t.charge_code = s.c)
     when not matched then insert (company_id, charge_code, charge_name, charge_class, default_treatment)
          values (p_company_id, s.c, s.n, s.k, s.tr);

    insert into sm_price_lists (company_id, list_code, list_name, currency_code, is_default)
    select p_company_id, 'STD', 'Standard price list', l_base, 'Y'
      from dual
     where not exists (select 1 from sm_price_lists where company_id = p_company_id and currency_code = l_base);

    insert into sm_sales_settings (company_id, default_customer_tax_cat, default_item_tax_cat)
    select p_company_id, c_reg, i_std
      from dual
     where not exists (select 1 from sm_sales_settings where company_id = p_company_id);

    add_level(p_company_id, 'SQ', 1, 'SALES_MANAGER');
    add_level(p_company_id, 'SO', 1, 'SALES_MANAGER');
    add_level(p_company_id, 'SO', 2, 'FINANCE_MANAGER', 1000000);
    add_level(p_company_id, 'SDISC', 1, 'SALES_MANAGER');
    add_level(p_company_id, 'SCRED', 1, 'FINANCE_MANAGER');
    add_level(p_company_id, 'SRET', 1, 'SALES_MANAGER');
    add_level(p_company_id, 'SICAN', 1, 'FINANCE_MANAGER');
    add_level(p_company_id, 'SRCT', 1, 'FINANCE_MANAGER');
    erp_util.api_end;
  exception
    when others then
      erp_util.api_end;
      raise;
  end init_company;
end pkg_sales_setup;
/
