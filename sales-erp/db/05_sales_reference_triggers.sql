-- =============================================================================
-- Sales module - 05: rules that hold however a master row is written (grid,
-- form or script): references stay inside one company, and credit and pricing
-- data can be changed only by their roles.
-- =============================================================================
create or replace trigger sm_territories_chk
before insert or update on sm_territories for each row
begin
  pkg_sales_validation.same_company('sm_regions', 'region_id', :new.region_id, :new.company_id, 'region');
end;
/

create or replace trigger sm_salespersons_chk
before insert or update on sm_salespersons for each row
begin
  :new.user_name := upper(trim(:new.user_name));
  pkg_sales_validation.same_company('sm_sales_teams', 'team_id', :new.team_id, :new.company_id, 'sales team');
  pkg_sales_validation.same_company('sm_territories', 'territory_id', :new.territory_id, :new.company_id, 'territory');
end;
/

create or replace trigger sm_tax_rules_chk
before insert or update on sm_tax_rules for each row
begin
  pkg_sales_validation.check_tax_category(:new.company_id, :new.customer_tax_cat_id, 'CUSTOMER');
  pkg_sales_validation.check_tax_category(:new.company_id, :new.item_tax_cat_id, 'ITEM');
  pkg_sales_validation.check_sales_tax(:new.company_id, :new.tax_id);
  pkg_sales_validation.check_sales_tax(:new.company_id, :new.further_tax_id);
end;
/

create or replace trigger sm_charge_types_chk
before insert or update on sm_charge_types for each row
begin
  pkg_sales_validation.check_account(:new.company_id, :new.income_account_id, 'income account');
  pkg_sales_validation.check_account(:new.company_id, :new.expense_account_id, 'expense account');
  pkg_sales_validation.check_account(:new.company_id, :new.accrual_account_id, 'accrual account');
end;
/

create or replace trigger sm_price_lists_chk
before insert or update or delete on sm_price_lists for each row
begin
  pkg_sales_validation.require_role('SALES_MANAGER', coalesce(:new.company_id, :old.company_id));
  if not deleting then
    pkg_sales_validation.same_company('sm_sales_types', 'sales_type_id', :new.sales_type_id, :new.company_id, 'sales type');
  end if;
end;
/

create or replace trigger sm_price_list_items_chk
before insert or update or delete on sm_price_list_items for each row
declare
  l_company number;
begin
  -- a cascade delete of the list is already covered by the list's trigger
  if not deleting then
    select company_id into l_company from sm_price_lists where price_list_id = :new.price_list_id;
    pkg_sales_validation.require_role('SALES_MANAGER', l_company);
    pkg_sales_validation.same_company('erp_items', 'item_id', :new.item_id, l_company, 'item');
    pkg_sales_validation.check_item_uom(:new.item_id, :new.uom_code);
  end if;
end;
/

create or replace trigger sm_customer_categories_chk
before insert or update on sm_customer_categories for each row
begin
  pkg_sales_validation.same_company('sm_price_lists', 'price_list_id', :new.price_list_id, :new.company_id, 'price list');
end;
/

create or replace trigger sm_customer_groups_chk
before insert or update on sm_customer_groups for each row
begin
  pkg_sales_validation.same_company('sm_price_lists', 'price_list_id', :new.price_list_id, :new.company_id, 'price list');
end;
/

create or replace trigger sm_customers_chk
before insert or update on sm_customers for each row
declare
  c number;
begin
  c := :new.company_id;
  :new.customer_code := upper(trim(:new.customer_code));
  :new.customer_name := trim(:new.customer_name);
  pkg_sales_validation.same_company('sm_customer_categories', 'category_id', :new.category_id, c, 'customer category');
  pkg_sales_validation.same_company('sm_customer_groups', 'group_id', :new.group_id, c, 'customer group');
  pkg_sales_validation.same_company('erp_payment_terms', 'term_id', :new.term_id, c, 'payment term');
  pkg_sales_validation.same_company('sm_price_lists', 'price_list_id', :new.price_list_id, c, 'price list');
  pkg_sales_validation.same_company('sm_salespersons', 'salesperson_id', :new.salesperson_id, c, 'salesperson');
  pkg_sales_validation.same_company('sm_territories', 'territory_id', :new.territory_id, c, 'territory');
  pkg_sales_validation.same_company('sm_delivery_terms', 'delivery_term_id', :new.delivery_term_id, c, 'delivery term');
  pkg_sales_validation.same_company('sm_shipping_methods', 'shipping_method_id', :new.shipping_method_id, c, 'shipping method');
  pkg_sales_validation.same_company('erp_suppliers', 'supplier_id', :new.supplier_id, c, 'supplier');
  pkg_sales_validation.check_tax_category(c, :new.tax_category_id, 'CUSTOMER');
  pkg_sales_validation.check_account(c, :new.receivable_account_id, 'receivable account');

  -- blocking and unblocking belong to credit control
  if (inserting and :new.is_blocked = 'Y') or (updating and :new.is_blocked <> :old.is_blocked) then
    pkg_sales_validation.require_role('CREDIT_CONTROLLER', c);
  end if;
  if :new.is_blocked = 'N' then
    :new.block_reason := null;
  end if;
  erp_util.assert(:new.is_blocked = 'N' or trim(:new.block_reason) is not null, 'Enter the reason for blocking the customer.');
end;
/

create or replace trigger sm_cust_credit_limits_chk
before insert or update or delete on sm_customer_credit_limits for each row
declare
  l_company  number;
  e_mutating exception;   -- cascade delete of the customer
  pragma exception_init(e_mutating, -4091);
begin
  select company_id into l_company from sm_customers
   where customer_id = coalesce(:new.customer_id, :old.customer_id);
  pkg_sales_validation.require_role('CREDIT_CONTROLLER', l_company);
exception
  when e_mutating then null;
end;
/

create or replace trigger sm_customer_prices_chk
before insert or update or delete on sm_customer_prices for each row
declare
  l_company  number;
  e_mutating exception;   -- cascade delete of the customer
  pragma exception_init(e_mutating, -4091);
begin
  select company_id into l_company from sm_customers
   where customer_id = coalesce(:new.customer_id, :old.customer_id);
  pkg_sales_validation.require_role('SALES_MANAGER', l_company);
  if not deleting then
    pkg_sales_validation.same_company('erp_items', 'item_id', :new.item_id, l_company, 'item');
    pkg_sales_validation.check_item_uom(:new.item_id, :new.uom_code);
  end if;
exception
  when e_mutating then null;
end;
/

create or replace trigger sm_discount_policies_chk
before insert or update or delete on sm_discount_policies for each row
begin
  pkg_sales_validation.require_role('SALES_MANAGER', coalesce(:new.company_id, :old.company_id));
  if not deleting then
    pkg_sales_validation.same_company('sm_customer_categories', 'category_id', :new.customer_category_id,
                                      :new.company_id, 'customer category');
    pkg_sales_validation.same_company('erp_item_categories', 'category_id', :new.item_category_id,
                                      :new.company_id, 'item category');
    pkg_sales_validation.same_company('erp_items', 'item_id', :new.item_id, :new.company_id, 'item');
  end if;
end;
/

create or replace trigger sm_item_sales_chk
before insert or update on sm_item_sales for each row
begin
  select company_id into :new.company_id from erp_items where item_id = :new.item_id;
  pkg_sales_validation.check_tax_category(:new.company_id, :new.tax_category_id, 'ITEM');
  pkg_sales_validation.check_item_uom(:new.item_id, :new.sales_uom);
end;
/

create or replace trigger sm_item_uom_chk
before insert or update on sm_item_uom for each row
declare
  l_stock_uom erp_items.uom_code%type;
begin
  select uom_code into l_stock_uom from erp_items where item_id = :new.item_id;
  erp_util.assert(:new.uom_code <> l_stock_uom,
                  'The stock unit needs no conversion factor; add only other units.');
end;
/

create or replace trigger sm_item_category_sales_chk
before insert or update on sm_item_category_sales for each row
begin
  select company_id into :new.company_id from erp_item_categories where category_id = :new.category_id;
  pkg_sales_validation.check_account(:new.company_id, :new.revenue_account_id, 'revenue account');
  pkg_sales_validation.check_account(:new.company_id, :new.cogs_account_id, 'cost of sales account');
  pkg_sales_validation.check_account(:new.company_id, :new.return_account_id, 'sales return account');
end;
/

create or replace trigger sm_sales_settings_chk
before insert or update on sm_sales_settings for each row
begin
  pkg_sales_validation.check_tax_category(:new.company_id, :new.default_customer_tax_cat, 'CUSTOMER');
  pkg_sales_validation.check_tax_category(:new.company_id, :new.default_item_tax_cat, 'ITEM');
end;
/
