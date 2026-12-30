-- =============================================================================
-- VisionFlow ERP - Production 02: triggers, business logic, views and setup
-- Stock moves through ERP_STOCK and postings through ERP_GL. Re-runnable.
-- =============================================================================
begin
  for t in (select table_name from user_tables where table_name like 'PM\_%' escape '\') loop
    erp_framework.add_who_columns(t.table_name);
    erp_framework.who_trigger(t.table_name);
  end loop;
  erp_framework.lock_triggers('PM_BOM', 'BOM_ID', 'PM_BOM_LINE', 'DRAFT');
  erp_framework.lock_triggers('PM_ORDER', 'ORDER_ID', 'PM_ORDER_MATERIAL', 'DRAFT');
  erp_framework.lock_triggers('PM_TXN', 'TXN_ID', 'PM_TXN_LINE', 'DRAFT');
  erp_framework.docno_trigger('PM_BOM', 'BOM_NO', 'BOM_DATE', 'BOM');
  erp_framework.docno_trigger('PM_ORDER', 'ORDER_NO', 'ORDER_DATE', 'PRD');
end;
/
create or replace trigger pm_txn_docno
before insert on pm_txn for each row
begin
  if :new.txn_no is null then
    :new.txn_no := erp_doc.next_no(:new.company_id, :new.branch_id,
                                   case :new.txn_type when 'ISSUE' then 'PMI' else 'PFG' end,
                                   nvl(:new.txn_date, trunc(sysdate)));
  end if;
end;
/
-- an issue line always belongs to a material of the same order
create or replace trigger pm_txn_line_chk
before insert or update of material_id, txn_id on pm_txn_line for each row
declare
  l_item number;
begin
  select m.item_id into l_item from pm_order_material m, pm_txn t
   where m.material_id = :new.material_id and t.txn_id = :new.txn_id and m.order_id = t.order_id;
  :new.item_id := l_item;
exception
  when no_data_found then
    erp_util.err('Pick a material of this production order.');
end;
/
create or replace package pkg_production authid definer as
  procedure install_company (p_company_id in number);
  procedure bom_activate (p_bom_id in number);
  procedure bom_deactivate (p_bom_id in number);
  function  bom_copy (p_bom_id in number) return number;
  function  order_create (p_bom_id in number, p_qty in number, p_rm_warehouse in number default null,
                          p_fg_warehouse in number default null, p_date in date default null) return number;
  procedure order_explode (p_order_id in number);
  procedure order_release (p_order_id in number);
  procedure order_cancel (p_order_id in number, p_reason in varchar2);
  procedure order_close (p_order_id in number, p_reason in varchar2);
  function  issue_create (p_order_id in number) return number;
  function  output_create (p_order_id in number, p_qty in number default null) return number;
  procedure txn_post (p_txn_id in number);
  procedure txn_cancel (p_txn_id in number, p_reason in varchar2);
  function  wip_balance (p_order_id in number) return number;
end pkg_production;
/
create or replace package body pkg_production as

  procedure manager (p_company_id in number) is
  begin
    erp_sec.require_role('PRODUCTION_MANAGER', p_company_id);
  end manager;

  procedure store_or_manager (p_company_id in number) is
  begin
    erp_util.assert(erp_sec.has_role('STORE_KEEPER', p_company_id) or erp_sec.has_role('PRODUCTION_MANAGER', p_company_id),
                    'This needs the Store Keeper or Production Manager role.');
  end store_or_manager;

  procedure begin_work is
  begin
    erp_util.api_begin;
  end begin_work;

  procedure end_work is
  begin
    erp_util.api_end;
  end end_work;

  function get_order (p_order_id in number) return pm_order%rowtype is
    o pm_order%rowtype;
  begin
    select * into o from pm_order where order_id = p_order_id;
    return o;
  exception
    when no_data_found then
      erp_util.err('Production order not found.');
      return null;
  end get_order;

  procedure lock_order (p_order_id in number) is
    l number;
  begin
    select order_id into l from pm_order where order_id = p_order_id for update;
  end lock_order;

  -- ---------------------------------------------------------------- setup
  function account_of (p_company_id in number, p_code in varchar2, p_name in varchar2, p_type in varchar2) return number is
    l_id number;
  begin
    select min(account_id) into l_id from erp_gl_accounts
     where company_id = p_company_id and upper(account_name) = upper(p_name);
    if l_id is null then
      insert into erp_gl_accounts (company_id, account_code, account_name, account_type, is_postable, is_active)
      values (p_company_id, p_code, p_name, p_type, 'Y', 'Y')
      returning account_id into l_id;
    end if;
    return l_id;
  end account_of;

  procedure install_company (p_company_id in number) is
    l_n   number;
    l_fg  number;
    l_wip number;
    l_lab number;
    l_oh  number;
    l_var number;
  begin
    select count(*) into l_n from pm_settings where company_id = p_company_id;
    if l_n = 0 then
      l_wip := account_of(p_company_id, '1220', 'Work in Progress', 'ASSET');
      l_lab := account_of(p_company_id, '5500', 'Production Labour Absorbed', 'EXPENSE');
      l_oh  := account_of(p_company_id, '5510', 'Production Overhead Absorbed', 'EXPENSE');
      l_var := account_of(p_company_id, '5520', 'Production Variance', 'EXPENSE');
      insert into pm_settings (company_id, wip_account_id, labour_account_id, overhead_account_id, variance_account_id)
      values (p_company_id, l_wip, l_lab, l_oh, l_var);
    end if;
    select count(*) into l_n from erp_item_categories where company_id = p_company_id and category_code = 'FG';
    if l_n = 0 then
      l_fg := account_of(p_company_id, '1230', 'Inventory - Finished Goods', 'ASSET');
      insert into erp_item_categories (company_id, category_code, category_name, inventory_account_id)
      values (p_company_id, 'FG', 'Finished Goods', l_fg);
    end if;
  end install_company;

  -- ---------------------------------------------------------------- BOM
  procedure bom_activate (p_bom_id in number) is
    b   pm_bom%rowtype;
    l_n number;
  begin
    select * into b from pm_bom where bom_id = p_bom_id for update;
    manager(b.company_id);
    erp_util.assert(b.status in ('DRAFT', 'INACTIVE'), 'This bill of materials is already active.');
    select count(*) into l_n from erp_items where item_id = b.item_id and company_id = b.company_id and item_type = 'STOCK';
    erp_util.assert(l_n = 1, 'The finished item must be a stock item.');
    select count(*) into l_n from pm_bom_line where bom_id = p_bom_id;
    erp_util.assert(l_n > 0, 'Add at least one component before activating.');
    for l in (select l.line_no, l.item_id, i.item_type, i.company_id, count(*) over (partition by l.item_id) times
                from pm_bom_line l join erp_items i on i.item_id = l.item_id where l.bom_id = p_bom_id) loop
      erp_util.assert(l.company_id = b.company_id and l.item_type = 'STOCK', 'Line ' || l.line_no || ': components must be stock items.');
      erp_util.assert(l.item_id <> b.item_id, 'Line ' || l.line_no || ': an item cannot be a component of itself.');
      erp_util.assert(l.times = 1, 'Line ' || l.line_no || ': the same component is listed twice.');
    end loop;
    begin_work;
    -- one active bill of materials per finished item
    update pm_bom set status = 'INACTIVE' where company_id = b.company_id and item_id = b.item_id and status = 'ACTIVE';
    update pm_bom set status = 'ACTIVE' where bom_id = p_bom_id;
    end_work;
  end bom_activate;

  procedure bom_deactivate (p_bom_id in number) is
    b pm_bom%rowtype;
  begin
    select * into b from pm_bom where bom_id = p_bom_id for update;
    manager(b.company_id);
    erp_util.assert(b.status = 'ACTIVE', 'Only an active bill of materials can be deactivated.');
    begin_work;
    update pm_bom set status = 'INACTIVE' where bom_id = p_bom_id;
    end_work;
  end bom_deactivate;

  function bom_copy (p_bom_id in number) return number is
    b    pm_bom%rowtype;
    l_id number;
  begin
    select * into b from pm_bom where bom_id = p_bom_id;
    manager(b.company_id);
    insert into pm_bom (company_id, branch_id, item_id, description, output_qty, labour_cost, overhead_cost, remarks)
    values (b.company_id, b.branch_id, b.item_id, b.description, b.output_qty, b.labour_cost, b.overhead_cost, b.remarks)
    returning bom_id into l_id;
    insert into pm_bom_line (bom_id, line_no, item_id, qty, scrap_pct, remarks)
    select l_id, line_no, item_id, qty, scrap_pct, remarks from pm_bom_line where bom_id = p_bom_id;
    return l_id;
  end bom_copy;

  -- ---------------------------------------------------------------- production order
  procedure order_explode (p_order_id in number) is
    o pm_order%rowtype := get_order(p_order_id);
    b pm_bom%rowtype;
  begin
    erp_util.assert(o.status = 'DRAFT', 'Materials are recalculated only while the order is a draft.');
    select * into b from pm_bom where bom_id = o.bom_id;
    begin_work;
    delete from pm_order_material where order_id = p_order_id;
    insert into pm_order_material (order_id, line_no, item_id, required_qty, remarks)
    select p_order_id, line_no, item_id, round(qty * o.qty_planned / b.output_qty * (1 + scrap_pct / 100), 4), remarks
      from pm_bom_line where bom_id = o.bom_id;
    update pm_order set item_id = b.item_id where order_id = p_order_id;
    end_work;
  end order_explode;

  function order_create (p_bom_id in number, p_qty in number, p_rm_warehouse in number default null,
                         p_fg_warehouse in number default null, p_date in date default null) return number is
    b     pm_bom%rowtype;
    l_br  number;
    l_wh  number;
    l_id  number;
  begin
    erp_util.assert(p_bom_id is not null, 'Pick a bill of materials.');
    erp_util.assert(p_qty > 0, 'Enter the quantity to produce.');
    select * into b from pm_bom where bom_id = p_bom_id;
    store_or_manager(b.company_id);
    erp_util.assert(b.status = 'ACTIVE', 'Only an active bill of materials can be produced.');
    l_br := nvl(to_number(v('G_BRANCH_ID')), b.branch_id);
    l_wh := erp_app.default_warehouse(b.company_id, l_br);
    erp_util.assert(l_wh is not null or (p_rm_warehouse is not null and p_fg_warehouse is not null), 'Pick the warehouses.');
    insert into pm_order (company_id, branch_id, order_date, bom_id, item_id, qty_planned, rm_warehouse_id, fg_warehouse_id)
    values (b.company_id, l_br, nvl(p_date, trunc(sysdate)), p_bom_id, b.item_id, p_qty,
            nvl(p_rm_warehouse, l_wh), nvl(p_fg_warehouse, l_wh))
    returning order_id into l_id;
    order_explode(l_id);
    return l_id;
  end order_create;

  procedure order_release (p_order_id in number) is
    o   pm_order%rowtype;
    l_n number;
  begin
    lock_order(p_order_id);
    o := get_order(p_order_id);
    manager(o.company_id);
    erp_util.assert(o.status = 'DRAFT', 'Only a draft order can be released.');
    select count(*) into l_n from pm_order_material where order_id = p_order_id;
    erp_util.assert(l_n > 0, 'The order has no materials.');
    begin_work;
    update pm_order set status = 'RELEASED', released_by = erp_util.app_user where order_id = p_order_id;
    end_work;
  end order_release;

  function wip_balance (p_order_id in number) return number is
    l_bal number;
  begin
    select nvl(sum(case txn_type when 'ISSUE' then material_cost else -material_cost end), 0) into l_bal
      from pm_txn where order_id = p_order_id and status = 'POSTED';
    for o in (select wip_adjust, wip_written_off from pm_order where order_id = p_order_id) loop
      l_bal := l_bal + o.wip_adjust - o.wip_written_off;
    end loop;
    return l_bal;
  end wip_balance;

  procedure order_cancel (p_order_id in number, p_reason in varchar2) is
    o   pm_order%rowtype;
    l_n number;
  begin
    lock_order(p_order_id);
    o := get_order(p_order_id);
    manager(o.company_id);
    erp_util.assert(o.status in ('DRAFT', 'RELEASED', 'IN_PROGRESS'), 'This order cannot be cancelled.');
    erp_util.assert(trim(p_reason) is not null, 'Give a reason for cancelling.');
    select count(*) into l_n from pm_txn where order_id = p_order_id and status = 'POSTED';
    erp_util.assert(l_n = 0 and wip_balance(p_order_id) = 0,
                    'Cancel the posted material issues and receipts first, or close the order.');
    begin_work;
    update pm_txn set status = 'CANCELLED', cancel_reason = p_reason where order_id = p_order_id and status = 'DRAFT';
    update pm_order set status = 'CANCELLED', cancel_reason = p_reason where order_id = p_order_id;
    end_work;
  end order_cancel;

  -- close short: whatever is left in work in progress is written off to variance
  procedure order_close (p_order_id in number, p_reason in varchar2) is
    o     pm_order%rowtype;
    s     pm_settings%rowtype;
    l_wip number;
    l_v   number;
  begin
    lock_order(p_order_id);
    o := get_order(p_order_id);
    manager(o.company_id);
    erp_util.assert(o.status in ('RELEASED', 'IN_PROGRESS'), 'Only a released order can be closed.');
    erp_util.assert(trim(p_reason) is not null, 'Give a reason for closing the order.');
    l_wip := wip_balance(p_order_id);
    begin_work;
    if l_wip <> 0 then
      select * into s from pm_settings where company_id = o.company_id;
      erp_gl.reset;
      erp_gl.add_line(s.variance_account_id, l_wip, 0);
      erp_gl.add_line(s.wip_account_id, 0, l_wip);
      l_v := erp_gl.post(o.company_id, o.branch_id, trunc(sysdate), 'PRD', o.order_id, o.order_no,
                         'Production variance on closing ' || o.order_no);
    end if;
    update pm_txn set status = 'CANCELLED', cancel_reason = 'Order closed' where order_id = p_order_id and status = 'DRAFT';
    update pm_order
       set status = 'COMPLETED', wip_written_off = wip_written_off + l_wip, completed_by = erp_util.app_user,
           cancel_reason = p_reason
     where order_id = p_order_id;
    end_work;
  end order_close;

  -- ---------------------------------------------------------------- material issue and receipt
  function issue_create (p_order_id in number) return number is
    o    pm_order%rowtype := get_order(p_order_id);
    l_id number;
    l_n  number;
  begin
    store_or_manager(o.company_id);
    erp_util.assert(o.status in ('RELEASED', 'IN_PROGRESS'), 'Release the order before issuing material.');
    select count(*) into l_n from pm_order_material where order_id = p_order_id and issued_qty < required_qty;
    erp_util.assert(l_n > 0, 'All the required material has been issued.');
    begin_work;
    insert into pm_txn (company_id, branch_id, txn_type, order_id, warehouse_id)
    values (o.company_id, o.branch_id, 'ISSUE', o.order_id, o.rm_warehouse_id)
    returning txn_id into l_id;
    l_n := 0;
    for m in (select material_id, item_id, required_qty - issued_qty qty from pm_order_material
               where order_id = p_order_id and issued_qty < required_qty order by line_no) loop
      l_n := l_n + 1;
      insert into pm_txn_line (txn_id, line_no, material_id, item_id, qty)
      values (l_id, l_n, m.material_id, m.item_id, m.qty);
    end loop;
    end_work;
    return l_id;
  end issue_create;

  function output_create (p_order_id in number, p_qty in number default null) return number is
    o     pm_order%rowtype := get_order(p_order_id);
    b     pm_bom%rowtype;
    l_qty number;
    l_id  number;
  begin
    store_or_manager(o.company_id);
    erp_util.assert(o.status in ('RELEASED', 'IN_PROGRESS'), 'Release the order before receiving finished goods.');
    l_qty := nvl(p_qty, o.qty_planned - o.qty_produced);
    erp_util.assert(l_qty > 0, 'Enter the quantity produced.');
    select * into b from pm_bom where bom_id = o.bom_id;
    insert into pm_txn (company_id, branch_id, txn_type, order_id, warehouse_id, qty, labour_cost, overhead_cost, is_final)
    values (o.company_id, o.branch_id, 'OUTPUT', o.order_id, o.fg_warehouse_id, l_qty,
            round(b.labour_cost * l_qty / b.output_qty, 2), round(b.overhead_cost * l_qty / b.output_qty, 2),
            case when o.qty_produced + l_qty >= o.qty_planned then 'Y' else 'N' end)
    returning txn_id into l_id;
    return l_id;
  end output_create;

  procedure post_issue (t in pm_txn%rowtype, o in pm_order%rowtype, s in pm_settings%rowtype) is
    l_cost  number;
    l_total number := 0;
    l_n     number := 0;
    l_v     number;
    l_boss  boolean := erp_sec.has_role('PRODUCTION_MANAGER', t.company_id);
  begin
    erp_gl.reset;
    for l in (select l.txn_line_id, l.line_no, l.material_id, l.item_id, l.qty, m.required_qty, m.issued_qty,
                     i.item_code, c.inventory_account_id
                from pm_txn_line l
                join pm_order_material m on m.material_id = l.material_id
                join erp_items i on i.item_id = l.item_id
                join erp_item_categories c on c.category_id = i.category_id
               where l.txn_id = t.txn_id
               order by l.item_id, l.line_no) loop
      l_n := l_n + 1;
      erp_util.assert(l_boss or l.issued_qty + l.qty <= l.required_qty,
                      l.item_code || ': only a Production Manager can issue more than the order requires.');
      l_cost := erp_stock.issue(t.company_id, t.branch_id, t.warehouse_id, l.item_id, t.txn_date, l.qty, 'ISSUE',
                                'PMI', t.txn_id, l.txn_line_id, t.txn_no);
      update pm_txn_line set cost = l_cost where txn_line_id = l.txn_line_id;
      update pm_order_material set issued_qty = issued_qty + l.qty where material_id = l.material_id;
      erp_gl.add_line(coalesce(l.inventory_account_id, erp_util.account_for(t.company_id, 'INVENTORY')),
                      0, l_cost, null, l.item_id);
      l_total := l_total + l_cost;
    end loop;
    erp_util.assert(l_n > 0, 'The issue has no lines.');
    if l_total > 0 then
      erp_gl.add_line(s.wip_account_id, l_total, 0);
      l_v := erp_gl.post(t.company_id, t.branch_id, t.txn_date, 'PMI', t.txn_id, t.txn_no,
                         'Material issued to ' || o.order_no);
    end if;
    update pm_txn set status = 'POSTED', material_cost = l_total, total_cost = l_total, voucher_id = l_v,
                      posted_by = erp_util.app_user
     where txn_id = t.txn_id;
    update pm_order set status = 'IN_PROGRESS' where order_id = o.order_id;
  end post_issue;

  procedure post_output (t in pm_txn%rowtype, o in pm_order%rowtype, s in pm_settings%rowtype) is
    l_wip   number := wip_balance(o.order_id);
    l_mat   number;
    l_total number;
    l_v     number;
    l_final boolean;
    l_acc   number;
    l_n     number;
  begin
    erp_util.assert(t.qty > 0, 'Enter the quantity produced.');
    erp_util.assert(o.qty_produced + t.qty <= o.qty_planned or erp_sec.has_role('PRODUCTION_MANAGER', t.company_id),
                    'Only a Production Manager can receive more than the planned quantity.');
    select count(*) into l_n from pm_txn where order_id = o.order_id and txn_type = 'ISSUE' and status = 'POSTED';
    erp_util.assert(l_n > 0, 'Issue material to the order before receiving finished goods.');
    l_final := t.is_final = 'Y' or o.qty_produced + t.qty >= o.qty_planned;
    -- the last receipt takes all that is left in work in progress, a part receipt its share
    l_mat := case when l_final then l_wip else round(l_wip * t.qty / (o.qty_planned - o.qty_produced), 2) end;
    l_total := l_mat + t.labour_cost + t.overhead_cost;
    erp_util.assert(l_total >= 0, 'The cost of this receipt would be negative.');
    erp_stock.receive(t.company_id, t.branch_id, t.warehouse_id, o.item_id, t.txn_date, t.qty, l_total,
                      'PFG', t.txn_id, t.txn_id, t.txn_no);
    select c.inventory_account_id into l_acc
      from erp_items i join erp_item_categories c on c.category_id = i.category_id where i.item_id = o.item_id;
    if l_total <> 0 or l_mat <> 0 then
      erp_gl.reset;
      erp_gl.add_line(coalesce(l_acc, erp_util.account_for(t.company_id, 'INVENTORY')), l_total, 0, null, o.item_id);
      erp_gl.add_line(s.wip_account_id, 0, l_mat);
      erp_gl.add_line(s.labour_account_id, 0, t.labour_cost);
      erp_gl.add_line(s.overhead_account_id, 0, t.overhead_cost);
      l_v := erp_gl.post(t.company_id, t.branch_id, t.txn_date, 'PFG', t.txn_id, t.txn_no,
                         'Finished goods from ' || o.order_no);
    end if;
    update pm_txn set status = 'POSTED', material_cost = l_mat, total_cost = l_total, voucher_id = l_v,
                      is_final = case when l_final then 'Y' else 'N' end, posted_by = erp_util.app_user
     where txn_id = t.txn_id;
    update pm_order
       set qty_produced = qty_produced + t.qty,
           status = case when l_final then 'COMPLETED' else 'IN_PROGRESS' end,
           completed_by = case when l_final then erp_util.app_user end
     where order_id = o.order_id;
  end post_output;

  procedure txn_post (p_txn_id in number) is
    t pm_txn%rowtype;
    o pm_order%rowtype;
    s pm_settings%rowtype;
  begin
    select * into t from pm_txn where txn_id = p_txn_id for update;
    store_or_manager(t.company_id);
    erp_util.assert(t.status = 'DRAFT', 'Only a draft can be posted.');
    lock_order(t.order_id);
    o := get_order(t.order_id);
    erp_util.assert(o.status in ('RELEASED', 'IN_PROGRESS'), 'The production order is not open.');
    erp_util.assert(t.txn_date >= o.order_date, 'The date cannot be before the order date.');
    select * into s from pm_settings where company_id = t.company_id;
    begin_work;
    if t.txn_type = 'ISSUE' then
      post_issue(t, o, s);
    else
      post_output(t, o, s);
    end if;
    end_work;
  end txn_post;

  procedure txn_cancel (p_txn_id in number, p_reason in varchar2) is
    t     pm_txn%rowtype;
    o     pm_order%rowtype;
    s     pm_settings%rowtype;
    l_v   number;
    l_out number;
    l_acc number;
    l_left number;
  begin
    select * into t from pm_txn where txn_id = p_txn_id for update;
    erp_util.assert(t.status in ('DRAFT', 'POSTED'), 'This document is already cancelled.');
    erp_util.assert(trim(p_reason) is not null, 'Give a reason for cancelling.');
    if t.status = 'DRAFT' then
      store_or_manager(t.company_id);
      begin_work;
      update pm_txn set status = 'CANCELLED', cancel_reason = p_reason where txn_id = p_txn_id;
      end_work;
      return;
    end if;
    manager(t.company_id);
    lock_order(t.order_id);
    o := get_order(t.order_id);
    erp_util.assert(o.wip_written_off = 0, 'The order was closed with a variance; its documents cannot be cancelled.');
    select * into s from pm_settings where company_id = t.company_id;
    begin_work;
    erp_gl.reset;
    if t.txn_type = 'ISSUE' then
      erp_util.assert(wip_balance(o.order_id) >= t.material_cost,
                      'Finished goods have used this material. Cancel the finished goods receipt first.');
      for l in (select l.txn_line_id, l.material_id, l.item_id, l.qty, l.cost, c.inventory_account_id
                  from pm_txn_line l
                  join erp_items i on i.item_id = l.item_id
                  join erp_item_categories c on c.category_id = i.category_id
                 where l.txn_id = p_txn_id order by l.item_id, l.line_no) loop
        erp_stock.receive(t.company_id, t.branch_id, t.warehouse_id, l.item_id, trunc(sysdate), l.qty, l.cost,
                          'PREV', t.txn_id, l.txn_line_id, t.txn_no);
        update pm_order_material set issued_qty = issued_qty - l.qty where material_id = l.material_id;
        erp_gl.add_line(coalesce(l.inventory_account_id, erp_util.account_for(t.company_id, 'INVENTORY')),
                        l.cost, 0, null, l.item_id);
      end loop;
      erp_gl.add_line(s.wip_account_id, 0, t.material_cost);
      if t.material_cost > 0 then
        l_v := erp_gl.post(t.company_id, t.branch_id, trunc(sysdate), 'PREV', t.txn_id, t.txn_no,
                           'Cancelled material issue ' || t.txn_no);
      end if;
    else
      -- goods leave at today's average cost; a difference stays in work in progress
      l_out := erp_stock.issue(t.company_id, t.branch_id, t.warehouse_id, o.item_id, trunc(sysdate), t.qty, 'ISSUE',
                               'PREV', t.txn_id, t.txn_id, t.txn_no);
      select c.inventory_account_id into l_acc
        from erp_items i join erp_item_categories c on c.category_id = i.category_id where i.item_id = o.item_id;
      erp_gl.add_line(coalesce(l_acc, erp_util.account_for(t.company_id, 'INVENTORY')), 0, l_out, null, o.item_id);
      erp_gl.add_line(s.labour_account_id, t.labour_cost, 0);
      erp_gl.add_line(s.overhead_account_id, t.overhead_cost, 0);
      erp_gl.add_line(s.wip_account_id, l_out - t.labour_cost - t.overhead_cost, 0);
      if t.total_cost <> 0 or l_out <> 0 then
        l_v := erp_gl.post(t.company_id, t.branch_id, trunc(sysdate), 'PREV', t.txn_id, t.txn_no,
                           'Cancelled finished goods receipt ' || t.txn_no);
      else
        erp_gl.reset;
      end if;
      update pm_order
         set qty_produced = qty_produced - t.qty,
             wip_adjust = wip_adjust + (l_out - t.total_cost)
       where order_id = o.order_id;
    end if;
    update pm_txn set status = 'CANCELLED', cancel_reason = p_reason, reversal_voucher_id = l_v where txn_id = p_txn_id;
    select count(*) into l_left from pm_txn where order_id = o.order_id and status = 'POSTED';
    update pm_order
       set status = case when l_left = 0 then 'RELEASED' else 'IN_PROGRESS' end, completed_by = null
     where order_id = o.order_id;
    end_work;
  end txn_cancel;

end pkg_production;
/
create or replace view pm_order_status_v as
select o.company_id, o.branch_id, o.order_id, o.order_no, o.order_date, o.due_date, o.status,
       i.item_code, i.item_name, i.uom_code, o.qty_planned, o.qty_produced,
       greatest(o.qty_planned - o.qty_produced, 0) qty_pending,
       nvl(t.material_issued, 0) material_issued, nvl(t.labour, 0) labour, nvl(t.overhead, 0) overhead,
       nvl(t.output_cost, 0) output_cost, pkg_production.wip_balance(o.order_id) wip_balance,
       case when o.qty_produced > 0 then round(t.output_cost / o.qty_produced, 4) end unit_cost
  from pm_order o
  join erp_items i on i.item_id = o.item_id
  left join (select order_id,
                    sum(case txn_type when 'ISSUE' then material_cost end) material_issued,
                    sum(case txn_type when 'OUTPUT' then labour_cost end) labour,
                    sum(case txn_type when 'OUTPUT' then overhead_cost end) overhead,
                    sum(case txn_type when 'OUTPUT' then total_cost end) output_cost
               from pm_txn where status = 'POSTED' group by order_id) t on t.order_id = o.order_id
/
create or replace view pm_material_requirement_v as
select o.company_id, m.item_id, o.rm_warehouse_id warehouse_id, i.item_code, i.item_name, i.uom_code, w.wh_code warehouse,
       count(distinct o.order_id) open_orders, sum(m.required_qty) required_qty, sum(m.issued_qty) issued_qty,
       sum(greatest(m.required_qty - m.issued_qty, 0)) pending_qty,
       nvl(max(s.qty_on_hand), 0) on_hand,
       greatest(sum(greatest(m.required_qty - m.issued_qty, 0)) - nvl(max(s.qty_on_hand), 0), 0) shortage_qty
  from pm_order o
  join pm_order_material m on m.order_id = o.order_id
  join erp_items i on i.item_id = m.item_id
  join erp_warehouses w on w.warehouse_id = o.rm_warehouse_id
  left join erp_item_stock s on s.warehouse_id = o.rm_warehouse_id and s.item_id = m.item_id
 where o.status in ('RELEASED', 'IN_PROGRESS')
 group by o.company_id, m.item_id, o.rm_warehouse_id, i.item_code, i.item_name, i.uom_code, w.wh_code
/
-- roles, document types and the accounts of the existing companies
begin
  merge into erp_roles t
  using (select 'PRODUCTION_MANAGER' c, 'Production Manager' n, 'Activates BOMs, releases, closes and cancels production' d from dual
         union all select 'PRODUCTION_USER', 'Production User', 'Views production and prepares BOMs and orders' from dual) s
     on (t.role_code = s.c)
   when not matched then insert (role_code, role_name, description) values (s.c, s.n, s.d);
  merge into erp_doc_types t
  using (select 'BOM' c, 'Bill of Materials' n, 'BOM' p from dual union all
         select 'PRD', 'Production Order', 'WO' from dual union all
         select 'PMI', 'Material Issue to Production', 'MI' from dual union all
         select 'PFG', 'Finished Goods Receipt', 'FGR' from dual union all
         select 'PREV', 'Production Cancellation', 'PRV' from dual) s
     on (t.doc_type = s.c)
   when not matched then insert (doc_type, doc_name, prefix) values (s.c, s.n, s.p);
  for c in (select company_id from erp_companies where is_active = 'Y') loop
    pkg_production.install_company(c.company_id);
  end loop;
  commit;
end;
/
