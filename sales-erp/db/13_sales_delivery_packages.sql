-- =============================================================================
-- Sales module - 13: delivery challan and outward gate pass (slice 3)
--   triggers               rules that hold however a row is written: the order
--                          is approved, never more than the order, one live
--                          gate pass per challan
--   PKG_DELIVERY_CHALLAN   create from order, post, cancel, stock posting
--   PKG_OUTWARD_GATE_PASS  create, post (goods leave), cancel
--   SM_PENDING_DELIVERY_V  order lines still waiting for a challan
-- Stock posts when the company setting says so: OGP (default) or DC.
-- Stock posting entry: debit GDNI, credit Inventory. A reversal posts the
-- contra voucher (type SREV) and puts the stock back at its original cost.
-- Re-runnable.
-- =============================================================================

-- challan header ---------------------------------------------------------------
create or replace trigger sm_dc_chk
before insert or update or delete on sm_delivery_challan_mast for each row
declare
  h       sm_sales_order_mast%rowtype;
  l_count number;
begin
  -- on insert the company and branch are only known once the order is read below
  if not inserting and not erp_util.in_api then
    erp_sec.require_role('STORE_KEEPER', :old.company_id, :old.branch_id);
  end if;
  if deleting then
    return;
  end if;
  if inserting then
    begin
      select * into h from sm_sales_order_mast where order_id = :new.order_id;
    exception
      when no_data_found then erp_util.err('Select the sales order to deliver.');
    end;
    erp_util.assert(h.status in ('APPROVED', 'PARTIAL'),
                    'A delivery challan needs an approved order that still has goods to deliver.');
    erp_util.assert(:new.company_id is null or :new.company_id = h.company_id,
                    'The order belongs to another company.');
    if not erp_util.in_api then
      erp_sec.require_role('STORE_KEEPER', h.company_id, h.branch_id);
    end if;
    :new.company_id          := h.company_id;
    :new.branch_id           := h.branch_id;
    :new.customer_id         := h.customer_id;
    :new.challan_date        := nvl(:new.challan_date, trunc(sysdate));
    :new.shipping_address_id := nvl(:new.shipping_address_id, h.shipping_address_id);
    :new.status              := 'DRAFT';
    :new.stock_posted        := 'N';
    :new.stock_posted_date   := null;
    :new.gatepass_id         := null;
    if :new.warehouse_id is null then
      select min(d.warehouse_id) into :new.warehouse_id
        from sm_sales_order_det d
       where d.order_id = h.order_id and d.warehouse_id is not null and d.qty > d.dc_qty;
    end if;
    erp_util.assert(:new.warehouse_id is not null, 'Nothing on this order is waiting to be delivered.');
    pkg_sales_common.check_warehouse(:new.company_id, :new.branch_id, :new.warehouse_id);
    erp_util.assert(:new.challan_date >= h.order_date, 'The challan date cannot be before the order date.');
  else
    erp_util.assert(:new.order_id = :old.order_id, 'The order of a challan cannot be changed.');
    if :new.warehouse_id <> :old.warehouse_id then
      select count(*) into l_count from sm_delivery_challan_det where challan_id = :old.challan_id;
      erp_util.assert(l_count = 0, 'Remove the lines before changing the warehouse.');
      pkg_sales_common.check_warehouse(:new.company_id, :new.branch_id, :new.warehouse_id);
    end if;
    if :new.challan_date <> :old.challan_date then
      select * into h from sm_sales_order_mast where order_id = :new.order_id;
      erp_util.assert(:new.challan_date >= h.order_date, 'The challan date cannot be before the order date.');
    end if;
  end if;
  if :new.shipping_address_id is not null
     and (inserting or nvl(:new.shipping_address_id, -1) <> nvl(:old.shipping_address_id, -1)) then
    select count(*) into l_count from sm_customer_addresses
     where address_id = :new.shipping_address_id and customer_id = :new.customer_id;
    erp_util.assert(l_count = 1, 'Select a delivery address of this customer.');
  end if;
end;
/

-- a challan takes company and branch from its order, so it is numbered only
-- after SM_DC_CHK has filled them
create or replace trigger sm_delivery_challan_mast_docno
before insert on sm_delivery_challan_mast for each row
follows sm_dc_chk
begin
  if :new.challan_no is null then
    :new.challan_no := erp_doc.next_no(:new.company_id, :new.branch_id, 'SDC',
                                       nvl(:new.challan_date, trunc(sysdate)));
  end if;
end;
/

-- challan lines: copied from the order line -------------------------------------
create or replace trigger sm_dcd_chk
before insert or update on sm_delivery_challan_det for each row
declare
  h sm_delivery_challan_mast%rowtype;
  l sm_sales_order_det%rowtype;
begin
  if inserting or :new.order_det_id <> :old.order_det_id or nvl(:new.qty, -1) <> :old.qty then
    select * into h from sm_delivery_challan_mast where challan_id = :new.challan_id;
    begin
      select * into l from sm_sales_order_det where order_det_id = :new.order_det_id;
    exception
      when no_data_found then erp_util.err('Select a line of the sales order.');
    end;
    erp_util.assert(l.order_id = h.order_id, 'Select a line of the challan''s sales order.');
    erp_util.assert(pkg_sales_common.is_stock_item(l.item_id),
                    'Line ' || l.line_no || ' is not a stock item: it is invoiced without a challan.');
    erp_util.assert(l.warehouse_id = h.warehouse_id,
                    'Line ' || l.line_no || ' of the order is delivered from another warehouse.');
    :new.item_id    := l.item_id;
    :new.uom_code   := l.uom_code;
    :new.uom_factor := l.uom_factor;
    if inserting then
      :new.description := nvl(:new.description, l.description);
      :new.qty         := nvl(:new.qty, l.qty - l.dc_qty);
    elsif :new.order_det_id <> :old.order_det_id then
      :new.description := l.description;
    end if;
    erp_util.assert(:new.qty > 0, 'Enter the quantity to deliver on line ' || l.line_no || '.');
    :new.stock_qty := round(:new.qty * l.uom_factor, 4);
  end if;
end;
/

-- quantity already on challans is kept on the order line ------------------------
create or replace trigger sm_dcd_qty
after insert or update or delete on sm_delivery_challan_det for each row
declare
  procedure move (p_order_det_id in number, p_delta in number) is
    l sm_sales_order_det%rowtype;
  begin
    if p_delta = 0 then
      return;
    end if;
    select * into l from sm_sales_order_det where order_det_id = p_order_det_id for update;
    if l.dc_qty + p_delta > l.qty then
      erp_util.err('Line ' || l.line_no || ' of the order has only '
                   || rtrim(to_char(l.qty - l.dc_qty, 'FM999999999990.9999'), '.') || ' left to deliver.');
    end if;
    erp_util.api_begin;
    begin
      update sm_sales_order_det set dc_qty = dc_qty + p_delta where order_det_id = p_order_det_id;
    exception
      when others then erp_util.api_end; raise;
    end;
    erp_util.api_end;
  end move;
begin
  if inserting then
    move(:new.order_det_id, :new.qty);
  elsif deleting then
    move(:old.order_det_id, -:old.qty);
  elsif :new.order_det_id = :old.order_det_id then
    move(:new.order_det_id, :new.qty - :old.qty);
  else
    move(:old.order_det_id, -:old.qty);
    move(:new.order_det_id, :new.qty);
  end if;
end;
/

-- gate pass header --------------------------------------------------------------
create or replace trigger sm_ogp_chk
before insert or update or delete on sm_outward_gate_pass_mast for each row
begin
  if not erp_util.in_api then
    erp_sec.require_role('GATE_KEEPER', coalesce(:new.company_id, :old.company_id),
                         coalesce(:new.branch_id, :old.branch_id));
  end if;
  if deleting then
    return;
  end if;
  :new.gatepass_date := nvl(:new.gatepass_date, trunc(sysdate));
  :new.vehicle_no    := upper(trim(:new.vehicle_no));
  if inserting then
    :new.status := 'DRAFT';
  end if;
  pkg_sales_validation.same_company('sm_transporters', 'transporter_id', :new.transporter_id, :new.company_id, 'transporter');
end;
/

-- gate pass lines: only posted challans that are on no other gate pass -----------
create or replace trigger sm_ogpd_chk
before insert or update on sm_outward_gate_pass_det for each row
declare
  h sm_outward_gate_pass_mast%rowtype;
  c sm_delivery_challan_mast%rowtype;
begin
  if inserting then
    :new.is_live := 'Y';
  end if;
  if inserting or :new.challan_id <> :old.challan_id then
    select * into h from sm_outward_gate_pass_mast where gatepass_id = :new.gatepass_id;
    begin
      select * into c from sm_delivery_challan_mast where challan_id = :new.challan_id for update;
    exception
      when no_data_found then erp_util.err('Select a delivery challan.');
    end;
    erp_util.assert(c.company_id = h.company_id and c.branch_id = h.branch_id,
                    'Select a challan of this branch.');
    erp_util.assert(c.status = 'POSTED', 'Challan ' || c.challan_no || ' must be posted before it can leave.');
    erp_util.assert(c.gatepass_id is null, 'Challan ' || c.challan_no || ' is already on a gate pass.');
  end if;
end;
/

-- the challan remembers its live gate pass --------------------------------------
create or replace trigger sm_ogpd_link
after insert or update or delete on sm_outward_gate_pass_det for each row
declare
  procedure link (p_challan_id in number, p_gatepass_id in number) is
  begin
    erp_util.api_begin;
    begin
      update sm_delivery_challan_mast set gatepass_id = p_gatepass_id where challan_id = p_challan_id;
    exception
      when others then erp_util.api_end; raise;
    end;
    erp_util.api_end;
  end link;
begin
  if (deleting or updating) and :old.is_live = 'Y'
     and (deleting or :new.is_live = 'N' or :new.challan_id <> :old.challan_id) then
    link(:old.challan_id, null);
  end if;
  if (inserting or updating) and :new.is_live = 'Y'
     and (inserting or :new.challan_id <> :old.challan_id) then
    link(:new.challan_id, :new.gatepass_id);
  end if;
end;
/

-- status timeline ---------------------------------------------------------------
create or replace trigger sm_dc_hist
after insert or update of status on sm_delivery_challan_mast for each row
begin
  if inserting or :new.status <> :old.status then
    pkg_sales_common.log_event(:new.company_id, :new.branch_id, 'SDC', :new.challan_id, :new.challan_no,
                               case when inserting then 'CREATED' else 'STATUS' end,
                               :old.status, :new.status,
                               case when :new.status = 'CANCELLED' then :new.cancel_reason end);
  end if;
end;
/

create or replace trigger sm_ogp_hist
after insert or update of status on sm_outward_gate_pass_mast for each row
begin
  if inserting or :new.status <> :old.status then
    pkg_sales_common.log_event(:new.company_id, :new.branch_id, 'SOGP', :new.gatepass_id, :new.gatepass_no,
                               case when inserting then 'CREATED' else 'STATUS' end,
                               :old.status, :new.status,
                               case when :new.status = 'CANCELLED' then :new.cancel_reason end);
  end if;
end;
/

create or replace package pkg_delivery_challan as
  -- draft challan for everything still open on the order in one warehouse
  function  create_from_order (p_order_id in number, p_warehouse_id in number default null,
                               p_date in date default trunc(sysdate)) return number;
  procedure post (p_challan_id in number);
  procedure cancel (p_challan_id in number, p_reason in varchar2);
  -- used by this package and the gate pass only
  procedure post_stock (p_challan_id in number, p_date in date, p_gatepass_id in number);
  procedure reverse_stock (p_challan_id in number, p_date in date);
  procedure hold_stock (p_challan_id in number);
end pkg_delivery_challan;
/

create or replace package body pkg_delivery_challan as
  function lock_doc (p_challan_id in number) return sm_delivery_challan_mast%rowtype is
    h sm_delivery_challan_mast%rowtype;
  begin
    select * into h from sm_delivery_challan_mast where challan_id = p_challan_id for update;
    return h;
  exception
    when no_data_found then
      erp_util.err('Delivery challan not found.');
      return h;
  end lock_doc;

  function create_from_order (p_order_id in number, p_warehouse_id in number default null,
                              p_date in date default trunc(sysdate)) return number is
    l_id  number;
    l_wh  number;
    l_n   number := 0;
  begin
    savepoint new_challan;
    insert into sm_delivery_challan_mast (order_id, warehouse_id, challan_date)
    values (p_order_id, p_warehouse_id, p_date)
    returning challan_id, warehouse_id into l_id, l_wh;

    for r in (select d.order_det_id, d.qty - d.dc_qty as open_qty
                from sm_sales_order_det d
                join erp_items i on i.item_id = d.item_id
               where d.order_id = p_order_id and d.warehouse_id = l_wh
                 and i.item_type = 'STOCK' and d.qty > d.dc_qty
               order by d.line_no) loop
      insert into sm_delivery_challan_det (challan_id, order_det_id, qty)
      values (l_id, r.order_det_id, r.open_qty);
      l_n := l_n + 1;
    end loop;
    erp_util.assert(l_n > 0, 'Nothing is left to deliver from this warehouse.');
    return l_id;
  exception
    when others then
      rollback to new_challan;
      raise;
  end create_from_order;

  -- the stock of the challan's lines stays reserved until it goes out
  procedure hold_stock (p_challan_id in number) is
    l_qty number;
  begin
    erp_util.assert(erp_util.in_api, 'Stock is held through the challan or gate pass only.');
    for l in (select d.order_det_id, d.stock_qty, h.warehouse_id, h.status
                from sm_delivery_challan_det d
                join sm_delivery_challan_mast h on h.challan_id = d.challan_id
               where d.challan_id = p_challan_id
               order by d.item_id, d.line_no) loop
      -- this line, plus what other posted challans still hold for the same order line
      select nvl(sum(d.stock_qty), 0) into l_qty
        from sm_delivery_challan_det d
        join sm_delivery_challan_mast h on h.challan_id = d.challan_id
       where d.order_det_id = l.order_det_id and h.status = 'POSTED' and h.stock_posted = 'N'
         and d.challan_id <> p_challan_id;
      pkg_stock_reservation.ensure_line(l.order_det_id, l.warehouse_id, l_qty + l.stock_qty);
    end loop;
  end hold_stock;

  procedure post_stock (p_challan_id in number, p_date in date, p_gatepass_id in number) is
    h         sm_delivery_challan_mast%rowtype;
    l_posting number;
    l_det     number;
    l_value   number;
    l_total   number := 0;
    l_voucher number;
    l_name    sm_customers.customer_name%type;
  begin
    erp_util.assert(erp_util.in_api, 'Stock is posted through the challan or gate pass only.');
    h := lock_doc(p_challan_id);
    erp_util.assert(h.status = 'POSTED' and h.stock_posted = 'N',
                    'Stock of challan ' || h.challan_no || ' cannot be posted now.');
    erp_util.assert(p_date >= h.challan_date,
                    'Stock of challan ' || h.challan_no || ' cannot leave before the challan date.');
    erp_util.check_period_open(h.company_id, p_date);
    select customer_name into l_name from sm_customers where customer_id = h.customer_id;

    insert into sm_delivery_posting (company_id, branch_id, challan_id, gatepass_id, posting_date)
    values (h.company_id, h.branch_id, h.challan_id, p_gatepass_id, trunc(p_date))
    returning posting_id into l_posting;

    erp_gl.reset;
    for l in (select d.challan_det_id, d.order_det_id, d.item_id, d.qty, d.stock_qty, c.inventory_account_id
                from sm_delivery_challan_det d
                join erp_items i on i.item_id = d.item_id
                join erp_item_categories c on c.category_id = i.category_id
               where d.challan_id = p_challan_id
               order by d.item_id, d.line_no) loop
      insert into sm_delivery_posting_det (posting_id, challan_det_id, stock_qty, cost_amount)
      values (l_posting, l.challan_det_id, l.stock_qty, 0)
      returning posting_det_id into l_det;

      pkg_stock_reservation.consume(l.order_det_id, h.warehouse_id, l.stock_qty);
      l_value := erp_stock.issue(h.company_id, h.branch_id, h.warehouse_id, l.item_id, p_date, l.stock_qty,
                                 'ISSUE', 'SDC', l_posting, l_det, h.challan_no);
      update sm_delivery_posting_det set cost_amount = l_value where posting_det_id = l_det;
      update sm_delivery_challan_det
         set cost_amount = l_value, unit_cost = round(l_value / l.stock_qty, 6)
       where challan_det_id = l.challan_det_id;
      update sm_sales_order_det set delivered_qty = delivered_qty + l.qty where order_det_id = l.order_det_id;

      erp_gl.add_line(erp_util.account_for(h.company_id, 'GDNI'), l_value, 0, null, l.item_id);
      erp_gl.add_line(coalesce(l.inventory_account_id, erp_util.account_for(h.company_id, 'INVENTORY')),
                      0, l_value, null, l.item_id);
      l_total := l_total + l_value;
    end loop;

    -- goods without a cost make no voucher
    if l_total > 0 then
      l_voucher := erp_gl.post(h.company_id, h.branch_id, p_date, 'SDC', l_posting, h.challan_no,
                               'Delivery ' || h.challan_no || ' to ' || l_name);
    end if;
    update sm_delivery_posting set cost_amount = l_total, voucher_id = l_voucher where posting_id = l_posting;
    update sm_delivery_challan_mast set stock_posted = 'Y', stock_posted_date = trunc(p_date)
     where challan_id = p_challan_id;
    pkg_sales_order.refresh_status(h.order_id);
    for o in (select order_no from sm_sales_order_mast where order_id = h.order_id) loop
      pkg_sales_common.log_event(h.company_id, h.branch_id, 'SO', h.order_id, o.order_no, 'DELIVERED',
                                 p_remarks => 'Challan ' || h.challan_no || ': stock issued.');
    end loop;
  end post_stock;

  procedure reverse_stock (p_challan_id in number, p_date in date) is
    h         sm_delivery_challan_mast%rowtype;
    p         sm_delivery_posting%rowtype;
    l_reverse number;
  begin
    erp_util.assert(erp_util.in_api, 'Stock is reversed through the challan or gate pass only.');
    h := lock_doc(p_challan_id);
    select * into p from sm_delivery_posting where challan_id = p_challan_id and is_reversed = 'N' for update;
    erp_util.assert(p_date >= p.posting_date, 'A reversal cannot be dated before the posting it reverses.');
    erp_util.check_period_open(h.company_id, p_date);

    for l in (select pd.posting_det_id, pd.stock_qty, pd.cost_amount, d.challan_det_id, d.order_det_id,
                     d.item_id, d.qty
                from sm_delivery_posting_det pd
                join sm_delivery_challan_det d on d.challan_det_id = pd.challan_det_id
               where pd.posting_id = p.posting_id
               order by d.item_id, d.line_no) loop
      erp_stock.receive(h.company_id, h.branch_id, h.warehouse_id, l.item_id, p_date, l.stock_qty, l.cost_amount,
                        'SDC', p.posting_id, l.posting_det_id, h.challan_no);
      update sm_delivery_challan_det set cost_amount = null, unit_cost = null where challan_det_id = l.challan_det_id;
      update sm_sales_order_det set delivered_qty = delivered_qty - l.qty where order_det_id = l.order_det_id;
    end loop;

    if p.voucher_id is not null then
      erp_gl.reset;
      for g in (select account_id, debit, credit, item_id from erp_gl_lines
                 where voucher_id = p.voucher_id order by line_no) loop
        erp_gl.add_line(g.account_id, g.credit, g.debit, null, g.item_id);
      end loop;
      -- keyed by the voucher it reverses, so no two reversals share a key
      l_reverse := erp_gl.post(h.company_id, h.branch_id, p_date, 'SREV', p.voucher_id, h.challan_no,
                               'Reversal of delivery ' || h.challan_no);
    end if;
    update sm_delivery_posting
       set is_reversed = 'Y', reversal_date = trunc(p_date), reversal_voucher_id = l_reverse
     where posting_id = p.posting_id;
    update sm_delivery_challan_mast set stock_posted = 'N', stock_posted_date = null
     where challan_id = p_challan_id;
    pkg_sales_order.refresh_status(h.order_id);
    for o in (select order_no from sm_sales_order_mast where order_id = h.order_id) loop
      pkg_sales_common.log_event(h.company_id, h.branch_id, 'SO', h.order_id, o.order_no, 'DELIVERY_REVERSED',
                                 p_remarks => 'Challan ' || h.challan_no || ': stock returned to the warehouse.');
    end loop;
  end reverse_stock;

  procedure post (p_challan_id in number) is
    h         sm_delivery_challan_mast%rowtype;
    o         sm_sales_order_mast%rowtype;
    l_count   number;
    l_excess  number;
    l_allowed number;
    l_event   varchar2(3);
  begin
    h := lock_doc(p_challan_id);
    erp_sec.require_role('STORE_KEEPER', h.company_id, h.branch_id);
    erp_util.assert(h.status = 'DRAFT', 'Only a draft challan can be posted.');
    select count(*) into l_count from sm_delivery_challan_det where challan_id = p_challan_id;
    erp_util.assert(l_count > 0, 'Add at least one line before posting the challan.');
    select * into o from sm_sales_order_mast where order_id = h.order_id for update;
    erp_util.assert(o.status in ('APPROVED', 'PARTIAL'), 'The sales order is ' || lower(o.status) || '.');
    select customer_id into l_count from sm_customers where customer_id = h.customer_id for update;
    pkg_sales_validation.check_customer(h.company_id, h.customer_id);
    l_excess := pkg_sales_order.credit_excess(h.order_id);
    if l_excess is not null then
      select nvl(max(doc_amount), 0) into l_allowed from erp_approval_requests
       where doc_type = 'SCRED' and doc_id = h.order_id and status = 'APPROVED';
      erp_util.assert(l_excess <= l_allowed + 0.005,
                      'The customer is over the credit limit by ' || to_char(l_excess, 'FM999G999G999G990D00')
                      || '. Raise the limit before delivering.');
    end if;

    erp_util.api_begin;
    hold_stock(p_challan_id);
    update sm_delivery_challan_mast
       set status = 'POSTED', posted_by = erp_util.app_user, posted_at = systimestamp
     where challan_id = p_challan_id;
    select nvl(max(stock_post_event), 'OGP') into l_event from sm_sales_settings where company_id = h.company_id;
    if l_event = 'DC' then
      post_stock(p_challan_id, h.challan_date, null);
    end if;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; erp_gl.reset; raise;
  end post;

  procedure cancel (p_challan_id in number, p_reason in varchar2) is
    h        sm_delivery_challan_mast%rowtype;
    l_count  number;
    l_status varchar2(20);
    l_back   boolean := false;
    l_short  varchar2(4000);
  begin
    h := lock_doc(p_challan_id);
    erp_util.assert(h.status in ('DRAFT', 'POSTED'), 'This challan is already cancelled.');
    erp_sec.require_role(case when h.status = 'POSTED' then 'SALES_MANAGER' else 'STORE_KEEPER' end,
                         h.company_id, h.branch_id);
    erp_util.assert(trim(p_reason) is not null, 'Enter the reason for cancelling.');
    erp_util.assert(h.gatepass_id is null, 'This challan is on a gate pass: cancel the gate pass or remove it first.');
    select count(*) into l_count from sm_delivery_challan_det
     where challan_id = p_challan_id and (invoiced_qty > 0 or returned_qty > 0);
    erp_util.assert(l_count = 0, 'This challan has been invoiced or returned and cannot be cancelled.');

    erp_util.api_begin;
    if h.stock_posted = 'Y' then
      reverse_stock(p_challan_id, greatest(trunc(sysdate), h.stock_posted_date));
      l_back := true;
    end if;
    update sm_delivery_challan_mast set status = 'CANCELLED', cancel_reason = substr(p_reason, 1, 500)
     where challan_id = p_challan_id;
    for l in (select order_det_id, qty from sm_delivery_challan_det where challan_id = p_challan_id) loop
      update sm_sales_order_det set dc_qty = dc_qty - l.qty where order_det_id = l.order_det_id;
    end loop;
    if l_back then
      select status into l_status from sm_sales_order_mast where order_id = h.order_id;
      if l_status in ('APPROVED', 'PARTIAL') then
        l_short := pkg_stock_reservation.auto_reserve(h.order_id);
      end if;
    end if;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; erp_gl.reset; raise;
  end cancel;
end pkg_delivery_challan;
/

create or replace package pkg_outward_gate_pass as
  -- draft gate pass carrying one posted challan; more are added on the screen
  function  create_for_challan (p_challan_id in number, p_date in date default trunc(sysdate)) return number;
  -- the goods leave: posts the stock of each challan unless already posted
  procedure post (p_gatepass_id in number);
  procedure cancel (p_gatepass_id in number, p_reason in varchar2);
end pkg_outward_gate_pass;
/

create or replace package body pkg_outward_gate_pass as
  function lock_doc (p_gatepass_id in number) return sm_outward_gate_pass_mast%rowtype is
    h sm_outward_gate_pass_mast%rowtype;
  begin
    select * into h from sm_outward_gate_pass_mast where gatepass_id = p_gatepass_id for update;
    return h;
  exception
    when no_data_found then
      erp_util.err('Gate pass not found.');
      return h;
  end lock_doc;

  function create_for_challan (p_challan_id in number, p_date in date default trunc(sysdate)) return number is
    c    sm_delivery_challan_mast%rowtype;
    l_id number;
  begin
    begin
      select * into c from sm_delivery_challan_mast where challan_id = p_challan_id;
    exception
      when no_data_found then erp_util.err('Delivery challan not found.');
    end;
    savepoint new_gate_pass;
    insert into sm_outward_gate_pass_mast (company_id, branch_id, gatepass_date)
    values (c.company_id, c.branch_id, greatest(p_date, c.challan_date))
    returning gatepass_id into l_id;
    insert into sm_outward_gate_pass_det (gatepass_id, challan_id) values (l_id, p_challan_id);
    return l_id;
  exception
    when others then
      rollback to new_gate_pass;
      raise;
  end create_for_challan;

  procedure post (p_gatepass_id in number) is
    h       sm_outward_gate_pass_mast%rowtype;
    l_count number;
  begin
    h := lock_doc(p_gatepass_id);
    erp_sec.require_role('GATE_KEEPER', h.company_id, h.branch_id);
    erp_util.assert(h.status = 'DRAFT', 'Only a draft gate pass can be posted.');
    erp_util.assert(h.vehicle_no is not null, 'Enter the vehicle number.');
    select count(*) into l_count from sm_outward_gate_pass_det where gatepass_id = p_gatepass_id;
    erp_util.assert(l_count > 0, 'Add at least one delivery challan.');

    erp_util.api_begin;
    for l in (select c.challan_id, c.challan_no, c.challan_date, c.status, c.stock_posted
                from sm_outward_gate_pass_det d
                join sm_delivery_challan_mast c on c.challan_id = d.challan_id
               where d.gatepass_id = p_gatepass_id and d.is_live = 'Y'
               order by d.line_no) loop
      erp_util.assert(l.status = 'POSTED', 'Challan ' || l.challan_no || ' is ' || lower(l.status) || '.');
      erp_util.assert(h.gatepass_date >= l.challan_date,
                      'The gate pass cannot be dated before challan ' || l.challan_no || '.');
      if l.stock_posted = 'N' then
        pkg_delivery_challan.post_stock(l.challan_id, h.gatepass_date, p_gatepass_id);
      end if;
      pkg_sales_common.log_event(h.company_id, h.branch_id, 'SDC', l.challan_id, l.challan_no, 'GATE_OUT',
                                 p_remarks => 'Gate pass ' || h.gatepass_no || ', vehicle ' || h.vehicle_no);
    end loop;
    update sm_outward_gate_pass_mast
       set status = 'POSTED', posted_by = erp_util.app_user, posted_at = systimestamp
     where gatepass_id = p_gatepass_id;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; erp_gl.reset; raise;
  end post;

  procedure cancel (p_gatepass_id in number, p_reason in varchar2) is
    h       sm_outward_gate_pass_mast%rowtype;
    l_short varchar2(4000);
  begin
    h := lock_doc(p_gatepass_id);
    erp_util.assert(h.status in ('DRAFT', 'POSTED'), 'This gate pass is already cancelled.');
    erp_sec.require_role(case when h.status = 'POSTED' then 'SALES_MANAGER' else 'GATE_KEEPER' end,
                         h.company_id, h.branch_id);
    erp_util.assert(trim(p_reason) is not null, 'Enter the reason for cancelling.');

    erp_util.api_begin;
    for l in (select d.gatepass_det_id, c.challan_id, c.challan_no, c.order_id, c.stock_posted_date,
                     m.status as order_status,
                     (select count(*) from sm_delivery_challan_det x
                       where x.challan_id = c.challan_id and (x.invoiced_qty > 0 or x.returned_qty > 0)) as billed,
                     (select count(*) from sm_delivery_posting p
                       where p.challan_id = c.challan_id and p.gatepass_id = p_gatepass_id
                         and p.is_reversed = 'N') as posted_here
                from sm_outward_gate_pass_det d
                join sm_delivery_challan_mast c on c.challan_id = d.challan_id
                join sm_sales_order_mast m on m.order_id = c.order_id
               where d.gatepass_id = p_gatepass_id and d.is_live = 'Y'
               order by d.line_no) loop
      if h.status = 'POSTED' then
        erp_util.assert(l.billed = 0, 'Challan ' || l.challan_no || ' has been invoiced or returned.');
        if l.posted_here > 0 then
          erp_util.assert(l.order_status <> 'CLOSED',
                          'The order of challan ' || l.challan_no || ' is closed: the gate pass cannot be cancelled.');
          pkg_delivery_challan.reverse_stock(l.challan_id, greatest(trunc(sysdate), l.stock_posted_date));
          -- the order is open again: reserve it, at least what the challan holds
          l_short := pkg_stock_reservation.auto_reserve(l.order_id);
          pkg_delivery_challan.hold_stock(l.challan_id);
        end if;
      end if;
      update sm_outward_gate_pass_det set is_live = 'N' where gatepass_det_id = l.gatepass_det_id;
    end loop;
    update sm_outward_gate_pass_mast set status = 'CANCELLED', cancel_reason = substr(p_reason, 1, 500)
     where gatepass_id = p_gatepass_id;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; erp_gl.reset; raise;
  end cancel;
end pkg_outward_gate_pass;
/

create or replace view sm_pending_delivery_v as
select h.company_id, h.branch_id, h.order_id, h.order_no, h.order_date, h.status as order_status,
       h.customer_id, c.customer_name, d.order_det_id, d.line_no, d.item_id, i.item_code, i.item_name,
       d.warehouse_id, w.wh_code, d.uom_code, d.qty as ordered_qty, d.dc_qty as challan_qty,
       d.delivered_qty, d.qty - d.dc_qty as open_qty,
       nvl((select sum(r.reserved_qty - r.consumed_qty - r.released_qty)
              from sm_stock_reservation r where r.order_det_id = d.order_det_id), 0) as reserved_stock_qty,
       nvl(d.delivery_date, h.delivery_date) as delivery_date
  from sm_sales_order_mast h
  join sm_sales_order_det d on d.order_id = h.order_id
  join sm_customers c on c.customer_id = h.customer_id
  join erp_items i on i.item_id = d.item_id
  join erp_warehouses w on w.warehouse_id = d.warehouse_id
 where h.status in ('APPROVED', 'PARTIAL') and i.item_type = 'STOCK' and d.qty > d.dc_qty
/
