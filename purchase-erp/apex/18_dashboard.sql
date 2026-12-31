-- =============================================================================
-- VisionFlow ERP - 18: dashboard across all modules (page 1). Display only.
-- Each section shows only when the user may open that module. Re-runnable.
-- =============================================================================
create or replace package erp_dashboard authid definer as
  function cards (p_company_id in number) return clob;
end erp_dashboard;
/
create or replace package body erp_dashboard as

  function can (p_scheme in varchar2) return boolean is
  begin
    return apex_authorization.is_authorized(p_authorization_name => p_scheme);
  end can;

  -- short amounts so a card never cuts a figure off; the full figure is the tooltip
  function short_money (p in number) return varchar2 is
  begin
    return case when abs(nvl(p, 0)) >= 1000000 then to_char(p / 1000000, 'FM999G990D00') || 'M'
                when abs(nvl(p, 0)) >= 100000 then to_char(p / 1000, 'FM999G990D0') || 'K'
                else to_char(round(nvl(p, 0)), 'FM999G999G990') end;
  end short_money;

  procedure card (p_html in out nocopy clob, p_label in varchar2, p_value in varchar2, p_icon in varchar2,
                  p_tone in varchar2, p_page in number, p_title in varchar2 default null) is
  begin
    p_html := p_html || '<a class="erp-kpi erp-kpi--' || p_tone || '" href="' || apex_page.get_url(p_page => p_page) || '"'
           || case when p_title is not null then ' title="' || apex_escape.html_attribute(p_title) || '"' end || '>'
           || '<span class="erp-kpi-icon fa ' || p_icon || '" aria-hidden="true"></span><span class="erp-kpi-body">'
           || '<span class="erp-kpi-value">' || apex_escape.html(p_value) || '</span><span class="erp-kpi-label">'
           || apex_escape.html(p_label) || '</span></span></a>';
  end card;

  procedure money_card (p_html in out nocopy clob, p_label in varchar2, p_value in number, p_icon in varchar2,
                        p_tone in varchar2, p_page in number) is
  begin
    card(p_html, p_label, short_money(p_value), p_icon, p_tone, p_page, to_char(nvl(p_value, 0), 'FM999G999G999G990D00'));
  end money_card;

  procedure open_section (p_html in out nocopy clob, p_title in varchar2) is
  begin
    p_html := p_html || '<div class="erp-section-title">' || apex_escape.html(p_title) || '</div><div class="erp-kpis">';
  end open_section;

  function cards (p_company_id in number) return clob is
    h       clob;
    l_month constant date := trunc(sysdate, 'MM');
    n1 number; n2 number; n3 number; n4 number; n5 number;
    l_cur varchar2(10);
  begin
    select base_currency into l_cur from erp_companies where company_id = p_company_id;

    if can('ERP User') then
      open_section(h, 'Money and Stock (' || l_cur || ')');
      select nvl(sum(stock_value), 0) into n1 from erp_item_stock where company_id = p_company_id;
      money_card(h, 'Stock value', n1, 'fa-cubes', 'info', 40);
      select nvl(sum(l.debit - l.credit), 0) into n2
        from erp_bank_accounts b join erp_gl_lines l on l.account_id = b.gl_account_id
        join erp_gl_vouchers v on v.voucher_id = l.voucher_id
       where b.company_id = p_company_id and v.company_id = p_company_id;
      money_card(h, 'Cash and bank balance', n2, 'fa-university', case when n2 < 0 then 'danger' else 'ok' end, 51);
      select nvl(sum(net_payable - paid_amount - returned_amount), 0),
             nvl(sum(case when due_date < trunc(sysdate) then net_payable - paid_amount - returned_amount end), 0)
        into n3, n4 from pur_inv_headers where company_id = p_company_id and status = 'POSTED';
      money_card(h, 'Owed to suppliers', n3, 'fa-money', 'warn', 43);
      money_card(h, 'Overdue to suppliers', n4, 'fa-clock-o', case when n4 > 0 then 'danger' else 'neutral' end, 44);
      h := h || '</div>';

      open_section(h, 'Purchase');
      select count(*) into n1 from pur_pr_headers where company_id = p_company_id and status = 'SUBMITTED';
      card(h, 'Requisitions to approve', to_char(n1), 'fa-file-text-o', case when n1 > 0 then 'warn' else 'neutral' end, 10);
      select count(*), nvl(sum(net_amount * exch_rate), 0) into n2, n3 from pur_po_headers
       where company_id = p_company_id and status in ('APPROVED', 'PARTIAL');
      card(h, 'Orders awaiting goods', to_char(n2), 'fa-shopping-cart', 'info', 16);
      money_card(h, 'Value of those orders', n3, 'fa-truck', 'neutral', 45);
      select count(*) into n4 from pur_grn_headers where company_id = p_company_id and status = 'POSTED' and grn_date >= l_month;
      card(h, 'Goods receipts this month', to_char(n4), 'fa-inbox', 'ok', 22);
      h := h || '</div>';
    end if;

    if can('Sales User') then
      open_section(h, 'Sales');
      select count(*), nvl(sum(total_amount), 0) into n1, n2 from sm_sales_order_mast
       where company_id = p_company_id and status in ('APPROVED', 'PARTIAL');
      card(h, 'Orders to deliver', to_char(n1), 'fa-shopping-bag', 'info', 124);
      money_card(h, 'Value to deliver', n2, 'fa-money', 'neutral', 124);
      select count(*) into n3 from sm_sales_quotation_mast
       where company_id = p_company_id and status in ('SUBMITTED', 'APPROVED', 'SENT');
      card(h, 'Open quotations', to_char(n3), 'fa-file-text-o', 'warn', 122);
      select count(*) into n4 from sm_outward_gate_pass_mast
       where company_id = p_company_id and status = 'POSTED' and gatepass_date >= l_month;
      card(h, 'Dispatches this month', to_char(n4), 'fa-sign-out', 'ok', 132);
      h := h || '</div>';
    end if;

    if can('Production User') then
      open_section(h, 'Production');
      select count(*) into n1 from pm_order where company_id = p_company_id and status in ('RELEASED', 'IN_PROGRESS');
      card(h, 'Orders in production', to_char(n1), 'fa-industry', 'info', 142);
      select nvl(sum(qty), 0) into n2 from pm_txn
       where company_id = p_company_id and txn_type = 'OUTPUT' and status = 'POSTED' and txn_date >= l_month;
      card(h, 'Units made this month', to_char(n2, 'FM999G999G990'), 'fa-cube', 'ok', 146);
      select nvl(sum(wip_balance), 0) into n3 from pm_order_status_v where company_id = p_company_id;
      money_card(h, 'Work in progress', n3, 'fa-cogs', 'neutral', 149);
      select count(*) into n4 from pm_material_requirement_v where company_id = p_company_id and shortage_qty > 0;
      card(h, 'Materials short', to_char(n4), 'fa-exclamation-triangle', case when n4 > 0 then 'danger' else 'neutral' end, 148);
      h := h || '</div>';
    end if;

    if can('HR Payroll') then
      open_section(h, 'HR and Payroll');
      select count(*) into n1 from hr_employee where company_id = p_company_id and emp_status = 'ACTIVE';
      card(h, 'Active employees', to_char(n1), 'fa-users', 'info', 160);
      select count(*) into n2 from hr_entry where company_id = p_company_id and entry_type = 'LEAVE' and status = 'SUBMITTED';
      card(h, 'Leave to approve', to_char(n2), 'fa-plane', case when n2 > 0 then 'warn' else 'neutral' end, 162);
      select nvl(sum(amount - recovered), 0) into n3 from hr_advance where company_id = p_company_id and status = 'PAID';
      money_card(h, 'Advances to recover', n3, 'fa-money', 'neutral', 164);
      select nvl(sum(s.net_pay), 0) into n4 from hr_payslip s join hr_payrun r on r.payrun_id = s.payrun_id
       where r.payrun_id = (select max(payrun_id) keep (dense_rank last order by pay_month) from hr_payrun
                             where company_id = p_company_id and status <> 'CANCELLED');
      money_card(h, 'Latest payroll (net)', n4, 'fa-calculator', 'ok', 166);
      h := h || '</div>';
    end if;
    return h;
  end cards;
end erp_dashboard;
/
declare
  r number;
  procedure chart (p_name in varchar2, p_seq in number, p_type in varchar2, p_sql in varchar2, p_series in varchar2,
                   p_new_row in boolean) is
  begin
    gen.chart(1, p_name, p_seq, p_type, p_sql, 'LABEL', 'VALUE', p_series, 6, p_new_row);
  end chart;
begin
  gen.start_app;
  gen.page(1, 'Dashboard', 'ERP User',
           p_help => 'Key figures of every module for the current company. Click a card to open the matching screen.');
  r := gen.region(1, 'Key Figures', 10, 'NATIVE_DYNAMIC_CONTENT', p_source => 'return erp_dashboard.cards(:G_COMPANY_ID);',
                  p_language => 'PLSQL', p_options => '#DEFAULT#:t-Region--removeHeader js-removeLandmark:t-Region--noUI');
  chart('Purchases by Month', 20, 'bar',
    'select to_char(month, ''Mon YY'') label, sum(net_amount) value from pur_monthly_purchases_v' || chr(10) ||
    ' where company_id = :G_COMPANY_ID and month >= add_months(trunc(sysdate, ''MM''), -11) group by month order by month',
    'Purchases', true);
  chart('Sales Orders by Month', 30, 'bar',
    'select to_char(trunc(order_date, ''MM''), ''Mon YY'') label, sum(total_amount) value from sm_sales_order_mast' || chr(10) ||
    ' where company_id = :G_COMPANY_ID and status not in (''DRAFT'', ''REJECTED'', ''CANCELLED'')' || chr(10) ||
    '   and order_date >= add_months(trunc(sysdate, ''MM''), -11) group by trunc(order_date, ''MM'') order by trunc(order_date, ''MM'')',
    'Sales', false);
  chart('Stock Value by Category', 40, 'donut',
    'select c.category_name label, sum(s.stock_value) value from erp_item_stock s join erp_items i on i.item_id = s.item_id' || chr(10) ||
    '  join erp_item_categories c on c.category_id = i.category_id where s.company_id = :G_COMPANY_ID' || chr(10) ||
    ' group by c.category_name having sum(s.stock_value) > 0 order by 2 desc',
    'Stock', true);
  chart('Units Made by Product', 50, 'bar',
    'select i.item_name label, sum(t.qty) value from pm_txn t join pm_order o on o.order_id = t.order_id' || chr(10) ||
    '  join erp_items i on i.item_id = o.item_id where t.company_id = :G_COMPANY_ID and t.txn_type = ''OUTPUT''' || chr(10) ||
    '   and t.status = ''POSTED'' group by i.item_name order by 2 desc fetch first 8 rows only',
    'Units', false);
  chart('Top Customers', 60, 'donut',
    'select k.customer_name label, sum(o.total_amount) value from sm_sales_order_mast o join sm_customers k on k.customer_id = o.customer_id' || chr(10) ||
    ' where o.company_id = :G_COMPANY_ID and o.status not in (''DRAFT'', ''REJECTED'', ''CANCELLED'')' || chr(10) ||
    ' group by k.customer_name order by 2 desc fetch first 8 rows only',
    'Sales', true);
  chart('Payroll Cost by Month', 70, 'bar',
    'select to_char(to_date(month, ''YYYY-MM''), ''Mon YY'') label, sum(gross + employer_cost) value from hr_payroll_register_v' || chr(10) ||
    ' where company_id = :G_COMPANY_ID and status <> ''CANCELLED'' group by month order by month',
    'Payroll', false);
  r := gen.ir(1, 'Waiting for My Approval',
    'select doc_type, doc_id, doc_name,' || chr(10) ||
    '       ''<a href="'' || erp_app.doc_url(doc_type, doc_id) || ''">'' || apex_escape.html(doc_no) || ''</a>'' document,' || chr(10) ||
    '       doc_amount, current_level, pending_role, submitted_by, submitted_at' || chr(10) ||
    '  from erp_approval_inbox_v where company_id = :G_COMPANY_ID and can_act = ''Y''',
    80, p_search => false, p_html_cols => 'DOCUMENT', p_sort => 'SUBMITTED_AT', p_sort_dir => 'ASC',
    p_labels => 'DOC_NAME=Document Type;CURRENT_LEVEL=Level', p_rows => 10, p_icon => 'fa-check-square-o', p_collapse => 'E');
  r := gen.ir(1, 'Open Production Orders',
    'select order_id, order_no, item_name, qty_planned, qty_produced, wip_balance, erp_app.badge(status) state' || chr(10) ||
    '  from pm_order_status_v where company_id = :G_COMPANY_ID and status in (''DRAFT'', ''RELEASED'', ''IN_PROGRESS'')',
    90, p_link_page => 143, p_link_items => 'P143_ORDER_ID', p_link_cols => 'ORDER_ID', p_search => false, p_html_cols => 'STATE',
    p_sort => 'ORDER_NO', p_labels => 'ORDER_NO=Order No.;ITEM_NAME=Product;QTY_PLANNED=Planned;QTY_PRODUCED=Produced;WIP_BALANCE=Work in Progress;STATE=Status',
    p_rows => 8, p_icon => 'fa-industry', p_collapse => 'E');
  r := gen.ir(1, 'Overdue Purchase Order Lines',
    'select po_id, po_no, supplier_name, item_code, item_name, delivery_date, pending_qty, pending_value_base' || chr(10) ||
    '  from pur_po_status_v where company_id = :G_COMPANY_ID and is_overdue = ''Y''',
    100, p_link_page => 17, p_link_items => 'P17_PO_ID', p_link_cols => 'PO_ID', p_search => false,
    p_sort => 'DELIVERY_DATE', p_sort_dir => 'ASC', p_labels => 'PENDING_VALUE_BASE=Pending Value', p_rows => 8,
    p_sum => 'PENDING_VALUE_BASE', p_icon => 'fa-exclamation-triangle', p_collapse => 'E');
  gen.finish_app;
end;
/
