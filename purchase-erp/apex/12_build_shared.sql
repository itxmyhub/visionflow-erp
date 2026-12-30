-- =============================================================================
-- Purchase ERP - 12: shared components of application 110951
--   application items, context process, authorization schemes, navigation menu
-- =============================================================================

create or replace synonym gen for erp_apex_gen
/

begin
  gen.start_app;

  -- application items (restricted: never set from the browser)
  gen.app_item(1, 'G_COMPANY_ID');
  gen.app_item(2, 'G_BRANCH_ID');
  gen.app_item(3, 'G_COMPANY_NAME');
  gen.app_item(4, 'G_BRANCH_NAME');
  gen.app_item(5, 'G_NEW_ID');

  -- company / branch context of the signed-in user
  gen.app_process(1, 'Load ERP context',
    'if :G_COMPANY_ID is null then erp_app.load_context; end if;');

  -- enterprise look and feel (stylesheet and print handler) on every page
  gen.app_process(2, 'ERP theme', 'erp_ui.add_theme;');
  -- header logo and print buttons (package in apex/17_print.sql)
  gen.app_process(3, 'ERP print', 'erp_print.page_script;');

  -- authorization schemes (the PL/SQL packages enforce the workflow roles again)
  gen.auth_scheme(1, 'ERP User',
    'if v(''G_COMPANY_ID'') is null then erp_app.load_context; end if;' || chr(10) ||
    'return erp_app.has_access_yn(v(''G_COMPANY_ID'')) = ''Y'';',
    'Your login has no role in this company. Ask an ERP administrator to grant you one.');
  gen.auth_scheme(2, 'ERP Admin',
    'if v(''G_COMPANY_ID'') is null then erp_app.load_context; end if;' || chr(10) ||
    'return erp_sec.has_role_yn(''ERP_ADMIN'', v(''G_COMPANY_ID'')) = ''Y'';',
    'Only an ERP administrator can open this page.');
  gen.auth_scheme(3, 'Master Data',
    'if v(''G_COMPANY_ID'') is null then erp_app.load_context; end if;' || chr(10) ||
    'return erp_sec.has_role_yn(''BUYER'', v(''G_COMPANY_ID'')) = ''Y''' || chr(10) ||
    '    or erp_sec.has_role_yn(''STORE_KEEPER'', v(''G_COMPANY_ID'')) = ''Y''' || chr(10) ||
    '    or erp_sec.has_role_yn(''ACCOUNTANT'', v(''G_COMPANY_ID'')) = ''Y'';',
    'Master data is maintained by buyers, store keepers, accountants and administrators.');

  -- navigation menu
  gen.nav(1,  10,  'Approval Inbox',        2,    'fa-check-square-o', p_auth => 'ERP User');
  -- the Purchase module: every purchase screen sits under this one menu entry
  gen.nav(260, 20, 'Purchase',             null, 'fa-shopping-cart', p_auth => 'ERP User');
  gen.nav(2,   1,  'Requisitions',         10,   null, 260, '10,11', 'ERP User');
  gen.nav(3,   2,  'Sourcing',             null, null, 260, p_auth => 'ERP User');
  gen.nav(31, 31,  'Supplier Quotations',   12,   null, 3, '12,13', 'ERP User');
  gen.nav(32, 32,  'Quotation Comparison',  14,   null, 3, '14,15', 'ERP User');
  gen.nav(4,   3,  'Purchase Orders',      16,   null, 260, '16,17', 'ERP User');
  gen.nav(5,   4,  'Receiving',            null, null, 260, p_auth => 'ERP User');
  gen.nav(51, 51,  'Inward Gate Passes',    18,   null, 5, '18,19', 'ERP User');
  gen.nav(52, 52,  'Inspections (IRN)',     20,   null, 5, '20,21', 'ERP User');
  gen.nav(53, 53,  'Goods Received Notes',  22,   null, 5, '22,23', 'ERP User');
  gen.nav(6,   5,  'Payables',             null, null, 260, p_auth => 'ERP User');
  gen.nav(61, 61,  'Purchase Invoices',     24,   null, 6, '24,25', 'ERP User');
  gen.nav(62, 62,  'Supplier Payments',     26,   null, 6, '26,27', 'ERP User');
  gen.nav(63, 63,  'Purchase Returns',      28,   null, 6, '28,29', 'ERP User');
  gen.nav(7,  70,  'Inventory & Reports',   null, 'fa-bar-chart',      p_auth => 'ERP User');
  gen.nav(71, 71,  'Stock on Hand',         40,   null, 7, p_auth => 'ERP User');
  gen.nav(72, 72,  'Stock Card',            41,   null, 7, p_auth => 'ERP User');
  gen.nav(73, 73,  'Supplier Ledger',       42,   null, 7, p_auth => 'ERP User');
  gen.nav(74, 74,  'Supplier Balances',     43,   null, 7, p_auth => 'ERP User');
  gen.nav(75, 75,  'Outstanding Invoices',  44,   null, 7, p_auth => 'ERP User');
  gen.nav(76, 76,  'PO Status',             45,   null, 7, p_auth => 'ERP User');
  gen.nav(77, 77,  'GRNI (Not Invoiced)',   46,   null, 7, p_auth => 'ERP User');
  gen.nav(78, 78,  'Landed Cost',           47,   null, 7, p_auth => 'ERP User');
  gen.nav(79, 79,  'Purchase Register',     48,   null, 7, p_auth => 'ERP User');
  gen.nav(80, 80,  'Requisition Status',    49,   null, 7, p_auth => 'ERP User');
  gen.nav(81, 81,  'Trial Balance',         51,   null, 7, p_auth => 'ERP User');
  gen.nav(82, 82,  'GL Vouchers',           52,   null, 7, p_auth => 'ERP User');
  gen.nav(83, 83,  'Audit Trail',           54,   null, 7, p_auth => 'ERP Admin');
  gen.nav(9,  90,  'Master Data',           null, 'fa-database',       p_auth => 'ERP User');
  gen.nav(91, 91,  'Items',                 60,   null, 9, p_auth => 'Master Data');
  gen.nav(92, 92,  'Item Categories',       61,   null, 9, p_auth => 'Master Data');
  gen.nav(93,  6,  'Suppliers',            62,   null, 260, p_auth => 'Master Data');
  gen.nav(94, 94,  'Units of Measure',      63,   null, 9, p_auth => 'Master Data');
  gen.nav(95, 95,  'Taxes',                 64,   null, 9, p_auth => 'Master Data');
  gen.nav(96, 96,  'Payment Terms',         65,   null, 9, p_auth => 'Master Data');
  gen.nav(97, 97,  'Warehouses',            66,   null, 9, p_auth => 'Master Data');
  gen.nav(98, 98,  'Departments',           67,   null, 9, p_auth => 'Master Data');
  gen.nav(99, 99,  'Bank Accounts',         68,   null, 9, p_auth => 'Master Data');
  gen.nav(100, 100, 'Currencies',           69,   null, 9, p_auth => 'Master Data');
  gen.nav(11, 110, 'Administration',        null, 'fa-cogs',           p_auth => 'ERP Admin');
  gen.nav(111, 111, 'Chart of Accounts',    70,   null, 11, p_auth => 'ERP Admin');
  gen.nav(112, 112, 'Posting Accounts',     71,   null, 11, p_auth => 'ERP Admin');
  gen.nav(113, 113, 'Approval Levels',      72,   null, 11, p_auth => 'ERP Admin');
  gen.nav(114, 114, 'Users & Roles',        73,   null, 11, p_auth => 'ERP Admin');
  gen.nav(115, 115, 'Accounting Periods',   74,   null, 11, p_auth => 'ERP Admin');
  gen.nav(116, 116, 'Companies & Branches', 75,   null, 11, '75,76', 'ERP Admin');
  gen.nav(117, 117, 'Document Numbering',   77,   null, 11, p_auth => 'ERP Admin');
  gen.nav(12, 120, 'Switch Company',        3,    'fa-exchange',       p_auth => 'ERP User');

  gen.finish_app;
end;
/
