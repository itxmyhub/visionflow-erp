-- =============================================================================
-- Sales module - 08: rules that hold however a sales document is written
--   * who-columns and audit on the new tables, line locking, numbering
--   * PKG_SALES_COMMON   roles, history, header defaults, line checks, pricing
--   * triggers           defaults, company / branch checks, status timeline
-- =============================================================================
begin
  for t in (select table_name from user_tables
             where table_name in ('SM_SALES_INQUIRY_MAST', 'SM_SALES_INQUIRY_DET', 'SM_SALES_QUOTATION_MAST',
                                  'SM_SALES_QUOTATION_DET', 'SM_SALES_ORDER_MAST', 'SM_SALES_ORDER_DET',
                                  'SM_STOCK_RESERVATION')) loop
    erp_framework.add_who_columns(t.table_name);
    erp_framework.who_trigger(t.table_name);
    erp_framework.audit_trigger(t.table_name);
  end loop;

  erp_framework.lock_triggers('SM_SALES_INQUIRY_MAST',   'INQUIRY_ID',   'SM_SALES_INQUIRY_DET',   'DRAFT,OPEN');
  erp_framework.lock_triggers('SM_SALES_QUOTATION_MAST', 'QUOTATION_ID', 'SM_SALES_QUOTATION_DET', 'DRAFT');
  erp_framework.lock_triggers('SM_SALES_ORDER_MAST',     'ORDER_ID',     'SM_SALES_ORDER_DET',     'DRAFT,REJECTED');

  erp_framework.docno_trigger('SM_SALES_INQUIRY_MAST',   'INQUIRY_NO',   'INQUIRY_DATE',   'SINQ');
  erp_framework.docno_trigger('SM_SALES_QUOTATION_MAST', 'QUOTATION_NO', 'QUOTATION_DATE', 'SQ');
  erp_framework.docno_trigger('SM_SALES_ORDER_MAST',     'ORDER_NO',     'ORDER_DATE',     'SO');
end;
/

create or replace package pkg_sales_common as
  -- SALES_EXEC or SALES_MANAGER on the branch; skipped while a package is in API mode
  procedure require_sales (p_company_id in number, p_branch_id in number);
  procedure log_event (p_company_id in number, p_branch_id in number, p_doc_type in varchar2,
                       p_doc_id in number, p_doc_no in varchar2, p_event in varchar2,
                       p_from in varchar2 default null, p_to in varchar2 default null,
                       p_remarks in varchar2 default null);
  -- fills what a new quotation or order leaves empty from the customer and the company
  procedure fill_header (p_company_id in number, p_customer_id in number, p_old_currency in varchar2,
                         p_currency in out varchar2, p_exch_rate in out number,
                         p_tax_inclusive in out varchar2, p_term_id in out number,
                         p_salesperson_id in out number, p_delivery_term_id in out number,
                         p_shipping_method_id in out number);
  -- every reference belongs to the company of the document
  procedure check_header_refs (p_company_id in number, p_customer_id in number, p_salesperson_id in number,
                               p_sales_type_id in number, p_term_id in number,
                               p_delivery_term_id in number, p_shipping_method_id in number);
  -- the item may be sold; fills the unit, its factor and the description
  procedure check_line_item (p_company_id in number, p_item_id in number, p_uom_code in out varchar2,
                             p_uom_factor out number, p_description in out varchar2);
  procedure check_warehouse (p_company_id in number, p_branch_id in number, p_warehouse_id in number);
  function  is_stock_item (p_item_id in number) return boolean;
  -- weighted-average cost of one stock unit, null when nothing is on hand
  function  unit_cost (p_company_id in number, p_item_id in number) return number;
  -- tax code and rate of one line. A rate typed by a user (or taken from a
  -- quotation) is kept; a rate that came from the price rules follows them.
  procedure price_line (p_company_id in number, p_customer_id in number, p_item_id in number,
                        p_uom_code in varchar2, p_qty in number, p_date in date,
                        p_currency in varchar2, p_sales_type_id in number, p_tax_inclusive in varchar2,
                        p_rate in out number, p_list_rate in out number, p_price_source in out varchar2,
                        p_tax_id out number, p_tax_pct out number,
                        p_further_tax_id out number, p_further_pct out number);
  -- the line's effective discount percent when it needs a discount approval:
  -- above the policy, below cost or minimum price, or a price typed where no
  -- rule gives one (unless a sales manager entered it). Null when it does not.
  function line_breach (p_company_id in number, p_customer_id in number, p_item_id in number,
                        p_date in date, p_qty in number, p_uom_factor in number, p_list_rate in number,
                        p_price_source in varchar2, p_gross in number, p_line_disc in number,
                        p_order_share in number, p_net in number, p_exch_rate in number,
                        p_is_manager in varchar2) return number;
end pkg_sales_common;
/

create or replace package body pkg_sales_common as
  procedure require_sales (p_company_id in number, p_branch_id in number) is
  begin
    if erp_util.in_api then
      return;
    end if;
    if not (erp_sec.has_role('SALES_EXEC', p_company_id, p_branch_id)
            or erp_sec.has_role('SALES_MANAGER', p_company_id, p_branch_id)) then
      erp_util.err('Access denied: sales documents need the SALES_EXEC or SALES_MANAGER role for this branch.');
    end if;
  end require_sales;

  procedure log_event (p_company_id in number, p_branch_id in number, p_doc_type in varchar2,
                       p_doc_id in number, p_doc_no in varchar2, p_event in varchar2,
                       p_from in varchar2 default null, p_to in varchar2 default null,
                       p_remarks in varchar2 default null) is
  begin
    insert into sm_sales_document_history
      (company_id, branch_id, doc_type, doc_id, doc_no, event, from_status, to_status, remarks, action_by)
    values
      (p_company_id, p_branch_id, p_doc_type, p_doc_id, p_doc_no, p_event, p_from, p_to,
       substr(p_remarks, 1, 1000), erp_util.app_user);
  end log_event;

  procedure fill_header (p_company_id in number, p_customer_id in number, p_old_currency in varchar2,
                         p_currency in out varchar2, p_exch_rate in out number,
                         p_tax_inclusive in out varchar2, p_term_id in out number,
                         p_salesperson_id in out number, p_delivery_term_id in out number,
                         p_shipping_method_id in out number) is
    c      sm_customers%rowtype;
    l_base varchar2(3) := erp_util.base_currency(p_company_id);
    l_incl varchar2(1);
  begin
    begin
      select * into c from sm_customers where customer_id = p_customer_id and company_id = p_company_id;
    exception
      when no_data_found then erp_util.err('Select a customer of this company.');
    end;
    p_currency           := nvl(p_currency, c.currency_code);
    p_term_id            := nvl(p_term_id, c.term_id);
    p_salesperson_id     := nvl(p_salesperson_id, c.salesperson_id);
    p_delivery_term_id   := nvl(p_delivery_term_id, c.delivery_term_id);
    p_shipping_method_id := nvl(p_shipping_method_id, c.shipping_method_id);

    if p_currency = l_base then
      p_exch_rate := 1;
    elsif p_old_currency <> p_currency and p_exch_rate = 1 then
      p_exch_rate := null;          -- left over from the previous currency
    end if;

    if p_tax_inclusive is null then
      select max(tax_inclusive) into l_incl from sm_price_lists
       where price_list_id = c.price_list_id and currency_code = p_currency and is_active = 'Y';
      if l_incl is null then
        select max(tax_inclusive) into l_incl from sm_price_lists
         where company_id = p_company_id and is_default = 'Y' and is_active = 'Y' and currency_code = p_currency;
      end if;
      if l_incl is null then
        select max(default_tax_inclusive) into l_incl from sm_sales_settings where company_id = p_company_id;
      end if;
      p_tax_inclusive := nvl(l_incl, 'N');
    end if;
  end fill_header;

  procedure check_header_refs (p_company_id in number, p_customer_id in number, p_salesperson_id in number,
                               p_sales_type_id in number, p_term_id in number,
                               p_delivery_term_id in number, p_shipping_method_id in number) is
  begin
    pkg_sales_validation.same_company('sm_customers', 'customer_id', p_customer_id, p_company_id, 'customer');
    pkg_sales_validation.same_company('sm_salespersons', 'salesperson_id', p_salesperson_id, p_company_id, 'salesperson');
    pkg_sales_validation.same_company('sm_sales_types', 'sales_type_id', p_sales_type_id, p_company_id, 'sales type');
    pkg_sales_validation.same_company('erp_payment_terms', 'term_id', p_term_id, p_company_id, 'payment term');
    pkg_sales_validation.same_company('sm_delivery_terms', 'delivery_term_id', p_delivery_term_id, p_company_id, 'delivery term');
    pkg_sales_validation.same_company('sm_shipping_methods', 'shipping_method_id', p_shipping_method_id, p_company_id, 'shipping method');
  end check_header_refs;

  procedure check_line_item (p_company_id in number, p_item_id in number, p_uom_code in out varchar2,
                             p_uom_factor out number, p_description in out varchar2) is
    l_uom      erp_items.uom_code%type;
    l_name     erp_items.item_name%type;
    l_code     erp_items.item_code%type;
    l_active   varchar2(1);
    l_saleable varchar2(1);
    l_sales    varchar2(10);
  begin
    begin
      select uom_code, item_name, item_code, is_active into l_uom, l_name, l_code, l_active
        from erp_items where item_id = p_item_id and company_id = p_company_id;
    exception
      when no_data_found then erp_util.err('Select an item of this company.');
    end;
    select max(is_saleable), max(sales_uom) into l_saleable, l_sales from sm_item_sales where item_id = p_item_id;
    erp_util.assert(l_active = 'Y', 'Item ' || l_code || ' is inactive.');
    erp_util.assert(nvl(l_saleable, 'Y') = 'Y', 'Item ' || l_code || ' is not for sale.');
    p_uom_code := nvl(p_uom_code, nvl(l_sales, l_uom));
    pkg_sales_validation.check_item_uom(p_item_id, p_uom_code);
    p_uom_factor  := pkg_sales_pricing.uom_factor(p_item_id, p_uom_code);
    p_description := nvl(p_description, l_name);
  end check_line_item;

  procedure check_warehouse (p_company_id in number, p_branch_id in number, p_warehouse_id in number) is
    l_ok number;
  begin
    if p_warehouse_id is null then
      return;
    end if;
    select count(*) into l_ok from erp_warehouses
     where warehouse_id = p_warehouse_id and company_id = p_company_id
       and branch_id = p_branch_id and is_active = 'Y';
    erp_util.assert(l_ok = 1, 'Select an active warehouse of this branch.');
  end check_warehouse;

  function is_stock_item (p_item_id in number) return boolean is
    l_count number;
  begin
    select count(*) into l_count from erp_items where item_id = p_item_id and item_type = 'STOCK';
    return l_count > 0;
  end is_stock_item;

  function unit_cost (p_company_id in number, p_item_id in number) return number is
    l_cost number;
  begin
    select sum(stock_value) / nullif(sum(qty_on_hand), 0) into l_cost
      from erp_item_stock where company_id = p_company_id and item_id = p_item_id;
    return l_cost;
  end unit_cost;

  procedure price_line (p_company_id in number, p_customer_id in number, p_item_id in number,
                        p_uom_code in varchar2, p_qty in number, p_date in date,
                        p_currency in varchar2, p_sales_type_id in number, p_tax_inclusive in varchar2,
                        p_rate in out number, p_list_rate in out number, p_price_source in out varchar2,
                        p_tax_id out number, p_tax_pct out number,
                        p_further_tax_id out number, p_further_pct out number) is
    l_rate   number;
    l_incl   varchar2(1);
    l_source varchar2(30);
    l_taxes  number;
  begin
    pkg_sales_pricing.get_tax(p_company_id, p_customer_id, p_item_id, p_date,
                              p_tax_id, p_tax_pct, p_further_tax_id, p_further_pct);
    if p_price_source = 'QUOTATION' and p_rate is not null then
      return;
    end if;
    pkg_sales_pricing.get_price(p_company_id, p_customer_id, p_item_id, p_uom_code, p_qty, p_date,
                                p_currency, p_sales_type_id, l_rate, l_incl, l_source);
    -- a list may quote with tax while the document is without it, and the other way round
    if l_rate is not null and l_incl <> p_tax_inclusive then
      l_taxes := 100 + nvl(p_tax_pct, 0) + nvl(p_further_pct, 0);
      l_rate  := round(case when p_tax_inclusive = 'Y' then l_rate * l_taxes / 100
                            else l_rate * 100 / l_taxes end, 6);
    end if;

    if p_rate is null or (nvl(p_price_source, '-') <> 'MANUAL' and p_rate = p_list_rate) then
      p_rate         := l_rate;
      p_price_source := case when l_rate is not null then l_source end;
    elsif p_rate = l_rate then
      p_price_source := l_source;
    else
      p_price_source := 'MANUAL';
    end if;
    p_list_rate := l_rate;
  end price_line;

  function line_breach (p_company_id in number, p_customer_id in number, p_item_id in number,
                        p_date in date, p_qty in number, p_uom_factor in number, p_list_rate in number,
                        p_price_source in varchar2, p_gross in number, p_line_disc in number,
                        p_order_share in number, p_net in number, p_exch_rate in number,
                        p_is_manager in varchar2) return number is
    l_after number := p_gross - p_line_disc - p_order_share;
    l_eff   number := 0;
    l_min   number;
    l_cost  number;
    l_unit  number;
  begin
    -- a price below the rule price counts as discount just like a percentage
    if p_list_rate > 0 then
      l_eff := 100 * (1 - l_after / (p_qty * p_list_rate));
    elsif p_gross > 0 then
      l_eff := 100 * (p_gross - l_after) / p_gross;
    end if;
    l_eff := greatest(round(l_eff, 4), 0);

    if l_eff > pkg_sales_pricing.max_discount_pct(p_company_id, p_customer_id, p_item_id, p_date) + 0.01 then
      return l_eff;
    end if;
    select max(min_price) into l_min from sm_item_sales where item_id = p_item_id;
    l_cost := unit_cost(p_company_id, p_item_id);
    l_unit := p_net * p_exch_rate / (p_qty * p_uom_factor);      -- base value of one stock unit
    if l_unit < l_min - 0.000001 or l_unit < l_cost - 0.000001 then
      return l_eff;
    end if;
    if p_price_source = 'MANUAL' and p_list_rate is null and p_is_manager = 'N' then
      return l_eff;
    end if;
    return null;
  end line_breach;
end pkg_sales_common;
/

-- inquiry ----------------------------------------------------------------------
create or replace trigger sm_inq_chk
before insert or update or delete on sm_sales_inquiry_mast for each row
begin
  pkg_sales_common.require_sales(coalesce(:new.company_id, :old.company_id), coalesce(:new.branch_id, :old.branch_id));
  if deleting then
    return;
  end if;
  :new.inquiry_date := nvl(:new.inquiry_date, trunc(sysdate));
  :new.source       := nvl(:new.source, 'PHONE');
  :new.prospect_name := trim(:new.prospect_name);
  erp_util.assert(:new.customer_id is not null or :new.prospect_name is not null,
                  'Select a customer or enter the name of the prospect.');
  pkg_sales_validation.same_company('sm_customers', 'customer_id', :new.customer_id, :new.company_id, 'customer');
  pkg_sales_validation.same_company('sm_salespersons', 'salesperson_id', :new.salesperson_id, :new.company_id, 'salesperson');
  if :new.customer_id is not null and :new.salesperson_id is null then
    select max(salesperson_id) into :new.salesperson_id from sm_customers where customer_id = :new.customer_id;
  end if;
  if :new.customer_id is not null and :new.contact_name is null then
    for c in (select contact_name, nvl(mobile, phone) phone, email from sm_customer_contacts
               where customer_id = :new.customer_id and is_primary = 'Y') loop
      :new.contact_name  := c.contact_name;
      :new.contact_phone := nvl(:new.contact_phone, c.phone);
      :new.contact_email := nvl(:new.contact_email, c.email);
    end loop;
  end if;
end;
/

create or replace trigger sm_inqd_chk
before insert or update on sm_sales_inquiry_det for each row
declare
  l_company number;
  l_factor  number;
begin
  if updating and :new.item_id <> :old.item_id then
    if :new.uom_code = :old.uom_code then :new.uom_code := null; end if;
    if :new.description = :old.description then :new.description := null; end if;
  end if;
  if inserting or :new.uom_code is null or :new.item_id <> :old.item_id or :new.uom_code <> :old.uom_code then
    select company_id into l_company from sm_sales_inquiry_mast where inquiry_id = :new.inquiry_id;
    pkg_sales_common.check_line_item(l_company, :new.item_id, :new.uom_code, l_factor, :new.description);
  end if;
end;
/

-- quotation --------------------------------------------------------------------
create or replace trigger sm_sq_chk
before insert or update or delete on sm_sales_quotation_mast for each row
declare
  l_count number;
  l_days  number;
begin
  pkg_sales_common.require_sales(coalesce(:new.company_id, :old.company_id), coalesce(:new.branch_id, :old.branch_id));
  if deleting then
    return;
  end if;
  :new.quotation_date   := nvl(:new.quotation_date, trunc(sysdate));
  :new.order_disc_type  := nvl(:new.order_disc_type, 'PCT');
  :new.order_disc_value := nvl(:new.order_disc_value, 0);
  erp_util.assert(:new.order_disc_type <> 'PCT' or :new.order_disc_value <= 100,
                  'The order discount percentage cannot exceed 100.');
  pkg_sales_common.fill_header(:new.company_id, :new.customer_id,
                               case when updating then :old.currency_code end,
                               :new.currency_code, :new.exch_rate, :new.tax_inclusive, :new.term_id,
                               :new.salesperson_id, :new.delivery_term_id, :new.shipping_method_id);
  pkg_sales_common.check_header_refs(:new.company_id, :new.customer_id, :new.salesperson_id, :new.sales_type_id,
                                     :new.term_id, :new.delivery_term_id, :new.shipping_method_id);
  pkg_sales_validation.same_company('sm_sales_inquiry_mast', 'inquiry_id', :new.inquiry_id, :new.company_id, 'inquiry');
  if :new.valid_until is null then
    select nvl(max(quote_valid_days), 15) into l_days from sm_sales_settings where company_id = :new.company_id;
    :new.valid_until := :new.quotation_date + l_days;
  end if;
  erp_util.assert(:new.valid_until >= :new.quotation_date, 'The validity date cannot be before the quotation date.');
end;
/

create or replace trigger sm_sqd_chk
before insert or update on sm_sales_quotation_det for each row
declare
  l_company number;
begin
  :new.disc_pct := nvl(:new.disc_pct, 0);
  if updating and (:new.item_id <> :old.item_id or :new.uom_code <> :old.uom_code or :new.uom_code is null) then
    if :new.item_id <> :old.item_id and :new.uom_code = :old.uom_code then :new.uom_code := null; end if;
    if :new.item_id <> :old.item_id and :new.description = :old.description then :new.description := null; end if;
    if :new.rate = :old.rate then
      :new.rate := null;               -- price the new item or unit again
    end if;
    :new.list_rate := null;
    :new.price_source := null;
  end if;
  if inserting or :new.uom_code is null or :new.item_id <> :old.item_id or :new.uom_code <> :old.uom_code then
    select company_id into l_company from sm_sales_quotation_mast where quotation_id = :new.quotation_id;
    pkg_sales_common.check_line_item(l_company, :new.item_id, :new.uom_code, :new.uom_factor, :new.description);
  end if;
end;
/

-- sales order ------------------------------------------------------------------
create or replace trigger sm_so_chk
before insert or update or delete on sm_sales_order_mast for each row
declare
  l_count number;
begin
  pkg_sales_common.require_sales(coalesce(:new.company_id, :old.company_id), coalesce(:new.branch_id, :old.branch_id));
  if deleting then
    return;
  end if;
  :new.order_date       := nvl(:new.order_date, trunc(sysdate));
  :new.order_disc_type  := nvl(:new.order_disc_type, 'PCT');
  :new.order_disc_value := nvl(:new.order_disc_value, 0);
  erp_util.assert(:new.order_disc_type <> 'PCT' or :new.order_disc_value <= 100,
                  'The order discount percentage cannot exceed 100.');
  pkg_sales_common.fill_header(:new.company_id, :new.customer_id,
                               case when updating then :old.currency_code end,
                               :new.currency_code, :new.exch_rate, :new.tax_inclusive, :new.term_id,
                               :new.salesperson_id, :new.delivery_term_id, :new.shipping_method_id);
  pkg_sales_common.check_header_refs(:new.company_id, :new.customer_id, :new.salesperson_id, :new.sales_type_id,
                                     :new.term_id, :new.delivery_term_id, :new.shipping_method_id);
  pkg_sales_common.check_warehouse(:new.company_id, :new.branch_id, :new.warehouse_id);
  pkg_sales_validation.same_company('sm_sales_quotation_mast', 'quotation_id', :new.quotation_id, :new.company_id, 'quotation');
  if :new.shipping_address_id is not null then
    select count(*) into l_count from sm_customer_addresses
     where address_id = :new.shipping_address_id and customer_id = :new.customer_id;
    if l_count = 0 then
      :new.shipping_address_id := null;          -- belongs to the previous customer
    end if;
  end if;
  if :new.shipping_address_id is null then
    select max(address_id) into :new.shipping_address_id from sm_customer_addresses
     where customer_id = :new.customer_id and address_type = 'SHIPPING' and is_default = 'Y';
  end if;
  erp_util.assert(:new.delivery_date is null or :new.delivery_date >= :new.order_date,
                  'The delivery date cannot be before the order date.');
  if updating and :new.quotation_id is not null and :new.customer_id <> :old.customer_id then
    erp_util.err('This order comes from a quotation: its customer cannot be changed.');
  end if;
end;
/

create or replace trigger sm_sod_chk
before insert or update on sm_sales_order_det for each row
declare
  l_company number;
  l_branch  number;
  l_wh      number;
  l_changed boolean;
begin
  :new.disc_pct := nvl(:new.disc_pct, 0);
  if updating and (:new.item_id <> :old.item_id or :new.uom_code <> :old.uom_code or :new.uom_code is null) then
    if :new.item_id <> :old.item_id and :new.uom_code = :old.uom_code then :new.uom_code := null; end if;
    if :new.item_id <> :old.item_id and :new.description = :old.description then :new.description := null; end if;
    if :new.rate = :old.rate then
      :new.rate := null;
    end if;
    :new.list_rate := null;
    :new.price_source := null;
    :new.quotation_det_id := null;
  end if;
  l_changed := inserting or :new.uom_code is null or :new.item_id <> :old.item_id or :new.uom_code <> :old.uom_code;
  if l_changed or nvl(:new.warehouse_id, -1) <> nvl(:old.warehouse_id, -1) then
    select company_id, branch_id, warehouse_id into l_company, l_branch, l_wh
      from sm_sales_order_mast where order_id = :new.order_id;
    if l_changed then
      pkg_sales_common.check_line_item(l_company, :new.item_id, :new.uom_code, :new.uom_factor, :new.description);
    end if;
    if pkg_sales_common.is_stock_item(:new.item_id) then
      :new.warehouse_id := nvl(:new.warehouse_id, l_wh);
    else
      :new.warehouse_id := null;
    end if;
    pkg_sales_common.check_warehouse(l_company, l_branch, :new.warehouse_id);
  end if;
end;
/

-- status timeline ---------------------------------------------------------------
create or replace trigger sm_inq_hist
after insert or update of status on sm_sales_inquiry_mast for each row
begin
  if inserting or :new.status <> :old.status then
    pkg_sales_common.log_event(:new.company_id, :new.branch_id, 'SINQ', :new.inquiry_id, :new.inquiry_no,
                               case when inserting then 'CREATED' else 'STATUS' end,
                               :old.status, :new.status);
  end if;
end;
/

create or replace trigger sm_sq_hist
after insert or update of status on sm_sales_quotation_mast for each row
begin
  if inserting then
    pkg_sales_common.log_event(:new.company_id, :new.branch_id, 'SQ', :new.quotation_id, :new.quotation_no,
                               case when :new.revision_no = 0 then 'CREATED' else 'REVISED' end,
                               null, :new.status,
                               case when :new.revision_no > 0
                                    then 'Revision ' || :new.revision_no || ': ' || :new.revision_reason end);
  elsif :new.status <> :old.status then
    pkg_sales_common.log_event(:new.company_id, :new.branch_id, 'SQ', :new.quotation_id, :new.quotation_no,
                               'STATUS', :old.status, :new.status,
                               case when :new.status = 'CANCELLED' then :new.cancel_reason end);
  end if;
end;
/

create or replace trigger sm_so_hist
after insert or update of status on sm_sales_order_mast for each row
begin
  if inserting or :new.status <> :old.status then
    pkg_sales_common.log_event(:new.company_id, :new.branch_id, 'SO', :new.order_id, :new.order_no,
                               case when inserting then 'CREATED' else 'STATUS' end,
                               :old.status, :new.status,
                               case when :new.status in ('CLOSED', 'CANCELLED') then :new.close_reason end);
  end if;
end;
/
