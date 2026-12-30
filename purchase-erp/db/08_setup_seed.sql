-- =============================================================================
-- Purchase ERP - 08: global seed data + ERP_SETUP package
-- Re-runnable: seed rows are merged.
-- After installing, create a company (as the schema owner):
--   declare l_id number;
--   begin
--     l_id := erp_setup.create_company('MC', 'My Company (Pvt) Ltd', 'PKR', 'HO', 'Head Office', 'ADMIN');
--     commit;
--   end;
-- =============================================================================

merge into erp_currencies t
using (select 'PKR' c, 'Pakistani Rupee' n from dual union all
       select 'USD', 'US Dollar' from dual union all
       select 'EUR', 'Euro' from dual union all
       select 'GBP', 'Pound Sterling' from dual union all
       select 'AED', 'UAE Dirham' from dual union all
       select 'CNY', 'Chinese Yuan' from dual) s
on (t.currency_code = s.c)
when not matched then insert (currency_code, currency_name) values (s.c, s.n);

merge into erp_roles t
using (select 'ERP_ADMIN' c, 'ERP Administrator' n, 'Full access to every company function and setup' d from dual union all
       select 'PR_REQUESTER', 'Requisitioner', 'Creates and submits purchase requisitions' from dual union all
       select 'PR_APPROVER', 'Requisition Approver', 'Approves purchase requisitions' from dual union all
       select 'BUYER', 'Buyer', 'Quotations, comparisons and purchase orders' from dual union all
       select 'PO_APPROVER', 'PO Approver', 'Approves comparisons and purchase orders' from dual union all
       select 'STORE_KEEPER', 'Store Keeper', 'Gate passes, GRNs and purchase returns' from dual union all
       select 'QC_INSPECTOR', 'QC Inspector', 'Material inspection' from dual union all
       select 'ACCOUNTANT', 'Accountant', 'Invoices, costing and payments' from dual union all
       select 'FINANCE_MANAGER', 'Finance Manager', 'Approves high-value POs and payments' from dual union all
       select 'VIEWER', 'Viewer', 'Read-only access to purchase documents and reports' from dual) s
on (t.role_code = s.c)
when matched then update set t.role_name = s.n, t.description = s.d
when not matched then insert (role_code, role_name, description) values (s.c, s.n, s.d);

merge into erp_doc_types t
using (select 'PR' c, 'Purchase Requisition' n, 'PR' p from dual union all
       select 'QUO', 'Supplier Quotation', 'QT' from dual union all
       select 'QCS', 'Quotation Comparison', 'QCS' from dual union all
       select 'PO', 'Purchase Order', 'PO' from dual union all
       select 'IGP', 'Inward Gate Pass', 'IGP' from dual union all
       select 'IRN', 'Inspection Report', 'IRN' from dual union all
       select 'GRN', 'Goods Received Note', 'GRN' from dual union all
       select 'PINV', 'Purchase Invoice', 'PI' from dual union all
       select 'PAY', 'Supplier Payment', 'PV' from dual union all
       select 'PRTN', 'Purchase Return', 'PRN' from dual union all
       select 'JV', 'Journal Voucher', 'JV' from dual) s
on (t.doc_type = s.c)
when matched then update set t.doc_name = s.n
when not matched then insert (doc_type, doc_name, prefix) values (s.c, s.n, s.p);

merge into erp_uoms t
using (select 'PCS' c, 'Pieces' n from dual union all
       select 'NOS', 'Numbers' from dual union all
       select 'KG', 'Kilogram' from dual union all
       select 'TON', 'Metric Ton' from dual union all
       select 'LTR', 'Litre' from dual union all
       select 'MTR', 'Metre' from dual union all
       select 'BOX', 'Box' from dual union all
       select 'SET', 'Set' from dual union all
       select 'ROLL', 'Roll' from dual union all
       select 'BAG', 'Bag' from dual union all
       select 'JOB', 'Job / Service' from dual) s
on (t.uom_code = s.c)
when not matched then insert (uom_code, uom_name) values (s.c, s.n);

commit;

-- -----------------------------------------------------------------------------
create or replace package erp_setup as
  -- company + branch + chart of accounts + account setup + periods + approval
  -- levels + defaults; grants ERP_ADMIN to p_admin_user. Returns company_id.
  function  create_company (p_company_code in varchar2, p_company_name in varchar2, p_currency in varchar2,
                            p_branch_code in varchar2, p_branch_name in varchar2,
                            p_admin_user in varchar2) return number;
  function  add_branch (p_company_id in number, p_branch_code in varchar2, p_branch_name in varchar2) return number;
  procedure create_periods (p_company_id in number, p_year in number);
  procedure grant_role (p_user in varchar2, p_role in varchar2, p_company_id in number, p_branch_id in number default null);
  procedure revoke_role (p_user in varchar2, p_role in varchar2, p_company_id in number, p_branch_id in number default null);
  procedure set_context (p_user in varchar2, p_company_id in number, p_branch_id in number);
  procedure set_period_status (p_period_id in number, p_status in varchar2);
end erp_setup;
/

create or replace package body erp_setup as
  function add_account (p_company_id in number, p_code in varchar2, p_name in varchar2, p_type in varchar2,
                        p_parent in number default null, p_postable in varchar2 default 'Y') return number is
    l_id number;
  begin
    insert into erp_gl_accounts (company_id, account_code, account_name, account_type, parent_id, is_postable)
    values (p_company_id, p_code, p_name, p_type, p_parent, p_postable)
    returning account_id into l_id;
    return l_id;
  end add_account;

  procedure map_key (p_company_id in number, p_key in varchar2, p_account_id in number) is
  begin
    insert into erp_account_setup (company_id, setup_key, account_id) values (p_company_id, p_key, p_account_id);
  end map_key;

  procedure add_level (p_company_id in number, p_doc_type in varchar2, p_level in number, p_role in varchar2,
                       p_min in number default 0) is
  begin
    insert into erp_approval_levels (company_id, doc_type, level_no, role_code, min_amount)
    values (p_company_id, p_doc_type, p_level, p_role, p_min);
  end add_level;

  procedure create_periods (p_company_id in number, p_year in number) is
    l_start date;
  begin
    for m in 1 .. 12 loop
      l_start := to_date(p_year || '-' || lpad(m, 2, '0') || '-01', 'YYYY-MM-DD');
      insert into erp_periods (company_id, period_name, start_date, end_date, status)
      select p_company_id, to_char(l_start, 'MON-YYYY', 'nls_date_language=english'), l_start,
             last_day(l_start), 'OPEN'
        from dual
       where not exists (select 1 from erp_periods where company_id = p_company_id and start_date = l_start);
    end loop;
  end create_periods;

  function add_branch (p_company_id in number, p_branch_code in varchar2, p_branch_name in varchar2) return number is
    l_id number;
  begin
    insert into erp_branches (company_id, branch_code, branch_name)
    values (p_company_id, upper(trim(p_branch_code)), trim(p_branch_name))
    returning branch_id into l_id;
    return l_id;
  exception
    when dup_val_on_index then
      erp_util.err('Branch code ' || p_branch_code || ' already exists in this company.');
      return null;
  end add_branch;

  procedure grant_role (p_user in varchar2, p_role in varchar2, p_company_id in number, p_branch_id in number default null) is
  begin
    insert into erp_user_roles (user_name, role_code, company_id, branch_id)
    values (upper(trim(p_user)), upper(p_role), p_company_id, p_branch_id);
  exception
    when dup_val_on_index then
      update erp_user_roles set is_active = 'Y'
       where upper(user_name) = upper(trim(p_user)) and role_code = upper(p_role)
         and company_id = p_company_id and nvl(branch_id, 0) = nvl(p_branch_id, 0);
  end grant_role;

  procedure revoke_role (p_user in varchar2, p_role in varchar2, p_company_id in number, p_branch_id in number default null) is
  begin
    delete from erp_user_roles
     where upper(user_name) = upper(trim(p_user)) and role_code = upper(p_role)
       and company_id = p_company_id and nvl(branch_id, 0) = nvl(p_branch_id, 0);
  end revoke_role;

  procedure set_context (p_user in varchar2, p_company_id in number, p_branch_id in number) is
    l_ok number;
  begin
    select count(*) into l_ok from erp_branches where branch_id = p_branch_id and company_id = p_company_id;
    erp_util.assert(l_ok = 1, 'The branch does not belong to the company.');
    merge into erp_user_context t
    using (select upper(trim(p_user)) u from dual) s
       on (t.user_name = s.u)
     when matched then update set t.company_id = p_company_id, t.branch_id = p_branch_id
     when not matched then insert (user_name, company_id, branch_id) values (s.u, p_company_id, p_branch_id);
  end set_context;

  procedure set_period_status (p_period_id in number, p_status in varchar2) is
    l_company number;
  begin
    select company_id into l_company from erp_periods where period_id = p_period_id;
    erp_sec.require_role('ERP_ADMIN', l_company);
    update erp_periods set status = upper(p_status) where period_id = p_period_id;
  end set_period_status;

  function create_company (p_company_code in varchar2, p_company_name in varchar2, p_currency in varchar2,
                           p_branch_code in varchar2, p_branch_name in varchar2,
                           p_admin_user in varchar2) return number is
    l_co   number;
    l_br   number;
    a_ast  number; a_liab number; a_eq number; a_exp number;
    a_cash number; a_bank number; a_inv number; a_store number; a_itax number;
    a_ap   number; a_grni number; a_wht number; a_frt number; a_fin number; a_ovh number; a_oth number;
    a_ppv  number; a_cons number; a_serv number; a_cap number;
    l_gst  number;
    l_dummy number;
  begin
    insert into erp_companies (company_code, company_name, base_currency)
    values (upper(trim(p_company_code)), trim(p_company_name), upper(p_currency))
    returning company_id into l_co;
    l_br := add_branch(l_co, p_branch_code, p_branch_name);

    -- chart of accounts
    a_ast  := add_account(l_co, '1000', 'Assets', 'ASSET', null, 'N');
    a_cash := add_account(l_co, '1100', 'Cash in Hand', 'ASSET', a_ast);
    a_bank := add_account(l_co, '1110', 'Bank - Current Account', 'ASSET', a_ast);
    a_inv  := add_account(l_co, '1200', 'Inventory - Raw Material', 'ASSET', a_ast);
    a_store:= add_account(l_co, '1210', 'Inventory - Stores and Spares', 'ASSET', a_ast);
    a_itax := add_account(l_co, '1300', 'Input Sales Tax Receivable', 'ASSET', a_ast);
    a_liab := add_account(l_co, '2000', 'Liabilities', 'LIABILITY', null, 'N');
    a_ap   := add_account(l_co, '2100', 'Trade Payables', 'LIABILITY', a_liab);
    a_grni := add_account(l_co, '2110', 'Goods Received Not Invoiced', 'LIABILITY', a_liab);
    a_wht  := add_account(l_co, '2120', 'Withholding Tax Payable', 'LIABILITY', a_liab);
    a_frt  := add_account(l_co, '2130', 'Accrued Freight', 'LIABILITY', a_liab);
    a_fin  := add_account(l_co, '2140', 'Accrued Finance Charges', 'LIABILITY', a_liab);
    a_ovh  := add_account(l_co, '2150', 'Accrued Overheads', 'LIABILITY', a_liab);
    a_oth  := add_account(l_co, '2160', 'Other Accrued Charges', 'LIABILITY', a_liab);
    a_eq   := add_account(l_co, '3000', 'Equity', 'EQUITY', null, 'N');
    a_cap  := add_account(l_co, '3100', 'Share Capital', 'EQUITY', a_eq);
    a_exp  := add_account(l_co, '5000', 'Expenses', 'EXPENSE', null, 'N');
    a_ppv  := add_account(l_co, '5100', 'Purchase Price Variance', 'EXPENSE', a_exp);
    a_cons := add_account(l_co, '5200', 'Consumables Expense', 'EXPENSE', a_exp);
    a_serv := add_account(l_co, '5300', 'Services and Repairs', 'EXPENSE', a_exp);

    map_key(l_co, 'INVENTORY', a_inv);
    map_key(l_co, 'GRNI', a_grni);
    map_key(l_co, 'AP', a_ap);
    map_key(l_co, 'INPUT_TAX', a_itax);
    map_key(l_co, 'WHT_PAYABLE', a_wht);
    map_key(l_co, 'PRICE_VARIANCE', a_ppv);
    map_key(l_co, 'EXPENSE', a_cons);
    map_key(l_co, 'FREIGHT_ACCRUAL', a_frt);
    map_key(l_co, 'FINANCE_ACCRUAL', a_fin);
    map_key(l_co, 'OVERHEAD_ACCRUAL', a_ovh);
    map_key(l_co, 'OTHER_ACCRUAL', a_oth);

    create_periods(l_co, extract(year from sysdate));
    create_periods(l_co, extract(year from sysdate) + 1);

    -- default approval workflow
    add_level(l_co, 'PR',  1, 'PR_APPROVER');
    add_level(l_co, 'QCS', 1, 'PO_APPROVER');
    add_level(l_co, 'PO',  1, 'PO_APPROVER');
    add_level(l_co, 'PO',  2, 'FINANCE_MANAGER', 1000000);
    add_level(l_co, 'PAY', 1, 'FINANCE_MANAGER');

    -- defaults
    insert into erp_departments (company_id, dept_code, dept_name)
    select l_co, c, n from (select 'ADMIN' c, 'Administration' n from dual union all
                            select 'PROD', 'Production' from dual union all
                            select 'STORE', 'Stores' from dual union all
                            select 'MAINT', 'Maintenance' from dual union all
                            select 'IT', 'Information Technology' from dual);
    insert into erp_warehouses (company_id, branch_id, wh_code, wh_name) values (l_co, l_br, 'MAIN', 'Main Store');
    insert into erp_payment_terms (company_id, term_code, term_name, due_days)
    select l_co, c, n, d from (select 'CASH' c, 'Cash / immediate' n, 0 d from dual union all
                               select 'NET15', 'Net 15 days', 15 from dual union all
                               select 'NET30', 'Net 30 days', 30 from dual union all
                               select 'NET60', 'Net 60 days', 60 from dual);
    insert into erp_taxes (company_id, tax_code, tax_name, tax_type, rate_pct, is_recoverable, account_id)
    values (l_co, 'GST18', 'Sales Tax 18%', 'INPUT', 18, 'Y', a_itax)
    returning tax_id into l_gst;
    insert into erp_taxes (company_id, tax_code, tax_name, tax_type, rate_pct, is_recoverable, account_id)
    values (l_co, 'NOTAX', 'Exempt / no tax', 'INPUT', 0, 'Y', a_itax);
    insert into erp_taxes (company_id, tax_code, tax_name, tax_type, rate_pct, is_recoverable, account_id)
    values (l_co, 'WHT45', 'Income Tax Withholding 4.5%', 'WHT', 4.5, 'Y', a_wht);
    insert into erp_item_categories (company_id, category_code, category_name, inventory_account_id, expense_account_id)
    values (l_co, 'RM', 'Raw Material', a_inv, a_cons);
    insert into erp_item_categories (company_id, category_code, category_name, inventory_account_id, expense_account_id)
    values (l_co, 'STORES', 'Stores and Spares', a_store, a_cons);
    insert into erp_item_categories (company_id, category_code, category_name, inventory_account_id, expense_account_id)
    values (l_co, 'SERV', 'Services', null, a_serv);
    insert into erp_bank_accounts (company_id, branch_id, account_title, bank_name, currency_code, gl_account_id)
    values (l_co, null, 'Main Bank Account', 'Bank', upper(p_currency), a_bank);
    insert into erp_bank_accounts (company_id, branch_id, account_title, bank_name, currency_code, gl_account_id)
    values (l_co, l_br, 'Petty Cash', null, upper(p_currency), a_cash);

    if p_admin_user is not null then
      grant_role(p_admin_user, 'ERP_ADMIN', l_co);
      set_context(p_admin_user, l_co, l_br);
    end if;
    l_dummy := l_gst;
    return l_co;
  exception
    when dup_val_on_index then
      erp_util.err('Company code ' || p_company_code || ' already exists.');
      return null;
  end create_company;
end erp_setup;
/
