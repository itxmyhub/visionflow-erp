-- =============================================================================
-- Sales module - 10: inquiry, quotation and sales order
--   PKG_SALES_QUOTATION  price, totals, submit, revise, send, accept, expire
--   PKG_SALES_INQUIRY    open, quote, lost / closed
--   PKG_SALES_ORDER      from quotation, price, credit, submit, close, cancel
-- Run after 08 and 09. No package commits. Approve / reject are in script 11.
-- =============================================================================
create or replace package pkg_sales_quotation as
  -- prices the lines of a draft and recomputes every amount
  procedure recalc (p_quotation_id in number);
  procedure submit (p_quotation_id in number);
  -- called by PKG_SALES_APPROVAL with APPROVED or REJECTED
  procedure finalize (p_quotation_id in number, p_result in varchar2);
  -- returns the new revision; the old one becomes read-only
  function  revise (p_quotation_id in number, p_reason in varchar2) return number;
  procedure mark_sent (p_quotation_id in number);
  procedure accept (p_quotation_id in number);
  procedure cancel (p_quotation_id in number, p_reason in varchar2);
  -- returns the number of quotations marked expired
  function  expire_overdue (p_company_id in number) return number;
  -- largest discount percent that is outside policy, null when none is
  function  discount_breach (p_quotation_id in number) return number;
end pkg_sales_quotation;
/

create or replace package body pkg_sales_quotation as
  function lock_doc (p_quotation_id in number) return sm_sales_quotation_mast%rowtype is
    h sm_sales_quotation_mast%rowtype;
  begin
    select * into h from sm_sales_quotation_mast where quotation_id = p_quotation_id for update;
    return h;
  exception
    when no_data_found then
      erp_util.err('Quotation not found.');
      return h;
  end lock_doc;

  procedure recalc (p_quotation_id in number) is
    h         sm_sales_quotation_mast%rowtype;
    l         sm_sales_quotation_det%rowtype;
    l_bases   pkg_sales_pricing.t_amounts;
    l_share   pkg_sales_pricing.t_amounts;
    l_sum     number := 0;
    l_disc    number := 0;
    l_cut     number;
    g number; ld number; n number; t number; f number; tot number;
  begin
    h := lock_doc(p_quotation_id);
    if h.status <> 'DRAFT' then
      return;
    end if;
    erp_util.api_begin;

    -- pass 1: tax code and price of every line
    for r in (select * from sm_sales_quotation_det where quotation_id = p_quotation_id order by line_no) loop
      l := r;
      pkg_sales_common.price_line(h.company_id, h.customer_id, l.item_id, l.uom_code, l.qty, h.quotation_date,
                                  h.currency_code, h.sales_type_id, h.tax_inclusive,
                                  l.rate, l.list_rate, l.price_source,
                                  l.tax_id, l.tax_pct, l.further_tax_id, l.further_pct);
      l_bases(l.quotation_det_id) := 0;
      if l.rate is not null then
        l_bases(l.quotation_det_id) := round(l.qty * l.rate, 2) - round(round(l.qty * l.rate, 2) * l.disc_pct / 100, 2);
        l_sum := l_sum + l_bases(l.quotation_det_id);
      end if;
      update sm_sales_quotation_det
         set rate = l.rate, list_rate = l.list_rate, price_source = l.price_source,
             tax_id = l.tax_id, tax_pct = l.tax_pct, further_tax_id = l.further_tax_id, further_pct = l.further_pct
       where quotation_det_id = l.quotation_det_id;
    end loop;

    -- pass 2: spread the order-wise discount by value, then each line's amounts
    if l_sum > 0 then
      l_disc := case h.order_disc_type when 'PCT' then round(l_sum * h.order_disc_value / 100, 2)
                                       else round(h.order_disc_value, 2) end;
      erp_util.assert(l_disc <= l_sum, 'The order discount is larger than the quotation value.');
      l_share := pkg_sales_pricing.spread(l_disc, l_bases);
    end if;
    for r in (select * from sm_sales_quotation_det where quotation_id = p_quotation_id) loop
      g := 0; ld := 0; n := 0; t := 0; f := 0; tot := 0;
      l_cut := 0;
      if l_share.exists(r.quotation_det_id) then
        l_cut := l_share(r.quotation_det_id);
      end if;
      if r.rate is not null then
        pkg_sales_pricing.calc_line(r.qty, r.rate, r.disc_pct, l_cut,
                                    r.tax_pct, r.further_pct, h.tax_inclusive, g, ld, n, t, f, tot);
      end if;
      update sm_sales_quotation_det
         set order_disc_share = l_cut,
             gross_amount = g, line_disc_amount = ld, net_amount = n,
             tax_amount = t, further_tax_amount = f, total_amount = tot
       where quotation_det_id = r.quotation_det_id;
    end loop;

    update sm_sales_quotation_mast m
       set (order_disc_amount, gross_amount, line_disc_amount, net_amount, tax_amount, further_tax_amount, total_amount) =
           (select nvl(sum(order_disc_share), 0), nvl(sum(gross_amount), 0), nvl(sum(line_disc_amount), 0),
                   nvl(sum(net_amount), 0), nvl(sum(tax_amount), 0), nvl(sum(further_tax_amount), 0),
                   nvl(sum(total_amount), 0)
              from sm_sales_quotation_det d where d.quotation_id = m.quotation_id)
     where quotation_id = p_quotation_id;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end recalc;

  function discount_breach (p_quotation_id in number) return number is
    h       sm_sales_quotation_mast%rowtype;
    l_pct   number;
    l_max   number;
    l_mgr   varchar2(1);
  begin
    select * into h from sm_sales_quotation_mast where quotation_id = p_quotation_id;
    l_mgr := erp_sec.has_role_yn('SALES_MANAGER', h.company_id, h.branch_id);
    for r in (select * from sm_sales_quotation_det where quotation_id = p_quotation_id and rate is not null) loop
      l_pct := pkg_sales_common.line_breach(h.company_id, h.customer_id, r.item_id, h.quotation_date, r.qty,
                                            r.uom_factor, r.list_rate, r.price_source, r.gross_amount,
                                            r.line_disc_amount, r.order_disc_share, r.net_amount,
                                            nvl(h.exch_rate, 1), l_mgr);
      if l_pct is not null then
        l_max := greatest(nvl(l_max, 0), l_pct);
      end if;
    end loop;
    return l_max;
  end discount_breach;

  procedure submit (p_quotation_id in number) is
    h       sm_sales_quotation_mast%rowtype;
    l_count number;
    l_res   varchar2(10);
  begin
    h := lock_doc(p_quotation_id);
    pkg_sales_common.require_sales(h.company_id, h.branch_id);
    erp_util.assert(h.status = 'DRAFT', 'Only a draft quotation can be submitted.');
    pkg_sales_validation.check_customer(h.company_id, h.customer_id);
    erp_util.assert(h.exch_rate is not null, 'Enter the exchange rate.');
    erp_util.assert(h.valid_until >= trunc(sysdate), 'The validity date has passed: change it before submitting.');
    select count(*) into l_count from sm_sales_quotation_det where quotation_id = p_quotation_id;
    erp_util.assert(l_count > 0, 'Add at least one item before submitting the quotation.');
    recalc(p_quotation_id);
    for r in (select line_no from sm_sales_quotation_det
               where quotation_id = p_quotation_id and rate is null order by line_no) loop
      erp_util.err('Line ' || r.line_no || ' has no price: enter the rate.');
    end loop;
    select * into h from sm_sales_quotation_mast where quotation_id = p_quotation_id;

    erp_util.api_begin;
    update sm_sales_quotation_mast set status = 'SUBMITTED' where quotation_id = p_quotation_id;
    l_res := erp_approval.submit(h.company_id, 'SQ', h.quotation_id, h.quotation_no,
                                 round(h.total_amount * h.exch_rate, 2));
    if l_res = 'APPROVED' then
      erp_util.assert(discount_breach(p_quotation_id) is null,
                      'The discount is outside policy and needs an approver: set up an approval level for quotations.');
      finalize(p_quotation_id, 'APPROVED');
    end if;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end submit;

  procedure finalize (p_quotation_id in number, p_result in varchar2) is
  begin
    erp_util.api_begin;
    update sm_sales_quotation_mast
       set status      = p_result,
           approved_by = case p_result when 'APPROVED' then erp_util.app_user end,
           approved_at = case p_result when 'APPROVED' then systimestamp end
     where quotation_id = p_quotation_id and status = 'SUBMITTED';
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end finalize;

  function revise (p_quotation_id in number, p_reason in varchar2) return number is
    h    sm_sales_quotation_mast%rowtype;
    l_id number;
  begin
    h := lock_doc(p_quotation_id);
    pkg_sales_common.require_sales(h.company_id, h.branch_id);
    erp_util.assert(h.is_current = 'Y' and h.status in ('SUBMITTED', 'APPROVED', 'REJECTED', 'SENT', 'ACCEPTED', 'EXPIRED'),
                    'A ' || lower(h.status) || ' quotation cannot be revised.');
    erp_util.assert(trim(p_reason) is not null, 'Enter the reason for the revision.');
    erp_util.api_begin;
    if h.status = 'SUBMITTED' then
      erp_approval.cancel('SQ', p_quotation_id, p_reason);
    end if;
    update sm_sales_quotation_mast set is_current = 'N', status = 'SUPERSEDED'
     where quotation_id = p_quotation_id;

    insert into sm_sales_quotation_mast
      (company_id, branch_id, quotation_no, revision_no, revision_reason, quotation_date, inquiry_id, customer_id,
       attention, salesperson_id, sales_type_id, currency_code, exch_rate, tax_inclusive, term_id, delivery_term_id,
       shipping_method_id, delivery_days, order_disc_type, order_disc_value, terms_text, remarks)
    values
      (h.company_id, h.branch_id, h.quotation_no, h.revision_no + 1, p_reason, trunc(sysdate), h.inquiry_id, h.customer_id,
       h.attention, h.salesperson_id, h.sales_type_id, h.currency_code, h.exch_rate, h.tax_inclusive, h.term_id,
       h.delivery_term_id, h.shipping_method_id, h.delivery_days, h.order_disc_type, h.order_disc_value,
       h.terms_text, h.remarks)
    returning quotation_id into l_id;

    insert into sm_sales_quotation_det
      (quotation_id, line_no, item_id, description, uom_code, qty, rate, list_rate, price_source, disc_pct, remarks)
    select l_id, line_no, item_id, description, uom_code, qty, rate, list_rate, price_source, disc_pct, remarks
      from sm_sales_quotation_det
     where quotation_id = p_quotation_id;
    recalc(l_id);
    erp_util.api_end;
    return l_id;
  exception
    when others then erp_util.api_reset; raise;
  end revise;

  procedure set_status (p_quotation_id in number, p_from in varchar2, p_to in varchar2, p_msg in varchar2) is
    h sm_sales_quotation_mast%rowtype;
  begin
    h := lock_doc(p_quotation_id);
    pkg_sales_common.require_sales(h.company_id, h.branch_id);
    erp_util.assert(instr(',' || p_from || ',', ',' || h.status || ',') > 0, p_msg);
    erp_util.assert(h.valid_until >= trunc(sysdate),
                    'This quotation expired on ' || to_char(h.valid_until, 'DD-MON-YYYY') || ': revise it first.');
    erp_util.api_begin;
    update sm_sales_quotation_mast set status = p_to where quotation_id = p_quotation_id;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end set_status;

  procedure mark_sent (p_quotation_id in number) is
  begin
    set_status(p_quotation_id, 'APPROVED', 'SENT', 'Only an approved quotation can be marked as sent.');
  end mark_sent;

  procedure accept (p_quotation_id in number) is
  begin
    set_status(p_quotation_id, 'APPROVED,SENT', 'ACCEPTED',
               'Only an approved or sent quotation can be accepted.');
  end accept;

  procedure cancel (p_quotation_id in number, p_reason in varchar2) is
    h       sm_sales_quotation_mast%rowtype;
    l_count number;
  begin
    h := lock_doc(p_quotation_id);
    pkg_sales_common.require_sales(h.company_id, h.branch_id);
    erp_util.assert(h.status not in ('CONVERTED', 'SUPERSEDED', 'CANCELLED'),
                    'A ' || lower(h.status) || ' quotation cannot be cancelled.');
    erp_util.assert(trim(p_reason) is not null, 'Enter the reason for cancelling.');
    erp_util.api_begin;
    if h.status = 'SUBMITTED' then
      erp_approval.cancel('SQ', p_quotation_id, p_reason);
    end if;
    update sm_sales_quotation_mast set status = 'CANCELLED', cancel_reason = substr(p_reason, 1, 500)
     where quotation_id = p_quotation_id;
    -- the inquiry is open again when nothing else quotes it
    select count(*) into l_count from sm_sales_quotation_mast
     where inquiry_id = h.inquiry_id and is_current = 'Y' and status <> 'CANCELLED';
    if l_count = 0 then
      update sm_sales_inquiry_mast set status = 'OPEN' where inquiry_id = h.inquiry_id and status = 'QUOTED';
    end if;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end cancel;

  function expire_overdue (p_company_id in number) return number is
    l_count number;
  begin
    pkg_sales_common.require_sales(p_company_id, null);
    erp_util.api_begin;
    update sm_sales_quotation_mast set status = 'EXPIRED'
     where company_id = p_company_id and is_current = 'Y' and status in ('APPROVED', 'SENT')
       and valid_until < trunc(sysdate);
    l_count := sql%rowcount;
    erp_util.api_end;
    return l_count;
  exception
    when others then erp_util.api_reset; raise;
  end expire_overdue;
end pkg_sales_quotation;
/

-- =============================================================================
create or replace package pkg_sales_inquiry as
  procedure open_inquiry (p_inquiry_id in number);
  -- returns the new draft quotation, priced
  function  create_quotation (p_inquiry_id in number) return number;
  procedure mark_lost (p_inquiry_id in number, p_reason in varchar2);
  procedure close_inquiry (p_inquiry_id in number);
  procedure reopen (p_inquiry_id in number);
end pkg_sales_inquiry;
/

create or replace package body pkg_sales_inquiry as
  function lock_doc (p_inquiry_id in number) return sm_sales_inquiry_mast%rowtype is
    h sm_sales_inquiry_mast%rowtype;
  begin
    select * into h from sm_sales_inquiry_mast where inquiry_id = p_inquiry_id for update;
    pkg_sales_common.require_sales(h.company_id, h.branch_id);
    return h;
  exception
    when no_data_found then
      erp_util.err('Inquiry not found.');
      return h;
  end lock_doc;

  procedure set_status (p_inquiry_id in number, p_status in varchar2, p_reason in varchar2 default null) is
  begin
    erp_util.api_begin;
    update sm_sales_inquiry_mast
       set status = p_status, lost_reason = case p_status when 'LOST' then substr(p_reason, 1, 500) end
     where inquiry_id = p_inquiry_id;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end set_status;

  procedure open_inquiry (p_inquiry_id in number) is
    h       sm_sales_inquiry_mast%rowtype;
    l_count number;
  begin
    h := lock_doc(p_inquiry_id);
    erp_util.assert(h.status = 'DRAFT', 'Only a draft inquiry can be opened.');
    select count(*) into l_count from sm_sales_inquiry_det where inquiry_id = p_inquiry_id;
    erp_util.assert(l_count > 0, 'Add at least one item to the inquiry.');
    set_status(p_inquiry_id, 'OPEN');
  end open_inquiry;

  function create_quotation (p_inquiry_id in number) return number is
    h    sm_sales_inquiry_mast%rowtype;
    l_id number;
  begin
    h := lock_doc(p_inquiry_id);
    erp_util.assert(h.status = 'OPEN', 'A quotation is made from an open inquiry.');
    erp_util.assert(h.customer_id is not null,
                    'Register ' || h.prospect_name || ' as a customer and select it on the inquiry first.');
    pkg_sales_validation.check_customer(h.company_id, h.customer_id);

    erp_util.api_begin;
    insert into sm_sales_quotation_mast
      (company_id, branch_id, quotation_date, inquiry_id, customer_id, attention, salesperson_id, remarks)
    values
      (h.company_id, h.branch_id, trunc(sysdate), h.inquiry_id, h.customer_id, h.contact_name,
       h.salesperson_id, h.remarks)
    returning quotation_id into l_id;
    insert into sm_sales_quotation_det (quotation_id, line_no, item_id, description, uom_code, qty, remarks)
    select l_id, line_no, item_id, description, uom_code, qty, remarks
      from sm_sales_inquiry_det
     where inquiry_id = p_inquiry_id;
    pkg_sales_quotation.recalc(l_id);
    set_status(p_inquiry_id, 'QUOTED');
    erp_util.api_end;
    return l_id;
  exception
    when others then erp_util.api_reset; raise;
  end create_quotation;

  procedure mark_lost (p_inquiry_id in number, p_reason in varchar2) is
    h sm_sales_inquiry_mast%rowtype;
  begin
    h := lock_doc(p_inquiry_id);
    erp_util.assert(h.status in ('DRAFT', 'OPEN', 'QUOTED'), 'A ' || lower(h.status) || ' inquiry cannot be marked lost.');
    erp_util.assert(trim(p_reason) is not null, 'Enter why the inquiry was lost.');
    set_status(p_inquiry_id, 'LOST', p_reason);
  end mark_lost;

  procedure close_inquiry (p_inquiry_id in number) is
    h sm_sales_inquiry_mast%rowtype;
  begin
    h := lock_doc(p_inquiry_id);
    erp_util.assert(h.status in ('OPEN', 'QUOTED'), 'Only an open or quoted inquiry can be closed.');
    set_status(p_inquiry_id, 'CLOSED');
  end close_inquiry;

  procedure reopen (p_inquiry_id in number) is
    h sm_sales_inquiry_mast%rowtype;
  begin
    h := lock_doc(p_inquiry_id);
    erp_util.assert(h.status in ('LOST', 'CLOSED'), 'Only a lost or closed inquiry can be reopened.');
    set_status(p_inquiry_id, 'OPEN');
  end reopen;
end pkg_sales_inquiry;
/

-- =============================================================================
create or replace package pkg_sales_order as
  -- returns the new draft order with the quoted prices
  function  create_from_quotation (p_quotation_id in number, p_warehouse_id in number default null,
                                   p_order_date in date default trunc(sysdate)) return number;
  procedure recalc (p_order_id in number);
  procedure submit (p_order_id in number);
  -- called by PKG_SALES_APPROVAL once nothing is pending; returns the stock shortfall
  function  finalize (p_order_id in number) return varchar2;
  procedure set_rejected (p_order_id in number);
  procedure cancel (p_order_id in number, p_reason in varchar2);
  procedure short_close (p_order_id in number, p_reason in varchar2);
  -- APPROVED / PARTIAL / DELIVERED from the delivered quantities
  procedure refresh_status (p_order_id in number);
  -- base-currency value of the customer's other orders that counts against the limit
  function  exposure (p_company_id in number, p_customer_id in number, p_exclude_order in number) return number;
  -- amount over the credit limit including this order, null when within it
  function  credit_excess (p_order_id in number) return number;
  function  discount_breach (p_order_id in number) return number;
end pkg_sales_order;
/

create or replace package body pkg_sales_order as
  function lock_doc (p_order_id in number) return sm_sales_order_mast%rowtype is
    h sm_sales_order_mast%rowtype;
  begin
    select * into h from sm_sales_order_mast where order_id = p_order_id for update;
    return h;
  exception
    when no_data_found then
      erp_util.err('Sales order not found.');
      return h;
  end lock_doc;

  -- two orders of one customer cannot use the same headroom
  procedure lock_customer (p_customer_id in number) is
    l_id number;
  begin
    select customer_id into l_id from sm_customers where customer_id = p_customer_id for update;
  end lock_customer;

  function create_from_quotation (p_quotation_id in number, p_warehouse_id in number default null,
                                  p_order_date in date default trunc(sysdate)) return number is
    q    sm_sales_quotation_mast%rowtype;
    l_wh number;
    l_id number;
    l_no sm_sales_order_mast.order_no%type;
  begin
    begin
      select * into q from sm_sales_quotation_mast where quotation_id = p_quotation_id for update;
    exception
      when no_data_found then erp_util.err('Quotation not found.');
    end;
    pkg_sales_common.require_sales(q.company_id, q.branch_id);
    erp_util.assert(q.status = 'ACCEPTED' and q.is_current = 'Y',
                    'An order is made from a quotation the customer has accepted.');
    pkg_sales_validation.check_customer(q.company_id, q.customer_id);
    l_wh := p_warehouse_id;
    if l_wh is null then
      select min(warehouse_id) into l_wh from erp_warehouses
       where company_id = q.company_id and branch_id = q.branch_id and is_active = 'Y';
    end if;

    erp_util.api_begin;
    insert into sm_sales_order_mast
      (company_id, branch_id, order_date, customer_id, quotation_id, salesperson_id, sales_type_id, currency_code,
       exch_rate, tax_inclusive, term_id, delivery_term_id, shipping_method_id, warehouse_id, delivery_date,
       order_disc_type, order_disc_value, remarks)
    values
      (q.company_id, q.branch_id, p_order_date, q.customer_id, q.quotation_id, q.salesperson_id, q.sales_type_id,
       q.currency_code, q.exch_rate, q.tax_inclusive, q.term_id, q.delivery_term_id, q.shipping_method_id, l_wh,
       case when q.delivery_days is not null then p_order_date + q.delivery_days end,
       q.order_disc_type, q.order_disc_value, q.remarks)
    returning order_id, order_no into l_id, l_no;

    insert into sm_sales_order_det
      (order_id, line_no, quotation_det_id, item_id, description, uom_code, qty, rate, list_rate, price_source,
       disc_pct, remarks)
    select l_id, line_no, quotation_det_id, item_id, description, uom_code, qty, rate, list_rate, 'QUOTATION',
           disc_pct, remarks
      from sm_sales_quotation_det
     where quotation_id = p_quotation_id;
    recalc(l_id);
    update sm_sales_quotation_mast set status = 'CONVERTED' where quotation_id = p_quotation_id;
    pkg_sales_common.log_event(q.company_id, q.branch_id, 'SQ', q.quotation_id, q.quotation_no, 'CONVERTED',
                               p_remarks => 'Sales order ' || l_no);
    erp_util.api_end;
    return l_id;
  exception
    when others then erp_util.api_reset; raise;
  end create_from_quotation;

  procedure recalc (p_order_id in number) is
    h         sm_sales_order_mast%rowtype;
    l         sm_sales_order_det%rowtype;
    l_bases   pkg_sales_pricing.t_amounts;
    l_share   pkg_sales_pricing.t_amounts;
    l_sum     number := 0;
    l_disc    number := 0;
    l_cut     number;
    g number; ld number; n number; t number; f number; tot number;
  begin
    h := lock_doc(p_order_id);
    if h.status not in ('DRAFT', 'REJECTED') then
      return;
    end if;
    erp_util.api_begin;

    for r in (select * from sm_sales_order_det where order_id = p_order_id order by line_no) loop
      l := r;
      pkg_sales_common.price_line(h.company_id, h.customer_id, l.item_id, l.uom_code, l.qty, h.order_date,
                                  h.currency_code, h.sales_type_id, h.tax_inclusive,
                                  l.rate, l.list_rate, l.price_source,
                                  l.tax_id, l.tax_pct, l.further_tax_id, l.further_pct);
      l_bases(l.order_det_id) := 0;
      if l.rate is not null then
        l_bases(l.order_det_id) := round(l.qty * l.rate, 2) - round(round(l.qty * l.rate, 2) * l.disc_pct / 100, 2);
        l_sum := l_sum + l_bases(l.order_det_id);
      end if;
      update sm_sales_order_det
         set rate = l.rate, list_rate = l.list_rate, price_source = l.price_source,
             tax_id = l.tax_id, tax_pct = l.tax_pct, further_tax_id = l.further_tax_id, further_pct = l.further_pct
       where order_det_id = l.order_det_id;
    end loop;

    if l_sum > 0 then
      l_disc := case h.order_disc_type when 'PCT' then round(l_sum * h.order_disc_value / 100, 2)
                                       else round(h.order_disc_value, 2) end;
      erp_util.assert(l_disc <= l_sum, 'The order discount is larger than the order value.');
      l_share := pkg_sales_pricing.spread(l_disc, l_bases);
    end if;
    for r in (select * from sm_sales_order_det where order_id = p_order_id) loop
      g := 0; ld := 0; n := 0; t := 0; f := 0; tot := 0;
      l_cut := 0;
      if l_share.exists(r.order_det_id) then
        l_cut := l_share(r.order_det_id);
      end if;
      if r.rate is not null then
        pkg_sales_pricing.calc_line(r.qty, r.rate, r.disc_pct, l_cut,
                                    r.tax_pct, r.further_pct, h.tax_inclusive, g, ld, n, t, f, tot);
      end if;
      update sm_sales_order_det
         set order_disc_share = l_cut,
             gross_amount = g, line_disc_amount = ld, net_amount = n,
             tax_amount = t, further_tax_amount = f, total_amount = tot
       where order_det_id = r.order_det_id;
    end loop;

    update sm_sales_order_mast m
       set (order_disc_amount, gross_amount, line_disc_amount, net_amount, tax_amount, further_tax_amount, total_amount) =
           (select nvl(sum(order_disc_share), 0), nvl(sum(gross_amount), 0), nvl(sum(line_disc_amount), 0),
                   nvl(sum(net_amount), 0), nvl(sum(tax_amount), 0), nvl(sum(further_tax_amount), 0),
                   nvl(sum(total_amount), 0)
              from sm_sales_order_det d where d.order_id = m.order_id)
     where order_id = p_order_id;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end recalc;

  function exposure (p_company_id in number, p_customer_id in number, p_exclude_order in number) return number is
    l_open  varchar2(1);
    l_value number;
  begin
    select nvl(max(count_open_orders), 'Y') into l_open from sm_sales_settings where company_id = p_company_id;
    -- delivered and not yet invoiced always counts; the open rest of an order
    -- counts unless the company switched that off. The ledger balance joins
    -- this sum when invoices exist.
    select nvl(sum((case when h.status = 'CLOSED' or l_open = 'N' then d.delivered_qty else d.qty end
                    - d.invoiced_qty) * d.total_amount / d.qty * h.exch_rate), 0)
      into l_value
      from sm_sales_order_mast h
      join sm_sales_order_det d on d.order_id = h.order_id
     where h.company_id = p_company_id and h.customer_id = p_customer_id
       and h.status in ('APPROVED', 'PARTIAL', 'DELIVERED', 'CLOSED')
       and h.order_id <> nvl(p_exclude_order, -1);
    return round(l_value, 2);
  end exposure;

  function credit_excess (p_order_id in number) return number is
    h       sm_sales_order_mast%rowtype;
    l_limit number;
    l_days  number;
    l_over  number;
  begin
    select * into h from sm_sales_order_mast where order_id = p_order_id;
    pkg_sales_pricing.get_credit_limit(h.customer_id, trunc(sysdate), l_limit, l_days);
    if l_limit is null then
      return null;                      -- no limit is set for this customer
    end if;
    l_over := round(exposure(h.company_id, h.customer_id, p_order_id)
                    + h.total_amount * nvl(h.exch_rate, 1) - l_limit, 2);
    return case when l_over > 0 then l_over end;
  end credit_excess;

  function discount_breach (p_order_id in number) return number is
    h        sm_sales_order_mast%rowtype;
    l_pct    number;
    l_max    number;
    l_mgr    varchar2(1);
    l_quoted number;
  begin
    select * into h from sm_sales_order_mast where order_id = p_order_id;
    l_mgr := erp_sec.has_role_yn('SALES_MANAGER', h.company_id, h.branch_id);
    for r in (select * from sm_sales_order_det where order_id = p_order_id and rate is not null) loop
      l_pct := pkg_sales_common.line_breach(h.company_id, h.customer_id, r.item_id, h.order_date, r.qty,
                                            r.uom_factor, r.list_rate, r.price_source, r.gross_amount,
                                            r.line_disc_amount, r.order_disc_share, r.net_amount,
                                            nvl(h.exch_rate, 1), l_mgr);
      if l_pct is not null and r.quotation_det_id is not null then
        -- not asked twice: an approver already accepted this price on the quotation
        select count(*) into l_quoted
          from sm_sales_quotation_det q
         where q.quotation_det_id = r.quotation_det_id
           and q.item_id = r.item_id and q.uom_code = r.uom_code
           and r.net_amount / r.qty >= q.net_amount / q.qty * 0.9999
           and exists (select 1 from erp_approval_history_v a
                        where a.doc_type = 'SQ' and a.doc_id = q.quotation_id
                          and a.action = 'APPROVE' and a.level_no is not null);
        if l_quoted > 0 then
          l_pct := null;
        end if;
      end if;
      if l_pct is not null then
        l_max := greatest(nvl(l_max, 0), l_pct);
      end if;
    end loop;
    return l_max;
  end discount_breach;

  function finalize (p_order_id in number) return varchar2 is
    h          sm_sales_order_mast%rowtype;
    l_excess   number;
    l_approved number;
    l_short    varchar2(4000);
    l_res      varchar2(10);
  begin
    h := lock_doc(p_order_id);
    erp_util.assert(h.status = 'SUBMITTED', 'This sales order is not waiting for approval.');
    lock_customer(h.customer_id);
    pkg_sales_validation.check_customer(h.company_id, h.customer_id);
    erp_util.api_begin;

    -- the customer may have taken more orders since this one was submitted
    l_excess := credit_excess(p_order_id);
    if l_excess is not null then
      select nvl(max(doc_amount), 0) into l_approved
        from erp_approval_requests
       where doc_type = 'SCRED' and doc_id = p_order_id and status = 'APPROVED'
         and request_id > (select nvl(max(request_id), 0) from erp_approval_requests
                            where doc_type = 'SO' and doc_id = p_order_id);
      if l_excess > l_approved + 0.005 then
        update sm_sales_order_mast set credit_excess = l_excess where order_id = p_order_id;
        l_res := erp_approval.submit(h.company_id, 'SCRED', h.order_id, h.order_no, l_excess);
        if l_res = 'PENDING' then
          erp_util.api_end;
          return null;
        end if;
      end if;
    end if;

    update sm_sales_order_mast
       set status = 'APPROVED', approved_by = erp_util.app_user, approved_at = systimestamp
     where order_id = p_order_id;
    l_short := pkg_stock_reservation.auto_reserve(p_order_id);
    erp_util.api_end;
    return l_short;
  exception
    when others then erp_util.api_reset; raise;
  end finalize;

  procedure submit (p_order_id in number) is
    h        sm_sales_order_mast%rowtype;
    l_count  number;
    l_disc   number;
    l_excess number;
    l_res    varchar2(10);
    l_dummy  varchar2(4000);
  begin
    h := lock_doc(p_order_id);
    pkg_sales_common.require_sales(h.company_id, h.branch_id);
    erp_util.assert(h.status in ('DRAFT', 'REJECTED'), 'Only a draft or rejected order can be submitted.');
    pkg_sales_validation.check_customer(h.company_id, h.customer_id);
    erp_util.assert(h.exch_rate is not null, 'Enter the exchange rate.');
    select count(*) into l_count from sm_sales_order_det where order_id = p_order_id;
    erp_util.assert(l_count > 0, 'Add at least one item before submitting the order.');
    recalc(p_order_id);
    for r in (select d.line_no, d.rate, d.warehouse_id, i.item_type
                from sm_sales_order_det d join erp_items i on i.item_id = d.item_id
               where d.order_id = p_order_id order by d.line_no) loop
      erp_util.assert(r.rate is not null, 'Line ' || r.line_no || ' has no price: enter the rate.');
      erp_util.assert(r.item_type <> 'STOCK' or r.warehouse_id is not null,
                      'Line ' || r.line_no || ' needs a warehouse.');
    end loop;

    lock_customer(h.customer_id);
    l_disc   := discount_breach(p_order_id);
    l_excess := credit_excess(p_order_id);
    select * into h from sm_sales_order_mast where order_id = p_order_id;

    erp_util.api_begin;
    update sm_sales_order_mast
       set status = 'SUBMITTED', disc_approval_pct = l_disc, credit_excess = l_excess,
           approved_by = null, approved_at = null
     where order_id = p_order_id;
    l_res := erp_approval.submit(h.company_id, 'SO', h.order_id, h.order_no, round(h.total_amount * h.exch_rate, 2));
    if l_disc is not null then
      l_res := erp_approval.submit(h.company_id, 'SDISC', h.order_id, h.order_no, l_disc);
    end if;
    if l_excess is not null then
      l_res := erp_approval.submit(h.company_id, 'SCRED', h.order_id, h.order_no, l_excess);
    end if;
    select count(*) into l_count from erp_approval_requests
     where doc_type in ('SO', 'SDISC', 'SCRED') and doc_id = p_order_id and status = 'PENDING';
    if l_count = 0 then
      l_dummy := finalize(p_order_id);
    end if;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end submit;

  procedure set_rejected (p_order_id in number) is
  begin
    erp_util.api_begin;
    update sm_sales_order_mast set status = 'REJECTED' where order_id = p_order_id and status = 'SUBMITTED';
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end set_rejected;

  procedure cancel (p_order_id in number, p_reason in varchar2) is
    h       sm_sales_order_mast%rowtype;
    l_count number;
  begin
    h := lock_doc(p_order_id);
    pkg_sales_common.require_sales(h.company_id, h.branch_id);
    erp_util.assert(h.status in ('DRAFT', 'SUBMITTED', 'REJECTED', 'APPROVED'),
                    'A ' || lower(h.status) || ' order cannot be cancelled.');
    if h.status = 'APPROVED' then
      erp_sec.require_role('SALES_MANAGER', h.company_id, h.branch_id);
    end if;
    erp_util.assert(trim(p_reason) is not null, 'Enter the reason for cancelling.');
    select count(*) into l_count from sm_sales_order_det where order_id = p_order_id and dc_qty > 0;
    erp_util.assert(l_count = 0, 'This order has delivery challans: cancel them or short-close the order.');

    erp_util.api_begin;
    for t in (select column_value as doc_type from table(sys.odcivarchar2list('SO', 'SDISC', 'SCRED'))) loop
      erp_approval.cancel(t.doc_type, p_order_id, p_reason);
    end loop;
    pkg_stock_reservation.release_order(p_order_id, 'Order cancelled: ' || p_reason);
    update sm_sales_order_mast set status = 'CANCELLED', close_reason = substr(p_reason, 1, 500)
     where order_id = p_order_id;
    -- the accepted quotation can be ordered again
    select count(*) into l_count from sm_sales_order_mast
     where quotation_id = h.quotation_id and status <> 'CANCELLED';
    if l_count = 0 then
      update sm_sales_quotation_mast set status = 'ACCEPTED'
       where quotation_id = h.quotation_id and status = 'CONVERTED';
    end if;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end cancel;

  procedure short_close (p_order_id in number, p_reason in varchar2) is
    h       sm_sales_order_mast%rowtype;
    l_count number;
  begin
    h := lock_doc(p_order_id);
    erp_sec.require_role('SALES_MANAGER', h.company_id, h.branch_id);
    erp_util.assert(h.status in ('APPROVED', 'PARTIAL'), 'Only an approved or partly delivered order can be closed.');
    erp_util.assert(trim(p_reason) is not null, 'Enter the reason for closing.');
    select count(*) into l_count from sm_sales_order_det where order_id = p_order_id and dc_qty > delivered_qty;
    erp_util.assert(l_count = 0, 'Some challans are still waiting to go out: post or cancel them first.');
    erp_util.api_begin;
    pkg_stock_reservation.release_order(p_order_id, 'Order closed: ' || p_reason);
    update sm_sales_order_mast set status = 'CLOSED', close_reason = substr(p_reason, 1, 500)
     where order_id = p_order_id;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end short_close;

  procedure refresh_status (p_order_id in number) is
    l_open number;
    l_done number;
  begin
    select count(case when i.item_type = 'STOCK' and d.delivered_qty < d.qty then 1 end),
           count(case when d.delivered_qty > 0 then 1 end)
      into l_open, l_done
      from sm_sales_order_det d join erp_items i on i.item_id = d.item_id
     where d.order_id = p_order_id;
    erp_util.api_begin;
    update sm_sales_order_mast
       set status = case when l_done = 0 then 'APPROVED' when l_open = 0 then 'DELIVERED' else 'PARTIAL' end
     where order_id = p_order_id and status in ('APPROVED', 'PARTIAL', 'DELIVERED');
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end refresh_status;
end pkg_sales_order;
/
