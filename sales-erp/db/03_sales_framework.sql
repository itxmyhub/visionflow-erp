-- =============================================================================
-- Sales module - 03: who-columns and audit trail for the SM_ tables, using the
-- existing ERP_FRAMEWORK (its INSTALL_ALL covers only ERP_ and PUR_ tables).
-- Run again after adding SM_ tables.
-- =============================================================================
begin
  for t in (select table_name from user_tables
             where table_name like 'SM\_%' escape '\'
               and table_name <> 'SM_SALES_DOCUMENT_HISTORY'   -- itself an append-only trail
             order by table_name) loop
    erp_framework.add_who_columns(t.table_name);
    erp_framework.who_trigger(t.table_name);
    erp_framework.audit_trigger(t.table_name);
  end loop;
end;
/
