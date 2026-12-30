-- =============================================================================
-- Sales module - 09: stock reservation
--   PKG_STOCK_RESERVATION  available quantity, reserve, release, consume
--   ERP_STOCK.ISSUE        changed so that no issue can take stock reserved for
--                          a sales order                       (approved D2)
-- Run again after purchase-erp/db/05_core_packages.sql, which holds the
-- unchanged ERP_STOCK.
-- =============================================================================
create or replace package pkg_stock_reservation as
  -- quantities are in the item's stock unit
  function reserved_qty (p_warehouse_id in number, p_item_id in number) return number;
  function available_qty (p_warehouse_id in number, p_item_id in number) return number;
  function line_reserved (p_order_det_id in number) return number;
  -- on a delivery challan but not yet out of stock
  function committed_qty (p_order_det_id in number) return number;

  -- reserves what is open on an approved order as far as free stock goes;
  -- returns the shortfall as text, null when everything is reserved
  function auto_reserve (p_order_id in number) return varchar2;       -- on approval
  function reserve_order (p_order_id in number) return varchar2;      -- store keeper
  procedure release_order (p_order_id in number, p_remarks in varchar2 default null);
  procedure release_line (p_order_det_id in number, p_remarks in varchar2 default null);
  -- delivery challan posting: makes sure this much is held for the line,
  -- reserving more from free stock, and refuses when there is not enough
  procedure ensure_line (p_order_det_id in number, p_warehouse_id in number, p_qty in number);
  -- used by delivery posting before it issues the stock
  procedure consume (p_order_det_id in number, p_warehouse_id in number, p_qty in number);
end pkg_stock_reservation;
/

create or replace package body pkg_stock_reservation as
  function reserved_qty (p_warehouse_id in number, p_item_id in number) return number is
    l_qty number;
  begin
    select nvl(sum(reserved_qty - consumed_qty - released_qty), 0) into l_qty
      from sm_stock_reservation
     where item_id = p_item_id and warehouse_id = p_warehouse_id;
    return l_qty;
  end reserved_qty;

  function available_qty (p_warehouse_id in number, p_item_id in number) return number is
  begin
    return erp_stock.on_hand(p_warehouse_id, p_item_id) - reserved_qty(p_warehouse_id, p_item_id);
  end available_qty;

  function line_reserved (p_order_det_id in number) return number is
    l_qty number;
  begin
    select nvl(sum(reserved_qty - consumed_qty - released_qty), 0) into l_qty
      from sm_stock_reservation
     where order_det_id = p_order_det_id;
    return l_qty;
  end line_reserved;

  function auto_reserve (p_order_id in number) return varchar2 is
    h       sm_sales_order_mast%rowtype;
    l_on    number;
    l_need  number;
    l_take  number;
    l_total number := 0;
    l_short varchar2(4000);
  begin
    select * into h from sm_sales_order_mast where order_id = p_order_id for update;
    erp_util.assert(h.status in ('APPROVED', 'PARTIAL'), 'Stock is reserved only for an approved order.');
    -- a fixed order of stock rows keeps two sessions from deadlocking
    for l in (select d.order_det_id, d.line_no, d.item_id, d.warehouse_id, d.uom_factor,
                     d.qty, d.delivered_qty, i.item_code
                from sm_sales_order_det d
                join erp_items i on i.item_id = d.item_id
               where d.order_id = p_order_id and i.item_type = 'STOCK'
               order by d.item_id, d.warehouse_id, d.line_no) loop
      l_need := round((l.qty - l.delivered_qty) * l.uom_factor, 4) - line_reserved(l.order_det_id);
      continue when l_need <= 0;
      erp_util.assert(l.warehouse_id is not null, 'Line ' || l.line_no || ' has no warehouse to reserve from.');

      begin
        -- the row ERP_STOCK locks to issue, so the same units cannot be taken twice
        select qty_on_hand into l_on from erp_item_stock
         where warehouse_id = l.warehouse_id and item_id = l.item_id for update;
      exception
        when no_data_found then l_on := 0;
      end;
      l_take := least(l_need, greatest(l_on - reserved_qty(l.warehouse_id, l.item_id), 0));

      if l_take > 0 then
        update sm_stock_reservation
           set reserved_qty = reserved_qty + l_take
         where order_det_id = l.order_det_id and warehouse_id = l.warehouse_id
           and reserved_qty - consumed_qty - released_qty > 0;
        if sql%rowcount = 0 then
          insert into sm_stock_reservation
            (company_id, branch_id, order_id, order_det_id, warehouse_id, item_id, reserved_qty)
          values
            (h.company_id, h.branch_id, h.order_id, l.order_det_id, l.warehouse_id, l.item_id, l_take);
        end if;
        l_total := l_total + l_take;
      end if;
      if l_take < l_need then
        l_short := substr(l_short || case when l_short is not null then '; ' end
                          || l.item_code || ' short ' || to_char(l_need - l_take, 'FM999999999990.9999'), 1, 3900);
        l_short := rtrim(l_short, '.');
      end if;
    end loop;

    if l_total > 0 or l_short is not null then
      pkg_sales_common.log_event(h.company_id, h.branch_id, 'SO', h.order_id, h.order_no, 'RESERVED',
                                 p_remarks => case when l_short is null then 'Stock reserved in full.'
                                                   else 'Stock reserved in part: ' || l_short end);
    end if;
    return l_short;
  end auto_reserve;

  -- on a delivery challan but not yet out of stock, in the stock unit
  function committed_qty (p_order_det_id in number) return number is
    l_qty number;
  begin
    select round((dc_qty - delivered_qty) * uom_factor, 4) into l_qty
      from sm_sales_order_det where order_det_id = p_order_det_id;
    return l_qty;
  end committed_qty;

  procedure require_store (p_company_id in number, p_branch_id in number) is
  begin
    if not (erp_sec.has_role('STORE_KEEPER', p_company_id, p_branch_id)
            or erp_sec.has_role('SALES_MANAGER', p_company_id, p_branch_id)) then
      erp_util.err('Access denied: stock reservation needs the STORE_KEEPER or SALES_MANAGER role for this branch.');
    end if;
  end require_store;

  function reserve_order (p_order_id in number) return varchar2 is
    h sm_sales_order_mast%rowtype;
  begin
    select * into h from sm_sales_order_mast where order_id = p_order_id;
    require_store(h.company_id, h.branch_id);
    return auto_reserve(p_order_id);
  end reserve_order;

  procedure release_order (p_order_id in number, p_remarks in varchar2 default null) is
    h sm_sales_order_mast%rowtype;
  begin
    select * into h from sm_sales_order_mast where order_id = p_order_id for update;
    -- stock already on a delivery challan stays reserved until it goes out
    -- or the challan is cancelled
    update sm_stock_reservation r
       set released_qty = reserved_qty - consumed_qty
                          - least(reserved_qty - consumed_qty - released_qty, committed_qty(r.order_det_id)),
           remarks      = substr(p_remarks, 1, 500)
     where order_id = p_order_id and reserved_qty - consumed_qty - released_qty > committed_qty(r.order_det_id);
    if sql%rowcount > 0 then
      pkg_sales_common.log_event(h.company_id, h.branch_id, 'SO', h.order_id, h.order_no, 'RELEASED',
                                 p_remarks => nvl(p_remarks, 'Reservation released.'));
    end if;
  end release_order;

  procedure release_line (p_order_det_id in number, p_remarks in varchar2 default null) is
    h      sm_sales_order_mast%rowtype;
    l_line number;
  begin
    select line_no into l_line from sm_sales_order_det where order_det_id = p_order_det_id;
    select m.* into h
      from sm_sales_order_mast m
     where m.order_id = (select order_id from sm_sales_order_det where order_det_id = p_order_det_id)
       for update;
    require_store(h.company_id, h.branch_id);
    update sm_stock_reservation r
       set released_qty = reserved_qty - consumed_qty
                          - least(reserved_qty - consumed_qty - released_qty, committed_qty(r.order_det_id)),
           remarks      = substr(p_remarks, 1, 500)
     where order_det_id = p_order_det_id and reserved_qty - consumed_qty - released_qty > committed_qty(r.order_det_id);
    erp_util.assert(sql%rowcount > 0, 'Line ' || l_line
                    || ' has no reserved stock to release (stock on a delivery challan stays reserved).');
    pkg_sales_common.log_event(h.company_id, h.branch_id, 'SO', h.order_id, h.order_no, 'RELEASED',
                               p_remarks => 'Line ' || l_line || ': ' || nvl(p_remarks, 'reservation released.'));
  end release_line;

  procedure ensure_line (p_order_det_id in number, p_warehouse_id in number, p_qty in number) is
    l_need    number;
    l_on      number;
    l_item    number;
    l_code    erp_items.item_code%type;
    h         sm_sales_order_mast%rowtype;
  begin
    l_need := round(p_qty, 4) - line_reserved(p_order_det_id);
    if l_need <= 0 then
      return;
    end if;
    select item_id into l_item from sm_sales_order_det where order_det_id = p_order_det_id;
    begin
      select qty_on_hand into l_on from erp_item_stock
       where warehouse_id = p_warehouse_id and item_id = l_item for update;
    exception
      when no_data_found then l_on := 0;
    end;
    if l_on - reserved_qty(p_warehouse_id, l_item) < l_need then
      select item_code into l_code from erp_items where item_id = l_item;
      erp_util.err('Not enough free stock of ' || l_code || ' in the warehouse: '
                   || rtrim(to_char(greatest(l_on - reserved_qty(p_warehouse_id, l_item), 0), 'FM999999999990.9999'), '.')
                   || ' free, ' || rtrim(to_char(l_need, 'FM999999999990.9999'), '.') || ' more needed.');
    end if;
    select m.* into h
      from sm_sales_order_mast m
     where m.order_id = (select order_id from sm_sales_order_det where order_det_id = p_order_det_id);
    update sm_stock_reservation
       set reserved_qty = reserved_qty + l_need
     where order_det_id = p_order_det_id and warehouse_id = p_warehouse_id
       and reserved_qty - consumed_qty - released_qty > 0;
    if sql%rowcount = 0 then
      insert into sm_stock_reservation
        (company_id, branch_id, order_id, order_det_id, warehouse_id, item_id, reserved_qty)
      values
        (h.company_id, h.branch_id, h.order_id, p_order_det_id, p_warehouse_id, l_item, l_need);
    end if;
  end ensure_line;

  procedure consume (p_order_det_id in number, p_warehouse_id in number, p_qty in number) is
  begin
    -- only what is still reserved is consumed; delivery without a reservation is
    -- checked against free stock by ERP_STOCK.ISSUE
    update sm_stock_reservation
       set consumed_qty = consumed_qty + least(p_qty, reserved_qty - consumed_qty - released_qty)
     where order_det_id = p_order_det_id and warehouse_id = p_warehouse_id
       and reserved_qty - consumed_qty - released_qty > 0;
  end consume;
end pkg_stock_reservation;
/

create or replace package body erp_stock as
  procedure lock_balance (p_company_id in number, p_warehouse_id in number, p_item_id in number,
                          p_qty out number, p_value out number, p_create in boolean) is
  begin
    if p_create then
      merge into erp_item_stock s
      using (select p_warehouse_id warehouse_id, p_item_id item_id from dual) x
         on (s.warehouse_id = x.warehouse_id and s.item_id = x.item_id)
       when not matched then
        insert (company_id, warehouse_id, item_id, qty_on_hand, stock_value)
        values (p_company_id, x.warehouse_id, x.item_id, 0, 0);
    end if;
    select qty_on_hand, stock_value into p_qty, p_value
      from erp_item_stock
     where warehouse_id = p_warehouse_id and item_id = p_item_id
       for update;
  exception
    when no_data_found then
      p_qty := 0;
      p_value := 0;
  end lock_balance;

  procedure write_txn (p_company_id in number, p_branch_id in number, p_warehouse_id in number,
                       p_item_id in number, p_date in date, p_type in varchar2,
                       p_doc_type in varchar2, p_doc_id in number, p_doc_line_id in number, p_doc_no in varchar2,
                       p_qty_in in number, p_qty_out in number, p_unit_cost in number,
                       p_value_in in number, p_value_out in number, p_bal_qty in number, p_bal_value in number) is
  begin
    update erp_item_stock
       set qty_on_hand = p_bal_qty, stock_value = p_bal_value
     where warehouse_id = p_warehouse_id and item_id = p_item_id;
    insert into erp_stock_txns
      (company_id, branch_id, warehouse_id, item_id, txn_date, txn_type, doc_type, doc_id, doc_line_id, doc_no,
       qty_in, qty_out, unit_cost, value_in, value_out, balance_qty, balance_value)
    values
      (p_company_id, p_branch_id, p_warehouse_id, p_item_id, trunc(p_date), p_type, p_doc_type, p_doc_id,
       p_doc_line_id, p_doc_no, p_qty_in, p_qty_out, p_unit_cost, p_value_in, p_value_out, p_bal_qty, p_bal_value);
  exception
    when dup_val_on_index then
      erp_util.err('This document line has already been posted to stock.');
  end write_txn;

  procedure receive (p_company_id in number, p_branch_id in number, p_warehouse_id in number,
                     p_item_id in number, p_date in date, p_qty in number, p_value in number,
                     p_doc_type in varchar2, p_doc_id in number, p_doc_line_id in number, p_doc_no in varchar2) is
    l_qty number;
    l_val number;
  begin
    erp_util.assert(p_qty > 0 and p_value >= 0, 'Stock receipt needs a positive quantity and value.');
    lock_balance(p_company_id, p_warehouse_id, p_item_id, l_qty, l_val, true);
    write_txn(p_company_id, p_branch_id, p_warehouse_id, p_item_id, p_date, 'RECEIPT',
              p_doc_type, p_doc_id, p_doc_line_id, p_doc_no,
              p_qty, 0, round(p_value / p_qty, 6), round(p_value, 2), 0,
              l_qty + p_qty, l_val + round(p_value, 2));
  end receive;

  function issue (p_company_id in number, p_branch_id in number, p_warehouse_id in number,
                  p_item_id in number, p_date in date, p_qty in number, p_txn_type in varchar2,
                  p_doc_type in varchar2, p_doc_id in number, p_doc_line_id in number, p_doc_no in varchar2) return number is
    l_qty   number;
    l_val   number;
    l_out   number;
    l_rsv   number;
    l_code  erp_items.item_code%type;
  begin
    erp_util.assert(p_qty > 0, 'Stock issue needs a positive quantity.');
    lock_balance(p_company_id, p_warehouse_id, p_item_id, l_qty, l_val, false);
    if l_qty < p_qty then
      select item_code into l_code from erp_items where item_id = p_item_id;
      erp_util.err('Insufficient stock for item ' || l_code || ': on hand ' || l_qty || ', required ' || p_qty || '.');
    end if;
    -- stock held for sales orders is not free; the sales delivery consumes its
    -- own reservation before it issues
    l_rsv := pkg_stock_reservation.reserved_qty(p_warehouse_id, p_item_id);
    if l_qty - l_rsv < p_qty then
      select item_code into l_code from erp_items where item_id = p_item_id;
      erp_util.err('Insufficient free stock for item ' || l_code || ': on hand ' || l_qty
                   || ', reserved for sales orders ' || l_rsv || ', required ' || p_qty || '.');
    end if;
    l_out := case when p_qty = l_qty then l_val else round(l_val / l_qty * p_qty, 2) end;
    write_txn(p_company_id, p_branch_id, p_warehouse_id, p_item_id, p_date, p_txn_type,
              p_doc_type, p_doc_id, p_doc_line_id, p_doc_no,
              0, p_qty, round(l_out / p_qty, 6), 0, l_out, l_qty - p_qty, l_val - l_out);
    return l_out;
  end issue;

  function revalue (p_company_id in number, p_branch_id in number, p_warehouse_id in number,
                    p_item_id in number, p_date in date, p_value_delta in number, p_ref_qty in number,
                    p_doc_type in varchar2, p_doc_id in number, p_doc_line_id in number, p_doc_no in varchar2) return number is
    l_qty number;
    l_val number;
    l_cap number;
  begin
    if nvl(p_value_delta, 0) = 0 or nvl(p_ref_qty, 0) <= 0 then
      return 0;
    end if;
    lock_balance(p_company_id, p_warehouse_id, p_item_id, l_qty, l_val, false);
    if l_qty <= 0 then
      return 0;
    end if;
    l_cap := round(p_value_delta * least(l_qty, p_ref_qty) / p_ref_qty, 2);
    if l_val + l_cap < 0 then
      l_cap := -l_val;
    end if;
    if l_cap = 0 then
      return 0;
    end if;
    write_txn(p_company_id, p_branch_id, p_warehouse_id, p_item_id, p_date, 'COST_ADJ',
              p_doc_type, p_doc_id, p_doc_line_id, p_doc_no,
              0, 0, 0, greatest(l_cap, 0), greatest(-l_cap, 0), l_qty, l_val + l_cap);
    return l_cap;
  end revalue;

  function on_hand (p_warehouse_id in number, p_item_id in number) return number is
    l_qty number;
  begin
    select qty_on_hand into l_qty from erp_item_stock
     where warehouse_id = p_warehouse_id and item_id = p_item_id;
    return l_qty;
  exception
    when no_data_found then return 0;
  end on_hand;
end erp_stock;
/
