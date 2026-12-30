-- =============================================================================
-- Sales module - 01: changes to existing objects and global seed data
--   * ERP_ACCOUNT_SETUP accepts the sales posting keys            (approved D3)
--   * ERP_TAXES accepts tax type SALES (output sales tax)         (approved D3)
--     (SALES, not OUTPUT, because TAX_TYPE holds 5 characters)
--   * sales document types and roles (data only)
-- Every statement ends with a "/" line so the file runs in SQL Scripts, SQLcl
-- and ERP_RUN_SCRIPT. Re-runnable.
-- =============================================================================
declare
  procedure drop_ck (p_table in varchar2, p_name in varchar2) is
    l_count number;
  begin
    select count(*) into l_count from user_constraints
     where table_name = p_table and constraint_name = p_name;
    if l_count > 0 then
      execute immediate 'alter table ' || p_table || ' drop constraint ' || p_name;
    end if;
  end drop_ck;
begin
  drop_ck('ERP_ACCOUNT_SETUP', 'ERP_ACC_SETUP_KEY_CK');
  execute immediate q'[alter table erp_account_setup add constraint erp_acc_setup_key_ck check (setup_key in (
    'INVENTORY','GRNI','AP','INPUT_TAX','WHT_PAYABLE','PRICE_VARIANCE','EXPENSE',
    'FREIGHT_ACCRUAL','FINANCE_ACCRUAL','OVERHEAD_ACCRUAL','OTHER_ACCRUAL',
    'AR','GDNI','WHT_RECEIVABLE','OUTPUT_TAX','FURTHER_TAX','CUSTOMER_ADVANCE',
    'SALES_REVENUE','SALES_DISCOUNT','SALES_RETURNS','FREIGHT_INCOME','FINANCE_INCOME','OTHER_INCOME',
    'FX_GAIN_LOSS','COGS','FREIGHT_OUT','FINANCE_EXPENSE','OVERHEAD_EXPENSE','OTHER_EXPENSE','BANK_CHARGES'))]';

  drop_ck('ERP_TAXES', 'ERP_TAXES_TYPE_CK');
  execute immediate q'[alter table erp_taxes add constraint erp_taxes_type_ck check (tax_type in ('INPUT','WHT','SALES'))]';
end;
/

merge into erp_doc_types t
using (select 'SINQ' c, 'Sales Inquiry' n, 'INQ' p from dual union all
       select 'SQ',    'Sales Quotation',                'SQ'  from dual union all
       select 'SO',    'Sales Order',                    'SO'  from dual union all
       select 'SDC',   'Delivery Challan',               'DC'  from dual union all
       select 'SOGP',  'Outward Gate Pass',              'OGP' from dual union all
       select 'SINV',  'Sales Invoice',                  'SI'  from dual union all
       select 'SRCT',  'Customer Receipt',               'RV'  from dual union all
       select 'SADJ',  'Advance Adjustment',             'ADJ' from dual union all
       select 'SRFD',  'Customer Refund',                'RFD' from dual union all
       select 'SRET',  'Sales Return',                   'SR'  from dual union all
       select 'SCN',   'Sales Credit Note',              'CN'  from dual union all
       select 'SREV',  'Sales Reversal',                 'REV' from dual union all
       select 'SDISC', 'Sales Discount Approval',        'SD'  from dual union all
       select 'SCRED', 'Credit Limit Override Approval', 'SCR' from dual union all
       select 'SICAN', 'Invoice Cancellation Approval',  'SIC' from dual) s
on (t.doc_type = s.c)
when matched then update set t.doc_name = s.n
when not matched then insert (doc_type, doc_name, prefix) values (s.c, s.n, s.p)
/

merge into erp_roles t
using (select 'SALES_EXEC' c, 'Sales Executive' n, 'Inquiries, quotations and sales orders' d from dual union all
       select 'SALES_MANAGER', 'Sales Manager', 'Approves quotations, orders, discounts and returns; maintains sales masters' from dual union all
       select 'CREDIT_CONTROLLER', 'Credit Controller', 'Customer credit limits and blocking' from dual union all
       select 'GATE_KEEPER', 'Gate Keeper', 'Outward gate passes' from dual union all
       select 'SALES_VIEWER', 'Sales Viewer', 'Read-only access to sales documents and reports' from dual) s
on (t.role_code = s.c)
when matched then update set t.role_name = s.n, t.description = s.d
when not matched then insert (role_code, role_name, description) values (s.c, s.n, s.d)
/
