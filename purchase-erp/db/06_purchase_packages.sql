-- =============================================================================
-- Purchase ERP - 06: purchase cycle packages
--   PUR_PR       requisition submit / approve / reject / cancel, ordered qty
--   PUR_PO       PO from PR, submit / approve / reject / cancel / short-close
--   PUR_QUOTE    quotations, comparison statement (QCS), POs from QCS
--   PUR_RECEIPT  inward gate pass, inspection, GRN (stock + GL)
--   PUR_INVOICE  invoice from GRNs, costing (landed cost), posting
--   PUR_PAYMENT  allocation, approval, posting (bank + WHT)
--   PUR_RETURN   rejected-material and stock returns / debit notes
-- Every public routine runs in API mode (erp_util.api_begin/api_end) so the
-- lock triggers allow it to change submitted / posted documents; nothing
-- here commits - APEX commits the page request as one transaction.
-- =============================================================================

create or replace package pur_pr as
  procedure recalc (p_pr_id in number);
  procedure submit (p_pr_id in number);
  procedure approve (p_pr_id in number, p_remarks in varchar2 default null);
  procedure reject (p_pr_id in number, p_remarks in varchar2);
  procedure cancel (p_pr_id in number, p_remarks in varchar2 default null);
  -- recomputes ordered qty from live POs; raises when a PR line is over-ordered
  procedure sync_ordered (p_pr_id in number);
end pur_pr;
/

create or replace package body pur_pr as
  function lock_pr (p_pr_id in number) return pur_pr_headers%rowtype is
    h pur_pr_headers%rowtype;
  begin
    select * into h from pur_pr_headers where pr_id = p_pr_id for update;
    return h;
  exception
    when no_data_found then
      erp_util.err('Purchase requisition ' || p_pr_id || ' was not found.');
      return h;
  end lock_pr;

  procedure recalc (p_pr_id in number) is
  begin
    erp_util.api_begin;
    update pur_pr_headers h
       set est_total = (select nvl(sum(l.est_amount), 0) from pur_pr_lines l
                         where l.pr_id = h.pr_id and l.line_status <> 'CANCELLED')
     where pr_id = p_pr_id;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end recalc;

  procedure submit (p_pr_id in number) is
    h       pur_pr_headers%rowtype;
    l_count number;
    l_res   varchar2(10);
  begin
    erp_util.api_begin;
    h := lock_pr(p_pr_id);
    erp_sec.require_role('PR_REQUESTER', h.company_id, h.branch_id);
    erp_util.assert(h.status in ('DRAFT', 'REJECTED'), 'Only draft or rejected requisitions can be submitted.');
    select count(*) into l_count from pur_pr_lines where pr_id = p_pr_id;
    erp_util.assert(l_count > 0, 'Add at least one item before submitting the requisition.');
    recalc(p_pr_id);
    select est_total into h.est_total from pur_pr_headers where pr_id = p_pr_id;
    l_res := erp_approval.submit(h.company_id, 'PR', h.pr_id, h.pr_no, h.est_total);
    update pur_pr_headers
       set status      = case l_res when 'APPROVED' then 'APPROVED' else 'SUBMITTED' end,
           approved_by = case l_res when 'APPROVED' then erp_util.app_user end,
           approved_at = case l_res when 'APPROVED' then systimestamp end
     where pr_id = p_pr_id;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end submit;

  procedure decide (p_pr_id in number, p_action in varchar2, p_remarks in varchar2) is
    h     pur_pr_headers%rowtype;
    l_res varchar2(10);
  begin
    erp_util.api_begin;
    h := lock_pr(p_pr_id);
    erp_util.assert(h.status = 'SUBMITTED', 'This requisition is not waiting for approval.');
    l_res := erp_approval.act('PR', p_pr_id, p_action, p_remarks);
    if l_res = 'APPROVED' then
      update pur_pr_headers set status = 'APPROVED', approved_by = erp_util.app_user, approved_at = systimestamp
       where pr_id = p_pr_id;
    elsif l_res = 'REJECTED' then
      update pur_pr_headers set status = 'REJECTED' where pr_id = p_pr_id;
    end if;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end decide;

  procedure approve (p_pr_id in number, p_remarks in varchar2 default null) is
  begin
    decide(p_pr_id, 'APPROVE', p_remarks);
  end approve;

  procedure reject (p_pr_id in number, p_remarks in varchar2) is
  begin
    decide(p_pr_id, 'REJECT', p_remarks);
  end reject;

  procedure cancel (p_pr_id in number, p_remarks in varchar2 default null) is
    h         pur_pr_headers%rowtype;
    l_ordered number;
  begin
    erp_util.api_begin;
    h := lock_pr(p_pr_id);
    erp_sec.require_role('PR_REQUESTER', h.company_id, h.branch_id);
    erp_util.assert(h.status in ('DRAFT', 'SUBMITTED', 'REJECTED', 'APPROVED'),
                    'A ' || lower(h.status) || ' requisition cannot be cancelled.');
    sync_ordered(p_pr_id);
    select nvl(sum(ordered_qty), 0) into l_ordered from pur_pr_lines where pr_id = p_pr_id;
    erp_util.assert(l_ordered = 0, 'This requisition already has purchase orders and cannot be cancelled.');
    if h.status = 'SUBMITTED' then
      erp_approval.cancel('PR', p_pr_id, p_remarks);
    end if;
    update pur_quotations set status = 'CANCELLED'
     where pr_id = p_pr_id and status in ('DRAFT', 'RECEIVED');
    update pur_qcs_headers set status = 'CANCELLED'
     where pr_id = p_pr_id and status in ('DRAFT', 'SUBMITTED', 'APPROVED', 'REJECTED');
    update pur_pr_lines set line_status = 'CANCELLED' where pr_id = p_pr_id;
    update pur_pr_headers set status = 'CANCELLED' where pr_id = p_pr_id;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end cancel;

  procedure sync_ordered (p_pr_id in number) is
    l_dummy number;
  begin
    erp_util.api_begin;
    select pr_id into l_dummy from pur_pr_headers where pr_id = p_pr_id for update;
    for l in (select pl.pr_line_id, pl.qty, i.item_code,
                     nvl((select sum(case
                                       when h.status = 'CANCELLED' or po.line_status = 'CANCELLED' then 0
                                       when h.status = 'CLOSED' or po.line_status = 'CLOSED'
                                         then least(po.qty, greatest(po.received_qty - po.returned_qty, 0))
                                       else po.qty end)
                            from pur_po_lines po
                            join pur_po_headers h on h.po_id = po.po_id
                           where po.pr_line_id = pl.pr_line_id), 0) as ordered
                from pur_pr_lines pl
                join erp_items i on i.item_id = pl.item_id
               where pl.pr_id = p_pr_id
                 and pl.line_status <> 'CANCELLED') loop
      if l.ordered > l.qty then
        erp_util.err('Ordered quantity ' || l.ordered || ' of item ' || l.item_code
                     || ' exceeds the requisitioned quantity ' || l.qty || '.');
      end if;
      update pur_pr_lines
         set ordered_qty = l.ordered,
             line_status = case when l.ordered >= l.qty then 'ORDERED'
                                when l.ordered > 0 then 'PARTIAL'
                                else 'OPEN' end
       where pr_line_id = l.pr_line_id;
    end loop;

    update pur_pr_headers h
       set status = case when not exists (select 1 from pur_pr_lines l
                                           where l.pr_id = h.pr_id and l.line_status in ('OPEN', 'PARTIAL'))
                         then 'CLOSED' else 'APPROVED' end
     where pr_id = p_pr_id and status in ('APPROVED', 'CLOSED');
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end sync_ordered;
end pur_pr;
/

-- =============================================================================
create or replace package pur_po as
  function  create_from_pr (p_pr_id in number, p_supplier_id in number, p_warehouse_id in number,
                            p_po_date in date default trunc(sysdate)) return number;
  procedure recalc (p_po_id in number);
  procedure submit (p_po_id in number);
  procedure approve (p_po_id in number, p_remarks in varchar2 default null);
  procedure reject (p_po_id in number, p_remarks in varchar2);
  procedure cancel (p_po_id in number, p_remarks in varchar2 default null);
  procedure short_close (p_po_id in number, p_reason in varchar2);
  procedure refresh_status (p_po_id in number);
end pur_po;
/

create or replace package body pur_po as
  function lock_po (p_po_id in number) return pur_po_headers%rowtype is
    h pur_po_headers%rowtype;
  begin
    select * into h from pur_po_headers where po_id = p_po_id for update;
    return h;
  exception
    when no_data_found then
      erp_util.err('Purchase order ' || p_po_id || ' was not found.');
      return h;
  end lock_po;

  procedure check_supplier (p_company_id in number, p_supplier_id in number) is
    l_ok number;
  begin
    select count(*) into l_ok from erp_suppliers
     where supplier_id = p_supplier_id and company_id = p_company_id
       and is_active = 'Y' and is_blocked = 'N';
    erp_util.assert(l_ok = 1, 'The supplier is not an active, unblocked supplier of this company.');
  end check_supplier;

  procedure check_warehouse (p_company_id in number, p_warehouse_id in number) is
    l_ok number;
  begin
    select count(*) into l_ok from erp_warehouses
     where warehouse_id = p_warehouse_id and company_id = p_company_id and is_active = 'Y';
    erp_util.assert(l_ok = 1, 'Select an active warehouse of this company.');
  end check_warehouse;

  procedure sync_prs (p_po_id in number) is
  begin
    for p in (select distinct pl.pr_id
                from pur_po_lines po join pur_pr_lines pl on pl.pr_line_id = po.pr_line_id
               where po.po_id = p_po_id) loop
      pur_pr.sync_ordered(p.pr_id);
    end loop;
  end sync_prs;

  function create_from_pr (p_pr_id in number, p_supplier_id in number, p_warehouse_id in number,
                           p_po_date in date default trunc(sysdate)) return number is
    pr      pur_pr_headers%rowtype;
    s       erp_suppliers%rowtype;
    l_id    number;
    l_count number;
  begin
    erp_util.api_begin;
    begin
      select * into pr from pur_pr_headers where pr_id = p_pr_id;
    exception
      when no_data_found then erp_util.err('Purchase requisition ' || p_pr_id || ' was not found.');
    end;
    erp_sec.require_role('BUYER', pr.company_id, pr.branch_id);
    pur_pr.sync_ordered(p_pr_id);
    select status into pr.status from pur_pr_headers where pr_id = p_pr_id;
    erp_util.assert(pr.status = 'APPROVED', 'A PO can be raised only from an approved, open requisition.');
    check_supplier(pr.company_id, p_supplier_id);
    check_warehouse(pr.company_id, p_warehouse_id);
    select * into s from erp_suppliers where supplier_id = p_supplier_id;

    select count(*) into l_count from pur_pr_lines
     where pr_id = p_pr_id and line_status in ('OPEN', 'PARTIAL') and qty - ordered_qty > 0;
    erp_util.assert(l_count > 0, 'Nothing is left to order on this requisition.');

    insert into pur_po_headers (company_id, branch_id, po_date, supplier_id, pr_id, currency_code, exch_rate,
                                term_id, delivery_date, warehouse_id, status)
    values (pr.company_id, pr.branch_id, p_po_date, p_supplier_id, p_pr_id, s.currency_code, 1,
            s.term_id, nvl(pr.required_date, p_po_date), p_warehouse_id, 'DRAFT')
    returning po_id into l_id;

    insert into pur_po_lines (po_id, line_no, pr_line_id, item_id, description, uom_code, qty, rate,
                              discount_pct, tax_id, tax_pct)
    select l_id, row_number() over (order by l.line_no), l.pr_line_id, l.item_id, l.description, l.uom_code,
           l.qty - l.ordered_qty, l.est_rate, 0, i.default_tax_id, nvl(t.rate_pct, 0)
      from pur_pr_lines l
      join erp_items i on i.item_id = l.item_id
      left join erp_taxes t on t.tax_id = i.default_tax_id
     where l.pr_id = p_pr_id and l.line_status in ('OPEN', 'PARTIAL') and l.qty - l.ordered_qty > 0;

    recalc(l_id);
    pur_pr.sync_ordered(p_pr_id);
    erp_util.api_end;
    return l_id;
  exception
    when others then erp_util.api_reset; raise;
  end create_from_pr;

  procedure recalc (p_po_id in number) is
  begin
    erp_util.api_begin;
    update pur_po_headers h
       set (gross_amount, discount_amount, tax_amount, net_amount) =
           (select nvl(sum(gross_amount), 0), nvl(sum(discount_amount), 0),
                   nvl(sum(tax_amount), 0), nvl(sum(net_amount), 0)
              from pur_po_lines l where l.po_id = h.po_id and l.line_status <> 'CANCELLED')
     where po_id = p_po_id;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end recalc;

  procedure submit (p_po_id in number) is
    h       pur_po_headers%rowtype;
    l_count number;
    l_res   varchar2(10);
  begin
    erp_util.api_begin;
    h := lock_po(p_po_id);
    erp_sec.require_role('BUYER', h.company_id, h.branch_id);
    erp_util.assert(h.status in ('DRAFT', 'REJECTED'), 'Only draft or rejected purchase orders can be submitted.');
    check_supplier(h.company_id, h.supplier_id);
    check_warehouse(h.company_id, h.warehouse_id);
    select count(*) into l_count from pur_po_lines where po_id = p_po_id;
    erp_util.assert(l_count > 0, 'Add at least one item before submitting the purchase order.');
    select count(*) into l_count from pur_po_lines where po_id = p_po_id and rate = 0;
    erp_util.assert(l_count = 0, 'Every PO line needs a rate.');
    sync_prs(p_po_id);
    recalc(p_po_id);
    select net_amount into h.net_amount from pur_po_headers where po_id = p_po_id;
    l_res := erp_approval.submit(h.company_id, 'PO', h.po_id, h.po_no, round(h.net_amount * h.exch_rate, 2));
    update pur_po_headers
       set status      = case l_res when 'APPROVED' then 'APPROVED' else 'SUBMITTED' end,
           approved_by = case l_res when 'APPROVED' then erp_util.app_user end,
           approved_at = case l_res when 'APPROVED' then systimestamp end
     where po_id = p_po_id;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end submit;

  procedure decide (p_po_id in number, p_action in varchar2, p_remarks in varchar2) is
    h     pur_po_headers%rowtype;
    l_res varchar2(10);
  begin
    erp_util.api_begin;
    h := lock_po(p_po_id);
    erp_util.assert(h.status = 'SUBMITTED', 'This purchase order is not waiting for approval.');
    l_res := erp_approval.act('PO', p_po_id, p_action, p_remarks);
    if l_res = 'APPROVED' then
      update pur_po_headers set status = 'APPROVED', approved_by = erp_util.app_user, approved_at = systimestamp
       where po_id = p_po_id;
    elsif l_res = 'REJECTED' then
      update pur_po_headers set status = 'REJECTED' where po_id = p_po_id;
    end if;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end decide;

  procedure approve (p_po_id in number, p_remarks in varchar2 default null) is
  begin
    decide(p_po_id, 'APPROVE', p_remarks);
  end approve;

  procedure reject (p_po_id in number, p_remarks in varchar2) is
  begin
    decide(p_po_id, 'REJECT', p_remarks);
  end reject;

  procedure cancel (p_po_id in number, p_remarks in varchar2 default null) is
    h       pur_po_headers%rowtype;
    l_count number;
  begin
    erp_util.api_begin;
    h := lock_po(p_po_id);
    erp_sec.require_role('BUYER', h.company_id, h.branch_id);
    erp_util.assert(h.status in ('DRAFT', 'SUBMITTED', 'REJECTED', 'APPROVED'),
                    'A ' || lower(h.status) || ' purchase order cannot be cancelled; use Short Close.');
    select count(*) into l_count from pur_igp_headers where po_id = p_po_id and status <> 'CANCELLED';
    erp_util.assert(l_count = 0, 'Goods have already arrived against this PO; use Short Close instead.');
    if h.status = 'SUBMITTED' then
      erp_approval.cancel('PO', p_po_id, p_remarks);
    end if;
    update pur_po_lines set line_status = 'CANCELLED' where po_id = p_po_id;
    update pur_po_headers set status = 'CANCELLED', closed_reason = p_remarks where po_id = p_po_id;
    sync_prs(p_po_id);
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end cancel;

  procedure short_close (p_po_id in number, p_reason in varchar2) is
    h       pur_po_headers%rowtype;
    l_count number;
  begin
    erp_util.api_begin;
    h := lock_po(p_po_id);
    erp_sec.require_role('BUYER', h.company_id, h.branch_id);
    erp_util.assert(h.status in ('APPROVED', 'PARTIAL', 'RECEIVED'), 'Only approved purchase orders can be closed.');
    erp_util.assert(p_reason is not null, 'Please enter the reason for closing the PO.');
    select count(*) into l_count from (
      select igp_id from pur_igp_headers where po_id = p_po_id and status = 'DRAFT'
      union all select irn_id from pur_irn_headers where po_id = p_po_id and status = 'DRAFT'
      union all select grn_id from pur_grn_headers where po_id = p_po_id and status = 'DRAFT');
    erp_util.assert(l_count = 0, 'Post or cancel the draft gate passes, inspections and GRNs of this PO first.');
    select count(*) into l_count
      from pur_igp_lines gl join pur_igp_headers g on g.igp_id = gl.igp_id
     where g.po_id = p_po_id and g.status = 'POSTED' and gl.inspected_qty < gl.qty;
    erp_util.assert(l_count = 0, 'Some gated material is not inspected yet.');
    select count(*) into l_count
      from pur_irn_lines il join pur_irn_headers i on i.irn_id = il.irn_id
     where i.po_id = p_po_id and i.status = 'POSTED' and il.accepted_qty > il.grn_qty;
    erp_util.assert(l_count = 0, 'Some accepted material has not been received on a GRN yet.');
    update pur_po_lines set line_status = 'CLOSED' where po_id = p_po_id and line_status <> 'CANCELLED';
    update pur_po_headers set status = 'CLOSED', closed_reason = p_reason where po_id = p_po_id;
    sync_prs(p_po_id);
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end short_close;

  procedure refresh_status (p_po_id in number) is
  begin
    erp_util.api_begin;
    update pur_po_lines
       set line_status = case when line_status in ('CANCELLED', 'CLOSED') then line_status
                              when received_qty - returned_qty >= qty then 'RECEIVED'
                              when gate_qty > 0 then 'PARTIAL'
                              else 'OPEN' end
     where po_id = p_po_id;
    update pur_po_headers h
       set status = case
                      when not exists (select 1 from pur_po_lines l
                                        where l.po_id = h.po_id and l.line_status in ('OPEN', 'PARTIAL')) then 'RECEIVED'
                      when exists (select 1 from pur_po_lines l where l.po_id = h.po_id and l.gate_qty > 0) then 'PARTIAL'
                      else 'APPROVED' end
     where po_id = p_po_id and status in ('APPROVED', 'PARTIAL', 'RECEIVED');
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end refresh_status;
end pur_po;
/

-- =============================================================================
create or replace package pur_quote as
  function  create_from_pr (p_pr_id in number, p_supplier_id in number,
                            p_quote_date in date default trunc(sysdate)) return number;
  procedure recalc (p_quote_id in number);
  procedure mark_received (p_quote_id in number);
  procedure cancel (p_quote_id in number);
  function  create_qcs (p_pr_id in number, p_qcs_date in date default trunc(sysdate)) return number;
  procedure submit_qcs (p_qcs_id in number);
  procedure approve_qcs (p_qcs_id in number, p_remarks in varchar2 default null);
  procedure reject_qcs (p_qcs_id in number, p_remarks in varchar2);
  -- one PO per selected supplier; returns the number of POs created
  function  create_pos (p_qcs_id in number, p_warehouse_id in number,
                        p_po_date in date default trunc(sysdate)) return number;
end pur_quote;
/

create or replace package body pur_quote as
  function lock_quote (p_quote_id in number) return pur_quotations%rowtype is
    q pur_quotations%rowtype;
  begin
    select * into q from pur_quotations where quote_id = p_quote_id for update;
    return q;
  exception
    when no_data_found then
      erp_util.err('Quotation ' || p_quote_id || ' was not found.');
      return q;
  end lock_quote;

  function lock_qcs (p_qcs_id in number) return pur_qcs_headers%rowtype is
    q pur_qcs_headers%rowtype;
  begin
    select * into q from pur_qcs_headers where qcs_id = p_qcs_id for update;
    return q;
  exception
    when no_data_found then
      erp_util.err('Comparison statement ' || p_qcs_id || ' was not found.');
      return q;
  end lock_qcs;

  function create_from_pr (p_pr_id in number, p_supplier_id in number,
                           p_quote_date in date default trunc(sysdate)) return number is
    pr      pur_pr_headers%rowtype;
    s       erp_suppliers%rowtype;
    l_id    number;
    l_count number;
  begin
    erp_util.api_begin;
    begin
      select * into pr from pur_pr_headers where pr_id = p_pr_id;
    exception
      when no_data_found then erp_util.err('Purchase requisition ' || p_pr_id || ' was not found.');
    end;
    erp_sec.require_role('BUYER', pr.company_id, pr.branch_id);
    erp_util.assert(pr.status = 'APPROVED', 'Quotations can be entered only for an approved, open requisition.');
    begin
      select * into s from erp_suppliers where supplier_id = p_supplier_id and company_id = pr.company_id;
    exception
      when no_data_found then erp_util.err('Supplier not found in this company.');
    end;
    erp_util.assert(s.is_active = 'Y' and s.is_blocked = 'N', 'Supplier ' || s.supplier_name || ' is inactive or blocked.');
    select count(*) into l_count from pur_quotations
     where pr_id = p_pr_id and supplier_id = p_supplier_id and status <> 'CANCELLED';
    erp_util.assert(l_count = 0, 'A quotation from ' || s.supplier_name || ' already exists for this requisition.');
    select count(*) into l_count from pur_pr_lines
     where pr_id = p_pr_id and line_status in ('OPEN', 'PARTIAL') and qty - ordered_qty > 0;
    erp_util.assert(l_count > 0, 'Nothing is left to quote on this requisition.');

    insert into pur_quotations (company_id, branch_id, quote_date, supplier_id, pr_id, valid_until,
                                currency_code, exch_rate, term_id, status)
    values (pr.company_id, pr.branch_id, p_quote_date, p_supplier_id, p_pr_id, p_quote_date + 30,
            s.currency_code, 1, s.term_id, 'DRAFT')
    returning quote_id into l_id;

    insert into pur_quotation_lines (quote_id, line_no, pr_line_id, item_id, description, uom_code, qty,
                                     rate, discount_pct, tax_id, tax_pct)
    select l_id, row_number() over (order by l.line_no), l.pr_line_id, l.item_id, l.description, l.uom_code,
           l.qty - l.ordered_qty, 0, 0, i.default_tax_id, nvl(t.rate_pct, 0)
      from pur_pr_lines l
      join erp_items i on i.item_id = l.item_id
      left join erp_taxes t on t.tax_id = i.default_tax_id
     where l.pr_id = p_pr_id and l.line_status in ('OPEN', 'PARTIAL') and l.qty - l.ordered_qty > 0;

    erp_util.api_end;
    return l_id;
  exception
    when others then erp_util.api_reset; raise;
  end create_from_pr;

  procedure recalc (p_quote_id in number) is
  begin
    erp_util.api_begin;
    update pur_quotations q
       set (gross_amount, discount_amount, tax_amount, net_amount) =
           (select nvl(sum(gross_amount), 0), nvl(sum(discount_amount), 0),
                   nvl(sum(tax_amount), 0), nvl(sum(net_amount), 0)
              from pur_quotation_lines l where l.quote_id = q.quote_id)
     where quote_id = p_quote_id;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end recalc;

  procedure mark_received (p_quote_id in number) is
    q       pur_quotations%rowtype;
    l_count number;
  begin
    erp_util.api_begin;
    q := lock_quote(p_quote_id);
    erp_sec.require_role('BUYER', q.company_id, q.branch_id);
    erp_util.assert(q.status = 'DRAFT', 'Only a draft quotation can be marked as received.');
    select count(*) into l_count from pur_quotation_lines where quote_id = p_quote_id;
    erp_util.assert(l_count > 0, 'The quotation has no lines.');
    select count(*) into l_count from pur_quotation_lines where quote_id = p_quote_id and rate = 0;
    erp_util.assert(l_count = 0, 'Enter the supplier''s rate on every quotation line.');
    select count(*) into l_count
      from pur_quotation_lines ql
      left join pur_pr_lines pl on pl.pr_line_id = ql.pr_line_id
     where ql.quote_id = p_quote_id and (pl.pr_id is null or pl.pr_id <> q.pr_id or pl.item_id <> ql.item_id);
    erp_util.assert(l_count = 0, 'Every quotation line must refer to an item line of its requisition.');
    recalc(p_quote_id);
    update pur_quotations set status = 'RECEIVED' where quote_id = p_quote_id;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end mark_received;

  procedure cancel (p_quote_id in number) is
    q       pur_quotations%rowtype;
    l_count number;
  begin
    erp_util.api_begin;
    q := lock_quote(p_quote_id);
    erp_sec.require_role('BUYER', q.company_id, q.branch_id);
    erp_util.assert(q.status in ('DRAFT', 'RECEIVED'), 'A ' || lower(q.status) || ' quotation cannot be cancelled.');
    select count(*) into l_count
      from pur_qcs_lines cl
      join pur_qcs_headers c on c.qcs_id = cl.qcs_id
      join pur_quotation_lines ql on ql.quote_line_id = cl.quote_line_id
     where ql.quote_id = p_quote_id and c.status <> 'CANCELLED';
    erp_util.assert(l_count = 0, 'This quotation is selected in a comparison statement.');
    update pur_quotations set status = 'CANCELLED' where quote_id = p_quote_id;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end cancel;

  procedure qcs_recalc (p_qcs_id in number) is
  begin
    update pur_qcs_lines cl
       set supplier_id = (select q.supplier_id from pur_quotation_lines ql
                            join pur_quotations q on q.quote_id = ql.quote_id
                           where ql.quote_line_id = cl.quote_line_id)
     where qcs_id = p_qcs_id;
    update pur_qcs_headers h
       set selected_total = (select nvl(sum(round(ql.net_amount * q.exch_rate, 2)), 0)
                               from pur_qcs_lines cl
                               join pur_quotation_lines ql on ql.quote_line_id = cl.quote_line_id
                               join pur_quotations q on q.quote_id = ql.quote_id
                              where cl.qcs_id = h.qcs_id)
     where qcs_id = p_qcs_id;
  end qcs_recalc;

  function create_qcs (p_pr_id in number, p_qcs_date in date default trunc(sysdate)) return number is
    pr      pur_pr_headers%rowtype;
    l_id    number;
    l_count number;
  begin
    erp_util.api_begin;
    begin
      select * into pr from pur_pr_headers where pr_id = p_pr_id;
    exception
      when no_data_found then erp_util.err('Purchase requisition ' || p_pr_id || ' was not found.');
    end;
    erp_sec.require_role('BUYER', pr.company_id, pr.branch_id);
    erp_util.assert(pr.status = 'APPROVED', 'A comparison can be prepared only for an approved, open requisition.');
    select count(*) into l_count from pur_qcs_headers where pr_id = p_pr_id and status <> 'CANCELLED';
    erp_util.assert(l_count = 0, 'A comparison statement already exists for this requisition.');
    select count(*) into l_count from pur_quotations
     where pr_id = p_pr_id and status = 'RECEIVED' and (valid_until is null or valid_until >= p_qcs_date);
    erp_util.assert(l_count > 0, 'There are no valid received quotations to compare.');

    insert into pur_qcs_headers (company_id, branch_id, qcs_date, pr_id, status)
    values (pr.company_id, pr.branch_id, p_qcs_date, p_pr_id, 'DRAFT')
    returning qcs_id into l_id;

    -- L1 = lowest taxable unit cost in base currency, then fastest delivery
    insert into pur_qcs_lines (qcs_id, line_no, pr_line_id, quote_line_id, supplier_id, selection_reason)
    select l_id, row_number() over (order by pr_line_no), pr_line_id, quote_line_id, supplier_id,
           'Lowest rate (L1)'
      from (select pl.line_no as pr_line_no, pl.pr_line_id, ql.quote_line_id, q.supplier_id,
                   row_number() over (partition by pl.pr_line_id
                                      order by ql.taxable_amount / ql.qty * q.exch_rate,
                                               nvl(ql.delivery_days, q.delivery_days) nulls last,
                                               ql.quote_line_id) as rn
              from pur_pr_lines pl
              join pur_quotation_lines ql on ql.pr_line_id = pl.pr_line_id
              join pur_quotations q on q.quote_id = ql.quote_id
             where pl.pr_id = p_pr_id
               and pl.line_status in ('OPEN', 'PARTIAL')
               and q.status = 'RECEIVED'
               and (q.valid_until is null or q.valid_until >= p_qcs_date))
     where rn = 1;
    erp_util.assert(sql%rowcount > 0, 'No open requisition line has a valid quotation.');
    qcs_recalc(l_id);
    erp_util.api_end;
    return l_id;
  exception
    when others then erp_util.api_reset; raise;
  end create_qcs;

  procedure submit_qcs (p_qcs_id in number) is
    c       pur_qcs_headers%rowtype;
    l_count number;
    l_res   varchar2(10);
  begin
    erp_util.api_begin;
    c := lock_qcs(p_qcs_id);
    erp_sec.require_role('BUYER', c.company_id, c.branch_id);
    erp_util.assert(c.status in ('DRAFT', 'REJECTED'), 'Only a draft or rejected comparison can be submitted.');
    select count(*) into l_count from pur_qcs_lines where qcs_id = p_qcs_id;
    erp_util.assert(l_count > 0, 'The comparison statement has no selections.');
    select count(*) into l_count
      from pur_qcs_lines cl
      join pur_quotation_lines ql on ql.quote_line_id = cl.quote_line_id
      join pur_quotations q on q.quote_id = ql.quote_id
      join pur_pr_lines pl on pl.pr_line_id = cl.pr_line_id
     where cl.qcs_id = p_qcs_id
       and (ql.pr_line_id <> cl.pr_line_id or q.status <> 'RECEIVED' or pl.pr_id <> c.pr_id);
    erp_util.assert(l_count = 0, 'Each selection must be a received quotation line for the same requisition line.');
    qcs_recalc(p_qcs_id);
    select selected_total into c.selected_total from pur_qcs_headers where qcs_id = p_qcs_id;
    l_res := erp_approval.submit(c.company_id, 'QCS', c.qcs_id, c.qcs_no, c.selected_total);
    update pur_qcs_headers
       set status      = case l_res when 'APPROVED' then 'APPROVED' else 'SUBMITTED' end,
           approved_by = case l_res when 'APPROVED' then erp_util.app_user end,
           approved_at = case l_res when 'APPROVED' then systimestamp end
     where qcs_id = p_qcs_id;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end submit_qcs;

  procedure decide_qcs (p_qcs_id in number, p_action in varchar2, p_remarks in varchar2) is
    c     pur_qcs_headers%rowtype;
    l_res varchar2(10);
  begin
    erp_util.api_begin;
    c := lock_qcs(p_qcs_id);
    erp_util.assert(c.status = 'SUBMITTED', 'This comparison statement is not waiting for approval.');
    l_res := erp_approval.act('QCS', p_qcs_id, p_action, p_remarks);
    if l_res = 'APPROVED' then
      update pur_qcs_headers set status = 'APPROVED', approved_by = erp_util.app_user, approved_at = systimestamp
       where qcs_id = p_qcs_id;
    elsif l_res = 'REJECTED' then
      update pur_qcs_headers set status = 'REJECTED' where qcs_id = p_qcs_id;
    end if;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end decide_qcs;

  procedure approve_qcs (p_qcs_id in number, p_remarks in varchar2 default null) is
  begin
    decide_qcs(p_qcs_id, 'APPROVE', p_remarks);
  end approve_qcs;

  procedure reject_qcs (p_qcs_id in number, p_remarks in varchar2) is
  begin
    decide_qcs(p_qcs_id, 'REJECT', p_remarks);
  end reject_qcs;

  function create_pos (p_qcs_id in number, p_warehouse_id in number,
                       p_po_date in date default trunc(sysdate)) return number is
    c       pur_qcs_headers%rowtype;
    qt      pur_quotations%rowtype;
    l_po    number;
    l_pos   number := 0;
    l_count number;
    l_wh    number;
  begin
    erp_util.api_begin;
    c := lock_qcs(p_qcs_id);
    erp_sec.require_role('BUYER', c.company_id, c.branch_id);
    erp_util.assert(c.status = 'APPROVED', 'Purchase orders can be created only from an approved comparison.');
    select count(*) into l_wh from erp_warehouses
     where warehouse_id = p_warehouse_id and company_id = c.company_id and is_active = 'Y';
    erp_util.assert(l_wh = 1, 'Select an active warehouse of this company.');
    pur_pr.sync_ordered(c.pr_id);

    for s in (select distinct ql.quote_id
                from pur_qcs_lines cl
                join pur_quotation_lines ql on ql.quote_line_id = cl.quote_line_id
               where cl.qcs_id = p_qcs_id) loop
      select count(*) into l_count
        from pur_qcs_lines cl
        join pur_quotation_lines ql on ql.quote_line_id = cl.quote_line_id
        join pur_pr_lines pl on pl.pr_line_id = cl.pr_line_id
       where cl.qcs_id = p_qcs_id and ql.quote_id = s.quote_id
         and pl.line_status in ('OPEN', 'PARTIAL') and pl.qty - pl.ordered_qty > 0;
      if l_count > 0 then
        select * into qt from pur_quotations where quote_id = s.quote_id;
        insert into pur_po_headers (company_id, branch_id, po_date, supplier_id, pr_id, qcs_id, supplier_ref,
                                    currency_code, exch_rate, term_id, delivery_date, warehouse_id, status)
        values (c.company_id, c.branch_id, p_po_date, qt.supplier_id, c.pr_id, c.qcs_id, qt.supplier_ref,
                qt.currency_code, qt.exch_rate, qt.term_id, p_po_date + nvl(qt.delivery_days, 0),
                p_warehouse_id, 'DRAFT')
        returning po_id into l_po;

        insert into pur_po_lines (po_id, line_no, pr_line_id, quote_line_id, item_id, description, uom_code,
                                  qty, rate, discount_pct, tax_id, tax_pct)
        select l_po, row_number() over (order by pl.line_no), pl.pr_line_id, ql.quote_line_id, ql.item_id,
               nvl(ql.description, pl.description), ql.uom_code, least(ql.qty, pl.qty - pl.ordered_qty),
               ql.rate, ql.discount_pct, ql.tax_id, ql.tax_pct
          from pur_qcs_lines cl
          join pur_quotation_lines ql on ql.quote_line_id = cl.quote_line_id
          join pur_pr_lines pl on pl.pr_line_id = cl.pr_line_id
         where cl.qcs_id = p_qcs_id and ql.quote_id = s.quote_id
           and pl.line_status in ('OPEN', 'PARTIAL') and pl.qty - pl.ordered_qty > 0;

        pur_po.recalc(l_po);
        update pur_quotations set status = 'SELECTED' where quote_id = s.quote_id;
        l_pos := l_pos + 1;
      end if;
    end loop;
    erp_util.assert(l_pos > 0, 'Nothing is left to order on this requisition.');

    update pur_quotations set status = 'REJECTED' where pr_id = c.pr_id and status = 'RECEIVED';
    update pur_qcs_headers set status = 'PO_CREATED' where qcs_id = p_qcs_id;
    pur_pr.sync_ordered(c.pr_id);
    erp_util.api_end;
    return l_pos;
  exception
    when others then erp_util.api_reset; raise;
  end create_pos;
end pur_quote;
/

-- =============================================================================
create or replace package pur_receipt as
  function  create_igp (p_po_id in number, p_igp_date in date default trunc(sysdate)) return number;
  procedure post_igp (p_igp_id in number);
  procedure cancel_igp (p_igp_id in number);
  function  create_irn (p_igp_id in number, p_irn_date in date default trunc(sysdate)) return number;
  procedure post_irn (p_irn_id in number);
  procedure cancel_irn (p_irn_id in number);
  function  create_grn (p_irn_id in number, p_grn_date in date default trunc(sysdate)) return number;
  procedure post_grn (p_grn_id in number);
  procedure cancel_grn (p_grn_id in number);
  -- inspection accepting everything + GRN, for items that need no QC; returns grn_id
  function  quick_receive (p_igp_id in number, p_date in date default trunc(sysdate)) return number;
end pur_receipt;
/

create or replace package body pur_receipt as
  function lock_po (p_po_id in number) return pur_po_headers%rowtype is
    h pur_po_headers%rowtype;
  begin
    select * into h from pur_po_headers where po_id = p_po_id for update;
    return h;
  end lock_po;

  function create_igp (p_po_id in number, p_igp_date in date default trunc(sysdate)) return number is
    po      pur_po_headers%rowtype;
    l_id    number;
    l_count number;
  begin
    erp_util.api_begin;
    begin
      select * into po from pur_po_headers where po_id = p_po_id;
    exception
      when no_data_found then erp_util.err('Purchase order ' || p_po_id || ' was not found.');
    end;
    erp_sec.require_role('STORE_KEEPER', po.company_id, po.branch_id);
    erp_util.assert(po.status in ('APPROVED', 'PARTIAL'), 'Goods can be received only against an approved, open PO.');
    select count(*) into l_count from pur_po_lines
     where po_id = p_po_id and line_status in ('OPEN', 'PARTIAL')
       and qty - (gate_qty - rejected_qty - returned_qty) > 0;
    erp_util.assert(l_count > 0, 'Nothing is outstanding on this purchase order.');

    insert into pur_igp_headers (company_id, branch_id, igp_date, supplier_id, po_id, warehouse_id, status)
    values (po.company_id, po.branch_id, p_igp_date, po.supplier_id, p_po_id, po.warehouse_id, 'DRAFT')
    returning igp_id into l_id;

    insert into pur_igp_lines (igp_id, line_no, po_line_id, item_id, qty)
    select l_id, row_number() over (order by line_no), po_line_id, item_id,
           qty - (gate_qty - rejected_qty - returned_qty)
      from pur_po_lines
     where po_id = p_po_id and line_status in ('OPEN', 'PARTIAL')
       and qty - (gate_qty - rejected_qty - returned_qty) > 0;

    erp_util.api_end;
    return l_id;
  exception
    when others then erp_util.api_reset; raise;
  end create_igp;

  procedure post_igp (p_igp_id in number) is
    g         pur_igp_headers%rowtype;
    po        pur_po_headers%rowtype;
    l_tol     number;
    l_allowed number;
    l_count   number;
  begin
    erp_util.api_begin;
    begin
      select * into g from pur_igp_headers where igp_id = p_igp_id for update;
    exception
      when no_data_found then erp_util.err('Gate pass ' || p_igp_id || ' was not found.');
    end;
    erp_sec.require_role('STORE_KEEPER', g.company_id, g.branch_id);
    erp_util.assert(g.status = 'DRAFT', 'This gate pass is already ' || lower(g.status) || '.');
    po := lock_po(g.po_id);
    erp_util.assert(po.status in ('APPROVED', 'PARTIAL'), 'The purchase order is not open for receiving.');
    erp_util.assert(po.supplier_id = g.supplier_id, 'The gate pass supplier differs from the PO supplier.');
    select count(*) into l_count from pur_igp_lines where igp_id = p_igp_id;
    erp_util.assert(l_count > 0, 'The gate pass has no lines.');
    select receipt_tolerance_pct into l_tol from erp_companies where company_id = g.company_id;

    for l in (select gl.igp_line_id, gl.qty, gl.item_id, pl.po_line_id, pl.po_id as line_po, pl.item_id as po_item,
                     pl.qty as po_qty, pl.gate_qty, pl.rejected_qty, pl.returned_qty, pl.line_status, i.item_code
                from pur_igp_lines gl
                join pur_po_lines pl on pl.po_line_id = gl.po_line_id
                join erp_items i on i.item_id = gl.item_id
               where gl.igp_id = p_igp_id
               order by gl.line_no) loop
      erp_util.assert(l.line_po = g.po_id and l.po_item = l.item_id,
                      'Item ' || l.item_code || ' is not a line of this purchase order.');
      erp_util.assert(l.line_status in ('OPEN', 'PARTIAL'), 'The PO line for item ' || l.item_code || ' is closed.');
      l_allowed := round(l.po_qty * (1 + l_tol / 100), 4) - (l.gate_qty - l.rejected_qty - l.returned_qty);
      if l.qty > l_allowed then
        erp_util.err('Gate quantity ' || l.qty || ' of item ' || l.item_code
                     || ' exceeds the open PO balance ' || greatest(l_allowed, 0) || '.');
      end if;
      update pur_po_lines set gate_qty = gate_qty + l.qty where po_line_id = l.po_line_id;
    end loop;

    update pur_igp_headers set status = 'POSTED', posted_by = erp_util.app_user, posted_at = systimestamp
     where igp_id = p_igp_id;
    pur_po.refresh_status(g.po_id);
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end post_igp;

  procedure cancel_igp (p_igp_id in number) is
    g       pur_igp_headers%rowtype;
    po      pur_po_headers%rowtype;
    l_count number;
  begin
    erp_util.api_begin;
    select * into g from pur_igp_headers where igp_id = p_igp_id for update;
    erp_sec.require_role('STORE_KEEPER', g.company_id, g.branch_id);
    if g.status = 'POSTED' then
      po := lock_po(g.po_id);
      select count(*) into l_count from pur_irn_headers where igp_id = p_igp_id and status <> 'CANCELLED';
      erp_util.assert(l_count = 0, 'This gate pass already has an inspection; it cannot be cancelled.');
      for l in (select po_line_id, qty from pur_igp_lines where igp_id = p_igp_id) loop
        update pur_po_lines set gate_qty = gate_qty - l.qty where po_line_id = l.po_line_id;
      end loop;
    else
      erp_util.assert(g.status = 'DRAFT', 'This gate pass is already cancelled.');
    end if;
    update pur_igp_headers set status = 'CANCELLED' where igp_id = p_igp_id;
    pur_po.refresh_status(g.po_id);
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end cancel_igp;

  function create_irn (p_igp_id in number, p_irn_date in date default trunc(sysdate)) return number is
    g       pur_igp_headers%rowtype;
    l_id    number;
    l_count number;
  begin
    erp_util.api_begin;
    begin
      select * into g from pur_igp_headers where igp_id = p_igp_id;
    exception
      when no_data_found then erp_util.err('Gate pass ' || p_igp_id || ' was not found.');
    end;
    erp_sec.require_role('QC_INSPECTOR', g.company_id, g.branch_id);
    erp_util.assert(g.status = 'POSTED', 'Only a posted gate pass can be inspected.');
    select count(*) into l_count from pur_irn_headers where igp_id = p_igp_id and status = 'DRAFT';
    erp_util.assert(l_count = 0, 'A draft inspection already exists for this gate pass.');
    select count(*) into l_count from pur_igp_lines where igp_id = p_igp_id and qty > inspected_qty;
    erp_util.assert(l_count > 0, 'Everything on this gate pass has been inspected.');

    insert into pur_irn_headers (company_id, branch_id, irn_date, igp_id, po_id, supplier_id, inspected_by, status)
    values (g.company_id, g.branch_id, p_irn_date, p_igp_id, g.po_id, g.supplier_id, erp_util.app_user, 'DRAFT')
    returning irn_id into l_id;

    insert into pur_irn_lines (irn_id, line_no, igp_line_id, po_line_id, item_id, inspected_qty, accepted_qty, rejected_qty)
    select l_id, row_number() over (order by line_no), igp_line_id, po_line_id, item_id,
           qty - inspected_qty, qty - inspected_qty, 0
      from pur_igp_lines
     where igp_id = p_igp_id and qty > inspected_qty;

    erp_util.api_end;
    return l_id;
  exception
    when others then erp_util.api_reset; raise;
  end create_irn;

  procedure post_irn (p_irn_id in number) is
    r       pur_irn_headers%rowtype;
    po      pur_po_headers%rowtype;
    l_count number;
  begin
    erp_util.api_begin;
    begin
      select * into r from pur_irn_headers where irn_id = p_irn_id for update;
    exception
      when no_data_found then erp_util.err('Inspection ' || p_irn_id || ' was not found.');
    end;
    erp_sec.require_role('QC_INSPECTOR', r.company_id, r.branch_id);
    erp_util.assert(r.status = 'DRAFT', 'This inspection is already ' || lower(r.status) || '.');
    select count(*) into l_count from pur_irn_lines where irn_id = p_irn_id;
    erp_util.assert(l_count > 0, 'The inspection has no lines.');
    po := lock_po(r.po_id);

    for l in (select il.*, gl.igp_id as line_igp, gl.qty as igp_qty, gl.inspected_qty as igp_inspected,
                     gl.po_line_id as igp_po_line, i.item_code
                from pur_irn_lines il
                join pur_igp_lines gl on gl.igp_line_id = il.igp_line_id
                join erp_items i on i.item_id = il.item_id
               where il.irn_id = p_irn_id
               order by il.line_no) loop
      erp_util.assert(l.line_igp = r.igp_id and l.igp_po_line = l.po_line_id,
                      'Item ' || l.item_code || ' is not a line of this gate pass.');
      if l.inspected_qty > l.igp_qty - l.igp_inspected then
        erp_util.err('Inspected quantity of item ' || l.item_code || ' exceeds the uninspected gate quantity '
                     || (l.igp_qty - l.igp_inspected) || '.');
      end if;
      erp_util.assert(l.rejected_qty = 0 or l.rejection_reason is not null,
                      'Enter the rejection reason for item ' || l.item_code || '.');
      update pur_igp_lines set inspected_qty = inspected_qty + l.inspected_qty where igp_line_id = l.igp_line_id;
      update pur_po_lines
         set accepted_qty = accepted_qty + l.accepted_qty,
             rejected_qty = rejected_qty + l.rejected_qty
       where po_line_id = l.po_line_id;
    end loop;

    update pur_irn_headers set status = 'POSTED', posted_by = erp_util.app_user, posted_at = systimestamp
     where irn_id = p_irn_id;
    pur_po.refresh_status(r.po_id);
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end post_irn;

  procedure cancel_irn (p_irn_id in number) is
    r pur_irn_headers%rowtype;
  begin
    erp_util.api_begin;
    select * into r from pur_irn_headers where irn_id = p_irn_id for update;
    erp_sec.require_role('QC_INSPECTOR', r.company_id, r.branch_id);
    erp_util.assert(r.status = 'DRAFT', 'Only a draft inspection can be cancelled.');
    update pur_irn_headers set status = 'CANCELLED' where irn_id = p_irn_id;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end cancel_irn;

  function create_grn (p_irn_id in number, p_grn_date in date default trunc(sysdate)) return number is
    r       pur_irn_headers%rowtype;
    po      pur_po_headers%rowtype;
    l_wh    number;
    l_id    number;
    l_count number;
  begin
    erp_util.api_begin;
    begin
      select * into r from pur_irn_headers where irn_id = p_irn_id;
    exception
      when no_data_found then erp_util.err('Inspection ' || p_irn_id || ' was not found.');
    end;
    erp_sec.require_role('STORE_KEEPER', r.company_id, r.branch_id);
    erp_util.assert(r.status = 'POSTED', 'A GRN can be made only from a posted inspection.');
    select count(*) into l_count from pur_grn_headers where irn_id = p_irn_id and status = 'DRAFT';
    erp_util.assert(l_count = 0, 'A draft GRN already exists for this inspection.');
    select count(*) into l_count from pur_irn_lines where irn_id = p_irn_id and accepted_qty > grn_qty;
    erp_util.assert(l_count > 0, 'All accepted material of this inspection has been received.');
    select * into po from pur_po_headers where po_id = r.po_id;
    select warehouse_id into l_wh from pur_igp_headers where igp_id = r.igp_id;

    insert into pur_grn_headers (company_id, branch_id, grn_date, supplier_id, po_id, igp_id, irn_id, warehouse_id, status)
    values (r.company_id, r.branch_id, p_grn_date, r.supplier_id, r.po_id, r.igp_id, p_irn_id, l_wh, 'DRAFT')
    returning grn_id into l_id;

    insert into pur_grn_lines (grn_id, line_no, irn_line_id, po_line_id, item_id, qty, unit_cost)
    select l_id, row_number() over (order by il.line_no), il.irn_line_id, il.po_line_id, il.item_id,
           il.accepted_qty - il.grn_qty,
           round(pl.rate * (1 - pl.discount_pct / 100) * po.exch_rate, 6)
      from pur_irn_lines il
      join pur_po_lines pl on pl.po_line_id = il.po_line_id
     where il.irn_id = p_irn_id and il.accepted_qty > il.grn_qty;

    erp_util.api_end;
    return l_id;
  exception
    when others then erp_util.api_reset; raise;
  end create_grn;

  procedure post_grn (p_grn_id in number) is
    r       pur_grn_headers%rowtype;
    po      pur_po_headers%rowtype;
    l_count number;
    l_value number;
    l_total number := 0;
    l_vch   number;
  begin
    erp_util.api_begin;
    begin
      select * into r from pur_grn_headers where grn_id = p_grn_id for update;
    exception
      when no_data_found then erp_util.err('GRN ' || p_grn_id || ' was not found.');
    end;
    erp_sec.require_role('STORE_KEEPER', r.company_id, r.branch_id);
    erp_util.assert(r.status = 'DRAFT', 'This GRN is already ' || lower(r.status) || '.');
    select count(*) into l_count from pur_grn_lines where grn_id = p_grn_id;
    erp_util.assert(l_count > 0, 'The GRN has no lines.');
    erp_util.check_period_open(r.company_id, r.grn_date);
    po := lock_po(r.po_id);
    erp_gl.reset;

    for l in (select gl.*, il.irn_id as line_irn, il.accepted_qty, il.grn_qty, il.po_line_id as irn_po_line,
                     i.item_type, i.item_code, c.inventory_account_id, c.expense_account_id
                from pur_grn_lines gl
                join pur_irn_lines il on il.irn_line_id = gl.irn_line_id
                join erp_items i on i.item_id = gl.item_id
                join erp_item_categories c on c.category_id = i.category_id
               where gl.grn_id = p_grn_id
               order by gl.line_no) loop
      erp_util.assert(l.line_irn = r.irn_id and l.irn_po_line = l.po_line_id,
                      'Item ' || l.item_code || ' is not a line of this inspection.');
      if l.qty > l.accepted_qty - l.grn_qty then
        erp_util.err('GRN quantity of item ' || l.item_code || ' exceeds the accepted quantity not yet received ('
                     || (l.accepted_qty - l.grn_qty) || ').');
      end if;
      l_value := round(l.qty * l.unit_cost, 2);
      update pur_irn_lines set grn_qty = grn_qty + l.qty where irn_line_id = l.irn_line_id;
      update pur_po_lines set received_qty = received_qty + l.qty where po_line_id = l.po_line_id;
      if l.item_type = 'STOCK' then
        erp_stock.receive(r.company_id, r.branch_id, r.warehouse_id, l.item_id, r.grn_date, l.qty, l_value,
                          'GRN', r.grn_id, l.grn_line_id, r.grn_no);
        erp_gl.add_line(coalesce(l.inventory_account_id, erp_util.account_for(r.company_id, 'INVENTORY')),
                        l_value, 0, null, l.item_id, 'GRN ' || r.grn_no || ' - ' || l.item_code);
      else
        erp_gl.add_line(coalesce(l.expense_account_id, erp_util.account_for(r.company_id, 'EXPENSE')),
                        l_value, 0, null, l.item_id, 'GRN ' || r.grn_no || ' - ' || l.item_code);
      end if;
      update erp_items set last_purchase_rate = l.unit_cost where item_id = l.item_id;
      l_total := l_total + l_value;
    end loop;

    if l_total > 0 then
      erp_gl.add_line(erp_util.account_for(r.company_id, 'GRNI'), 0, l_total, r.supplier_id, null,
                      'Goods received not invoiced - ' || r.grn_no);
      l_vch := erp_gl.post(r.company_id, r.branch_id, r.grn_date, 'GRN', r.grn_id, r.grn_no,
                           'Goods received ' || r.grn_no);
    end if;
    erp_gl.reset;

    update pur_grn_headers
       set status = 'POSTED', total_value = l_total, voucher_id = l_vch,
           posted_by = erp_util.app_user, posted_at = systimestamp
     where grn_id = p_grn_id;
    pur_po.refresh_status(r.po_id);
    erp_util.api_end;
  exception
    when others then erp_gl.reset; erp_util.api_reset; raise;
  end post_grn;

  procedure cancel_grn (p_grn_id in number) is
    r pur_grn_headers%rowtype;
  begin
    erp_util.api_begin;
    select * into r from pur_grn_headers where grn_id = p_grn_id for update;
    erp_sec.require_role('STORE_KEEPER', r.company_id, r.branch_id);
    erp_util.assert(r.status = 'DRAFT', 'A posted GRN cannot be cancelled; use a purchase return.');
    update pur_grn_headers set status = 'CANCELLED' where grn_id = p_grn_id;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end cancel_grn;

  function quick_receive (p_igp_id in number, p_date in date default trunc(sysdate)) return number is
    l_irn  number;
    l_grn  number;
    l_list varchar2(4000);
  begin
    -- items flagged for inspection must go through an IRN
    select listagg(distinct i.item_code, ', ') within group (order by i.item_code)
      into l_list
      from pur_igp_lines l join erp_items i on i.item_id = l.item_id
     where l.igp_id = p_igp_id and i.inspection_required = 'Y';
    if l_list is not null then
      erp_util.err('These items require inspection and cannot be received without QC: ' || l_list
                   || '. Create an inspection (IRN) instead.');
    end if;
    l_irn := create_irn(p_igp_id, p_date);
    post_irn(l_irn);
    l_grn := create_grn(l_irn, p_date);
    post_grn(l_grn);
    return l_grn;
  end quick_receive;
end pur_receipt;
/

-- =============================================================================
create or replace package pur_invoice as
  function  create_from_po (p_po_id in number, p_supplier_inv_no in varchar2, p_supplier_inv_date in date,
                            p_inv_date in date default trunc(sysdate)) return number;
  procedure add_charge (p_inv_id in number, p_charge_type in varchar2, p_calc_basis in varchar2, p_value in number,
                        p_alloc_method in varchar2 default 'VALUE', p_payable_to in varchar2 default 'OTHER',
                        p_party_name in varchar2 default null);
  -- charge amounts, allocation to lines and landed cost (draft invoices)
  procedure calc_costing (p_inv_id in number);
  procedure post (p_inv_id in number);
  procedure cancel (p_inv_id in number);
  function  balance (p_inv_id in number) return number;
end pur_invoice;
/

create or replace package body pur_invoice as
  function lock_inv (p_inv_id in number) return pur_inv_headers%rowtype is
    h pur_inv_headers%rowtype;
  begin
    select * into h from pur_inv_headers where inv_id = p_inv_id for update;
    return h;
  exception
    when no_data_found then
      erp_util.err('Purchase invoice ' || p_inv_id || ' was not found.');
      return h;
  end lock_inv;

  function create_from_po (p_po_id in number, p_supplier_inv_no in varchar2, p_supplier_inv_date in date,
                           p_inv_date in date default trunc(sysdate)) return number is
    po      pur_po_headers%rowtype;
    l_days  number;
    l_id    number;
    l_count number;
    l_dup   varchar2(40);
  begin
    erp_util.api_begin;
    begin
      select * into po from pur_po_headers where po_id = p_po_id;
    exception
      when no_data_found then erp_util.err('Purchase order ' || p_po_id || ' was not found.');
    end;
    erp_sec.require_role('ACCOUNTANT', po.company_id, po.branch_id);
    erp_util.assert(trim(p_supplier_inv_no) is not null and p_supplier_inv_date is not null,
                    'Enter the supplier''s invoice number and date.');
    select max(inv_no) into l_dup from pur_inv_headers
     where company_id = po.company_id and supplier_id = po.supplier_id
       and upper(supplier_inv_no) = upper(trim(p_supplier_inv_no)) and status <> 'CANCELLED';
    erp_util.assert(l_dup is null, 'Supplier invoice ' || p_supplier_inv_no || ' is already recorded as ' || l_dup || '.');

    select count(*) into l_count
      from pur_grn_lines gl
      join pur_grn_headers g on g.grn_id = gl.grn_id
     where g.po_id = p_po_id and g.status = 'POSTED'
       and gl.qty - gl.invoiced_qty - gl.returned_qty > 0
       and not exists (select 1 from pur_inv_lines il join pur_inv_headers ih on ih.inv_id = il.inv_id
                        where il.grn_line_id = gl.grn_line_id and ih.status = 'DRAFT');
    erp_util.assert(l_count > 0, 'No received quantity of this PO is waiting to be invoiced.');

    select max(due_days) into l_days from erp_payment_terms where term_id = po.term_id;
    insert into pur_inv_headers (company_id, branch_id, inv_date, supplier_id, po_id, supplier_inv_no,
                                 supplier_inv_date, currency_code, exch_rate, term_id, due_date, status)
    values (po.company_id, po.branch_id, p_inv_date, po.supplier_id, p_po_id, trim(p_supplier_inv_no),
            p_supplier_inv_date, po.currency_code, po.exch_rate, po.term_id,
            p_supplier_inv_date + nvl(l_days, 0), 'DRAFT')
    returning inv_id into l_id;

    insert into pur_inv_lines (inv_id, line_no, grn_line_id, po_line_id, item_id, qty, rate, discount_pct,
                               tax_id, tax_pct, grn_unit_cost)
    select l_id, row_number() over (order by g.grn_id, gl.line_no), gl.grn_line_id, gl.po_line_id, gl.item_id,
           gl.qty - gl.invoiced_qty - gl.returned_qty, pl.rate, pl.discount_pct, pl.tax_id, pl.tax_pct, gl.unit_cost
      from pur_grn_lines gl
      join pur_grn_headers g on g.grn_id = gl.grn_id
      join pur_po_lines pl on pl.po_line_id = gl.po_line_id
     where g.po_id = p_po_id and g.status = 'POSTED'
       and gl.qty - gl.invoiced_qty - gl.returned_qty > 0
       and not exists (select 1 from pur_inv_lines il join pur_inv_headers ih on ih.inv_id = il.inv_id
                        where il.grn_line_id = gl.grn_line_id and ih.status = 'DRAFT');

    calc_costing(l_id);
    erp_util.api_end;
    return l_id;
  exception
    when others then erp_util.api_reset; raise;
  end create_from_po;

  procedure add_charge (p_inv_id in number, p_charge_type in varchar2, p_calc_basis in varchar2, p_value in number,
                        p_alloc_method in varchar2 default 'VALUE', p_payable_to in varchar2 default 'OTHER',
                        p_party_name in varchar2 default null) is
    h    pur_inv_headers%rowtype;
    l_no number;
  begin
    erp_util.api_begin;
    h := lock_inv(p_inv_id);
    erp_sec.require_role('ACCOUNTANT', h.company_id, h.branch_id);
    erp_util.assert(h.status = 'DRAFT', 'Charges can be added only to a draft invoice.');
    erp_util.assert(nvl(p_value, -1) >= 0, 'Enter a charge percentage or amount of zero or more.');
    select nvl(max(line_no), 0) + 1 into l_no from pur_inv_charges where inv_id = p_inv_id;
    insert into pur_inv_charges (inv_id, line_no, charge_type, calc_basis, charge_pct, charge_amount,
                                 alloc_method, payable_to, party_name)
    values (p_inv_id, l_no, upper(p_charge_type), upper(p_calc_basis),
            case when upper(p_calc_basis) = 'PCT' then p_value end,
            case when upper(p_calc_basis) = 'AMOUNT' then p_value else 0 end,
            upper(p_alloc_method), upper(p_payable_to), p_party_name);
    calc_costing(p_inv_id);
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end add_charge;

  procedure calc_costing (p_inv_id in number) is
    h           pur_inv_headers%rowtype;
    l_goods     number;
    l_qty       number;
    l_lines     number;
    l_basis     number;
    l_by_qty    boolean;
    l_share     number;
    l_done      number;
    l_i         number;
  begin
    erp_util.api_begin;
    h := lock_inv(p_inv_id);
    erp_util.assert(h.status = 'DRAFT', 'Costing can be recalculated only on a draft invoice.');

    update pur_inv_lines
       set base_goods = round(taxable_amount * h.exch_rate, 2),
           base_tax   = round(tax_amount * h.exch_rate, 2),
           freight_alloc = 0, finance_alloc = 0, overhead_alloc = 0, other_alloc = 0
     where inv_id = p_inv_id;
    select nvl(sum(base_goods), 0), nvl(sum(qty), 0), count(*) into l_goods, l_qty, l_lines
      from pur_inv_lines where inv_id = p_inv_id;

    update pur_inv_charges
       set charge_amount = round(l_goods * charge_pct / 100, 2)
     where inv_id = p_inv_id and calc_basis = 'PCT';

    for c in (select * from pur_inv_charges where inv_id = p_inv_id and charge_amount > 0 order by line_no) loop
      erp_util.assert(l_lines > 0, 'The invoice has no lines to carry its charges.');
      l_by_qty := c.alloc_method = 'QTY' or l_goods = 0;
      l_basis  := case when l_by_qty then l_qty else l_goods end;
      l_done := 0;
      l_i    := 0;
      for l in (select inv_line_id, qty, base_goods from pur_inv_lines where inv_id = p_inv_id order by line_no) loop
        l_i := l_i + 1;
        if l_i = l_lines then
          l_share := c.charge_amount - l_done;            -- rounding difference to the last line
        else
          l_share := round(c.charge_amount * case when l_by_qty then l.qty else l.base_goods end / l_basis, 2);
        end if;
        l_done := l_done + l_share;
        update pur_inv_lines
           set freight_alloc  = freight_alloc  + case when c.charge_type = 'FREIGHT'  then l_share else 0 end,
               finance_alloc  = finance_alloc  + case when c.charge_type = 'FINANCE'  then l_share else 0 end,
               overhead_alloc = overhead_alloc + case when c.charge_type = 'OVERHEAD' then l_share else 0 end,
               other_alloc    = other_alloc    + case when c.charge_type = 'OTHER'    then l_share else 0 end
         where inv_line_id = l.inv_line_id;
      end loop;
    end loop;

    -- landed value = goods + non-recoverable tax + allocated charges
    update pur_inv_lines l
       set landed_value = base_goods
                          + case when exists (select 1 from erp_taxes t
                                               where t.tax_id = l.tax_id and t.is_recoverable = 'N')
                                 then base_tax else 0 end
                          + freight_alloc + finance_alloc + overhead_alloc + other_alloc
     where inv_id = p_inv_id;
    update pur_inv_lines set landed_unit_cost = round(landed_value / qty, 6) where inv_id = p_inv_id;

    update pur_inv_headers h
       set (goods_amount_fc, tax_amount_fc, net_amount_fc, goods_amount, tax_amount, landed_total) =
           (select nvl(sum(taxable_amount), 0), nvl(sum(tax_amount), 0), nvl(sum(net_amount), 0),
                   nvl(sum(base_goods), 0), nvl(sum(base_tax), 0), nvl(sum(landed_value), 0)
              from pur_inv_lines l where l.inv_id = h.inv_id),
           (supplier_charges, total_charges) =
           (select nvl(sum(case when payable_to = 'SUPPLIER' then charge_amount end), 0), nvl(sum(charge_amount), 0)
              from pur_inv_charges c where c.inv_id = h.inv_id)
     where inv_id = p_inv_id;
    update pur_inv_headers set net_payable = goods_amount + tax_amount + supplier_charges where inv_id = p_inv_id;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end calc_costing;

  procedure post (p_inv_id in number) is
    h       pur_inv_headers%rowtype;
    po      pur_po_headers%rowtype;
    l_count number;
    l_grni  number;
    l_delta number;
    l_cap   number;
    l_ap    number;
    l_vch   number;
  begin
    erp_util.api_begin;
    h := lock_inv(p_inv_id);
    erp_sec.require_role('ACCOUNTANT', h.company_id, h.branch_id);
    erp_util.assert(h.status = 'DRAFT', 'This invoice is already ' || lower(h.status) || '.');
    select count(*) into l_count from pur_inv_lines where inv_id = p_inv_id;
    erp_util.assert(l_count > 0, 'The invoice has no lines.');
    erp_util.check_period_open(h.company_id, h.inv_date);
    if h.po_id is not null then
      select * into po from pur_po_headers where po_id = h.po_id for update;
    end if;
    calc_costing(p_inv_id);
    h := lock_inv(p_inv_id);
    erp_gl.reset;

    for l in (select il.*, gl.qty as grn_qty, gl.invoiced_qty as grn_invoiced, gl.returned_qty as grn_returned,
                     gl.po_line_id as grn_po_line, g.status as grn_status, g.supplier_id as grn_supplier,
                     g.warehouse_id, i.item_type, i.item_code, c.inventory_account_id, c.expense_account_id,
                     t.is_recoverable, t.account_id as tax_account_id
                from pur_inv_lines il
                join pur_grn_lines gl on gl.grn_line_id = il.grn_line_id
                join pur_grn_headers g on g.grn_id = gl.grn_id
                join erp_items i on i.item_id = il.item_id
                join erp_item_categories c on c.category_id = i.category_id
                left join erp_taxes t on t.tax_id = il.tax_id
               where il.inv_id = p_inv_id
               order by il.line_no) loop
      erp_util.assert(l.grn_status = 'POSTED' and l.grn_supplier = h.supplier_id and l.grn_po_line = l.po_line_id,
                      'Invoice line ' || l.line_no || ' does not match a posted GRN of this supplier.');
      if l.qty > l.grn_qty - l.grn_invoiced - l.grn_returned then
        erp_util.err('Invoiced quantity of item ' || l.item_code || ' exceeds the received quantity not yet invoiced ('
                     || (l.grn_qty - l.grn_invoiced - l.grn_returned) || ').');
      end if;

      l_grni  := round(l.qty * l.grn_unit_cost, 2);
      l_delta := l.landed_value - l_grni;
      erp_gl.add_line(erp_util.account_for(h.company_id, 'GRNI'), l_grni, 0, h.supplier_id, l.item_id,
                      'Clear GRNI - ' || l.item_code);
      if l.item_type = 'STOCK' then
        l_cap := erp_stock.revalue(h.company_id, h.branch_id, l.warehouse_id, l.item_id, h.inv_date, l_delta, l.qty,
                                   'PINV', h.inv_id, l.inv_line_id, h.inv_no);
        erp_gl.add_line(coalesce(l.inventory_account_id, erp_util.account_for(h.company_id, 'INVENTORY')),
                        l_cap, 0, null, l.item_id, 'Landed cost - ' || l.item_code);
        erp_gl.add_line(erp_util.account_for(h.company_id, 'PRICE_VARIANCE'),
                        l_delta - l_cap, 0, null, l.item_id, 'Cost variance - ' || l.item_code);
      else
        erp_gl.add_line(coalesce(l.expense_account_id, erp_util.account_for(h.company_id, 'EXPENSE')),
                        l_delta, 0, null, l.item_id, 'Landed cost - ' || l.item_code);
      end if;
      if nvl(l.is_recoverable, 'Y') = 'Y' then
        erp_gl.add_line(coalesce(l.tax_account_id, erp_util.account_for(h.company_id, 'INPUT_TAX')),
                        l.base_tax, 0, null, l.item_id, 'Input tax - ' || l.item_code);
      end if;
      update pur_grn_lines set invoiced_qty = invoiced_qty + l.qty where grn_line_id = l.grn_line_id;
      update pur_po_lines set invoiced_qty = invoiced_qty + l.qty where po_line_id = l.po_line_id;
    end loop;

    for c in (select * from pur_inv_charges where inv_id = p_inv_id and payable_to = 'OTHER' and charge_amount > 0) loop
      erp_gl.add_line(coalesce(c.account_id, erp_util.account_for(h.company_id, c.charge_type || '_ACCRUAL')),
                      0, c.charge_amount, null, null,
                      initcap(c.charge_type) || ' payable' || case when c.party_name is not null then ' - ' || c.party_name end);
    end loop;

    select payable_account_id into l_ap from erp_suppliers where supplier_id = h.supplier_id;
    erp_gl.add_line(coalesce(l_ap, erp_util.account_for(h.company_id, 'AP')), 0, h.net_payable, h.supplier_id, null,
                    'Supplier invoice ' || h.supplier_inv_no);
    l_vch := erp_gl.post(h.company_id, h.branch_id, h.inv_date, 'PINV', h.inv_id, h.inv_no,
                         'Purchase invoice ' || h.inv_no || ' / supplier invoice ' || h.supplier_inv_no);

    insert into erp_supplier_ledger (company_id, branch_id, supplier_id, entry_date, doc_type, doc_id, doc_no, ref_no,
                                     narration, debit, credit, currency_code, exch_rate, fc_debit, fc_credit, voucher_id)
    values (h.company_id, h.branch_id, h.supplier_id, h.inv_date, 'PINV', h.inv_id, h.inv_no, h.supplier_inv_no,
            'Purchase invoice', 0, h.net_payable, h.currency_code, h.exch_rate, 0, round(h.net_payable / h.exch_rate, 2), l_vch);

    update pur_inv_headers
       set status = 'POSTED', voucher_id = l_vch, posted_by = erp_util.app_user, posted_at = systimestamp
     where inv_id = p_inv_id;
    erp_util.api_end;
  exception
    when others then erp_gl.reset; erp_util.api_reset; raise;
  end post;

  procedure cancel (p_inv_id in number) is
    h pur_inv_headers%rowtype;
  begin
    erp_util.api_begin;
    h := lock_inv(p_inv_id);
    erp_sec.require_role('ACCOUNTANT', h.company_id, h.branch_id);
    erp_util.assert(h.status = 'DRAFT', 'A posted invoice cannot be cancelled; use a purchase return / debit note.');
    update pur_inv_headers set status = 'CANCELLED' where inv_id = p_inv_id;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end cancel;

  function balance (p_inv_id in number) return number is
    l_bal number;
  begin
    select net_payable - paid_amount - returned_amount into l_bal from pur_inv_headers where inv_id = p_inv_id;
    return l_bal;
  end balance;
end pur_invoice;
/

-- =============================================================================
create or replace package pur_payment as
  procedure auto_allocate (p_pay_id in number);
  procedure submit (p_pay_id in number);
  procedure approve (p_pay_id in number, p_remarks in varchar2 default null);
  procedure reject (p_pay_id in number, p_remarks in varchar2);
  procedure post (p_pay_id in number);
  procedure cancel (p_pay_id in number, p_remarks in varchar2 default null);
end pur_payment;
/

create or replace package body pur_payment as
  function lock_pay (p_pay_id in number) return pur_payments%rowtype is
    p pur_payments%rowtype;
  begin
    select * into p from pur_payments where pay_id = p_pay_id for update;
    return p;
  exception
    when no_data_found then
      erp_util.err('Payment ' || p_pay_id || ' was not found.');
      return p;
  end lock_pay;

  -- open balance of an invoice, less amounts reserved by other unposted payments
  function free_balance (p_inv_id in number, p_pay_id in number) return number is
    l_bal number;
  begin
    select h.net_payable - h.paid_amount - h.returned_amount
           - nvl((select sum(a.alloc_amount)
                    from pur_payment_allocs a join pur_payments p on p.pay_id = a.pay_id
                   where a.inv_id = h.inv_id and p.pay_id <> p_pay_id
                     and p.status in ('DRAFT', 'SUBMITTED', 'APPROVED', 'REJECTED')), 0)
      into l_bal
      from pur_inv_headers h where h.inv_id = p_inv_id;
    return l_bal;
  end free_balance;

  procedure auto_allocate (p_pay_id in number) is
    p      pur_payments%rowtype;
    l_left number;
    l_bal  number;
    l_amt  number;
    l_no   number := 0;
  begin
    erp_util.api_begin;
    p := lock_pay(p_pay_id);
    erp_sec.require_role('ACCOUNTANT', p.company_id, p.branch_id);
    erp_util.assert(p.status in ('DRAFT', 'REJECTED'), 'Allocations can be changed only on a draft payment.');
    delete from pur_payment_allocs where pay_id = p_pay_id;
    l_left := round(p.amount * p.exch_rate, 2);
    for i in (select inv_id
                from pur_inv_headers
               where company_id = p.company_id and supplier_id = p.supplier_id and status = 'POSTED'
               order by due_date nulls last, inv_id) loop
      exit when l_left <= 0;
      l_bal := free_balance(i.inv_id, p_pay_id);
      if l_bal > 0 then
        l_amt := least(l_bal, l_left);
        l_no  := l_no + 1;
        insert into pur_payment_allocs (pay_id, line_no, inv_id, alloc_amount) values (p_pay_id, l_no, i.inv_id, l_amt);
        l_left := l_left - l_amt;
      end if;
    end loop;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end auto_allocate;

  procedure validate (p pur_payments%rowtype) is
    l_count number;
    l_alloc number;
  begin
    select count(*) into l_count from erp_suppliers
     where supplier_id = p.supplier_id and company_id = p.company_id and is_active = 'Y';
    erp_util.assert(l_count = 1, 'The supplier is not an active supplier of this company.');
    select count(*) into l_count from erp_bank_accounts
     where bank_account_id = p.bank_account_id and company_id = p.company_id and is_active = 'Y';
    erp_util.assert(l_count = 1, 'Select an active bank / cash account of this company.');
    select nvl(sum(alloc_amount), 0) into l_alloc from pur_payment_allocs where pay_id = p.pay_id;
    erp_util.assert(l_alloc <= round(p.amount * p.exch_rate, 2), 'Allocations exceed the payment amount.');
    for a in (select a.alloc_amount, h.inv_no, h.status, h.supplier_id, h.inv_id
                from pur_payment_allocs a join pur_inv_headers h on h.inv_id = a.inv_id
               where a.pay_id = p.pay_id) loop
      erp_util.assert(a.status = 'POSTED' and a.supplier_id = p.supplier_id,
                      'Invoice ' || a.inv_no || ' is not a posted invoice of this supplier.');
      erp_util.assert(a.alloc_amount <= free_balance(a.inv_id, p.pay_id),
                      'Allocation to invoice ' || a.inv_no || ' exceeds its open balance.');
    end loop;
  end validate;

  procedure submit (p_pay_id in number) is
    p     pur_payments%rowtype;
    l_pct number;
    l_res varchar2(10);
  begin
    erp_util.api_begin;
    p := lock_pay(p_pay_id);
    erp_sec.require_role('ACCOUNTANT', p.company_id, p.branch_id);
    erp_util.assert(p.status in ('DRAFT', 'REJECTED'), 'Only a draft or rejected payment can be submitted.');
    if p.wht_tax_id is not null and p.wht_amount = 0 then
      select rate_pct into l_pct from erp_taxes where tax_id = p.wht_tax_id;
      p.wht_amount := round(p.amount * l_pct / 100, 2);
      update pur_payments set wht_amount = p.wht_amount where pay_id = p_pay_id;
    end if;
    validate(p);
    l_res := erp_approval.submit(p.company_id, 'PAY', p.pay_id, p.pay_no, round(p.amount * p.exch_rate, 2));
    update pur_payments
       set status      = case l_res when 'APPROVED' then 'APPROVED' else 'SUBMITTED' end,
           approved_by = case l_res when 'APPROVED' then erp_util.app_user end,
           approved_at = case l_res when 'APPROVED' then systimestamp end
     where pay_id = p_pay_id;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end submit;

  procedure decide (p_pay_id in number, p_action in varchar2, p_remarks in varchar2) is
    p     pur_payments%rowtype;
    l_res varchar2(10);
  begin
    erp_util.api_begin;
    p := lock_pay(p_pay_id);
    erp_util.assert(p.status = 'SUBMITTED', 'This payment is not waiting for approval.');
    l_res := erp_approval.act('PAY', p_pay_id, p_action, p_remarks);
    if l_res = 'APPROVED' then
      update pur_payments set status = 'APPROVED', approved_by = erp_util.app_user, approved_at = systimestamp
       where pay_id = p_pay_id;
    elsif l_res = 'REJECTED' then
      update pur_payments set status = 'REJECTED' where pay_id = p_pay_id;
    end if;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end decide;

  procedure approve (p_pay_id in number, p_remarks in varchar2 default null) is
  begin
    decide(p_pay_id, 'APPROVE', p_remarks);
  end approve;

  procedure reject (p_pay_id in number, p_remarks in varchar2) is
  begin
    decide(p_pay_id, 'REJECT', p_remarks);
  end reject;

  procedure post (p_pay_id in number) is
    p       pur_payments%rowtype;
    l_base  number;
    l_wht   number;
    l_bank  number;
    l_ap    number;
    l_whtac number;
    l_vch   number;
  begin
    erp_util.api_begin;
    p := lock_pay(p_pay_id);
    erp_sec.require_role('ACCOUNTANT', p.company_id, p.branch_id);
    erp_util.assert(p.status = 'APPROVED', 'The payment must be approved before it is posted.');
    erp_util.check_period_open(p.company_id, p.pay_date);
    -- lock the invoices being settled, then re-validate
    for a in (select h.inv_id from pur_payment_allocs a join pur_inv_headers h on h.inv_id = a.inv_id
               where a.pay_id = p_pay_id for update of h.paid_amount) loop
      null;
    end loop;
    validate(p);

    l_base := round(p.amount * p.exch_rate, 2);
    l_wht  := round(p.wht_amount * p.exch_rate, 2);
    select gl_account_id into l_bank from erp_bank_accounts where bank_account_id = p.bank_account_id;
    select payable_account_id into l_ap from erp_suppliers where supplier_id = p.supplier_id;
    if p.wht_tax_id is not null then
      select account_id into l_whtac from erp_taxes where tax_id = p.wht_tax_id;
    end if;

    erp_gl.reset;
    erp_gl.add_line(coalesce(l_ap, erp_util.account_for(p.company_id, 'AP')), l_base, 0, p.supplier_id, null,
                    'Payment ' || p.pay_no);
    erp_gl.add_line(l_bank, 0, l_base - l_wht, null, null,
                    'Payment ' || p.pay_no || case when p.cheque_no is not null then ' cheque ' || p.cheque_no end);
    if l_wht > 0 then
      erp_gl.add_line(coalesce(l_whtac, erp_util.account_for(p.company_id, 'WHT_PAYABLE')), 0, l_wht, p.supplier_id, null,
                      'Withholding tax on payment ' || p.pay_no);
    end if;
    l_vch := erp_gl.post(p.company_id, p.branch_id, p.pay_date, 'PAY', p.pay_id, p.pay_no, 'Supplier payment ' || p.pay_no);

    for a in (select inv_id, alloc_amount from pur_payment_allocs where pay_id = p_pay_id) loop
      update pur_inv_headers set paid_amount = paid_amount + a.alloc_amount where inv_id = a.inv_id;
    end loop;

    insert into erp_supplier_ledger (company_id, branch_id, supplier_id, entry_date, doc_type, doc_id, doc_no, ref_no,
                                     narration, debit, credit, currency_code, exch_rate, fc_debit, fc_credit, voucher_id)
    values (p.company_id, p.branch_id, p.supplier_id, p.pay_date, 'PAY', p.pay_id, p.pay_no, p.cheque_no,
            'Payment (' || lower(replace(p.pay_mode, '_', ' ')) || ')', l_base, 0, p.currency_code, p.exch_rate,
            p.amount, 0, l_vch);

    update pur_payments
       set status = 'POSTED', voucher_id = l_vch, posted_by = erp_util.app_user, posted_at = systimestamp
     where pay_id = p_pay_id;
    erp_util.api_end;
  exception
    when others then erp_gl.reset; erp_util.api_reset; raise;
  end post;

  procedure cancel (p_pay_id in number, p_remarks in varchar2 default null) is
    p pur_payments%rowtype;
  begin
    erp_util.api_begin;
    p := lock_pay(p_pay_id);
    erp_sec.require_role('ACCOUNTANT', p.company_id, p.branch_id);
    erp_util.assert(p.status in ('DRAFT', 'SUBMITTED', 'APPROVED', 'REJECTED'), 'A posted payment cannot be cancelled.');
    if p.status = 'SUBMITTED' then
      erp_approval.cancel('PAY', p_pay_id, p_remarks);
    end if;
    update pur_payments set status = 'CANCELLED', remarks = nvl(p_remarks, remarks) where pay_id = p_pay_id;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end cancel;
end pur_payment;
/

-- =============================================================================
create or replace package pur_return as
  -- rejected material from an inspection (no stock / GL effect)
  function  create_rejected (p_irn_id in number, p_ret_date in date default trunc(sysdate)) return number;
  -- accepted material not yet invoiced (reverses GRNI)
  function  create_from_grn (p_grn_id in number, p_ret_date in date default trunc(sysdate)) return number;
  -- invoiced material: debit note against the invoice
  function  create_from_invoice (p_inv_id in number, p_ret_date in date default trunc(sysdate)) return number;
  procedure post (p_ret_id in number);
  procedure cancel (p_ret_id in number);
end pur_return;
/

create or replace package body pur_return as
  function lock_ret (p_ret_id in number) return pur_returns%rowtype is
    r pur_returns%rowtype;
  begin
    select * into r from pur_returns where ret_id = p_ret_id for update;
    return r;
  exception
    when no_data_found then
      erp_util.err('Purchase return ' || p_ret_id || ' was not found.');
      return r;
  end lock_ret;

  function create_rejected (p_irn_id in number, p_ret_date in date default trunc(sysdate)) return number is
    r       pur_irn_headers%rowtype;
    l_wh    number;
    l_fx    number;
    l_id    number;
    l_count number;
  begin
    erp_util.api_begin;
    begin
      select * into r from pur_irn_headers where irn_id = p_irn_id;
    exception
      when no_data_found then erp_util.err('Inspection ' || p_irn_id || ' was not found.');
    end;
    erp_sec.require_role('STORE_KEEPER', r.company_id, r.branch_id);
    erp_util.assert(r.status = 'POSTED', 'Rejected material can be returned only from a posted inspection.');
    select count(*) into l_count from pur_irn_lines where irn_id = p_irn_id and rejected_qty > returned_qty;
    erp_util.assert(l_count > 0, 'There is no rejected material left to return on this inspection.');
    select warehouse_id into l_wh from pur_igp_headers where igp_id = r.igp_id;
    select exch_rate into l_fx from pur_po_headers where po_id = r.po_id;

    insert into pur_returns (company_id, branch_id, ret_date, supplier_id, return_type, po_id, irn_id, warehouse_id, status)
    values (r.company_id, r.branch_id, p_ret_date, r.supplier_id, 'REJECTED', r.po_id, p_irn_id, l_wh, 'DRAFT')
    returning ret_id into l_id;

    insert into pur_return_lines (ret_id, line_no, irn_line_id, po_line_id, item_id, qty, unit_cost, reason)
    select l_id, row_number() over (order by il.line_no), il.irn_line_id, il.po_line_id, il.item_id,
           il.rejected_qty - il.returned_qty, round(pl.rate * (1 - pl.discount_pct / 100) * l_fx, 6), il.rejection_reason
      from pur_irn_lines il join pur_po_lines pl on pl.po_line_id = il.po_line_id
     where il.irn_id = p_irn_id and il.rejected_qty > il.returned_qty;

    erp_util.api_end;
    return l_id;
  exception
    when others then erp_util.api_reset; raise;
  end create_rejected;

  function create_from_grn (p_grn_id in number, p_ret_date in date default trunc(sysdate)) return number is
    g       pur_grn_headers%rowtype;
    l_id    number;
    l_count number;
  begin
    erp_util.api_begin;
    begin
      select * into g from pur_grn_headers where grn_id = p_grn_id;
    exception
      when no_data_found then erp_util.err('GRN ' || p_grn_id || ' was not found.');
    end;
    erp_sec.require_role('STORE_KEEPER', g.company_id, g.branch_id);
    erp_util.assert(g.status = 'POSTED', 'Only a posted GRN can be returned.');
    select count(*) into l_count from pur_grn_lines where grn_id = p_grn_id and qty - invoiced_qty - returned_qty > 0;
    erp_util.assert(l_count > 0, 'Nothing un-invoiced is left on this GRN; return against the invoice instead.');

    insert into pur_returns (company_id, branch_id, ret_date, supplier_id, return_type, po_id, grn_id, warehouse_id, status)
    values (g.company_id, g.branch_id, p_ret_date, g.supplier_id, 'STOCK', g.po_id, p_grn_id, g.warehouse_id, 'DRAFT')
    returning ret_id into l_id;

    insert into pur_return_lines (ret_id, line_no, grn_line_id, po_line_id, item_id, qty, unit_cost)
    select l_id, row_number() over (order by line_no), grn_line_id, po_line_id, item_id,
           qty - invoiced_qty - returned_qty, unit_cost
      from pur_grn_lines
     where grn_id = p_grn_id and qty - invoiced_qty - returned_qty > 0;

    erp_util.api_end;
    return l_id;
  exception
    when others then erp_util.api_reset; raise;
  end create_from_grn;

  function create_from_invoice (p_inv_id in number, p_ret_date in date default trunc(sysdate)) return number is
    h       pur_inv_headers%rowtype;
    l_wh    number;
    l_id    number;
    l_count number;
  begin
    erp_util.api_begin;
    begin
      select * into h from pur_inv_headers where inv_id = p_inv_id;
    exception
      when no_data_found then erp_util.err('Purchase invoice ' || p_inv_id || ' was not found.');
    end;
    erp_sec.require_role('ACCOUNTANT', h.company_id, h.branch_id);
    erp_util.assert(h.status = 'POSTED', 'A debit note can be raised only against a posted invoice.');
    select count(*) into l_count from pur_inv_lines where inv_id = p_inv_id and qty > returned_qty;
    erp_util.assert(l_count > 0, 'Everything on this invoice has already been returned.');
    select min(g.warehouse_id) into l_wh
      from pur_inv_lines il join pur_grn_lines gl on gl.grn_line_id = il.grn_line_id
      join pur_grn_headers g on g.grn_id = gl.grn_id
     where il.inv_id = p_inv_id;

    insert into pur_returns (company_id, branch_id, ret_date, supplier_id, return_type, po_id, inv_id, warehouse_id, status)
    values (h.company_id, h.branch_id, p_ret_date, h.supplier_id, 'STOCK', h.po_id, p_inv_id, l_wh, 'DRAFT')
    returning ret_id into l_id;

    insert into pur_return_lines (ret_id, line_no, grn_line_id, inv_line_id, po_line_id, item_id, qty, unit_cost)
    select l_id, row_number() over (order by line_no), grn_line_id, inv_line_id, po_line_id, item_id,
           qty - returned_qty, round(base_goods / qty, 6)
      from pur_inv_lines
     where inv_id = p_inv_id and qty > returned_qty;

    erp_util.api_end;
    return l_id;
  exception
    when others then erp_util.api_reset; raise;
  end create_from_invoice;

  procedure post (p_ret_id in number) is
    r        pur_returns%rowtype;
    po       pur_po_headers%rowtype;
    l_count  number;
    l_issue  number;
    l_acc    number;
    l_grni   number;
    l_goods  number;
    l_tax    number;
    l_total  number := 0;
    l_taxsum number := 0;
    l_ap     number;
    l_vch    number;
  begin
    erp_util.api_begin;
    r := lock_ret(p_ret_id);
    erp_sec.require_role('STORE_KEEPER', r.company_id, r.branch_id);
    if r.inv_id is not null then
      erp_sec.require_role('ACCOUNTANT', r.company_id, r.branch_id);
    end if;
    erp_util.assert(r.status = 'DRAFT', 'This return is already ' || lower(r.status) || '.');
    select count(*) into l_count from pur_return_lines where ret_id = p_ret_id;
    erp_util.assert(l_count > 0, 'The return has no lines.');
    select * into po from pur_po_headers where po_id = r.po_id for update;

    if r.return_type = 'REJECTED' then
      for l in (select rl.*, il.irn_id as line_irn, il.rejected_qty, il.returned_qty as irn_returned, i.item_code
                  from pur_return_lines rl
                  join pur_irn_lines il on il.irn_line_id = rl.irn_line_id
                  join erp_items i on i.item_id = rl.item_id
                 where rl.ret_id = p_ret_id order by rl.line_no) loop
        erp_util.assert(l.line_irn = r.irn_id, 'Item ' || l.item_code || ' is not a line of the inspection.');
        if l.qty > l.rejected_qty - l.irn_returned then
          erp_util.err('Return quantity of item ' || l.item_code || ' exceeds the rejected quantity not yet returned ('
                       || (l.rejected_qty - l.irn_returned) || ').');
        end if;
        update pur_irn_lines set returned_qty = returned_qty + l.qty where irn_line_id = l.irn_line_id;
        l_total := l_total + round(l.qty * l.unit_cost, 2);
      end loop;
      select count(*) into l_count from pur_return_lines where ret_id = p_ret_id and irn_line_id is null;
      erp_util.assert(l_count = 0, 'Every rejected-material return line must refer to an inspection line.');
    else
      erp_util.check_period_open(r.company_id, r.ret_date);
      select count(*) into l_count from pur_return_lines
       where ret_id = p_ret_id and (grn_line_id is null or (r.inv_id is not null and inv_line_id is null));
      erp_util.assert(l_count = 0, 'Every stock return line must refer to a GRN line (and an invoice line for debit notes).');
      select payable_account_id into l_ap from erp_suppliers where supplier_id = r.supplier_id;
      erp_gl.reset;

      for l in (select rl.*, gl.grn_id as line_grn, gl.qty as grn_qty, gl.invoiced_qty, gl.returned_qty as grn_returned,
                       gl.unit_cost as grn_cost, g.warehouse_id as line_wh, g.supplier_id as grn_supplier,
                       il.inv_id as line_inv, il.qty as inv_qty, il.returned_qty as inv_returned,
                       il.base_goods, il.base_tax, t.is_recoverable, t.account_id as tax_account_id,
                       i.item_type, i.item_code, c.inventory_account_id, c.expense_account_id
                  from pur_return_lines rl
                  join pur_grn_lines gl on gl.grn_line_id = rl.grn_line_id
                  join pur_grn_headers g on g.grn_id = gl.grn_id
                  left join pur_inv_lines il on il.inv_line_id = rl.inv_line_id
                  left join erp_taxes t on t.tax_id = il.tax_id
                  join erp_items i on i.item_id = rl.item_id
                  join erp_item_categories c on c.category_id = i.category_id
                 where rl.ret_id = p_ret_id order by rl.line_no) loop
        erp_util.assert(l.grn_supplier = r.supplier_id, 'Item ' || l.item_code || ' was not received from this supplier.');
        -- document quantity limits first, so the user sees the real reason before any stock check
        if r.inv_id is null then
          erp_util.assert(l.line_grn = r.grn_id, 'Item ' || l.item_code || ' is not a line of the GRN.');
          if l.qty > l.grn_qty - l.invoiced_qty - l.grn_returned then
            erp_util.err('Return quantity of item ' || l.item_code || ' exceeds the un-invoiced GRN quantity ('
                         || (l.grn_qty - l.invoiced_qty - l.grn_returned) || ').');
          end if;
        else
          erp_util.assert(l.line_inv = r.inv_id, 'Item ' || l.item_code || ' is not a line of the invoice.');
          if l.qty > l.inv_qty - l.inv_returned then
            erp_util.err('Return quantity of item ' || l.item_code || ' exceeds the invoiced quantity not yet returned ('
                         || (l.inv_qty - l.inv_returned) || ').');
          end if;
        end if;

        if l.item_type = 'STOCK' then
          l_issue := erp_stock.issue(r.company_id, r.branch_id, l.line_wh, l.item_id, r.ret_date, l.qty, 'RETURN_OUT',
                                     'PRTN', r.ret_id, l.ret_line_id, r.ret_no);
          l_acc := coalesce(l.inventory_account_id, erp_util.account_for(r.company_id, 'INVENTORY'));
        else
          l_issue := round(l.qty * l.grn_cost, 2);
          l_acc := coalesce(l.expense_account_id, erp_util.account_for(r.company_id, 'EXPENSE'));
        end if;
        erp_gl.add_line(l_acc, 0, l_issue, null, l.item_id, 'Return ' || r.ret_no || ' - ' || l.item_code);

        if r.inv_id is null then
          l_grni := round(l.qty * l.grn_cost, 2);
          erp_gl.add_line(erp_util.account_for(r.company_id, 'GRNI'), l_grni, 0, r.supplier_id, l.item_id,
                          'Return ' || r.ret_no || ' - ' || l.item_code);
          erp_gl.add_line(erp_util.account_for(r.company_id, 'PRICE_VARIANCE'), l_issue - l_grni, 0, null, l.item_id,
                          'Return cost difference - ' || l.item_code);
          update pur_grn_lines set returned_qty = returned_qty + l.qty where grn_line_id = l.grn_line_id;
          l_goods := l_grni;
          l_tax   := 0;
        else
          l_goods := round(l.base_goods * l.qty / l.inv_qty, 2);
          l_tax   := round(l.base_tax * l.qty / l.inv_qty, 2);
          erp_gl.add_line(coalesce(l_ap, erp_util.account_for(r.company_id, 'AP')), l_goods + l_tax, 0, r.supplier_id,
                          l.item_id, 'Debit note ' || r.ret_no || ' - ' || l.item_code);
          if nvl(l.is_recoverable, 'Y') = 'Y' then
            erp_gl.add_line(coalesce(l.tax_account_id, erp_util.account_for(r.company_id, 'INPUT_TAX')), 0, l_tax, null,
                            l.item_id, 'Input tax reversal - ' || l.item_code);
            erp_gl.add_line(erp_util.account_for(r.company_id, 'PRICE_VARIANCE'), l_issue - l_goods, 0, null, l.item_id,
                            'Return cost difference - ' || l.item_code);
          else
            erp_gl.add_line(erp_util.account_for(r.company_id, 'PRICE_VARIANCE'), l_issue - l_goods - l_tax, 0, null,
                            l.item_id, 'Return cost difference - ' || l.item_code);
          end if;
          update pur_inv_lines set returned_qty = returned_qty + l.qty where inv_line_id = l.inv_line_id;
        end if;

        update pur_return_lines set tax_amount = l_tax where ret_line_id = l.ret_line_id;
        update pur_po_lines set returned_qty = returned_qty + l.qty where po_line_id = l.po_line_id;
        l_total  := l_total + l_goods;
        l_taxsum := l_taxsum + l_tax;
      end loop;

      l_vch := erp_gl.post(r.company_id, r.branch_id, r.ret_date, 'PRTN', r.ret_id, r.ret_no,
                           'Purchase return ' || r.ret_no);
      if r.inv_id is not null then
        update pur_inv_headers set returned_amount = returned_amount + l_total + l_taxsum where inv_id = r.inv_id;
        insert into erp_supplier_ledger (company_id, branch_id, supplier_id, entry_date, doc_type, doc_id, doc_no,
                                         narration, debit, credit, currency_code, exch_rate, fc_debit, fc_credit, voucher_id)
        select r.company_id, r.branch_id, r.supplier_id, r.ret_date, 'PRTN', r.ret_id, r.ret_no,
               'Debit note against ' || h.inv_no, l_total + l_taxsum, 0, h.currency_code, h.exch_rate,
               round((l_total + l_taxsum) / h.exch_rate, 2), 0, l_vch
          from pur_inv_headers h where h.inv_id = r.inv_id;
      end if;
    end if;

    update pur_returns
       set status = 'POSTED', total_value = l_total, tax_amount = l_taxsum, voucher_id = l_vch,
           posted_by = erp_util.app_user, posted_at = systimestamp
     where ret_id = p_ret_id;
    pur_po.refresh_status(r.po_id);
    erp_util.api_end;
  exception
    when others then erp_gl.reset; erp_util.api_reset; raise;
  end post;

  procedure cancel (p_ret_id in number) is
    r pur_returns%rowtype;
  begin
    erp_util.api_begin;
    r := lock_ret(p_ret_id);
    erp_sec.require_role('STORE_KEEPER', r.company_id, r.branch_id);
    erp_util.assert(r.status = 'DRAFT', 'A posted return cannot be cancelled.');
    update pur_returns set status = 'CANCELLED' where ret_id = p_ret_id;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end cancel;
end pur_return;
/
