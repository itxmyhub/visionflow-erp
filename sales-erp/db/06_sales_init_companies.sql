-- =============================================================================
-- Sales module - 06: prepare every existing company for Sales (re-runnable).
-- Adds only what is missing: income and sales accounts, posting keys, output
-- tax codes, tax categories and rules, classifications, an empty default price
-- list, settings and approval levels. No customers, items or prices are added.
-- =============================================================================
begin
  for c in (select company_id from erp_companies order by company_id) loop
    pkg_sales_setup.init_company(c.company_id);
  end loop;
  commit;
end;
/
