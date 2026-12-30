-- =============================================================================
-- Sales module - PKG_SALES_UI: what the sales screens show (reads only)
--   badge       status pill, with the sales wording
--   doc_banner  header of a sales document: number, status, steps, key figures
--   list_kpis   summary cards above a document list
--   print_html  printable quotation / sales order
-- Uses the styles of the ERP theme (ERP_UI); the purchase screens are not touched.
-- =============================================================================
create or replace package pkg_sales_ui as
  function status_label (p_status in varchar2) return varchar2;
  function badge (p_status in varchar2) return varchar2;
  function doc_banner (p_doc_type in varchar2, p_doc_id in number) return clob;
  function list_kpis (p_doc_type in varchar2, p_company_id in number) return clob;
  function print_html (p_doc_type in varchar2, p_doc_id in number) return clob;
end pkg_sales_ui;
/

create or replace package body pkg_sales_ui as
  c_date constant varchar2(11) := 'DD-MON-YYYY';

  function esc (p_text in varchar2) return varchar2 is
  begin
    return apex_escape.html(p_text);
  end esc;

  function status_label (p_status in varchar2) return varchar2 is
  begin
    return case p_status
             when 'SUBMITTED' then 'Pending Approval'
             when 'PARTIAL'   then 'Partially Delivered'
             else initcap(replace(p_status, '_', ' '))
           end;
  end status_label;

  function badge (p_status in varchar2) return varchar2 is
    l_tone varchar2(20);
  begin
    if p_status is null then
      return null;
    end if;
    -- the theme colours a fixed set of statuses; the sales ones borrow those colours
    l_tone := case
                when p_status in ('ACCEPTED', 'DELIVERED', 'DISPATCHED') then 'APPROVED'
                when p_status in ('SENT', 'QUOTED', 'CONVERTED') then 'PO_CREATED'
                when p_status in ('LOST', 'EXPIRED') then 'REJECTED'
                when p_status = 'SUPERSEDED' then 'CLOSED'
                else p_status
              end;
    return '<span class="erp-badge erp-' || apex_escape.html_attribute(l_tone) || '">'
        || esc(status_label(p_status)) || '</span>';
  end badge;

  -- ---------------------------------------------------------------------------
  -- document banner
  -- ---------------------------------------------------------------------------
  function doc_banner (p_doc_type in varchar2, p_doc_id in number) return clob is
    l_company number := nv('G_COMPANY_ID');
    l_base    varchar2(10);
    l_title   varchar2(100);
    l_icon    varchar2(60);
    l_steps   varchar2(400);
    l_no      varchar2(100);
    l_status  varchar2(30) := 'DRAFT';
    l_meta    varchar2(32767);
    l_figs    varchar2(32767);
    l_html    clob;
    l_found   boolean := false;
    l_pos     pls_integer;
    l_n       pls_integer;
    l_step    varchar2(30);
    l_cls     varchar2(30);

    procedure meta (p_icon in varchar2, p_label in varchar2, p_text in varchar2) is
    begin
      if p_text is not null then
        l_meta := l_meta || '<span title="' || apex_escape.html_attribute(p_label) || '"><span class="fa ' || p_icon
               || '" aria-hidden="true"></span>' || esc(p_label) || ': <b>' || esc(p_text) || '</b></span>';
      end if;
    end meta;

    procedure fig (p_label in varchar2, p_text in varchar2, p_main in boolean default false) is
    begin
      l_figs := l_figs || '<div class="erp-fig' || case when p_main then ' erp-fig--main' end || '">'
             || '<span class="erp-fig-label">' || esc(p_label) || '</span>'
             || '<span class="erp-fig-value">' || esc(p_text) || '</span></div>';
    end fig;
  begin
    begin
      l_base := erp_util.base_currency(l_company);
    exception
      when others then l_base := null;
    end;

    case p_doc_type
      when 'SINQ' then
        l_title := 'Customer Inquiry'; l_icon := 'fa-comments-o'; l_steps := 'DRAFT,OPEN,QUOTED,CLOSED';
        for r in (select h.inquiry_no, h.status, h.inquiry_date, h.required_date, h.source, h.lost_reason,
                         nvl(c.customer_name, h.prospect_name || ' (prospect)') party, s.salesperson_name,
                         (select count(*) from sm_sales_inquiry_det d where d.inquiry_id = h.inquiry_id) lines
                    from sm_sales_inquiry_mast h
                    left join sm_customers c on c.customer_id = h.customer_id
                    left join sm_salespersons s on s.salesperson_id = h.salesperson_id
                   where h.inquiry_id = p_doc_id and h.company_id = l_company) loop
          l_found := true; l_no := r.inquiry_no; l_status := r.status;
          meta('fa-building-o', 'Customer', r.party);
          meta('fa-calendar-o', 'Date', to_char(r.inquiry_date, c_date));
          meta('fa-clock-o', 'Required by', to_char(r.required_date, c_date));
          meta('fa-user-o', 'Salesperson', r.salesperson_name);
          meta('fa-phone', 'Source', initcap(replace(r.source, '_', ' ')));
          meta('fa-info-circle', 'Lost because', r.lost_reason);
          fig('Items', to_char(r.lines), true);
        end loop;
      when 'SQ' then
        l_title := 'Sales Quotation'; l_icon := 'fa-file-text-o';
        l_steps := 'DRAFT,SUBMITTED,APPROVED,SENT,ACCEPTED,CONVERTED';
        for r in (select h.quotation_no, h.revision_no, h.status, h.quotation_date, h.valid_until, c.customer_name,
                         s.salesperson_name, i.inquiry_no, h.currency_code, h.net_amount,
                         h.tax_amount + h.further_tax_amount tax, h.total_amount, h.cancel_reason
                    from sm_sales_quotation_mast h
                    join sm_customers c on c.customer_id = h.customer_id
                    left join sm_salespersons s on s.salesperson_id = h.salesperson_id
                    left join sm_sales_inquiry_mast i on i.inquiry_id = h.inquiry_id
                   where h.quotation_id = p_doc_id and h.company_id = l_company) loop
          l_found := true; l_status := r.status;
          l_no := r.quotation_no || case when r.revision_no > 0 then ' Rev. ' || r.revision_no end;
          meta('fa-building-o', 'Customer', r.customer_name);
          meta('fa-calendar-o', 'Date', to_char(r.quotation_date, c_date));
          meta('fa-clock-o', 'Valid until', to_char(r.valid_until, c_date));
          meta('fa-user-o', 'Salesperson', r.salesperson_name);
          meta('fa-comments-o', 'Inquiry', r.inquiry_no);
          meta('fa-hourglass-half', 'Waiting for', pkg_sales_approval.pending_text('SQ', p_doc_id));
          meta('fa-info-circle', 'Cancelled because', r.cancel_reason);
          fig('Net Amount', erp_ui.money(r.net_amount, r.currency_code));
          fig('Tax', erp_ui.money(r.tax, r.currency_code));
          fig('Total', erp_ui.money(r.total_amount, r.currency_code), true);
        end loop;
      when 'SO' then
        l_title := 'Sales Order'; l_icon := 'fa-shopping-bag';
        l_steps := 'DRAFT,SUBMITTED,APPROVED,PARTIAL,DELIVERED,CLOSED';
        for r in (select h.order_no, h.status, h.order_date, h.delivery_date, c.customer_name, h.customer_po_no,
                         w.wh_name, q.quotation_no, h.currency_code, h.net_amount,
                         h.tax_amount + h.further_tax_amount tax, h.total_amount, h.disc_approval_pct,
                         h.credit_excess, h.close_reason
                    from sm_sales_order_mast h
                    join sm_customers c on c.customer_id = h.customer_id
                    left join erp_warehouses w on w.warehouse_id = h.warehouse_id
                    left join sm_sales_quotation_mast q on q.quotation_id = h.quotation_id
                   where h.order_id = p_doc_id and h.company_id = l_company) loop
          l_found := true; l_no := r.order_no; l_status := r.status;
          meta('fa-building-o', 'Customer', r.customer_name);
          meta('fa-calendar-o', 'Date', to_char(r.order_date, c_date));
          meta('fa-truck', 'Delivery', to_char(r.delivery_date, c_date));
          meta('fa-home', 'Warehouse', r.wh_name);
          meta('fa-hashtag', 'Customer PO', r.customer_po_no);
          meta('fa-file-text-o', 'Quotation', r.quotation_no);
          meta('fa-hourglass-half', 'Waiting for', pkg_sales_approval.pending_text('SO', p_doc_id));
          if r.status = 'SUBMITTED' then
            meta('fa-percent', 'Discount to approve',
                 case when r.disc_approval_pct is not null then to_char(r.disc_approval_pct, 'FM990D00') || ' %' end);
            meta('fa-exclamation-triangle', 'Over credit limit by',
                 case when r.credit_excess is not null then erp_ui.money(r.credit_excess, l_base) end);
          end if;
          meta('fa-info-circle', 'Closed because', r.close_reason);
          fig('Net Amount', erp_ui.money(r.net_amount, r.currency_code));
          fig('Tax', erp_ui.money(r.tax, r.currency_code));
          fig('Total', erp_ui.money(r.total_amount, r.currency_code), true);
        end loop;
      when 'SDC' then
        l_title := 'Delivery Challan'; l_icon := 'fa-truck'; l_steps := 'DRAFT,POSTED,DISPATCHED';
        for r in (select h.challan_no, h.status, h.challan_date, h.stock_posted, h.stock_posted_date, h.cancel_reason,
                         c.customer_name, o.order_no, w.wh_name, g.gatepass_no, g.status gatepass_status,
                         a.address_line || case when a.city is not null then ', ' || a.city end address,
                         (select count(*) from sm_delivery_challan_det d where d.challan_id = h.challan_id) lines,
                         (select sum(d.cost_amount) from sm_delivery_challan_det d where d.challan_id = h.challan_id) cost
                    from sm_delivery_challan_mast h
                    join sm_customers c on c.customer_id = h.customer_id
                    join sm_sales_order_mast o on o.order_id = h.order_id
                    join erp_warehouses w on w.warehouse_id = h.warehouse_id
                    left join sm_outward_gate_pass_mast g on g.gatepass_id = h.gatepass_id
                    left join sm_customer_addresses a on a.address_id = h.shipping_address_id
                   where h.challan_id = p_doc_id and h.company_id = l_company) loop
          l_found := true; l_no := r.challan_no;
          l_status := case when r.status = 'POSTED' and r.gatepass_status = 'POSTED' then 'DISPATCHED' else r.status end;
          meta('fa-building-o', 'Customer', r.customer_name);
          meta('fa-calendar-o', 'Date', to_char(r.challan_date, c_date));
          meta('fa-shopping-bag', 'Sales order', r.order_no);
          meta('fa-home', 'Warehouse', r.wh_name);
          meta('fa-map-marker', 'Deliver to', r.address);
          meta('fa-sign-out', 'Gate pass', r.gatepass_no);
          if r.status = 'POSTED' then
            meta('fa-cubes', 'Stock', case when r.stock_posted = 'Y'
                                           then 'issued on ' || to_char(r.stock_posted_date, c_date)
                                           else 'reserved, leaves with the gate pass' end);
          end if;
          meta('fa-info-circle', 'Cancelled because', r.cancel_reason);
          fig('Items', to_char(r.lines), r.cost is null);
          if r.cost is not null then
            fig('Cost of Goods', erp_ui.money(r.cost, l_base), true);
          end if;
        end loop;
      when 'SOGP' then
        l_title := 'Outward Gate Pass'; l_icon := 'fa-sign-out'; l_steps := 'DRAFT,POSTED';
        for r in (select h.gatepass_no, h.status, h.gatepass_date, h.vehicle_no, h.driver_name, h.bilty_no,
                         h.cancel_reason, t.transporter_name,
                         (select count(*) from sm_outward_gate_pass_det d where d.gatepass_id = h.gatepass_id) challans,
                         (select sum(d.packages) from sm_outward_gate_pass_det d where d.gatepass_id = h.gatepass_id) packages
                    from sm_outward_gate_pass_mast h
                    left join sm_transporters t on t.transporter_id = h.transporter_id
                   where h.gatepass_id = p_doc_id and h.company_id = l_company) loop
          l_found := true; l_no := r.gatepass_no; l_status := r.status;
          meta('fa-calendar-o', 'Date', to_char(r.gatepass_date, c_date));
          meta('fa-truck', 'Vehicle', r.vehicle_no);
          meta('fa-user-o', 'Driver', r.driver_name);
          meta('fa-building-o', 'Transporter', r.transporter_name);
          meta('fa-hashtag', 'Bilty', r.bilty_no);
          meta('fa-info-circle', 'Cancelled because', r.cancel_reason);
          fig('Challans', to_char(r.challans), true);
          fig('Packages', to_char(nvl(r.packages, 0)));
        end loop;
      else
        return null;
    end case;

    if not l_found then
      l_no := 'New ' || l_title;
      l_meta := '<span><span class="fa fa-info-circle" aria-hidden="true"></span>'
             || case when p_doc_type = 'SDC' then 'Create a challan from the Delivery Challans page or from an approved sales order.'
                     else 'Fill in the details below and click Save to create the document.' end || '</span>';
    end if;

    l_html := '<div class="erp-banner"><div class="erp-banner-head"><div class="erp-banner-id">'
           || '<span class="erp-banner-icon fa ' || l_icon || '" aria-hidden="true"></span><div>'
           || '<div class="erp-banner-type">' || esc(l_title) || '</div>'
           || '<div class="erp-banner-no">' || esc(l_no) || ' ' || badge(l_status) || '</div>'
           || '<div class="erp-banner-meta">' || l_meta || '</div></div></div>'
           || '<div class="erp-banner-side">' || l_figs || '</div></div>';

    -- workflow steps: done / current / still to come; a document off the normal flow ends in red
    l_pos := instr(',' || l_steps || ',', ',' || l_status || ',');
    l_html := l_html || '<ol class="erp-steps" aria-label="Workflow">';
    l_n := regexp_count(l_steps, ',') + 1;
    for i in 1 .. l_n loop
      l_step := regexp_substr(l_steps, '[^,]+', 1, i);
      l_cls  := null;
      if l_pos > 0 then
        l_cls := case when instr(',' || l_steps || ',', ',' || l_step || ',') < l_pos then 'is-done'
                      when l_step = l_status then case when i = l_n then 'is-done' else 'is-current' end end;
      end if;
      l_html := l_html || '<li' || case when l_cls is not null then ' class="' || l_cls || '"' end
             || case when l_cls = 'is-current' then ' aria-current="step"' end || '>'
             || esc(status_label(l_step)) || '</li>';
    end loop;
    if l_pos = 0 then
      l_html := l_html || '<li class="is-bad" aria-current="step">' || esc(status_label(l_status)) || '</li>';
    end if;
    return l_html || '</ol></div>';
  end doc_banner;

  -- ---------------------------------------------------------------------------
  -- summary cards above the document lists
  -- ---------------------------------------------------------------------------
  function list_kpis (p_doc_type in varchar2, p_company_id in number) return clob is
    l_html clob;
    l_base varchar2(10);

    procedure card (p_label in varchar2, p_value in varchar2, p_icon in varchar2, p_tone in varchar2) is
    begin
      l_html := l_html || '<div class="erp-kpi erp-kpi--' || p_tone || '">'
             || '<span class="erp-kpi-icon fa ' || p_icon || '" aria-hidden="true"></span>'
             || '<span class="erp-kpi-body"><span class="erp-kpi-value">' || esc(p_value) || '</span>'
             || '<span class="erp-kpi-label">' || esc(p_label) || '</span></span></div>';
    end card;
  begin
    if p_company_id is null then
      return null;
    end if;
    begin
      l_base := erp_util.base_currency(p_company_id);
    exception
      when others then l_base := null;
    end;
    l_html := '<div class="erp-kpis">';
    case p_doc_type
      when 'SINQ' then
        for r in (select count(*) n, count(case when status = 'DRAFT' then 1 end) draft,
                         count(case when status = 'OPEN' then 1 end) opened,
                         count(case when status = 'QUOTED' then 1 end) quoted,
                         count(case when status = 'LOST' then 1 end) lost
                    from sm_sales_inquiry_mast where company_id = p_company_id) loop
          card('All inquiries', r.n, 'fa-comments-o', 'info');
          card('Draft', r.draft, 'fa-pencil', 'neutral');
          card('Waiting for a quotation', r.opened, 'fa-hourglass-half', 'warn');
          card('Quoted', r.quoted, 'fa-check-circle', 'ok');
          card('Lost', r.lost, 'fa-times-circle', 'danger');
        end loop;
      when 'SQ' then
        for r in (select count(case when status = 'DRAFT' then 1 end) draft,
                         count(case when status = 'SUBMITTED' then 1 end) pending,
                         count(case when status in ('APPROVED', 'SENT') then 1 end) with_customer,
                         count(case when status = 'ACCEPTED' then 1 end) accepted,
                         nvl(sum(case when status in ('APPROVED', 'SENT', 'ACCEPTED')
                                      then total_amount * nvl(exch_rate, 1) end), 0) open_value
                    from sm_sales_quotation_mast where company_id = p_company_id and is_current = 'Y') loop
          card('Draft', r.draft, 'fa-pencil', 'neutral');
          card('Pending approval', r.pending, 'fa-hourglass-half', 'warn');
          card('Approved / sent', r.with_customer, 'fa-send', 'info');
          card('Accepted, to be ordered', r.accepted, 'fa-check-circle', 'ok');
          card('Open quotation value', erp_ui.money(r.open_value, l_base), 'fa-money', 'info');
        end loop;
      when 'SO' then
        for r in (select count(case when status in ('DRAFT', 'REJECTED') then 1 end) draft,
                         count(case when status = 'SUBMITTED' then 1 end) pending,
                         count(case when status in ('APPROVED', 'PARTIAL') then 1 end) opened,
                         count(case when status = 'DELIVERED' then 1 end) delivered,
                         nvl(sum(case when status in ('APPROVED', 'PARTIAL')
                                      then total_amount * nvl(exch_rate, 1) end), 0) open_value
                    from sm_sales_order_mast where company_id = p_company_id) loop
          card('Draft / returned', r.draft, 'fa-pencil', 'neutral');
          card('Pending approval', r.pending, 'fa-hourglass-half', 'warn');
          card('Approved, to deliver', r.opened, 'fa-truck', 'info');
          card('Delivered', r.delivered, 'fa-check-circle', 'ok');
          card('Open order value', erp_ui.money(r.open_value, l_base), 'fa-money', 'info');
        end loop;
      when 'SDC' then
        for r in (select x.draft, x.waiting, x.dispatched,
                         (select count(distinct p.order_id) from sm_pending_delivery_v p
                           where p.company_id = p_company_id) orders
                    from (select count(case when c.status = 'DRAFT' then 1 end) draft,
                                 count(case when c.status = 'POSTED' and c.gatepass_id is null then 1 end) waiting,
                                 count(case when c.status = 'POSTED' and g.status = 'POSTED' then 1 end) dispatched
                            from sm_delivery_challan_mast c
                            left join sm_outward_gate_pass_mast g on g.gatepass_id = c.gatepass_id
                           where c.company_id = p_company_id) x) loop
          card('Orders waiting for a challan', r.orders, 'fa-shopping-bag', 'info');
          card('Draft challans', r.draft, 'fa-pencil', 'neutral');
          card('Waiting at the gate', r.waiting, 'fa-hourglass-half', 'warn');
          card('Dispatched', r.dispatched, 'fa-check-circle', 'ok');
        end loop;
      when 'SOGP' then
        for r in (select x.draft, x.today, x.posted,
                         (select count(*) from sm_delivery_challan_mast c
                           where c.company_id = p_company_id and c.status = 'POSTED' and c.gatepass_id is null) waiting
                    from (select count(case when status = 'DRAFT' then 1 end) draft,
                                 count(case when status = 'POSTED' and gatepass_date = trunc(sysdate) then 1 end) today,
                                 count(case when status = 'POSTED' then 1 end) posted
                            from sm_outward_gate_pass_mast where company_id = p_company_id) x) loop
          card('Challans waiting at the gate', r.waiting, 'fa-hourglass-half', 'warn');
          card('Draft gate passes', r.draft, 'fa-pencil', 'neutral');
          card('Gone out today', r.today, 'fa-truck', 'info');
          card('Posted gate passes', r.posted, 'fa-check-circle', 'ok');
        end loop;
      else
        return null;
    end case;
    return l_html || '</div>';
  end list_kpis;

  -- ---------------------------------------------------------------------------
  -- printable delivery challan and gate pass: quantities only, no prices
  -- ---------------------------------------------------------------------------
  function print_dispatch (p_doc_type in varchar2, p_doc_id in number) return clob is
    l_company number := nv('G_COMPANY_ID');
    l_html    clob;
    l_found   boolean := false;
    l_no      number := 0;
    c_cell    constant varchar2(100) := 'style="border:1px solid #cdd5e0;padding:5px 8px;text-align:left;';

    procedure put (p_text in varchar2) is
    begin
      l_html := l_html || p_text;
    end put;

    function qty (p_value in number) return varchar2 is
    begin
      return rtrim(to_char(p_value, 'FM999G999G990D9999'), '.');
    end qty;

    procedure th (p_text in varchar2) is
    begin
      put('<th ' || c_cell || 'background:#f5f7fa">' || esc(p_text) || '</th>');
    end th;

    procedure td (p_text in varchar2) is
    begin
      put('<td ' || c_cell || 'vertical-align:top">' || esc(p_text) || '</td>');
    end td;

    procedure head (p_company_id in number, p_branch_id in number, p_title in varchar2, p_doc_no in varchar2,
                    p_date in date, p_status in varchar2) is
    begin
      put('<div class="sm-print" style="background:#fff;border:1px solid #e3e8ef;border-radius:8px;padding:24px;font-size:13px">'
          || '<div style="display:flex;justify-content:space-between;gap:16px;flex-wrap:wrap">');
      for c in (select c.company_name, nvl(b.address, c.address) address, c.phone, b.branch_name
                  from erp_companies c join erp_branches b on b.company_id = c.company_id
                 where c.company_id = p_company_id and b.branch_id = p_branch_id) loop
        put('<div><div style="font-size:20px;font-weight:700">' || esc(c.company_name) || '</div>'
            || '<div>' || esc(c.branch_name) || case when c.address is not null then ' - ' || esc(c.address) end || '</div>'
            || '<div>' || esc(c.phone) || '</div></div>');
      end loop;
      put('<div style="text-align:right"><div style="font-size:18px;font-weight:700;letter-spacing:.05em">' || p_title || '</div>'
          || '<div><b>' || esc(p_doc_no) || '</b></div><div>Date: ' || to_char(p_date, c_date) || '</div>'
          || case when p_status <> 'POSTED'
                  then '<div style="color:#b42318;font-weight:700">' || esc(upper(status_label(p_status))) || ' - NOT VALID</div>' end
          || '</div></div><hr style="border:0;border-top:2px solid #0a5fc2;margin:14px 0">');
    end head;

    procedure signatures (p_labels in varchar2) is
    begin
      put('<div style="display:flex;justify-content:space-between;gap:16px;margin-top:56px">');
      for s in (select column_value label from table(apex_string.split(p_labels, ','))) loop
        put('<div style="border-top:1px solid #98a2b3;padding-top:4px;min-width:140px">' || esc(s.label) || '</div>');
      end loop;
      put('</div></div>');
    end signatures;
  begin
    if p_doc_type = 'SDC' then
      for h in (select h.*, c.customer_name, o.order_no, o.customer_po_no, w.wh_name, g.gatepass_no, g.vehicle_no,
                       a.address_line || case when a.city is not null then ', ' || a.city end address
                  from sm_delivery_challan_mast h
                  join sm_customers c on c.customer_id = h.customer_id
                  join sm_sales_order_mast o on o.order_id = h.order_id
                  join erp_warehouses w on w.warehouse_id = h.warehouse_id
                  left join sm_outward_gate_pass_mast g on g.gatepass_id = h.gatepass_id
                  left join sm_customer_addresses a on a.address_id = h.shipping_address_id
                 where h.challan_id = p_doc_id and h.company_id = l_company) loop
        l_found := true;
        head(h.company_id, h.branch_id, 'DELIVERY CHALLAN', h.challan_no, h.challan_date, h.status);
        put('<div style="display:flex;justify-content:space-between;gap:16px;flex-wrap:wrap;margin-bottom:12px">'
            || '<div><div style="color:#5d6b7e">Deliver to</div><b>' || esc(h.customer_name) || '</b><div>'
            || esc(h.address) || '</div></div><div style="text-align:right"><div>Sales order: ' || esc(h.order_no) || '</div>'
            || case when h.customer_po_no is not null then '<div>Your PO: ' || esc(h.customer_po_no) || '</div>' end
            || '<div>Warehouse: ' || esc(h.wh_name) || '</div>'
            || case when h.gatepass_no is not null
                    then '<div>Gate pass: ' || esc(h.gatepass_no) || ', vehicle ' || esc(h.vehicle_no) || '</div>' end
            || '</div></div><table style="width:100%;border-collapse:collapse"><thead><tr>');
        th('#'); th('Item'); th('Description'); th('Quantity'); th('Unit'); th('Remarks');
        put('</tr></thead><tbody>');
        for l in (select d.line_no, i.item_code, d.description, d.qty, d.uom_code, d.remarks
                    from sm_delivery_challan_det d join erp_items i on i.item_id = d.item_id
                   where d.challan_id = p_doc_id order by d.line_no) loop
          put('<tr>');
          td(l.line_no); td(l.item_code); td(l.description); td(qty(l.qty)); td(l.uom_code); td(l.remarks);
          put('</tr>');
        end loop;
        put('</tbody></table>');
        if h.remarks is not null then
          put('<div style="margin-top:8px;white-space:pre-wrap">' || esc(h.remarks) || '</div>');
        end if;
        signatures('Store Keeper,Checked by,Received by (name and stamp)');
      end loop;
    else
      for h in (select h.*, t.transporter_name
                  from sm_outward_gate_pass_mast h
                  left join sm_transporters t on t.transporter_id = h.transporter_id
                 where h.gatepass_id = p_doc_id and h.company_id = l_company) loop
        l_found := true;
        head(h.company_id, h.branch_id, 'OUTWARD GATE PASS', h.gatepass_no, h.gatepass_date, h.status);
        put('<div style="display:flex;gap:28px;flex-wrap:wrap;margin-bottom:12px">'
            || '<div>Vehicle: <b>' || esc(h.vehicle_no) || '</b></div><div>Driver: <b>' || esc(h.driver_name) || '</b> '
            || esc(h.driver_phone) || '</div>'
            || case when h.transporter_name is not null then '<div>Transporter: ' || esc(h.transporter_name) || '</div>' end
            || case when h.bilty_no is not null then '<div>Bilty: ' || esc(h.bilty_no) || '</div>' end
            || '</div><table style="width:100%;border-collapse:collapse"><thead><tr>');
        th('#'); th('Challan'); th('Customer'); th('Item'); th('Description'); th('Quantity'); th('Unit'); th('Packages');
        put('</tr></thead><tbody>');
        for l in (select c.challan_no, k.customer_name, i.item_code, d.description, d.qty, d.uom_code, g.packages,
                         row_number() over (partition by g.gatepass_det_id order by d.line_no) seq_in_challan
                    from sm_outward_gate_pass_det g
                    join sm_delivery_challan_mast c on c.challan_id = g.challan_id
                    join sm_customers k on k.customer_id = c.customer_id
                    join sm_delivery_challan_det d on d.challan_id = c.challan_id
                    join erp_items i on i.item_id = d.item_id
                   where g.gatepass_id = p_doc_id
                   order by g.line_no, d.line_no) loop
          l_no := l_no + 1;
          put('<tr>');
          td(l_no); td(l.challan_no); td(l.customer_name); td(l.item_code); td(l.description); td(qty(l.qty));
          td(l.uom_code); td(case when l.seq_in_challan = 1 then to_char(l.packages) end);
          put('</tr>');
        end loop;
        put('</tbody></table>');
        if h.remarks is not null then
          put('<div style="margin-top:8px;white-space:pre-wrap">' || esc(h.remarks) || '</div>');
        end if;
        signatures('Gate Keeper,Driver,Authorised signature');
      end loop;
    end if;

    if not l_found then
      return '<div class="erp-empty">The document was not found in the current company.</div>';
    end if;
    return l_html;
  end print_dispatch;

  -- ---------------------------------------------------------------------------
  -- printable document
  -- ---------------------------------------------------------------------------
  function print_html (p_doc_type in varchar2, p_doc_id in number) return clob is
    l_company number := nv('G_COMPANY_ID');
    l_html    clob;
    l_found   boolean := false;
    c_cell    constant varchar2(100) := 'style="border:1px solid #cdd5e0;padding:5px 8px;';

    procedure put (p_text in varchar2) is
    begin
      l_html := l_html || p_text;
    end put;

    function num (p_value in number) return varchar2 is
    begin
      return to_char(nvl(p_value, 0), 'FM999G999G999G990D00');
    end num;

    function qty (p_value in number) return varchar2 is
    begin
      return rtrim(to_char(p_value, 'FM999G999G990D9999'), '.');
    end qty;

    procedure th (p_text in varchar2, p_right in boolean default false) is
    begin
      put('<th ' || c_cell || 'background:#f5f7fa;text-align:' || case when p_right then 'right' else 'left' end
          || '">' || esc(p_text) || '</th>');
    end th;

    procedure td (p_text in varchar2, p_right in boolean default false) is
    begin
      put('<td ' || c_cell || 'vertical-align:top;text-align:' || case when p_right then 'right' else 'left' end
          || '">' || esc(p_text) || '</td>');
    end td;

    procedure total (p_label in varchar2, p_value in number, p_bold in boolean default false) is
    begin
      put('<tr><td style="padding:3px 12px' || case when p_bold then ';font-weight:700' end || '">' || esc(p_label)
          || '</td><td style="padding:3px 0;text-align:right' || case when p_bold then ';font-weight:700' end || '">'
          || num(p_value) || '</td></tr>');
    end total;
  begin
    if p_doc_type in ('SDC', 'SOGP') then
      return print_dispatch(p_doc_type, p_doc_id);
    end if;
    for h in (
      select q.quotation_no || case when q.revision_no > 0 then ' Rev. ' || q.revision_no end doc_no,
             'QUOTATION' title, q.quotation_date doc_date, 'Valid until' date2_label, q.valid_until date2, q.status,
             q.company_id, q.branch_id, q.customer_id, q.currency_code, q.gross_amount,
             q.line_disc_amount + q.order_disc_amount discount, q.net_amount, q.tax_amount, q.further_tax_amount,
             q.total_amount, q.term_id, q.delivery_term_id, q.shipping_method_id, q.terms_text, q.attention,
             cast(null as varchar2(50)) customer_po, cast(null as number) address_id, q.tax_inclusive
        from sm_sales_quotation_mast q
       where p_doc_type = 'SQ' and q.quotation_id = p_doc_id and q.company_id = l_company
      union all
      select o.order_no, 'SALES ORDER', o.order_date, 'Delivery date', o.delivery_date, o.status,
             o.company_id, o.branch_id, o.customer_id, o.currency_code, o.gross_amount,
             o.line_disc_amount + o.order_disc_amount, o.net_amount, o.tax_amount, o.further_tax_amount,
             o.total_amount, o.term_id, o.delivery_term_id, o.shipping_method_id, null, null,
             o.customer_po_no, o.shipping_address_id, o.tax_inclusive
        from sm_sales_order_mast o
       where p_doc_type = 'SO' and o.order_id = p_doc_id and o.company_id = l_company) loop
      l_found := true;
      put('<div class="sm-print" style="background:#fff;border:1px solid #e3e8ef;border-radius:8px;padding:24px;font-size:13px">');

      -- company and document title
      put('<div style="display:flex;justify-content:space-between;gap:16px;flex-wrap:wrap">');
      for c in (select c.company_name, nvl(b.address, c.address) address, c.phone, c.email, c.tax_reg_no, b.branch_name
                  from erp_companies c join erp_branches b on b.company_id = c.company_id
                 where c.company_id = h.company_id and b.branch_id = h.branch_id) loop
        put('<div><div style="font-size:20px;font-weight:700">' || esc(c.company_name) || '</div>'
            || '<div>' || esc(c.branch_name) || case when c.address is not null then ' - ' || esc(c.address) end || '</div>'
            || '<div>' || esc(trim(both ' ' from c.phone || '  ' || c.email)) || '</div>'
            || case when c.tax_reg_no is not null then '<div>NTN: ' || esc(c.tax_reg_no) || '</div>' end || '</div>');
      end loop;
      put('<div style="text-align:right"><div style="font-size:18px;font-weight:700;letter-spacing:.05em">' || h.title || '</div>'
          || '<div><b>' || esc(h.doc_no) || '</b></div>'
          || '<div>Date: ' || to_char(h.doc_date, c_date) || '</div>'
          || case when h.date2 is not null then '<div>' || h.date2_label || ': ' || to_char(h.date2, c_date) || '</div>' end
          || case when h.status in ('DRAFT', 'SUBMITTED', 'REJECTED', 'CANCELLED', 'SUPERSEDED')
                  then '<div style="color:#b42318;font-weight:700">' || esc(upper(status_label(h.status))) || ' - NOT VALID</div>' end
          || '</div></div><hr style="border:0;border-top:2px solid #0a5fc2;margin:14px 0">');

      -- customer
      for c in (select customer_name, tax_reg_no, sales_tax_no from sm_customers where customer_id = h.customer_id) loop
        put('<div style="margin-bottom:12px"><div style="color:#5d6b7e">To</div><b>' || esc(c.customer_name) || '</b>'
            || case when h.attention is not null then '<div>Attention: ' || esc(h.attention) || '</div>' end);
        for a in (select address_line, city, country from sm_customer_addresses
                   where customer_id = h.customer_id
                     and (address_id = h.address_id or (h.address_id is null and is_default = 'Y' and address_type = 'BILLING'))
                   fetch first 1 row only) loop
          put('<div>' || esc(a.address_line || case when a.city is not null then ', ' || a.city end
                             || case when a.country is not null then ', ' || a.country end) || '</div>');
        end loop;
        put(case when c.tax_reg_no is not null then '<div>NTN: ' || esc(c.tax_reg_no) || '</div>' end
            || case when c.sales_tax_no is not null then '<div>STRN: ' || esc(c.sales_tax_no) || '</div>' end
            || case when h.customer_po is not null then '<div>Your PO: ' || esc(h.customer_po) || '</div>' end || '</div>');
      end loop;

      -- lines
      put('<table style="width:100%;border-collapse:collapse"><thead><tr>');
      th('#'); th('Item'); th('Description'); th('Qty', true); th('Unit'); th('Rate', true); th('Disc %', true);
      th('Tax %', true); th('Amount', true);
      put('</tr></thead><tbody>');
      for l in (
        select d.line_no, i.item_code, d.description, d.qty, d.uom_code, d.rate, d.disc_pct,
               d.tax_pct + d.further_pct tax_pct, d.total_amount
          from sm_sales_quotation_det d join erp_items i on i.item_id = d.item_id
         where p_doc_type = 'SQ' and d.quotation_id = p_doc_id
        union all
        select d.line_no, i.item_code, d.description, d.qty, d.uom_code, d.rate, d.disc_pct,
               d.tax_pct + d.further_pct, d.total_amount
          from sm_sales_order_det d join erp_items i on i.item_id = d.item_id
         where p_doc_type = 'SO' and d.order_id = p_doc_id
         order by 1) loop
        put('<tr>');
        td(l.line_no); td(l.item_code); td(l.description); td(qty(l.qty), true); td(l.uom_code);
        td(num(l.rate), true); td(qty(l.disc_pct), true); td(qty(l.tax_pct), true); td(num(l.total_amount), true);
        put('</tr>');
      end loop;
      put('</tbody></table>');

      -- totals
      put('<div style="display:flex;justify-content:flex-end;margin-top:12px"><table style="min-width:280px">');
      total('Gross amount', h.gross_amount);
      if h.discount <> 0 then total('Discount', h.discount); end if;
      total('Amount before tax', h.net_amount);
      total('Sales tax', h.tax_amount);
      if h.further_tax_amount <> 0 then total('Further tax', h.further_tax_amount); end if;
      total('Total (' || h.currency_code || ')', h.total_amount, true);
      put('</table></div>');

      -- terms
      put('<div style="margin-top:16px">');
      for t in (select (select term_name from erp_payment_terms where term_id = h.term_id) payment,
                       (select term_name from sm_delivery_terms where delivery_term_id = h.delivery_term_id) delivery,
                       (select method_name from sm_shipping_methods where shipping_method_id = h.shipping_method_id) shipping
                  from dual) loop
        put(case when t.payment is not null then '<div>Payment terms: ' || esc(t.payment) || '</div>' end
            || case when t.delivery is not null then '<div>Delivery terms: ' || esc(t.delivery) || '</div>' end
            || case when t.shipping is not null then '<div>Shipping: ' || esc(t.shipping) || '</div>' end);
      end loop;
      if h.terms_text is not null then
        put('<div style="margin-top:8px;white-space:pre-wrap">' || esc(h.terms_text) || '</div>');
      end if;
      put('</div><div style="display:flex;justify-content:space-between;margin-top:56px">'
          || '<div style="border-top:1px solid #98a2b3;padding-top:4px;min-width:180px">Prepared by</div>'
          || '<div style="border-top:1px solid #98a2b3;padding-top:4px;min-width:180px">Authorised signature</div></div></div>');
    end loop;

    if not l_found then
      return '<div class="erp-empty">The document was not found in the current company.</div>';
    end if;
    return l_html;
  end print_html;
end pkg_sales_ui;
/
