-- =============================================================================
-- Sales module - APEX slice 1: security schemes, menu and master screens
-- (pages 100-113) of application 110951. Uses the Purchase page generator
-- (GEN); purchase pages and menu entries are not touched. Re-runnable.
-- =============================================================================

-- Authorization schemes and menu -----------------------------------------------
declare
  procedure scheme (p_n in number, p_name in varchar2, p_roles in varchar2, p_error in varchar2) is
  begin
    gen.auth_scheme(p_n, p_name,
      'if v(''G_COMPANY_ID'') is null then erp_app.load_context; end if;' || chr(10) ||
      'for r in (select column_value role_code from table(apex_string.split(''' || p_roles || ''', '',''))) loop' || chr(10) ||
      '  if erp_sec.has_role_yn(r.role_code, v(''G_COMPANY_ID'')) = ''Y'' then return true; end if;' || chr(10) ||
      'end loop;' || chr(10) ||
      'return false;',
      p_error);
  end scheme;
begin
  gen.start_app;
  scheme(11, 'Sales User', 'SALES_EXEC,SALES_MANAGER,CREDIT_CONTROLLER,GATE_KEEPER,SALES_VIEWER,ACCOUNTANT,FINANCE_MANAGER,ERP_ADMIN',
         'You need a sales role to open this page.');
  scheme(12, 'Sales Master', 'SALES_EXEC,SALES_MANAGER,CREDIT_CONTROLLER,ERP_ADMIN',
         'Customers are maintained by sales executives, sales managers and credit controllers.');
  scheme(13, 'Sales Manager', 'SALES_MANAGER,ERP_ADMIN', 'Only a sales manager can open this page.');
  scheme(14, 'Sales Tax', 'SALES_MANAGER,ACCOUNTANT,FINANCE_MANAGER,ERP_ADMIN',
         'Tax rules are maintained by accountants, finance and sales managers.');

  -- the Sales module: every sales screen sits under this one menu entry
  gen.nav(250, 30, 'Sales',       null, 'fa-line-chart', p_auth => 'Sales User');
  gen.nav(200, 7,  'Customers',   100,  null, 250, '100,101', 'Sales User');
  gen.nav(210, 8,  'Sales Setup', null, null, 250, p_auth => 'Sales User');
  gen.nav(211, 1,  'Categories & Groups',   102, null, 210, p_auth => 'Sales Manager');
  gen.nav(212, 2,  'Sales Team',            103, null, 210, p_auth => 'Sales Manager');
  gen.nav(213, 3,  'Regions & Territories', 104, null, 210, p_auth => 'Sales Manager');
  gen.nav(214, 4,  'Price Lists',           105, null, 210, '105,106', 'Sales Manager');
  gen.nav(215, 5,  'Customer Prices',       107, null, 210, p_auth => 'Sales Manager');
  gen.nav(216, 6,  'Discount Policies',     108, null, 210, p_auth => 'Sales Manager');
  gen.nav(217, 7,  'Sales Tax Rules',       109, null, 210, p_auth => 'Sales Tax');
  gen.nav(218, 8,  'Delivery & Transport',  110, null, 210, p_auth => 'Sales Manager');
  gen.nav(219, 9,  'Sales & Charge Types',  111, null, 210, p_auth => 'Sales Manager');
  gen.nav(220, 10, 'Item Sales Settings',   112, null, 210, p_auth => 'Sales Manager');
  gen.nav(221, 11, 'Sales Settings',        113, null, 210, p_auth => 'Sales Manager');
  gen.finish_app;
end;
/

-- 100 Customers (list) and 101 Customer ------------------------------------------
declare
  r number;
  a number;
  c_ccat constant varchar2(300) := 'select category_code || '' - '' || category_name d, category_id r from sm_customer_categories where company_id = :G_COMPANY_ID order by 1';
  c_cgrp constant varchar2(300) := 'select group_code || '' - '' || group_name d, group_id r from sm_customer_groups where company_id = :G_COMPANY_ID order by 1';
  c_pl   constant varchar2(300) := 'select list_code || '' - '' || list_name d, price_list_id r from sm_price_lists where company_id = :G_COMPANY_ID order by 1';
  c_sp   constant varchar2(300) := 'select salesperson_code || '' - '' || salesperson_name d, salesperson_id r from sm_salespersons where company_id = :G_COMPANY_ID order by 1';
  c_terr constant varchar2(300) := 'select territory_code || '' - '' || territory_name d, territory_id r from sm_territories where company_id = :G_COMPANY_ID order by 1';
  c_dt   constant varchar2(300) := 'select term_name d, delivery_term_id r from sm_delivery_terms where company_id = :G_COMPANY_ID order by 1';
  c_ship constant varchar2(300) := 'select method_name d, shipping_method_id r from sm_shipping_methods where company_id = :G_COMPANY_ID order by 1';
  c_tax  constant varchar2(300) := 'select category_name d, tax_category_id r from sm_tax_categories where company_id = :G_COMPANY_ID and applies_to = ''CUSTOMER'' order by 1';
  c_acc  constant varchar2(300) := 'select account_code || '' - '' || account_name d, account_id r from erp_gl_accounts where company_id = :G_COMPANY_ID and is_postable = ''Y'' order by 1';
  c_no_credit constant varchar2(200) := 'erp_sec.has_role_yn(''CREDIT_CONTROLLER'', :G_COMPANY_ID) = ''N''';
  c_no_mgr    constant varchar2(200) := 'erp_sec.has_role_yn(''SALES_MANAGER'', :G_COMPANY_ID) = ''N''';
begin
  gen.start_app;
  gen.grid_titles(true);

  gen.page(100, 'Customers', 'Sales User',
           p_help => 'Customers of the current company with their classification, salesperson and the credit limit in force today.');
  r := gen.ir(100, 'Customers',
    'select c.customer_id, c.customer_code, c.customer_name, cc.category_name category, cg.group_name customer_group,' || chr(10) ||
    '       sp.salesperson_name salesperson, t.territory_name territory, c.currency_code, pt.term_name payment_term,' || chr(10) ||
    '       (select max(l.credit_limit) keep (dense_rank last order by l.valid_from) from sm_customer_credit_limits l' || chr(10) ||
    '         where l.customer_id = c.customer_id and l.valid_from <= trunc(sysdate)) credit_limit, c.tax_reg_no,' || chr(10) ||
    '       case when c.is_active = ''N'' then ''<span class="erp-badge erp-CLOSED">Inactive</span>''' || chr(10) ||
    '            when c.is_blocked = ''Y'' then ''<span class="erp-badge erp-REJECTED">Blocked</span>''' || chr(10) ||
    '            else ''<span class="erp-badge erp-OPEN">Active</span>'' end state' || chr(10) ||
    '  from sm_customers c' || chr(10) ||
    '  left join sm_customer_categories cc on cc.category_id = c.category_id' || chr(10) ||
    '  left join sm_customer_groups cg on cg.group_id = c.group_id' || chr(10) ||
    '  left join sm_salespersons sp on sp.salesperson_id = c.salesperson_id' || chr(10) ||
    '  left join sm_territories t on t.territory_id = c.territory_id' || chr(10) ||
    '  left join erp_payment_terms pt on pt.term_id = c.term_id' || chr(10) ||
    ' where c.company_id = :G_COMPANY_ID',
    10, p_link_page => 101, p_link_items => 'P101_CUSTOMER_ID', p_link_cols => 'CUSTOMER_ID',
    p_sort => 'CUSTOMER_CODE', p_sort_dir => 'ASC', p_rows => 50, p_html_cols => 'STATE',
    p_labels => 'CUSTOMER_CODE=Code;CUSTOMER_NAME=Customer;CURRENCY_CODE=Currency;TAX_REG_NO=NTN;STATE=Status',
    p_icon => 'fa-address-book-o');
  gen.button(100, r, 'CREATE', 'New Customer', 10, p_hot => true, p_icon => 'fa-plus',
             p_url => 'f?p=&APP_ID.:101:&APP_SESSION.::&DEBUG.:RP,101::', p_position => 'RIGHT_OF_IR_SEARCH_BAR');

  gen.page(101, 'Customer', 'Sales Master', p_parent => 100,
           p_help => 'Save the customer first, then add addresses, contacts, credit limits and special prices. Credit limits and blocking need the credit controller role; special prices need the sales manager role.');
  gen.reset_cols;
  gen.section('Customer', 'fa-address-book-o', 8);
  gen.c('CUSTOMER_CODE', 'Code', p_width => 3);
  gen.c('CUSTOMER_NAME', 'Name', p_width => 9);
  gen.c('CATEGORY_ID', 'Category', p_lov => c_ccat);
  gen.c('GROUP_ID', 'Group', p_lov => c_cgrp);
  gen.c('CURRENCY_CODE', 'Currency', p_default => 'erp_util.base_currency(v(''G_COMPANY_ID''))');
  gen.c('TERM_ID', 'Payment Terms');
  gen.c('PRICE_LIST_ID', 'Price List', p_lov => c_pl);
  gen.c('SALESPERSON_ID', 'Salesperson', p_lov => c_sp);
  gen.c('TERRITORY_ID', 'Territory', p_lov => c_terr);
  gen.c('DELIVERY_TERM_ID', 'Delivery Terms', p_lov => c_dt);
  gen.c('SHIPPING_METHOD_ID', 'Shipping Method', p_lov => c_ship);
  gen.section('Status', 'fa-shield', 4);
  gen.c('IS_ACTIVE', 'Active', p_width => 12);
  gen.c('IS_BLOCKED', 'Blocked', p_width => 12);
  gen.c('BLOCK_REASON', 'Reason for Blocking', p_width => 12);
  gen.section('Tax and Accounting', 'fa-percent', 12, 'OPEN');
  gen.c('TAX_CATEGORY_ID', 'Tax Category', p_lov => c_tax);
  gen.c('TAX_REG_NO', 'NTN');
  gen.c('SALES_TAX_NO', 'STRN');
  gen.c('RECEIVABLE_ACCOUNT_ID', 'Receivable Account (optional)', p_lov => c_acc);
  gen.c('SUPPLIER_ID', 'Same Party as Supplier (optional)');
  r := gen.form(101, 'Customer Header', 'SM_CUSTOMERS', 'CUSTOMER_ID', 10, p_icon => 'fa-address-book-o');

  a := gen.action_bar(101);
  gen.button(101, a, 'BACK', 'Back to List', 10, p_url => 'f?p=&APP_ID.:100:&APP_SESSION.::&DEBUG.:::', p_position => 'PREVIOUS');
  gen.button(101, a, 'SAVE', 'Save', 20, p_hot => true);

  gen.reset_cols;
  gen.c('ADDRESS_TYPE', 'Type'); gen.c('ADDRESS_LINE', 'Address'); gen.c('CITY', 'City'); gen.c('COUNTRY', 'Country');
  gen.c('IS_DEFAULT', 'Default');
  r := gen.ig(101, 'Addresses', 'SM_CUSTOMER_ADDRESSES', 'ADDRESS_ID',
    'select address_id, address_type, address_line, city, country, is_default' || chr(10) ||
    '  from sm_customer_addresses where customer_id = :P101_CUSTOMER_ID order by address_type, address_id',
    20, 'CUSTOMER_ID', 'P101_CUSTOMER_ID', p_cond => ':P101_CUSTOMER_ID is not null', p_add_label => 'Add Address',
    p_icon => 'fa-map-marker');

  gen.reset_cols;
  gen.c('CONTACT_NAME', 'Name'); gen.c('DESIGNATION', 'Designation'); gen.c('PHONE', 'Phone'); gen.c('MOBILE', 'Mobile');
  gen.c('EMAIL', 'Email'); gen.c('IS_PRIMARY', 'Primary');
  r := gen.ig(101, 'Contacts', 'SM_CUSTOMER_CONTACTS', 'CONTACT_ID',
    'select contact_id, contact_name, designation, phone, mobile, email, is_primary' || chr(10) ||
    '  from sm_customer_contacts where customer_id = :P101_CUSTOMER_ID order by contact_name',
    30, 'CUSTOMER_ID', 'P101_CUSTOMER_ID', p_cond => ':P101_CUSTOMER_ID is not null', p_add_label => 'Add Contact',
    p_icon => 'fa-phone');

  gen.reset_cols;
  gen.c('VALID_FROM', 'Valid From'); gen.c('CREDIT_LIMIT', 'Credit Limit'); gen.c('OVERDUE_DAYS_ALLOWED', 'Overdue Days Allowed');
  gen.c('REMARKS', 'Remarks');
  r := gen.ig(101, 'Credit Limits', 'SM_CUSTOMER_CREDIT_LIMITS', 'LIMIT_ID',
    'select limit_id, valid_from, credit_limit, overdue_days_allowed, remarks' || chr(10) ||
    '  from sm_customer_credit_limits where customer_id = :P101_CUSTOMER_ID order by valid_from desc',
    40, 'CUSTOMER_ID', 'P101_CUSTOMER_ID', p_ro_cond => c_no_credit, p_cond => ':P101_CUSTOMER_ID is not null',
    p_add_label => 'Add Limit', p_icon => 'fa-shield');

  gen.reset_cols;
  gen.c('ITEM_ID', 'Item'); gen.c('UOM_CODE', 'UOM', p_required => true); gen.c('MIN_QTY', 'From Quantity'); gen.c('RATE', 'Rate');
  gen.c('TAX_INCLUSIVE', 'Tax Inclusive'); gen.c('VALID_FROM', 'Valid From'); gen.c('VALID_TO', 'Valid To');
  r := gen.ig(101, 'Special Prices', 'SM_CUSTOMER_PRICES', 'CUSTOMER_PRICE_ID',
    'select customer_price_id, item_id, uom_code, min_qty, rate, tax_inclusive, valid_from, valid_to' || chr(10) ||
    '  from sm_customer_prices where customer_id = :P101_CUSTOMER_ID order by item_id, uom_code, min_qty',
    50, 'CUSTOMER_ID', 'P101_CUSTOMER_ID', p_ro_cond => c_no_mgr, p_cond => ':P101_CUSTOMER_ID is not null',
    p_add_label => 'Add Price', p_icon => 'fa-tag');

  gen.branch(101, 'f?p=&APP_ID.:101:&APP_SESSION.::&DEBUG.:RP,101:P101_CUSTOMER_ID:&P101_CUSTOMER_ID.', 100);
  gen.finish_app;
end;
/

-- 102 Categories & Groups, 103 Sales Team, 104 Regions & Territories --------------
declare
  r number;
  c_pl   constant varchar2(300) := 'select list_code || '' - '' || list_name d, price_list_id r from sm_price_lists where company_id = :G_COMPANY_ID order by 1';
  c_team constant varchar2(300) := 'select team_code || '' - '' || team_name d, team_id r from sm_sales_teams where company_id = :G_COMPANY_ID order by 1';
  c_terr constant varchar2(300) := 'select territory_code || '' - '' || territory_name d, territory_id r from sm_territories where company_id = :G_COMPANY_ID order by 1';
  c_reg  constant varchar2(300) := 'select region_code || '' - '' || region_name d, region_id r from sm_regions where company_id = :G_COMPANY_ID order by 1';
begin
  gen.start_app;
  gen.grid_titles(true);

  gen.page(102, 'Customer Categories and Groups', 'Sales Manager',
           p_help => 'A customer takes prices from the customer price list, then the group list, then the category list, then the default list.');
  gen.reset_cols;
  gen.c('CATEGORY_CODE', 'Code'); gen.c('CATEGORY_NAME', 'Name'); gen.c('PRICE_LIST_ID', 'Price List', p_lov => c_pl);
  gen.c('IS_ACTIVE', 'Active');
  r := gen.ig(102, 'Customer Categories', 'SM_CUSTOMER_CATEGORIES', 'CATEGORY_ID',
    'select category_id, category_code, category_name, price_list_id, is_active from sm_customer_categories' || chr(10) ||
    ' where company_id = :G_COMPANY_ID order by category_code', 10, p_add_label => 'Add Category', p_icon => 'fa-tags');
  gen.reset_cols;
  gen.c('GROUP_CODE', 'Code'); gen.c('GROUP_NAME', 'Name'); gen.c('PRICE_LIST_ID', 'Price List', p_lov => c_pl);
  gen.c('IS_ACTIVE', 'Active');
  r := gen.ig(102, 'Customer Groups', 'SM_CUSTOMER_GROUPS', 'GROUP_ID',
    'select group_id, group_code, group_name, price_list_id, is_active from sm_customer_groups' || chr(10) ||
    ' where company_id = :G_COMPANY_ID order by group_code', 20, p_add_label => 'Add Group', p_icon => 'fa-object-group');

  gen.page(103, 'Sales Team', 'Sales Manager', p_help => 'Sales teams and salespersons. The user name links a salesperson to an APEX login.');
  gen.reset_cols;
  gen.c('TEAM_CODE', 'Code'); gen.c('TEAM_NAME', 'Name'); gen.c('IS_ACTIVE', 'Active');
  r := gen.ig(103, 'Teams', 'SM_SALES_TEAMS', 'TEAM_ID',
    'select team_id, team_code, team_name, is_active from sm_sales_teams where company_id = :G_COMPANY_ID order by team_code',
    10, p_add_label => 'Add Team', p_icon => 'fa-users');
  gen.reset_cols;
  gen.c('SALESPERSON_CODE', 'Code'); gen.c('SALESPERSON_NAME', 'Name'); gen.c('TEAM_ID', 'Team', p_lov => c_team);
  gen.c('TERRITORY_ID', 'Territory', p_lov => c_terr); gen.c('USER_NAME', 'User (login name)'); gen.c('PHONE', 'Phone');
  gen.c('EMAIL', 'Email'); gen.c('IS_TEAM_LEAD', 'Team Lead'); gen.c('IS_ACTIVE', 'Active');
  r := gen.ig(103, 'Salespersons', 'SM_SALESPERSONS', 'SALESPERSON_ID',
    'select salesperson_id, salesperson_code, salesperson_name, team_id, territory_id, user_name, phone, email,' || chr(10) ||
    '       is_team_lead, is_active from sm_salespersons where company_id = :G_COMPANY_ID order by salesperson_code',
    20, p_add_label => 'Add Salesperson', p_icon => 'fa-user');

  gen.page(104, 'Regions and Territories', 'Sales Manager');
  gen.reset_cols;
  gen.c('REGION_CODE', 'Code'); gen.c('REGION_NAME', 'Name'); gen.c('IS_ACTIVE', 'Active');
  r := gen.ig(104, 'Regions', 'SM_REGIONS', 'REGION_ID',
    'select region_id, region_code, region_name, is_active from sm_regions where company_id = :G_COMPANY_ID order by region_code',
    10, p_add_label => 'Add Region', p_icon => 'fa-globe');
  gen.reset_cols;
  gen.c('TERRITORY_CODE', 'Code'); gen.c('TERRITORY_NAME', 'Name'); gen.c('REGION_ID', 'Region', p_lov => c_reg);
  gen.c('IS_ACTIVE', 'Active');
  r := gen.ig(104, 'Territories', 'SM_TERRITORIES', 'TERRITORY_ID',
    'select territory_id, territory_code, territory_name, region_id, is_active from sm_territories' || chr(10) ||
    ' where company_id = :G_COMPANY_ID order by territory_code', 20, p_add_label => 'Add Territory', p_icon => 'fa-map');
  gen.finish_app;
end;
/

-- 105 Price Lists, 106 Price List, 107 Customer Prices -----------------------------
declare
  r number;
  a number;
  c_stype constant varchar2(300) := 'select type_name d, sales_type_id r from sm_sales_types where company_id = :G_COMPANY_ID order by 1';
begin
  gen.start_app;
  gen.grid_titles(true);

  gen.page(105, 'Price Lists', 'Sales Manager', p_help => 'One default list per currency (and sales type) applies when a customer has no other price.');
  r := gen.ir(105, 'Price Lists',
    'select p.price_list_id, p.list_code, p.list_name, p.currency_code, s.type_name sales_type, p.valid_from, p.valid_to,' || chr(10) ||
    '       decode(p.tax_inclusive, ''Y'', ''Yes'', ''No'') tax_inclusive, decode(p.is_default, ''Y'', ''Yes'', ''No'') default_list,' || chr(10) ||
    '       decode(p.is_active, ''Y'', ''Yes'', ''No'') active,' || chr(10) ||
    '       (select count(*) from sm_price_list_items i where i.price_list_id = p.price_list_id) rates' || chr(10) ||
    '  from sm_price_lists p left join sm_sales_types s on s.sales_type_id = p.sales_type_id' || chr(10) ||
    ' where p.company_id = :G_COMPANY_ID',
    10, p_link_page => 106, p_link_items => 'P106_PRICE_LIST_ID', p_link_cols => 'PRICE_LIST_ID',
    p_sort => 'LIST_CODE', p_sort_dir => 'ASC', p_labels => 'LIST_CODE=Code;LIST_NAME=Name;CURRENCY_CODE=Currency',
    p_icon => 'fa-money');
  gen.button(105, r, 'CREATE', 'New Price List', 10, p_hot => true, p_icon => 'fa-plus',
             p_url => 'f?p=&APP_ID.:106:&APP_SESSION.::&DEBUG.:RP,106::', p_position => 'RIGHT_OF_IR_SEARCH_BAR');

  gen.page(106, 'Price List', 'Sales Manager', p_parent => 105,
           p_help => 'Save the list, then add rates. A rate from a quantity applies to orders of at least that quantity; the latest "valid from" wins.');
  gen.reset_cols;
  gen.section('Price List', 'fa-money', 12);
  gen.c('LIST_CODE', 'Code', p_width => 3); gen.c('LIST_NAME', 'Name', p_width => 6); gen.c('CURRENCY_CODE', 'Currency', p_width => 3,
        p_default => 'erp_util.base_currency(v(''G_COMPANY_ID''))');
  gen.c('SALES_TYPE_ID', 'Sales Type (empty = all)', p_lov => c_stype, p_width => 3);
  gen.c('VALID_FROM', 'Valid From', p_width => 3); gen.c('VALID_TO', 'Valid To', p_width => 3);
  gen.c('TAX_INCLUSIVE', 'Prices Include Tax', p_width => 3);
  gen.c('IS_DEFAULT', 'Default List', p_width => 3); gen.c('IS_ACTIVE', 'Active', p_width => 3);
  r := gen.form(106, 'Price List Header', 'SM_PRICE_LISTS', 'PRICE_LIST_ID', 10, p_icon => 'fa-money');
  a := gen.action_bar(106);
  gen.button(106, a, 'BACK', 'Back to List', 10, p_url => 'f?p=&APP_ID.:105:&APP_SESSION.::&DEBUG.:::', p_position => 'PREVIOUS');
  gen.button(106, a, 'SAVE', 'Save', 20, p_hot => true);
  gen.reset_cols;
  gen.c('ITEM_ID', 'Item'); gen.c('UOM_CODE', 'UOM', p_required => true); gen.c('MIN_QTY', 'From Quantity'); gen.c('RATE', 'Rate');
  gen.c('VALID_FROM', 'Valid From'); gen.c('VALID_TO', 'Valid To');
  r := gen.ig(106, 'Rates', 'SM_PRICE_LIST_ITEMS', 'PRICE_LIST_ITEM_ID',
    'select price_list_item_id, item_id, uom_code, min_qty, rate, valid_from, valid_to' || chr(10) ||
    '  from sm_price_list_items where price_list_id = :P106_PRICE_LIST_ID order by item_id, uom_code, min_qty, valid_from',
    20, 'PRICE_LIST_ID', 'P106_PRICE_LIST_ID', p_cond => ':P106_PRICE_LIST_ID is not null', p_add_label => 'Add Rate',
    p_icon => 'fa-list');
  gen.branch(106, 'f?p=&APP_ID.:106:&APP_SESSION.::&DEBUG.:RP,106:P106_PRICE_LIST_ID:&P106_PRICE_LIST_ID.', 100);

  gen.page(107, 'Customer Prices', 'Sales Manager',
           p_help => 'All customer-wise special prices. Open a customer to add or change them.');
  r := gen.ir(107, 'Customer Special Prices',
    'select c.customer_id, c.customer_code, c.customer_name, i.item_code, i.item_name, p.uom_code, p.min_qty, p.rate,' || chr(10) ||
    '       decode(p.tax_inclusive, ''Y'', ''Yes'', ''No'') tax_inclusive, p.valid_from, p.valid_to' || chr(10) ||
    '  from sm_customer_prices p' || chr(10) ||
    '  join sm_customers c on c.customer_id = p.customer_id' || chr(10) ||
    '  join erp_items i on i.item_id = p.item_id' || chr(10) ||
    ' where c.company_id = :G_COMPANY_ID',
    10, p_link_page => 101, p_link_items => 'P101_CUSTOMER_ID', p_link_cols => 'CUSTOMER_ID',
    p_sort => 'CUSTOMER_CODE', p_sort_dir => 'ASC', p_rows => 50,
    p_labels => 'CUSTOMER_CODE=Code;CUSTOMER_NAME=Customer;UOM_CODE=UOM;MIN_QTY=From Quantity', p_icon => 'fa-tag');
  gen.finish_app;
end;
/

-- 108 Discount Policies, 109 Sales Tax Rules --------------------------------------
declare
  r number;
  c_ccat constant varchar2(300) := 'select category_code || '' - '' || category_name d, category_id r from sm_customer_categories where company_id = :G_COMPANY_ID order by 1';
  c_cust constant varchar2(300) := 'select category_name d, tax_category_id r from sm_tax_categories where company_id = :G_COMPANY_ID and applies_to = ''CUSTOMER'' order by 1';
  c_item constant varchar2(300) := 'select category_name d, tax_category_id r from sm_tax_categories where company_id = :G_COMPANY_ID and applies_to = ''ITEM'' order by 1';
  c_tax  constant varchar2(300) := 'select tax_code || '' - '' || tax_name d, tax_id r from erp_taxes where company_id = :G_COMPANY_ID and tax_type = ''SALES'' order by 1';
begin
  gen.start_app;
  gen.grid_titles(true);

  gen.page(108, 'Discount Policies', 'Sales Manager',
           p_help => 'Highest discount allowed without approval. Leave a scope empty for "any"; the most specific policy wins. Choose an item or an item category, not both.');
  gen.reset_cols;
  gen.c('POLICY_NAME', 'Policy'); gen.c('CUSTOMER_CATEGORY_ID', 'Customer Category', p_lov => c_ccat);
  gen.c('ITEM_CATEGORY_ID', 'Item Category'); gen.c('ITEM_ID', 'Item'); gen.c('MAX_DISCOUNT_PCT', 'Max Discount %');
  gen.c('VALID_FROM', 'Valid From'); gen.c('VALID_TO', 'Valid To'); gen.c('IS_ACTIVE', 'Active');
  r := gen.ig(108, 'Discount Policies', 'SM_DISCOUNT_POLICIES', 'POLICY_ID',
    'select policy_id, policy_name, customer_category_id, item_category_id, item_id, max_discount_pct, valid_from, valid_to,' || chr(10) ||
    '       is_active from sm_discount_policies where company_id = :G_COMPANY_ID order by policy_name',
    10, p_add_label => 'Add Policy', p_icon => 'fa-percent');

  gen.page(109, 'Sales Tax Rules', 'Sales Tax',
           p_help => 'The rule for a customer tax category and an item tax category gives the sales tax code. Tax codes and rates are kept on the Taxes page with type SALES.');
  gen.reset_cols;
  gen.c('CUSTOMER_TAX_CAT_ID', 'Customer Category', p_lov => c_cust); gen.c('ITEM_TAX_CAT_ID', 'Item Category', p_lov => c_item);
  gen.c('TAX_ID', 'Sales Tax', p_lov => c_tax); gen.c('FURTHER_TAX_ID', 'Further Tax', p_lov => c_tax);
  gen.c('VALID_FROM', 'Valid From');
  r := gen.ig(109, 'Tax Rules', 'SM_TAX_RULES', 'TAX_RULE_ID',
    'select tax_rule_id, customer_tax_cat_id, item_tax_cat_id, tax_id, further_tax_id, valid_from from sm_tax_rules' || chr(10) ||
    ' where company_id = :G_COMPANY_ID order by customer_tax_cat_id, item_tax_cat_id, valid_from', 10,
    p_add_label => 'Add Rule', p_icon => 'fa-random');
  gen.reset_cols;
  gen.c('CATEGORY_CODE', 'Code'); gen.c('CATEGORY_NAME', 'Name'); gen.c('APPLIES_TO', 'Applies To'); gen.c('IS_ACTIVE', 'Active');
  r := gen.ig(109, 'Tax Categories', 'SM_TAX_CATEGORIES', 'TAX_CATEGORY_ID',
    'select tax_category_id, category_code, category_name, applies_to, is_active from sm_tax_categories' || chr(10) ||
    ' where company_id = :G_COMPANY_ID order by applies_to, category_code', 20, p_add_label => 'Add Tax Category', p_icon => 'fa-tags');
  r := gen.ir(109, 'Sales Tax Codes',
    'select tax_code, tax_name, rate_pct, decode(is_active, ''Y'', ''Yes'', ''No'') active from erp_taxes' || chr(10) ||
    ' where company_id = :G_COMPANY_ID and tax_type = ''SALES''', 30, p_search => false, p_sort => 'TAX_CODE',
    p_sort_dir => 'ASC', p_labels => 'RATE_PCT=Rate %', p_icon => 'fa-percent');
  gen.finish_app;
end;
/

-- 110 Delivery & Transport, 111 Sales & Charge Types -------------------------------
declare
  r number;
  c_acc constant varchar2(300) := 'select account_code || '' - '' || account_name d, account_id r from erp_gl_accounts where company_id = :G_COMPANY_ID and is_postable = ''Y'' order by 1';
begin
  gen.start_app;
  gen.grid_titles(true);

  gen.page(110, 'Delivery and Transport', 'Sales Manager');
  gen.reset_cols;
  gen.c('TERM_CODE', 'Code'); gen.c('TERM_NAME', 'Name'); gen.c('IS_ACTIVE', 'Active');
  r := gen.ig(110, 'Delivery Terms', 'SM_DELIVERY_TERMS', 'DELIVERY_TERM_ID',
    'select delivery_term_id, term_code, term_name, is_active from sm_delivery_terms where company_id = :G_COMPANY_ID order by term_code',
    10, p_add_label => 'Add Term', p_icon => 'fa-handshake-o');
  gen.reset_cols;
  gen.c('METHOD_CODE', 'Code'); gen.c('METHOD_NAME', 'Name'); gen.c('IS_ACTIVE', 'Active');
  r := gen.ig(110, 'Shipping Methods', 'SM_SHIPPING_METHODS', 'SHIPPING_METHOD_ID',
    'select shipping_method_id, method_code, method_name, is_active from sm_shipping_methods where company_id = :G_COMPANY_ID order by method_code',
    20, p_add_label => 'Add Method', p_icon => 'fa-road');
  gen.reset_cols;
  gen.c('TRANSPORTER_CODE', 'Code'); gen.c('TRANSPORTER_NAME', 'Name'); gen.c('CONTACT_PERSON', 'Contact'); gen.c('PHONE', 'Phone');
  gen.c('ADDRESS', 'Address'); gen.c('TAX_REG_NO', 'NTN'); gen.c('IS_ACTIVE', 'Active');
  r := gen.ig(110, 'Transporters', 'SM_TRANSPORTERS', 'TRANSPORTER_ID',
    'select transporter_id, transporter_code, transporter_name, contact_person, phone, address, tax_reg_no, is_active' || chr(10) ||
    '  from sm_transporters where company_id = :G_COMPANY_ID order by transporter_code', 30,
    p_add_label => 'Add Transporter', p_icon => 'fa-truck');

  gen.page(111, 'Sales and Charge Types', 'Sales Manager',
           p_help => 'Charge types are the freight, finance and other lines of an invoice. BILLED charges the customer; ABSORBED is the company''s own cost. Empty accounts use the posting account defaults.');
  gen.reset_cols;
  gen.c('TYPE_CODE', 'Code'); gen.c('TYPE_NAME', 'Name'); gen.c('IS_EXPORT', 'Export'); gen.c('IS_ACTIVE', 'Active');
  r := gen.ig(111, 'Sales Types', 'SM_SALES_TYPES', 'SALES_TYPE_ID',
    'select sales_type_id, type_code, type_name, is_export, is_active from sm_sales_types where company_id = :G_COMPANY_ID order by type_code',
    10, p_add_label => 'Add Sales Type', p_icon => 'fa-tags');
  gen.reset_cols;
  gen.c('CHARGE_CODE', 'Code'); gen.c('CHARGE_NAME', 'Name'); gen.c('CHARGE_CLASS', 'Class'); gen.c('DEFAULT_TREATMENT', 'Treatment');
  gen.c('IS_TAXABLE', 'Taxable'); gen.c('ALLOC_METHOD', 'Spread By');
  gen.c('INCOME_ACCOUNT_ID', 'Income Account', p_lov => c_acc); gen.c('EXPENSE_ACCOUNT_ID', 'Expense Account', p_lov => c_acc);
  gen.c('ACCRUAL_ACCOUNT_ID', 'Accrual Account', p_lov => c_acc); gen.c('IS_ACTIVE', 'Active');
  r := gen.ig(111, 'Charge Types', 'SM_CHARGE_TYPES', 'CHARGE_TYPE_ID',
    'select charge_type_id, charge_code, charge_name, charge_class, default_treatment, is_taxable, alloc_method,' || chr(10) ||
    '       income_account_id, expense_account_id, accrual_account_id, is_active' || chr(10) ||
    '  from sm_charge_types where company_id = :G_COMPANY_ID order by charge_code', 20,
    p_add_label => 'Add Charge Type', p_icon => 'fa-calculator');
  gen.finish_app;
end;
/

-- 112 Item Sales Settings, 113 Sales Settings --------------------------------------
declare
  r number;
  a number;
  c_itax constant varchar2(300) := 'select category_name d, tax_category_id r from sm_tax_categories where company_id = :G_COMPANY_ID and applies_to = ''ITEM'' order by 1';
  c_ctax constant varchar2(300) := 'select category_name d, tax_category_id r from sm_tax_categories where company_id = :G_COMPANY_ID and applies_to = ''CUSTOMER'' order by 1';
  c_acc  constant varchar2(300) := 'select account_code || '' - '' || account_name d, account_id r from erp_gl_accounts where company_id = :G_COMPANY_ID and is_postable = ''Y'' order by 1';
  c_uom  constant varchar2(300) := 'select uom_code || '' - '' || uom_name d, uom_code r from erp_uoms order by 1';
begin
  gen.start_app;
  gen.grid_titles(true);

  gen.page(112, 'Item Sales Settings', 'Sales Manager',
           p_help => 'Sales attributes of the existing items and item categories. Items themselves are maintained under Master Data.');
  gen.reset_cols;
  gen.c('ITEM_CODE', 'Code', 'R'); gen.c('ITEM_NAME', 'Item', 'R'); gen.c('STOCK_UOM', 'Stock UOM', 'R');
  gen.c('IS_SALEABLE', 'Saleable', p_lov => 'STATIC2:Yes;Y,No;N'); gen.c('TAX_CATEGORY_ID', 'Tax Category', p_lov => c_itax);
  gen.c('SALES_UOM', 'Sales UOM', p_lov => c_uom); gen.c('MIN_PRICE', 'Minimum Price'); gen.c('HS_CODE', 'HS Code');
  r := gen.ig(112, 'Items for Sale', 'SM_ITEM_SALES', 'ITEM_ID',
    'select i.item_id, i.item_code, i.item_name, i.uom_code stock_uom, nvl(s.is_saleable, ''Y'') is_saleable,' || chr(10) ||
    '       s.tax_category_id, s.sales_uom, s.min_price, s.hs_code' || chr(10) ||
    '  from erp_items i left join sm_item_sales s on s.item_id = i.item_id' || chr(10) ||
    ' where i.company_id = :G_COMPANY_ID and i.is_active = ''Y'' order by i.item_code', 10, p_ops => 'u', p_company => false,
    p_dml => 'begin' || chr(10) ||
             '  if :APEX$ROW_STATUS = ''U'' then' || chr(10) ||
             '    merge into sm_item_sales t' || chr(10) ||
             '    using (select item_id from erp_items where item_id = :ITEM_ID and company_id = :G_COMPANY_ID) s' || chr(10) ||
             '       on (t.item_id = s.item_id)' || chr(10) ||
             '     when matched then update set t.is_saleable = nvl(:IS_SALEABLE, ''Y''), t.tax_category_id = :TAX_CATEGORY_ID,' || chr(10) ||
             '          t.sales_uom = :SALES_UOM, t.min_price = :MIN_PRICE, t.hs_code = :HS_CODE' || chr(10) ||
             '     when not matched then insert (item_id, company_id, is_saleable, tax_category_id, sales_uom, min_price, hs_code)' || chr(10) ||
             '          values (s.item_id, :G_COMPANY_ID, nvl(:IS_SALEABLE, ''Y''), :TAX_CATEGORY_ID, :SALES_UOM, :MIN_PRICE, :HS_CODE);' || chr(10) ||
             '  end if;' || chr(10) ||
             'end;', p_icon => 'fa-cube');
  gen.reset_cols;
  gen.c('ITEM_ID', 'Item'); gen.c('UOM_CODE', 'Unit', p_required => true); gen.c('FACTOR', 'Stock Units in One');
  r := gen.ig(112, 'Alternate Units', 'SM_ITEM_UOM', 'ITEM_UOM_ID',
    'select u.item_uom_id, u.item_id, u.uom_code, u.factor from sm_item_uom u join erp_items i on i.item_id = u.item_id' || chr(10) ||
    ' where i.company_id = :G_COMPANY_ID order by i.item_code, u.uom_code', 20, p_add_label => 'Add Unit', p_icon => 'fa-balance-scale');
  gen.reset_cols;
  gen.c('CATEGORY_CODE', 'Code', 'R'); gen.c('CATEGORY_NAME', 'Item Category', 'R');
  gen.c('REVENUE_ACCOUNT_ID', 'Revenue Account', p_lov => c_acc); gen.c('COGS_ACCOUNT_ID', 'Cost of Sales Account', p_lov => c_acc);
  gen.c('RETURN_ACCOUNT_ID', 'Sales Return Account', p_lov => c_acc);
  r := gen.ig(112, 'Accounts by Item Category', 'SM_ITEM_CATEGORY_SALES', 'CATEGORY_ID',
    'select c.category_id, c.category_code, c.category_name, s.revenue_account_id, s.cogs_account_id, s.return_account_id' || chr(10) ||
    '  from erp_item_categories c left join sm_item_category_sales s on s.category_id = c.category_id' || chr(10) ||
    ' where c.company_id = :G_COMPANY_ID order by c.category_code', 30, p_ops => 'u', p_company => false,
    p_dml => 'begin' || chr(10) ||
             '  if :APEX$ROW_STATUS = ''U'' then' || chr(10) ||
             '    merge into sm_item_category_sales t' || chr(10) ||
             '    using (select category_id from erp_item_categories where category_id = :CATEGORY_ID and company_id = :G_COMPANY_ID) s' || chr(10) ||
             '       on (t.category_id = s.category_id)' || chr(10) ||
             '     when matched then update set t.revenue_account_id = :REVENUE_ACCOUNT_ID,' || chr(10) ||
             '          t.cogs_account_id = :COGS_ACCOUNT_ID, t.return_account_id = :RETURN_ACCOUNT_ID' || chr(10) ||
             '     when not matched then insert (category_id, company_id, revenue_account_id, cogs_account_id, return_account_id)' || chr(10) ||
             '          values (s.category_id, :G_COMPANY_ID, :REVENUE_ACCOUNT_ID, :COGS_ACCOUNT_ID, :RETURN_ACCOUNT_ID);' || chr(10) ||
             '  end if;' || chr(10) ||
             'end;', p_icon => 'fa-sitemap');

  gen.page(113, 'Sales Settings', 'Sales Manager', p_help => 'Company-wide defaults for the sales cycle.');
  gen.reset_cols;
  gen.section('Stock and Tax', 'fa-cubes', 12);
  gen.c('STOCK_POST_EVENT', 'Stock Leaves Inventory At', p_lov => 'STATIC2:Outward gate pass;OGP,Delivery challan;DC');
  gen.c('DEFAULT_TAX_INCLUSIVE', 'Prices Include Tax by Default');
  gen.c('DEFAULT_CUSTOMER_TAX_CAT', 'Default Customer Tax Category', p_lov => c_ctax);
  gen.c('DEFAULT_ITEM_TAX_CAT', 'Default Item Tax Category', p_lov => c_itax);
  gen.section('Controls', 'fa-shield', 12);
  gen.c('DEFAULT_MAX_DISCOUNT_PCT', 'Discount Allowed without Policy %');
  gen.c('QUOTE_VALID_DAYS', 'Quotation Valid for (days)');
  gen.c('CHECK_OVERDUE', 'Check Overdue Invoices');
  gen.c('COUNT_OPEN_ORDERS', 'Count Open Orders in Credit Exposure');
  r := gen.form(113, 'Sales Settings', 'SM_SALES_SETTINGS', 'COMPANY_ID', 10, p_icon => 'fa-sliders');
  gen.process(113, 'Current company', ':P113_COMPANY_ID := :G_COMPANY_ID;', 5, p_point => 'BEFORE_HEADER');
  a := gen.action_bar(113);
  gen.button(113, a, 'SAVE', 'Save', 10, p_hot => true);
  gen.branch(113, 'f?p=&APP_ID.:113:&APP_SESSION.::&DEBUG.:::', 100);
  gen.finish_app;
end;
/
