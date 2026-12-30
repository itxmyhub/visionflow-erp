-- =============================================================================
-- Purchase ERP - 15: reports (40-54), master data (60-69), administration (70-77)
-- =============================================================================

-- Reports -------------------------------------------------------------------------
declare
  r number;
  c_doc constant varchar2(200) := '''<a href="'' || erp_app.doc_url(doc_type, doc_id) || ''">'' || apex_escape.html(doc_no) || ''</a>''';
begin
  gen.start_app;

  gen.page(40, 'Stock on Hand', 'ERP User', p_help => 'Quantity and weighted-average value per item and warehouse. "Below Reorder" flags items at or under their reorder level.');
  r := gen.ir(40, 'Stock on Hand',
    'select wh_code, wh_name, item_code, item_name, category_name, uom_code, qty_on_hand, avg_cost, stock_value,' || chr(10) ||
    '       reorder_level, below_reorder' || chr(10) ||
    '  from erp_stock_v where company_id = :G_COMPANY_ID',
    10, p_sort => 'ITEM_CODE', p_sort_dir => 'ASC', p_rows => 50, p_icon => 'fa-cubes',
    p_sum => 'STOCK_VALUE');

  gen.page(41, 'Stock Card', 'ERP User', p_help => 'Every stock movement with the running quantity and value per item and warehouse.');
  r := gen.ir(41, 'Stock Card',
    'select txn_id, txn_date, wh_name, item_code, item_name, txn_type, doc_type, doc_id, ' || c_doc || ' document,' || chr(10) ||
    '       qty_in, qty_out, unit_cost, value_in, value_out, balance_qty, balance_value' || chr(10) ||
    '  from erp_stock_card_v where company_id = :G_COMPANY_ID',
    10, p_html_cols => 'DOCUMENT', p_sort => 'TXN_ID', p_rows => 50,
    p_show => 'TXN_DATE,WH_NAME,ITEM_CODE,ITEM_NAME,TXN_TYPE,DOC_TYPE,DOCUMENT,QTY_IN,QTY_OUT,UNIT_COST,VALUE_IN,VALUE_OUT,BALANCE_QTY,BALANCE_VALUE',
    p_labels => 'WH_NAME=Warehouse', p_icon => 'fa-exchange', p_sum => 'VALUE_IN,VALUE_OUT');

  gen.page(42, 'Supplier Ledger', 'ERP User', p_help => 'Invoices (credit), payments and debit notes (debit) per supplier with the running balance.');
  r := gen.ir(42, 'Supplier Ledger',
    'select entry_id, entry_date, supplier_code, supplier_name, doc_name, doc_type, doc_id, ' || c_doc || ' document,' || chr(10) ||
    '       ref_no, narration, debit, credit, running_balance, currency_code, fc_debit, fc_credit' || chr(10) ||
    '  from pur_supplier_ledger_v where company_id = :G_COMPANY_ID',
    10, p_html_cols => 'DOCUMENT', p_sort => 'ENTRY_ID', p_rows => 50,
    p_show => 'ENTRY_DATE,SUPPLIER_CODE,SUPPLIER_NAME,DOC_NAME,DOCUMENT,REF_NO,NARRATION,DEBIT,CREDIT,RUNNING_BALANCE,CURRENCY_CODE,FC_DEBIT,FC_CREDIT',
    p_labels => 'DOC_NAME=Document Type;REF_NO=Reference;FC_DEBIT=Debit (FC);FC_CREDIT=Credit (FC)', p_icon => 'fa-book',
    p_sum => 'DEBIT,CREDIT');

  gen.page(43, 'Supplier Balances', 'ERP User', p_help => 'Amount owed to each supplier (credits less debits).');
  r := gen.ir(43, 'Supplier Balances',
    'select supplier_code, supplier_name, is_blocked, total_credit, total_debit, balance' || chr(10) ||
    '  from pur_supplier_balance_v where company_id = :G_COMPANY_ID',
    10, p_sort => 'BALANCE', p_rows => 50, p_labels => 'IS_BLOCKED=Blocked', p_icon => 'fa-users',
    p_sum => 'TOTAL_CREDIT,TOTAL_DEBIT,BALANCE');

  gen.page(44, 'Outstanding Invoices', 'ERP User', p_help => 'Posted invoices with an open balance, aged by due date.');
  r := gen.ir(44, 'Outstanding Invoices',
    'select inv_id, inv_no, inv_date, supplier_name, supplier_inv_no, supplier_inv_date, due_date, net_payable, paid_amount,' || chr(10) ||
    '       returned_amount, balance, overdue_days, aging_bucket' || chr(10) ||
    '  from pur_inv_outstanding_v where company_id = :G_COMPANY_ID',
    10, 25, 'P25_INV_ID', 'INV_ID', p_sort => 'DUE_DATE', p_sort_dir => 'ASC', p_rows => 50,
    p_labels => 'INV_NO=Invoice No.;SUPPLIER_INV_NO=Supplier Inv. No.;RETURNED_AMOUNT=Debit Notes', p_icon => 'fa-clock-o',
    p_sum => 'NET_PAYABLE,PAID_AMOUNT,RETURNED_AMOUNT,BALANCE');

  gen.page(45, 'PO Status', 'ERP User', p_help => 'Ordered, at gate, accepted, received, returned and invoiced quantities for every PO line, with the value still to receive.');
  r := gen.ir(45, 'Purchase Order Lines',
    'select po_id, po_no, po_date, delivery_date, po_status, supplier_name, wh_name, line_no, item_code, item_name, uom_code,' || chr(10) ||
    '       qty, rate, net_amount, gate_qty, accepted_qty, rejected_qty, received_qty, returned_qty, invoiced_qty,' || chr(10) ||
    '       pending_qty, pending_value_base, is_overdue, line_status' || chr(10) ||
    '  from pur_po_status_v where company_id = :G_COMPANY_ID',
    10, 17, 'P17_PO_ID', 'PO_ID', p_sort => 'PO_NO', p_rows => 50,
    p_labels => 'PO_NO=PO No.;WH_NAME=Warehouse;PENDING_VALUE_BASE=Pending Value;IS_OVERDUE=Overdue', p_icon => 'fa-tasks',
    p_sum => 'PENDING_VALUE_BASE');

  gen.page(46, 'GRNI - Received Not Invoiced', 'ERP User', p_help => 'Goods received into stock that the supplier has not invoiced yet. The total equals the GRNI account balance.');
  r := gen.ir(46, 'Received, Not Invoiced',
    'select grn_id, grn_no, grn_date, po_no, supplier_name, item_code, item_name, qty, invoiced_qty, returned_qty,' || chr(10) ||
    '       uninvoiced_qty, unit_cost, uninvoiced_value, age_days' || chr(10) ||
    '  from pur_grni_v where company_id = :G_COMPANY_ID',
    10, 23, 'P23_GRN_ID', 'GRN_ID', p_sort => 'GRN_DATE', p_sort_dir => 'ASC', p_rows => 50,
    p_labels => 'GRN_NO=GRN No.;PO_NO=PO No.', p_icon => 'fa-inbox', p_sum => 'UNINVOICED_VALUE');

  gen.page(47, 'Landed Cost', 'ERP User', p_help => 'Per invoice line: goods value, allocated freight / finance / overhead / other charges and the resulting landed unit cost against the GRN cost.');
  r := gen.ir(47, 'Landed Cost Analysis',
    'select inv_id, inv_no, inv_date, inv_status, supplier_name, supplier_inv_no, currency_code, exch_rate, line_no,' || chr(10) ||
    '       item_code, item_name, qty, rate, base_goods, base_tax, freight_alloc, finance_alloc, overhead_alloc, other_alloc,' || chr(10) ||
    '       total_charges, landed_value, landed_unit_cost, grn_unit_cost, unit_cost_uplift' || chr(10) ||
    '  from pur_landed_cost_v where company_id = :G_COMPANY_ID',
    10, 25, 'P25_INV_ID', 'INV_ID', p_sort => 'INV_NO', p_rows => 50,
    p_labels => 'INV_NO=Invoice No.;SUPPLIER_INV_NO=Supplier Inv. No.;BASE_GOODS=Goods (base);BASE_TAX=Tax (base)', p_icon => 'fa-calculator',
    p_sum => 'BASE_GOODS,BASE_TAX,FREIGHT_ALLOC,FINANCE_ALLOC,OVERHEAD_ALLOC,OTHER_ALLOC,TOTAL_CHARGES,LANDED_VALUE');

  gen.page(48, 'Purchase Register', 'ERP User', p_help => 'Posted purchase invoices and debit notes with goods, tax, charges and net amounts.');
  r := gen.ir(48, 'Purchase Register',
    'select doc_date, doc_type, doc_id, ' || c_doc || ' document, supplier_name, ref_no, goods_amount, tax_amount, charges, net_amount' || chr(10) ||
    '  from pur_purchase_register_v where company_id = :G_COMPANY_ID',
    10, p_html_cols => 'DOCUMENT', p_sort => 'DOC_DATE', p_rows => 50,
    p_show => 'DOC_DATE,DOC_TYPE,DOCUMENT,SUPPLIER_NAME,REF_NO,GOODS_AMOUNT,TAX_AMOUNT,CHARGES,NET_AMOUNT',
    p_labels => 'REF_NO=Supplier Ref.', p_icon => 'fa-list-alt',
    p_sum => 'GOODS_AMOUNT,TAX_AMOUNT,CHARGES,NET_AMOUNT');

  gen.page(49, 'Requisition Status', 'ERP User', p_help => 'Requested, ordered and pending quantities per requisition line.');
  r := gen.ir(49, 'Requisition Lines',
    'select pr_id, pr_no, pr_date, required_date, priority, pr_status, dept_name, requested_by, line_no, item_code, item_name,' || chr(10) ||
    '       uom_code, qty, ordered_qty, pending_qty, est_rate, est_amount, line_status' || chr(10) ||
    '  from pur_pr_status_v where company_id = :G_COMPANY_ID',
    10, 11, 'P11_PR_ID', 'PR_ID', p_sort => 'PR_NO', p_rows => 50, p_labels => 'PR_NO=PR No.;DEPT_NAME=Department', p_icon => 'fa-file-text-o');

  gen.page(51, 'Trial Balance', 'ERP User', p_help => 'Debit and credit totals per account from all posted vouchers. Total debits equal total credits.');
  r := gen.ir(51, 'Trial Balance',
    'select account_code, account_name, account_type, debit, credit, balance' || chr(10) ||
    '  from erp_trial_balance_v where company_id = :G_COMPANY_ID',
    10, p_sort => 'ACCOUNT_CODE', p_sort_dir => 'ASC', p_rows => 100, p_icon => 'fa-balance-scale',
    p_sum => 'DEBIT,CREDIT');

  gen.page(52, 'GL Vouchers', 'ERP User', p_help => 'Journal lines of every voucher posted by the purchase cycle.');
  r := gen.ir(52, 'Voucher Lines',
    'select voucher_no, voucher_date, source_doc_type, source_doc_no, voucher_narration, line_no, account_code, account_name,' || chr(10) ||
    '       account_type, debit, credit, supplier_name, item_code, narration' || chr(10) ||
    '  from erp_gl_lines_v where company_id = :G_COMPANY_ID',
    10, p_sort => 'VOUCHER_NO', p_rows => 50,
    p_labels => 'SOURCE_DOC_TYPE=Source;SOURCE_DOC_NO=Source No.;VOUCHER_NARRATION=Voucher Narration', p_icon => 'fa-book',
    p_sum => 'DEBIT,CREDIT');

  gen.page(54, 'Audit Trail', 'ERP Admin', p_help => 'Every insert, update and delete on ERP tables with the old and new row values, who made it and when.');
  r := gen.ir(54, 'Audit Trail',
    'select audit_id, changed_at, changed_by, table_name, pk_value, action,' || chr(10) ||
    '       dbms_lob.substr(old_values, 3000, 1) old_values, dbms_lob.substr(new_values, 3000, 1) new_values' || chr(10) ||
    '  from erp_audit_trail_v',
    10, p_sort => 'AUDIT_ID', p_rows => 50, p_show => 'CHANGED_AT,CHANGED_BY,TABLE_NAME,PK_VALUE,ACTION,OLD_VALUES,NEW_VALUES',
    p_labels => 'PK_VALUE=Key', p_icon => 'fa-history');

  gen.finish_app;
end;
/

-- Master data (editable grids) ----------------------------------------------------------
declare
  r number;
  c_input constant varchar2(400) := 'select tax_code || '' - '' || tax_name d, tax_id r from erp_taxes where company_id = :G_COMPANY_ID and tax_type = ''INPUT'' order by 1';
  c_wht   constant varchar2(400) := 'select tax_code || '' - '' || tax_name d, tax_id r from erp_taxes where company_id = :G_COMPANY_ID and tax_type = ''WHT'' order by 1';
  c_post  constant varchar2(400) := 'select account_code || '' - '' || account_name d, account_id r from erp_gl_accounts where company_id = :G_COMPANY_ID and is_postable = ''Y'' order by 1';
begin
  gen.start_app;

  gen.page(60, 'Items', 'Master Data', p_help => 'Items you buy. Stock items are valued at weighted average cost; "QC Required" sends receipts through inspection. Last purchase rate is updated by posted invoices.');
  gen.reset_cols;
  gen.c('ITEM_CODE', 'Code'); gen.c('ITEM_NAME', 'Name'); gen.c('CATEGORY_ID', 'Category'); gen.c('UOM_CODE', 'UOM');
  gen.c('ITEM_TYPE', 'Type'); gen.c('INSPECTION_REQUIRED', 'QC Required'); gen.c('DEFAULT_TAX_ID', 'Default Tax', p_lov => c_input);
  gen.c('REORDER_LEVEL', 'Reorder Level'); gen.c('LAST_PURCHASE_RATE', 'Last Rate', 'R'); gen.c('SPECIFICATION', 'Specification');
  gen.c('IS_ACTIVE', 'Active');
  r := gen.ig(60, 'Items', 'ERP_ITEMS', 'ITEM_ID',
    'select item_id, item_code, item_name, category_id, uom_code, item_type, inspection_required, default_tax_id,' || chr(10) ||
    '       reorder_level, last_purchase_rate, specification, is_active' || chr(10) ||
    '  from erp_items where company_id = :G_COMPANY_ID order by item_code',
    10, p_add_label => 'Add Item', p_icon => 'fa-cube');

  gen.page(61, 'Item Categories', 'Master Data', p_help => 'Item categories; optional inventory / expense accounts override the defaults in Posting Accounts.');
  gen.reset_cols;
  gen.c('CATEGORY_CODE', 'Code'); gen.c('CATEGORY_NAME', 'Name');
  gen.c('INVENTORY_ACCOUNT_ID', 'Inventory Account', p_lov => c_post); gen.c('EXPENSE_ACCOUNT_ID', 'Expense Account', p_lov => c_post);
  gen.c('IS_ACTIVE', 'Active');
  r := gen.ig(61, 'Item Categories', 'ERP_ITEM_CATEGORIES', 'CATEGORY_ID',
    'select category_id, category_code, category_name, inventory_account_id, expense_account_id, is_active' || chr(10) ||
    '  from erp_item_categories where company_id = :G_COMPANY_ID order by category_code',
    10, p_add_label => 'Add Category', p_icon => 'fa-tags');

  gen.page(62, 'Suppliers', 'Master Data', p_help => 'Supplier codes, names and NTN must be unique. Blocked suppliers cannot receive new quotations or orders.');
  gen.reset_cols;
  gen.c('SUPPLIER_CODE', 'Code'); gen.c('SUPPLIER_NAME', 'Name'); gen.c('TAX_REG_NO', 'NTN'); gen.c('SALES_TAX_NO', 'STRN');
  gen.c('CONTACT_PERSON', 'Contact'); gen.c('PHONE', 'Phone'); gen.c('EMAIL', 'Email'); gen.c('CITY', 'City'); gen.c('ADDRESS', 'Address');
  gen.c('CURRENCY_CODE', 'Currency'); gen.c('TERM_ID', 'Payment Terms'); gen.c('WHT_TAX_ID', 'Withholding Tax', p_lov => c_wht);
  gen.c('PAYABLE_ACCOUNT_ID', 'Payable Account', p_lov => c_post); gen.c('CREDIT_LIMIT', 'Credit Limit');
  gen.c('IS_BLOCKED', 'Blocked'); gen.c('IS_ACTIVE', 'Active');
  r := gen.ig(62, 'Suppliers', 'ERP_SUPPLIERS', 'SUPPLIER_ID',
    'select supplier_id, supplier_code, supplier_name, tax_reg_no, sales_tax_no, contact_person, phone, email, city, address,' || chr(10) ||
    '       currency_code, term_id, wht_tax_id, payable_account_id, credit_limit, is_blocked, is_active' || chr(10) ||
    '  from erp_suppliers where company_id = :G_COMPANY_ID order by supplier_code',
    10, p_add_label => 'Add Supplier', p_icon => 'fa-users');

  gen.page(63, 'Units of Measure', 'Master Data');
  gen.reset_cols;
  gen.c('UOM_CODE', 'Code'); gen.c('UOM_NAME', 'Name'); gen.c('IS_ACTIVE', 'Active');
  r := gen.ig(63, 'Units of Measure', 'ERP_UOMS', 'UOM_CODE',
    'select uom_code, uom_name, is_active from erp_uoms order by uom_code', 10, p_add_label => 'Add UOM', p_company => false, p_icon => 'fa-balance-scale');

  gen.page(64, 'Taxes', 'Master Data', p_help => 'INPUT taxes apply to purchases (GST); WHT taxes are withheld from supplier payments.');
  gen.reset_cols;
  gen.c('TAX_CODE', 'Code'); gen.c('TAX_NAME', 'Name'); gen.c('TAX_TYPE', 'Type'); gen.c('RATE_PCT', 'Rate %');
  gen.c('IS_RECOVERABLE', 'Recoverable'); gen.c('ACCOUNT_ID', 'Account (optional)', p_lov => c_post); gen.c('IS_ACTIVE', 'Active');
  r := gen.ig(64, 'Taxes', 'ERP_TAXES', 'TAX_ID',
    'select tax_id, tax_code, tax_name, tax_type, rate_pct, is_recoverable, account_id, is_active' || chr(10) ||
    '  from erp_taxes where company_id = :G_COMPANY_ID order by tax_code', 10, p_add_label => 'Add Tax', p_icon => 'fa-percent');

  gen.page(65, 'Payment Terms', 'Master Data');
  gen.reset_cols;
  gen.c('TERM_CODE', 'Code'); gen.c('TERM_NAME', 'Name'); gen.c('DUE_DAYS', 'Due Days'); gen.c('IS_ACTIVE', 'Active');
  r := gen.ig(65, 'Payment Terms', 'ERP_PAYMENT_TERMS', 'TERM_ID',
    'select term_id, term_code, term_name, due_days, is_active from erp_payment_terms where company_id = :G_COMPANY_ID order by due_days',
    10, p_add_label => 'Add Term', p_icon => 'fa-calendar');

  gen.page(66, 'Warehouses', 'Master Data');
  gen.reset_cols;
  gen.c('WH_CODE', 'Code'); gen.c('WH_NAME', 'Name'); gen.c('BRANCH_ID', 'Branch'); gen.c('IS_ACTIVE', 'Active');
  r := gen.ig(66, 'Warehouses', 'ERP_WAREHOUSES', 'WAREHOUSE_ID',
    'select warehouse_id, wh_code, wh_name, branch_id, is_active from erp_warehouses where company_id = :G_COMPANY_ID order by wh_code',
    10, p_add_label => 'Add Warehouse', p_icon => 'fa-building');

  gen.page(67, 'Departments', 'Master Data');
  gen.reset_cols;
  gen.c('DEPT_CODE', 'Code'); gen.c('DEPT_NAME', 'Name'); gen.c('IS_ACTIVE', 'Active');
  r := gen.ig(67, 'Departments', 'ERP_DEPARTMENTS', 'DEPT_ID',
    'select dept_id, dept_code, dept_name, is_active from erp_departments where company_id = :G_COMPANY_ID order by dept_code',
    10, p_add_label => 'Add Department', p_icon => 'fa-sitemap');

  gen.page(68, 'Bank Accounts', 'Master Data', p_help => 'Bank and cash accounts used for supplier payments, each linked to its GL account.');
  gen.reset_cols;
  gen.c('ACCOUNT_TITLE', 'Title'); gen.c('BANK_NAME', 'Bank'); gen.c('ACCOUNT_NO', 'Account No.'); gen.c('BRANCH_ID', 'Branch');
  gen.c('CURRENCY_CODE', 'Currency'); gen.c('GL_ACCOUNT_ID', 'GL Account', p_lov => c_post); gen.c('IS_ACTIVE', 'Active');
  r := gen.ig(68, 'Bank Accounts', 'ERP_BANK_ACCOUNTS', 'BANK_ACCOUNT_ID',
    'select bank_account_id, account_title, bank_name, account_no, branch_id, currency_code, gl_account_id, is_active' || chr(10) ||
    '  from erp_bank_accounts where company_id = :G_COMPANY_ID order by account_title',
    10, p_add_label => 'Add Bank Account', p_icon => 'fa-university');

  gen.page(69, 'Currencies', 'Master Data');
  gen.reset_cols;
  gen.c('CURRENCY_CODE', 'Code'); gen.c('CURRENCY_NAME', 'Name'); gen.c('IS_ACTIVE', 'Active');
  r := gen.ig(69, 'Currencies', 'ERP_CURRENCIES', 'CURRENCY_CODE',
    'select currency_code, currency_name, is_active from erp_currencies order by currency_code',
    10, p_add_label => 'Add Currency', p_company => false, p_icon => 'fa-money');

  gen.finish_app;
end;
/

-- Administration --------------------------------------------------------------------------
declare
  r number;
  c_post constant varchar2(400) := 'select account_code || '' - '' || account_name d, account_id r from erp_gl_accounts where company_id = :G_COMPANY_ID and is_postable = ''Y'' order by 1';
begin
  gen.start_app;

  gen.page(70, 'Chart of Accounts', 'ERP Admin', p_help => 'Only postable accounts can receive vouchers. Parent accounts group them for reporting.');
  gen.reset_cols;
  gen.c('ACCOUNT_CODE', 'Code'); gen.c('ACCOUNT_NAME', 'Name'); gen.c('ACCOUNT_TYPE', 'Type');
  gen.c('PARENT_ID', 'Parent', p_lov => 'select account_code || '' - '' || account_name d, account_id r from erp_gl_accounts where company_id = :G_COMPANY_ID and is_postable = ''N'' order by 1');
  gen.c('IS_POSTABLE', 'Postable'); gen.c('IS_ACTIVE', 'Active');
  r := gen.ig(70, 'Chart of Accounts', 'ERP_GL_ACCOUNTS', 'ACCOUNT_ID',
    'select account_id, account_code, account_name, account_type, parent_id, is_postable, is_active' || chr(10) ||
    '  from erp_gl_accounts where company_id = :G_COMPANY_ID order by account_code',
    10, p_add_label => 'Add Account', p_icon => 'fa-sitemap');

  gen.page(71, 'Posting Accounts', 'ERP Admin', p_help => 'The GL accounts the purchase cycle posts to: inventory, GRNI, payables, input tax, WHT, price variance and the charge accruals.');
  gen.reset_cols;
  gen.c('SETUP_KEY', 'Posting Key'); gen.c('ACCOUNT_ID', 'Account', p_lov => c_post);
  r := gen.ig(71, 'Posting Accounts', 'ERP_ACCOUNT_SETUP', 'SETUP_ID',
    'select setup_id, setup_key, account_id from erp_account_setup where company_id = :G_COMPANY_ID order by setup_key',
    10, p_ops => 'i:u', p_icon => 'fa-link');

  gen.page(72, 'Approval Levels', 'ERP Admin', p_help => 'Approval steps per document type. A level applies when the document amount is at least its minimum amount; levels are approved in order by users holding the role.');
  gen.reset_cols;
  gen.c('DOC_TYPE', 'Document'); gen.c('LEVEL_NO', 'Level'); gen.c('ROLE_CODE', 'Approver Role');
  gen.c('MIN_AMOUNT', 'From Amount'); gen.c('IS_ACTIVE', 'Active');
  r := gen.ig(72, 'Approval Levels', 'ERP_APPROVAL_LEVELS', 'LEVEL_ID',
    'select level_id, doc_type, level_no, role_code, min_amount, is_active' || chr(10) ||
    '  from erp_approval_levels where company_id = :G_COMPANY_ID order by doc_type, level_no',
    10, p_add_label => 'Add Level', p_icon => 'fa-check-square-o');

  gen.page(73, 'Users and Roles', 'ERP Admin',
           p_help => 'Grant roles to APEX workspace users (enter the login name exactly as they sign in). An empty branch means all branches. ERP_ADMIN implies every role. The second grid sets the branch each user works in.');
  gen.reset_cols;
  gen.c('USER_NAME', 'User (login name)', p_expr => 'upper(trim(:USER_NAME))'); gen.c('ROLE_CODE', 'Role');
  gen.c('BRANCH_ID', 'Branch (empty = all)'); gen.c('IS_ACTIVE', 'Active');
  r := gen.ig(73, 'Role Assignments', 'ERP_USER_ROLES', 'USER_ROLE_ID',
    'select user_role_id, user_name, role_code, branch_id, is_active' || chr(10) ||
    '  from erp_user_roles where company_id = :G_COMPANY_ID order by user_name, role_code',
    10, p_add_label => 'Grant Role', p_icon => 'fa-user-plus');
  gen.reset_cols;
  gen.c('USER_NAME', 'User (login name)', p_expr => 'upper(trim(:USER_NAME))'); gen.c('BRANCH_ID', 'Working Branch');
  r := gen.ig(73, 'Working Branch per User', 'ERP_USER_CONTEXT', 'USER_NAME',
    'select user_name, branch_id from erp_user_context where company_id = :G_COMPANY_ID order by user_name',
    20, p_add_label => 'Add User', p_icon => 'fa-map-marker');
  r := gen.ir(73, 'Roles', 'select role_code, role_name, description from erp_roles', 30,
    p_search => false, p_sort => 'ROLE_CODE', p_sort_dir => 'ASC', p_rows => 20, p_icon => 'fa-id-badge');

  gen.page(74, 'Accounting Periods', 'ERP Admin', p_help => 'Documents can be posted only into open periods. Close a month once its books are final.');
  r := gen.region(74, 'Open a Financial Year', 5, p_icon => 'fa-calendar-plus-o');
  gen.item(74, r, 'P74_YEAR', 'Year', 'NATIVE_NUMBER_FIELD', 10, p_required => true, p_span => 3, p_new_line => true,
           p_default => 'to_char(sysdate, ''YYYY'') + 1');
  gen.button(74, r, 'CREATE_YEAR', 'Create 12 Periods', 10, p_hot => true, p_icon => 'fa-plus');
  gen.process(74, 'Create periods', 'erp_setup.create_periods(:G_COMPANY_ID, to_number(:P74_YEAR));', 10,
              p_button => 'CREATE_YEAR', p_success => 'Periods created.');
  gen.branch(74, 'f?p=&APP_ID.:74:&APP_SESSION.::&DEBUG.:::', 100);
  gen.reset_cols;
  gen.c('PERIOD_NAME', 'Period', 'R'); gen.c('START_DATE', 'From', 'R'); gen.c('END_DATE', 'To', 'R'); gen.c('STATUS', 'Status');
  r := gen.ig(74, 'Periods', 'ERP_PERIODS', 'PERIOD_ID',
    'select period_id, period_name, start_date, end_date, status from erp_periods where company_id = :G_COMPANY_ID order by start_date',
    20, p_ops => 'u',
    p_dml => 'begin' || chr(10) ||
             '  if :APEX$ROW_STATUS = ''U'' then' || chr(10) ||
             '    erp_setup.set_period_status(:PERIOD_ID, :STATUS);' || chr(10) ||
             '  end if;' || chr(10) ||
             'end;', p_icon => 'fa-calendar');

  gen.page(75, 'Companies', 'ERP Admin', p_help => 'Create Company sets up a complete company: chart of accounts, posting accounts, periods, approval levels, taxes, warehouse, payment terms and bank accounts, and makes you its ERP administrator.');
  r := gen.region(75, 'Create Company', 5, p_icon => 'fa-plus-circle');
  gen.item(75, r, 'P75_CODE', 'Company Code', 'NATIVE_TEXT_FIELD', 10, p_required => true, p_span => 2, p_new_line => true, p_max => 10);
  gen.item(75, r, 'P75_NAME', 'Company Name', 'NATIVE_TEXT_FIELD', 20, p_required => true, p_span => 4, p_max => 200);
  gen.item(75, r, 'P75_CURRENCY', 'Base Currency', 'NATIVE_SELECT_LIST', 30,
           p_lov => 'select currency_code || '' - '' || currency_name d, currency_code r from erp_currencies where is_active = ''Y'' order by 1',
           p_required => true, p_span => 2, p_default => '''PKR''');
  gen.item(75, r, 'P75_BRANCH_CODE', 'First Branch Code', 'NATIVE_TEXT_FIELD', 40, p_required => true, p_span => 2, p_max => 10, p_default => '''HO''');
  gen.item(75, r, 'P75_BRANCH_NAME', 'First Branch Name', 'NATIVE_TEXT_FIELD', 50, p_required => true, p_span => 2, p_max => 200, p_default => '''Head Office''');
  gen.button(75, r, 'CREATE_COMPANY', 'Create Company', 10, p_hot => true, p_icon => 'fa-plus',
             p_confirm => 'Create this company with the standard setup?');
  gen.process(75, 'Create company',
    ':G_NEW_ID := erp_setup.create_company(upper(trim(:P75_CODE)), trim(:P75_NAME), :P75_CURRENCY,' || chr(10) ||
    '                                      upper(trim(:P75_BRANCH_CODE)), trim(:P75_BRANCH_NAME), v(''APP_USER''));' || chr(10) ||
    'erp_app.load_context;', 10,
    p_button => 'CREATE_COMPANY', p_success => 'Company created. Use Switch Company to work in it.');
  gen.branch(75, 'f?p=&APP_ID.:75:&APP_SESSION.::&DEBUG.:RP,75::', 100);
  gen.reset_cols;
  gen.c('COMPANY_CODE', 'Code', 'R'); gen.c('COMPANY_NAME', 'Name'); gen.c('BASE_CURRENCY', 'Base Currency', 'R');
  gen.c('TAX_REG_NO', 'NTN'); gen.c('PHONE', 'Phone'); gen.c('EMAIL', 'Email'); gen.c('ADDRESS', 'Address');
  gen.c('RECEIPT_TOLERANCE_PCT', 'Over-receipt Tolerance %'); gen.c('IS_ACTIVE', 'Active');
  r := gen.ig(75, 'Companies You Administer', 'ERP_COMPANIES', 'COMPANY_ID',
    'select company_id, company_code, company_name, base_currency, tax_reg_no, phone, email, address, receipt_tolerance_pct, is_active' || chr(10) ||
    '  from erp_companies where erp_sec.has_role_yn(''ERP_ADMIN'', company_id) = ''Y'' order by company_code',
    20, p_ops => 'u', p_company => false,
    p_dml => 'begin' || chr(10) ||
             '  if :APEX$ROW_STATUS = ''U'' then' || chr(10) ||
             '    erp_sec.require_role(''ERP_ADMIN'', :COMPANY_ID);' || chr(10) ||
             '    update erp_companies' || chr(10) ||
             '       set company_name = :COMPANY_NAME, tax_reg_no = :TAX_REG_NO, phone = :PHONE, email = :EMAIL,' || chr(10) ||
             '           address = :ADDRESS, receipt_tolerance_pct = nvl(:RECEIPT_TOLERANCE_PCT, 0), is_active = :IS_ACTIVE' || chr(10) ||
             '     where company_id = :COMPANY_ID;' || chr(10) ||
             '  end if;' || chr(10) ||
             'end;', p_icon => 'fa-building');

  gen.page(76, 'Branches', 'ERP Admin', p_parent => 75, p_help => 'Branches of the current company. Document numbers run separately per branch and year.');
  gen.reset_cols;
  gen.c('BRANCH_CODE', 'Code'); gen.c('BRANCH_NAME', 'Name'); gen.c('ADDRESS', 'Address'); gen.c('IS_ACTIVE', 'Active');
  r := gen.ig(76, 'Branches', 'ERP_BRANCHES', 'BRANCH_ID',
    'select branch_id, branch_code, branch_name, address, is_active from erp_branches where company_id = :G_COMPANY_ID order by branch_code',
    10, p_ops => 'i:u', p_add_label => 'Add Branch', p_icon => 'fa-map-marker');

  gen.page(77, 'Document Numbering', 'ERP Admin', p_help => 'Numbers are PREFIX-BRANCH-YEAR-SEQUENCE, gap-free per company, branch, document type and year. Change a prefix here; sequences advance automatically.');
  gen.reset_cols;
  gen.c('DOC_TYPE', 'Type', 'R'); gen.c('DOC_NAME', 'Document'); gen.c('PREFIX', 'Prefix');
  r := gen.ig(77, 'Document Types', 'ERP_DOC_TYPES', 'DOC_TYPE',
    'select doc_type, doc_name, prefix from erp_doc_types order by doc_type', 10, p_ops => 'u', p_company => false, p_icon => 'fa-hashtag');
  r := gen.ir(77, 'Sequences in Use',
    'select d.doc_name, b.branch_code, s.fiscal_year, s.next_no, s.pad_length' || chr(10) ||
    '  from erp_doc_sequences s' || chr(10) ||
    '  join erp_doc_types d on d.doc_type = s.doc_type' || chr(10) ||
    '  join erp_branches b on b.branch_id = s.branch_id' || chr(10) ||
    ' where s.company_id = :G_COMPANY_ID',
    20, p_search => false, p_rows => 50, p_labels => 'DOC_NAME=Document;NEXT_NO=Next Number', p_icon => 'fa-sort-numeric-asc');

  gen.finish_app;
end;
/
