-- =============================================================================
-- VisionFlow ERP - 17: common print template (display only, never writes data)
--   ERP_PRINT.render    body of page 129: any document, or any list / report page
--   ERP_PRINT.document  one document for a company (also used by the print test)
--   ERP_PRINT.page_script  logo in the header and print buttons on every page
-- Each document is three queries: header, lines and totals. The column aliases
-- are the printed labels. Re-runnable.
-- =============================================================================
create or replace package erp_print authid definer as
  function logo_svg return varchar2;
  function render   (p_doc_type in varchar2, p_id in number) return clob;
  function document (p_doc_type in varchar2, p_id in number, p_company_id in number) return clob;
  procedure page_script;
end erp_print;
/

create or replace package body erp_print as

  c_date   constant varchar2(20) := 'DD-MON-YYYY';
  c_money  constant varchar2(30) := 'FM999G999G999G990D00';
  c_qty    constant varchar2(30) := 'FM999G999G999G990D999999';
  c_brand  constant varchar2(10) := '#0b2a5b';

  type t_vals is table of varchar2(4000) index by pls_integer;
  type t_rows is table of t_vals index by pls_integer;
  type t_map is table of varchar2(4000) index by varchar2(4000);

  type t_query is record (
    title   varchar2(60),
    page_no number,               -- the page whose authorization protects the document
    land    boolean := false,
    party   varchar2(10),         -- SUPPLIER / CUSTOMER
    head    varchar2(4000),
    lines   varchar2(4000),
    totals  varchar2(2000),
    extra_title varchar2(60),
    extra   varchar2(2000),
    signs   varchar2(200) := 'Prepared By,Checked By,Approved By,Authorised Signature');

  function esc (p in varchar2) return varchar2 is
  begin
    return apex_escape.html(p);
  end esc;

  -- the company mark: a V with a plus
  function logo_svg return varchar2 is
  begin
    return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="56" height="56" role="img" aria-label="Logo">'
        || '<rect width="64" height="64" rx="14" fill="' || c_brand || '"/>'
        || '<path d="M12 18h11l9 24 9-24h5L37 50h-10z" fill="#ffffff"/>'
        || '<path d="M46 10h6v6h6v6h-6v6h-6v-6h-6v-6h6z" fill="#ff8a1f"/></svg>';
  end logo_svg;

  function allowed (p_page in number) return boolean is
    l_scheme apex_application_pages.authorization_scheme%type;
  begin
    select authorization_scheme into l_scheme from apex_application_pages
     where application_id = nv('APP_ID') and page_id = p_page;
    return l_scheme is not null and apex_authorization.is_authorized(p_authorization_name => l_scheme);
  exception
    when no_data_found then return false;
  end allowed;

  function is_money (p_label in varchar2) return boolean is
  begin
    return instr(p_label, '%') = 0
       and regexp_like(p_label, 'amount|rate|value|total|debit|credit|cost|discount|gross|net|charges|balance|payable|price|tax$|^tax|basic|allowances|overtime|deductions|eobi|advance|installment|recovered|pay$', 'i')
       and not regexp_like(p_label, 'exch|no\.$|type|code|name|days', 'i');
  end is_money;

  function fmt_num (p_value in number, p_label in varchar2) return varchar2 is
  begin
    if p_value is null then
      return null;
    elsif upper(p_label) like '%\_ID' escape '\' or p_label in ('#', 'Line', 'Level', 'Rank') then
      return to_char(p_value);
    elsif is_money(p_label) then
      return to_char(p_value, c_money);
    end if;
    return rtrim(to_char(p_value, c_qty), '.');
  end fmt_num;

  -- runs a template query; binds :id and :co where the text uses them
  procedure run (p_sql in varchar2, p_id in number, p_co in number,
                 p_names out t_vals, p_types out t_vals, p_rows out t_rows) is
    c      pls_integer := dbms_sql.open_cursor;
    l_n    pls_integer;
    l_desc dbms_sql.desc_tab2;
    v      varchar2(4000);
    num    number;
    d      date;
    r      pls_integer := 0;
    x      pls_integer;
  begin
    dbms_sql.parse(c, p_sql, dbms_sql.native);
    if instr(p_sql, ':id') > 0 then dbms_sql.bind_variable(c, ':id', p_id); end if;
    if instr(p_sql, ':co') > 0 then dbms_sql.bind_variable(c, ':co', p_co); end if;
    dbms_sql.describe_columns2(c, l_n, l_desc);
    for i in 1 .. l_n loop
      p_names(i) := l_desc(i).col_name;
      p_types(i) := case when l_desc(i).col_type = 2 then 'N' when l_desc(i).col_type = 12 then 'D' else 'C' end;
      case p_types(i)
        when 'N' then dbms_sql.define_column(c, i, num);
        when 'D' then dbms_sql.define_column(c, i, d);
        else dbms_sql.define_column(c, i, v, 4000);
      end case;
    end loop;
    x := dbms_sql.execute(c);
    while dbms_sql.fetch_rows(c) > 0 loop
      r := r + 1;
      for i in 1 .. l_n loop
        case p_types(i)
          when 'N' then
            dbms_sql.column_value(c, i, num);
            p_rows(r)(i) := fmt_num(num, p_names(i));
          when 'D' then
            dbms_sql.column_value(c, i, d);
            p_rows(r)(i) := to_char(d, c_date);
          else
            dbms_sql.column_value(c, i, v);
            p_rows(r)(i) := v;
        end case;
      end loop;
    end loop;
    dbms_sql.close_cursor(c);
  exception
    when others then
      if dbms_sql.is_open(c) then dbms_sql.close_cursor(c); end if;
      raise;
  end run;

  procedure put (p_html in out nocopy clob, p_text in varchar2) is
  begin
    if p_text is not null then
      p_html := p_html || p_text;
    end if;
  end put;

  procedure add_table (p_html in out nocopy clob, p_sql in varchar2, p_id in number, p_co in number,
                       p_title in varchar2 default null) is
    n t_vals; t t_vals; r t_rows;
  begin
    if p_sql is null then return; end if;
    run(p_sql, p_id, p_co, n, t, r);
    if r.count = 0 then return; end if;
    if p_title is not null then put(p_html, '<div class="xp-cap">' || esc(p_title) || '</div>'); end if;
    put(p_html, '<div class="xp-scroll"><table class="xp-t"><thead><tr>');
    for i in 1 .. n.count loop
      put(p_html, '<th' || case when t(i) = 'N' then ' class="xp-num"' end || '>' || esc(n(i)) || '</th>');
    end loop;
    put(p_html, '</tr></thead><tbody>');
    for k in 1 .. r.count loop
      put(p_html, '<tr>');
      for i in 1 .. n.count loop
        put(p_html, '<td' || case when t(i) = 'N' then ' class="xp-num"' end || '>' || esc(r(k)(i)) || '</td>');
      end loop;
      put(p_html, '</tr>');
    end loop;
    put(p_html, '</tbody></table></div>');
  end add_table;

  -- ---------------------------------------------------------------------------
  -- the common template: style, letterhead, footer
  -- ---------------------------------------------------------------------------
  procedure open_page (p_html in out nocopy clob, p_company in number, p_branch in number, p_title in varchar2,
                       p_no in varchar2, p_date in varchar2, p_status in varchar2, p_land in boolean) is
    l_run varchar2(200) := replace(replace(p_title || '  ' || p_no, '"', ''), '<', '');
  begin
    put(p_html, '<style>@page{size:A4 ' || case when p_land then 'landscape' else 'portrait' end
      || ';margin:14mm 11mm 16mm 11mm;'
      || '@top-right{content:"' || l_run || '";font:8pt Arial;color:#667085}'
      || '@bottom-left{content:"Printed ' || to_char(sysdate, 'DD-MON-YYYY HH24:MI') || '";font:8pt Arial;color:#667085}'
      || '@bottom-right{content:"Page " counter(page) " of " counter(pages);font:8pt Arial;color:#667085}}'
      || q'[.xp{position:relative;background:#fff;color:#14213d;max-width:860px;margin:0 auto;padding:30px;border:1px solid #e3e8ef;border-radius:10px;font:12.5px/1.45 "Segoe UI",Arial,sans-serif}]'
      || q'[.xp.land{max-width:1180px}.xp *{box-sizing:border-box}]'
      || q'[.xp-head{display:flex;justify-content:space-between;gap:20px;flex-wrap:wrap;padding-bottom:12px;border-bottom:3px solid #0b2a5b}]'
      || q'[.xp-co{display:flex;gap:14px;align-items:flex-start}.xp-co b{display:block;font-size:21px;color:#0b2a5b;line-height:1.2}]'
      || q'[.xp-doc{text-align:right}.xp-title{font-size:19px;font-weight:800;letter-spacing:.06em;color:#0b2a5b;text-transform:uppercase}]'
      || q'[.xp-kv{display:grid;grid-template-columns:auto auto;gap:1px 12px;justify-content:end;margin-top:6px}]'
      || q'[.xp-kv span{color:#667085}.xp-status{display:inline-block;margin-top:6px;padding:2px 10px;border:1px solid #0b2a5b;border-radius:20px;font-size:11px;font-weight:700}]'
      || q'[.xp-bad{color:#b42318;border-color:#b42318}]'
      || q'[.xp-blocks{display:grid;grid-template-columns:1fr 1.4fr;gap:16px;margin:16px 0}]'
      || q'[.xp-box{border:1px solid #d5deea;border-radius:8px;padding:10px 12px;break-inside:avoid}]'
      || q'[.xp-cap{font-size:10.5px;font-weight:700;letter-spacing:.08em;text-transform:uppercase;color:#667085;margin:14px 0 5px}]'
      || q'[.xp-box .xp-cap{margin-top:0}]'
      || q'[.xp-meta{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:6px 16px}.xp-meta span{display:block;font-size:11px;color:#667085}]'
      || q'[.xp-scroll{overflow-x:auto;margin-top:6px}table.xp-t{width:100%;border-collapse:collapse}]'
      || q'[.xp-t th{background:#0b2a5b;color:#fff;font-size:11px;text-align:left;padding:6px 8px;border:1px solid #0b2a5b}]'
      || q'[.xp-t td{padding:5px 8px;border:1px solid #d5deea;vertical-align:top;overflow-wrap:anywhere}]'
      || q'[.xp-t tbody tr:nth-child(even){background:#f6f8fc}.xp-t tr{break-inside:avoid}.xp-t thead{display:table-header-group}]'
      || q'[.xp .xp-num{text-align:right;white-space:nowrap}]'
      || q'[.xp-totals{margin:12px 0 0 auto;min-width:300px;border-collapse:collapse;break-inside:avoid}]'
      || q'[.xp-totals td{padding:4px 10px;border-bottom:1px solid #e3e8ef}.xp-totals tr:last-child td{background:#0b2a5b;color:#fff;font-weight:700;font-size:14px}]'
      || q'[.xp-notes{white-space:pre-wrap}]'
      || q'[.xp-sign{display:flex;gap:24px;margin-top:52px;break-inside:avoid}]'
      || q'[.xp-sign div{flex:1;text-align:center;font-size:11.5px}.xp-sign b{display:block;min-height:17px;font-weight:600;overflow-wrap:anywhere}]'
      || q'[.xp-sign span{display:block;border-top:1px solid #667085;padding-top:4px;color:#475467}]'
      || q'[.xp-foot{margin-top:22px;padding-top:8px;border-top:1px solid #d5deea;font-size:10.5px;color:#667085;display:flex;justify-content:space-between;gap:12px;flex-wrap:wrap}]'
      || q'[.xp-mark{display:none}]'
      || q'[@media (max-width:640px){.xp{padding:14px}.xp-blocks{grid-template-columns:1fr}.xp-doc{text-align:left}.xp-kv{justify-content:start}.xp-sign{flex-wrap:wrap}}]'
      || q'[@media print{.t-Region{break-inside:auto!important}.erp-listprint{display:none!important}]'
      || q'[.t-Header,.t-Body-nav,.t-Body-title,.t-Body-actions,.t-Footer,.t-Body-topButton,.t-ButtonRegion,.t-Body-alert,#apexDevToolbar,.a-DevToolbar,.apex-page-success{display:none!important}]'
      || q'[html,body,.t-PageBody,.t-Body,.t-Body-main,.t-Body-content,.t-Body-contentInner{display:block!important;background:#fff!important;margin:0!important;padding:0!important;height:auto!important;min-height:0!important;overflow:visible!important;max-width:none!important;width:auto!important}]'
      || q'[.xp,.xp.land{border:0;border-radius:0;padding:0;max-width:none;font-size:11px}.xp *{-webkit-print-color-adjust:exact;print-color-adjust:exact}]'
      || q'[.xp-scroll{overflow:visible}.xp-blocks{grid-template-columns:1fr 1.4fr}]'
      || q'[.xp-mark{display:block;position:fixed;top:45%;left:0;right:0;text-align:center;font-size:90px;font-weight:800;color:rgba(180,35,24,.09);transform:rotate(-28deg);pointer-events:none}}]'
      || '</style>');

    put(p_html, '<div class="xp' || case when p_land then ' land' end || '">');
    if p_status in ('DRAFT', 'SUBMITTED', 'REJECTED', 'CANCELLED', 'SUPERSEDED') then
      put(p_html, '<div class="xp-mark" aria-hidden="true">' || esc(replace(p_status, '_', ' ')) || '</div>');
    end if;

    put(p_html, '<div class="xp-head"><div class="xp-co">' || logo_svg);
    for c in (select c.company_name, b.branch_name, nvl(b.address, c.address) address, c.phone, c.email, c.tax_reg_no
                from erp_companies c
                left join erp_branches b on b.company_id = c.company_id and b.branch_id = p_branch
               where c.company_id = p_company) loop
      put(p_html, '<div><b>' || esc(c.company_name) || '</b>'
        || case when c.branch_name is not null then '<div>Branch: ' || esc(c.branch_name) || '</div>' end
        || case when c.address is not null then '<div>' || esc(c.address) || '</div>' end
        || case when c.phone is not null then '<div>Phone: ' || esc(c.phone) || '</div>' end
        || case when c.email is not null then '<div>Email: ' || esc(c.email) || '</div>' end
        || case when c.tax_reg_no is not null then '<div>NTN: ' || esc(c.tax_reg_no) || '</div>' end || '</div>');
    end loop;
    put(p_html, '</div><div class="xp-doc"><div class="xp-title">' || esc(p_title) || '</div><div class="xp-kv">'
      || case when p_no is not null then '<span>No.</span><b>' || esc(p_no) || '</b>' end
      || '<span>Date</span><b>' || esc(p_date) || '</b></div>'
      || case when p_status is not null then
           '<div class="xp-status' || case when p_status in ('DRAFT', 'SUBMITTED', 'REJECTED', 'CANCELLED', 'SUPERSEDED') then ' xp-bad' end
           || '">' || esc(replace(p_status, '_', ' ')) || '</div>' end
      || '</div></div>');
  end open_page;

  procedure close_page (p_html in out nocopy clob) is
  begin
    put(p_html, '<div class="xp-foot"><span>Computer generated by VisionFlow ERP</span><span>Printed on '
      || to_char(sysdate, 'DD-MON-YYYY HH24:MI') || case when v('APP_USER') is not null then ' by ' || esc(lower(v('APP_USER'))) end
      || '</span></div></div>');
  end close_page;

  -- ---------------------------------------------------------------------------
  -- the documents
  -- Header columns 1-9: number, date, status, branch, prepared by, approved by,
  -- party id, address id, currency. Any further column prints in the details box.
  -- ---------------------------------------------------------------------------
  function template (p_type in varchar2) return t_query is
    q t_query;
    c_item constant varchar2(200) := 'i.item_code "Item", nvl(l.description, i.item_name) "Description", ';
    c_cur  constant varchar2(120) := '(select base_currency from erp_companies where company_id = h.company_id)';
  begin
    case p_type
    when 'PR' then
      q.title := 'Purchase Requisition'; q.page_no := 11;
      q.head := 'select h.pr_no, h.pr_date, h.status, h.branch_id, h.created_by, h.approved_by, null sup_id, null adr_id, ' || c_cur || ',
        (select dept_name from erp_departments d where d.dept_id = h.dept_id) "Department", h.requested_by "Requested By",
        h.required_date "Required By", initcap(h.priority) "Priority", h.purpose "Remarks"
        from pur_pr_headers h where h.pr_id = :id and h.company_id = :co';
      q.lines := 'select l.line_no "#", ' || c_item || 'l.uom_code "Unit", l.qty "Quantity", l.est_rate "Est. Rate", l.est_amount "Est. Amount",
        l.required_date "Required" from pur_pr_lines l join erp_items i on i.item_id = l.item_id where l.pr_id = :id order by l.line_no';
      q.totals := 'select h.est_total "Estimated Total" from pur_pr_headers h where h.pr_id = :id';
    when 'QUO' then
      q.title := 'Supplier Quotation'; q.page_no := 13; q.party := 'SUPPLIER'; q.land := true;
      q.head := 'select h.quote_no, h.quote_date, h.status, h.branch_id, h.created_by, null, h.supplier_id, null, h.currency_code,
        (select pr_no from pur_pr_headers p where p.pr_id = h.pr_id) "Requisition", h.supplier_ref "Supplier Ref.", h.valid_until "Valid Until",
        h.currency_code "Currency", h.exch_rate "Exchange Rate", (select term_name from erp_payment_terms t where t.term_id = h.term_id) "Payment Terms",
        h.delivery_days "Delivery (days)", h.remarks "Remarks" from pur_quotations h where h.quote_id = :id and h.company_id = :co';
      q.lines := 'select l.line_no "#", ' || c_item || 'l.uom_code "Unit", l.qty "Quantity", l.rate "Rate", l.discount_pct "Disc. %",
        l.tax_pct "Tax %", l.tax_amount "Tax Amount", l.net_amount "Net Amount"
        from pur_quotation_lines l join erp_items i on i.item_id = l.item_id where l.quote_id = :id order by l.line_no';
      q.totals := 'select h.gross_amount "Gross", h.discount_amount "Discount", h.tax_amount "Sales Tax", h.net_amount "Net Total"
        from pur_quotations h where h.quote_id = :id';
    when 'QCS' then
      q.title := 'Quotation Comparison Statement'; q.page_no := 15; q.land := true;
      q.head := 'select h.qcs_no, h.qcs_date, h.status, h.branch_id, h.created_by, h.approved_by, null, null, ' || c_cur || ',
        (select pr_no from pur_pr_headers p where p.pr_id = h.pr_id) "Requisition", h.remarks "Remarks"
        from pur_qcs_headers h where h.qcs_id = :id and h.company_id = :co';
      q.lines := 'select l.line_no "#", i.item_code "Item", i.item_name "Description", pl.qty "Quantity", s.supplier_name "Selected Supplier",
        q.quote_no "Quotation", ql.rate "Rate", ql.net_amount "Net Amount", l.selection_reason "Reason"
        from pur_qcs_lines l join pur_pr_lines pl on pl.pr_line_id = l.pr_line_id join erp_items i on i.item_id = pl.item_id
        join pur_quotation_lines ql on ql.quote_line_id = l.quote_line_id join pur_quotations q on q.quote_id = ql.quote_id
        join erp_suppliers s on s.supplier_id = l.supplier_id where l.qcs_id = :id order by l.line_no';
      q.totals := 'select h.selected_total "Selected Total" from pur_qcs_headers h where h.qcs_id = :id';
      q.extra_title := 'All quotations compared';
      q.extra := 'select v.pr_line_no "Line", v.item_code "Item", v.supplier_name "Supplier", v.quote_no "Quotation", v.rate "Rate",
        v.discount_pct "Disc. %", v.tax_pct "Tax %", v.base_net_amount "Net Amount", v.delivery_days "Delivery (days)", v.price_rank "Rank"
        from pur_quote_compare_v v where v.pr_id = (select pr_id from pur_qcs_headers where qcs_id = :id) order by v.pr_line_no, v.price_rank';
    when 'PO' then
      q.title := 'Purchase Order'; q.page_no := 17; q.party := 'SUPPLIER'; q.land := true;
      q.head := 'select h.po_no, h.po_date, h.status, h.branch_id, h.created_by, h.approved_by, h.supplier_id, null, h.currency_code,
        (select pr_no from pur_pr_headers p where p.pr_id = h.pr_id) "Requisition", h.supplier_ref "Supplier Ref.", h.currency_code "Currency",
        h.exch_rate "Exchange Rate", (select term_name from erp_payment_terms t where t.term_id = h.term_id) "Payment Terms",
        h.delivery_date "Delivery Date", (select wh_name from erp_warehouses w where w.warehouse_id = h.warehouse_id) "Deliver To",
        h.delivery_terms "Delivery Terms", h.remarks "Remarks" from pur_po_headers h where h.po_id = :id and h.company_id = :co';
      q.lines := 'select l.line_no "#", ' || c_item || 'l.uom_code "Unit", l.qty "Quantity", l.rate "Rate", l.discount_pct "Disc. %",
        l.tax_pct "Tax %", l.tax_amount "Tax Amount", l.net_amount "Net Amount"
        from pur_po_lines l join erp_items i on i.item_id = l.item_id where l.po_id = :id order by l.line_no';
      q.totals := 'select h.gross_amount "Gross", h.discount_amount "Discount", h.tax_amount "Sales Tax", h.net_amount "Net Total"
        from pur_po_headers h where h.po_id = :id';
    when 'IGP' then
      q.title := 'Inward Gate Pass'; q.page_no := 19; q.party := 'SUPPLIER';
      q.head := 'select h.igp_no, h.igp_date, h.status, h.branch_id, h.created_by, h.posted_by, h.supplier_id, null, null,
        (select po_no from pur_po_headers p where p.po_id = h.po_id) "Purchase Order",
        (select wh_name from erp_warehouses w where w.warehouse_id = h.warehouse_id) "Warehouse", h.supplier_dc_no "Delivery Challan",
        h.supplier_dc_date "Challan Date", h.vehicle_no "Vehicle No.", h.driver_name "Driver", h.transporter "Transporter",
        h.bilty_no "Bilty No.", h.remarks "Remarks" from pur_igp_headers h where h.igp_id = :id and h.company_id = :co';
      q.lines := 'select l.line_no "#", i.item_code "Item", i.item_name "Description", p.uom_code "Unit", p.qty "PO Qty", l.qty "Qty Arrived",
        l.remarks "Remarks" from pur_igp_lines l join pur_po_lines p on p.po_line_id = l.po_line_id
        join erp_items i on i.item_id = l.item_id where l.igp_id = :id order by l.line_no';
      q.signs := 'Prepared By,Checked By,Approved By,Gate Keeper';
    when 'IRN' then
      q.title := 'Inspection Report'; q.page_no := 21; q.party := 'SUPPLIER';
      q.head := 'select h.irn_no, h.irn_date, h.status, h.branch_id, h.created_by, h.posted_by, h.supplier_id, null, null,
        (select igp_no from pur_igp_headers g where g.igp_id = h.igp_id) "Gate Pass",
        (select po_no from pur_po_headers p where p.po_id = h.po_id) "Purchase Order", h.inspected_by "Inspected By", h.remarks "Remarks"
        from pur_irn_headers h where h.irn_id = :id and h.company_id = :co';
      q.lines := 'select l.line_no "#", i.item_code "Item", i.item_name "Description", l.inspected_qty "Inspected", l.accepted_qty "Accepted",
        l.rejected_qty "Rejected", l.rejection_reason "Rejection Reason"
        from pur_irn_lines l join erp_items i on i.item_id = l.item_id where l.irn_id = :id order by l.line_no';
    when 'GRN' then
      q.title := 'Goods Received Note'; q.page_no := 23; q.party := 'SUPPLIER';
      q.head := 'select h.grn_no, h.grn_date, h.status, h.branch_id, h.created_by, h.posted_by, h.supplier_id, null, ' || c_cur || ',
        (select po_no from pur_po_headers p where p.po_id = h.po_id) "Purchase Order",
        (select igp_no from pur_igp_headers g where g.igp_id = h.igp_id) "Gate Pass",
        (select irn_no from pur_irn_headers n where n.irn_id = h.irn_id) "Inspection",
        (select wh_name from erp_warehouses w where w.warehouse_id = h.warehouse_id) "Warehouse", h.remarks "Remarks"
        from pur_grn_headers h where h.grn_id = :id and h.company_id = :co';
      q.lines := 'select l.line_no "#", i.item_code "Item", i.item_name "Description", i.uom_code "Unit", l.qty "Quantity",
        l.unit_cost "Unit Cost", l.line_value "Value"
        from pur_grn_lines l join erp_items i on i.item_id = l.item_id where l.grn_id = :id order by l.line_no';
      q.totals := 'select h.total_value "Total Value" from pur_grn_headers h where h.grn_id = :id';
    when 'PINV' then
      q.title := 'Purchase Invoice'; q.page_no := 25; q.party := 'SUPPLIER'; q.land := true;
      q.head := 'select h.inv_no, h.inv_date, h.status, h.branch_id, h.created_by, h.posted_by, h.supplier_id, null, ' || c_cur || ',
        h.supplier_inv_no "Supplier Invoice", h.supplier_inv_date "Supplier Invoice Date",
        (select po_no from pur_po_headers p where p.po_id = h.po_id) "Purchase Order", h.currency_code "Currency", h.exch_rate "Exchange Rate",
        (select term_name from erp_payment_terms t where t.term_id = h.term_id) "Payment Terms", h.due_date "Due Date",
        h.landed_total "Landed Cost", h.paid_amount "Paid Amount", h.returned_amount "Returned Amount", h.remarks "Remarks"
        from pur_inv_headers h where h.inv_id = :id and h.company_id = :co';
      q.lines := 'select l.line_no "#", i.item_code "Item", i.item_name "Description", l.qty "Quantity", l.rate "Rate", l.discount_pct "Disc. %",
        l.tax_pct "Tax %", l.tax_amount "Tax Amount", l.net_amount "Net Amount", l.landed_unit_cost "Landed Unit Cost",
        l.landed_value "Landed Value" from pur_inv_lines l join erp_items i on i.item_id = l.item_id where l.inv_id = :id order by l.line_no';
      q.totals := 'select h.goods_amount "Goods Amount", h.tax_amount "Sales Tax", h.supplier_charges "Supplier Charges",
        h.net_payable "Net Payable" from pur_inv_headers h where h.inv_id = :id';
      q.extra_title := 'Charges';
      q.extra := 'select c.line_no "#", initcap(c.charge_type) "Type", c.party_name "Party", c.charge_amount "Amount", c.remarks "Remarks"
        from pur_inv_charges c where c.inv_id = :id order by c.line_no';
    when 'PAY' then
      q.title := 'Supplier Payment Voucher'; q.page_no := 27; q.party := 'SUPPLIER';
      q.head := 'select h.pay_no, h.pay_date, h.status, h.branch_id, h.created_by, h.approved_by, h.supplier_id, null, h.currency_code,
        (select account_title from erp_bank_accounts b where b.bank_account_id = h.bank_account_id) "Paid From",
        (select bank_name from erp_bank_accounts b where b.bank_account_id = h.bank_account_id) "Bank",
        initcap(replace(h.pay_mode, ''_'', '' '')) "Mode", h.cheque_no "Cheque No.", h.cheque_date "Cheque Date",
        h.currency_code "Currency", h.exch_rate "Exchange Rate", h.remarks "Remarks"
        from pur_payments h where h.pay_id = :id and h.company_id = :co';
      q.lines := 'select a.line_no "#", i.inv_no "Invoice", i.supplier_inv_no "Supplier Invoice", i.inv_date "Invoice Date",
        i.net_payable "Invoice Amount", a.alloc_amount "Amount Settled"
        from pur_payment_allocs a join pur_inv_headers i on i.inv_id = a.inv_id where a.pay_id = :id order by a.line_no';
      q.totals := 'select h.amount "Payment Amount", h.wht_amount "Withholding Tax", h.bank_amount "Net Paid"
        from pur_payments h where h.pay_id = :id';
      q.signs := 'Prepared By,Checked By,Approved By,Received By';
    when 'PRTN' then
      q.title := 'Purchase Return'; q.page_no := 29; q.party := 'SUPPLIER';
      q.head := 'select h.ret_no, h.ret_date, h.status, h.branch_id, h.created_by, h.posted_by, h.supplier_id, null, ' || c_cur || ',
        initcap(replace(h.return_type, ''_'', '' '')) "Return Type", (select po_no from pur_po_headers p where p.po_id = h.po_id) "Purchase Order",
        (select wh_name from erp_warehouses w where w.warehouse_id = h.warehouse_id) "Warehouse", h.vehicle_no "Vehicle No.",
        h.reason "Remarks" from pur_returns h where h.ret_id = :id and h.company_id = :co';
      q.lines := 'select l.line_no "#", i.item_code "Item", i.item_name "Description", i.uom_code "Unit", l.qty "Quantity",
        l.unit_cost "Unit Cost", l.line_value "Value", l.tax_amount "Tax Amount", l.reason "Reason"
        from pur_return_lines l join erp_items i on i.item_id = l.item_id where l.ret_id = :id order by l.line_no';
      q.totals := 'select h.tax_amount "Tax", h.total_value "Return Value" from pur_returns h where h.ret_id = :id';
      q.signs := 'Prepared By,Checked By,Approved By,Received By';
    when 'INQ' then
      q.title := 'Customer Inquiry'; q.page_no := 121; q.party := 'CUSTOMER';
      q.head := 'select h.inquiry_no, h.inquiry_date, h.status, h.branch_id, h.created_by, null, h.customer_id, null, null,
        case when h.customer_id is null then h.prospect_name end "Prospect", h.contact_name "Contact", h.contact_phone "Phone",
        h.contact_email "Email", h.source "Source", h.required_date "Required By", h.remarks "Remarks"
        from sm_sales_inquiry_mast h where h.inquiry_id = :id and h.company_id = :co';
      q.lines := 'select l.line_no "#", ' || c_item || 'l.uom_code "Unit", l.qty "Quantity", l.target_rate "Target Rate", l.remarks "Remarks"
        from sm_sales_inquiry_det l join erp_items i on i.item_id = l.item_id where l.inquiry_id = :id order by l.line_no';
    when 'SQ' then
      q.title := 'Sales Quotation'; q.page_no := 123; q.party := 'CUSTOMER'; q.land := true;
      q.head := 'select h.quotation_no || case when h.revision_no > 0 then '' Rev. '' || h.revision_no end, h.quotation_date, h.status,
        h.branch_id, h.created_by, h.approved_by, h.customer_id, null, h.currency_code, h.attention "Attention", h.valid_until "Valid Until",
        (select term_name from erp_payment_terms t where t.term_id = h.term_id) "Payment Terms",
        (select term_name from sm_delivery_terms t where t.delivery_term_id = h.delivery_term_id) "Delivery Terms",
        (select method_name from sm_shipping_methods m where m.shipping_method_id = h.shipping_method_id) "Shipping",
        h.delivery_days "Delivery (days)", h.terms_text "Remarks" from sm_sales_quotation_mast h where h.quotation_id = :id and h.company_id = :co';
      q.lines := 'select l.line_no "#", ' || c_item || 'l.qty "Quantity", l.uom_code "Unit", l.rate "Rate", l.disc_pct "Disc. %",
        l.tax_pct + l.further_pct "Tax %", l.total_amount "Amount"
        from sm_sales_quotation_det l join erp_items i on i.item_id = l.item_id where l.quotation_id = :id order by l.line_no';
      q.totals := 'select h.gross_amount "Gross Amount", h.line_disc_amount + h.order_disc_amount "Discount", h.net_amount "Amount Before Tax",
        h.tax_amount "Sales Tax", h.further_tax_amount "Further Tax", h.total_amount "Total" from sm_sales_quotation_mast h where h.quotation_id = :id';
    when 'SO' then
      q.title := 'Sales Order'; q.page_no := 125; q.party := 'CUSTOMER'; q.land := true;
      q.head := 'select h.order_no, h.order_date, h.status, h.branch_id, h.created_by, h.approved_by, h.customer_id, h.shipping_address_id,
        h.currency_code, h.customer_po_no "Customer PO", h.customer_po_date "Customer PO Date", h.delivery_date "Delivery Date",
        (select wh_name from erp_warehouses w where w.warehouse_id = h.warehouse_id) "Warehouse",
        (select term_name from erp_payment_terms t where t.term_id = h.term_id) "Payment Terms",
        (select term_name from sm_delivery_terms t where t.delivery_term_id = h.delivery_term_id) "Delivery Terms",
        (select method_name from sm_shipping_methods m where m.shipping_method_id = h.shipping_method_id) "Shipping", h.remarks "Remarks"
        from sm_sales_order_mast h where h.order_id = :id and h.company_id = :co';
      q.lines := 'select l.line_no "#", ' || c_item || 'l.qty "Quantity", l.uom_code "Unit", l.rate "Rate", l.disc_pct "Disc. %",
        l.tax_pct + l.further_pct "Tax %", l.total_amount "Amount"
        from sm_sales_order_det l join erp_items i on i.item_id = l.item_id where l.order_id = :id order by l.line_no';
      q.totals := 'select h.gross_amount "Gross Amount", h.line_disc_amount + h.order_disc_amount "Discount", h.net_amount "Amount Before Tax",
        h.tax_amount "Sales Tax", h.further_tax_amount "Further Tax", h.total_amount "Total" from sm_sales_order_mast h where h.order_id = :id';
    when 'SDC' then
      q.title := 'Delivery Challan'; q.page_no := 131; q.party := 'CUSTOMER';
      q.head := 'select h.challan_no, h.challan_date, h.status, h.branch_id, h.created_by, h.posted_by, h.customer_id, h.shipping_address_id, null,
        (select order_no from sm_sales_order_mast o where o.order_id = h.order_id) "Sales Order",
        (select wh_name from erp_warehouses w where w.warehouse_id = h.warehouse_id) "Warehouse",
        (select gatepass_no || nvl2(vehicle_no, '', vehicle '' || vehicle_no, null) from sm_outward_gate_pass_mast g
          where g.gatepass_id = h.gatepass_id) "Gate Pass", h.remarks "Remarks"
        from sm_delivery_challan_mast h where h.challan_id = :id and h.company_id = :co';
      q.lines := 'select l.line_no "#", ' || c_item || 'l.qty "Quantity", l.uom_code "Unit", l.remarks "Remarks"
        from sm_delivery_challan_det l join erp_items i on i.item_id = l.item_id where l.challan_id = :id order by l.line_no';
      q.signs := 'Prepared By,Checked By,Approved By,Received By (name and stamp)';
    when 'SOGP' then
      q.title := 'Outward Gate Pass'; q.page_no := 133; q.land := true;
      q.head := 'select h.gatepass_no, h.gatepass_date, h.status, h.branch_id, h.created_by, h.posted_by, null, null, null,
        (select transporter_name from sm_transporters t where t.transporter_id = h.transporter_id) "Transporter",
        h.vehicle_no "Vehicle No.", h.driver_name "Driver", h.driver_phone "Driver Phone", h.bilty_no "Bilty No.", h.remarks "Remarks"
        from sm_outward_gate_pass_mast h where h.gatepass_id = :id and h.company_id = :co';
      q.lines := 'select row_number() over (order by g.line_no, l.line_no) "#", c.challan_no "Challan", k.customer_name "Customer",
        i.item_code "Item", nvl(l.description, i.item_name) "Description", l.qty "Quantity", l.uom_code "Unit",
        case when row_number() over (partition by g.gatepass_det_id order by l.line_no) = 1 then g.packages end "Packages"
        from sm_outward_gate_pass_det g join sm_delivery_challan_mast c on c.challan_id = g.challan_id
        join sm_customers k on k.customer_id = c.customer_id join sm_delivery_challan_det l on l.challan_id = c.challan_id
        join erp_items i on i.item_id = l.item_id where g.gatepass_id = :id order by g.line_no, l.line_no';
      q.signs := 'Prepared By,Gate Keeper,Approved By,Driver';
    when 'BOM' then
      q.title := 'Bill of Materials'; q.page_no := 141;
      q.head := 'select h.bom_no, h.bom_date, h.status, h.branch_id, h.created_by, null, null, null, null,
        (select item_code || '' - '' || item_name from erp_items i where i.item_id = h.item_id) "Finished Product",
        h.output_qty "Quantity per Batch", h.labour_cost "Labour Cost", h.overhead_cost "Overhead Cost",
        h.description "Description", h.remarks "Remarks" from pm_bom h where h.bom_id = :id and h.company_id = :co';
      q.lines := 'select l.line_no "#", i.item_code "Item", i.item_name "Component", i.uom_code "Unit", l.qty "Quantity",
        l.scrap_pct "Scrap %", l.remarks "Remarks" from pm_bom_line l join erp_items i on i.item_id = l.item_id
        where l.bom_id = :id order by l.line_no';
    when 'PRD' then
      q.title := 'Production Order'; q.page_no := 143;
      q.head := 'select h.order_no, h.order_date, h.status, h.branch_id, h.created_by, h.released_by, null, null, null,
        (select item_code || '' - '' || item_name from erp_items i where i.item_id = h.item_id) "Product",
        (select bom_no from pm_bom b where b.bom_id = h.bom_id) "Bill of Materials", h.qty_planned "Planned Quantity",
        h.qty_produced "Produced", h.due_date "Due Date",
        (select wh_name from erp_warehouses w where w.warehouse_id = h.rm_warehouse_id) "Material Warehouse",
        (select wh_name from erp_warehouses w where w.warehouse_id = h.fg_warehouse_id) "Finished Goods Warehouse",
        h.remarks "Remarks" from pm_order h where h.order_id = :id and h.company_id = :co';
      q.lines := 'select l.line_no "#", i.item_code "Item", i.item_name "Material", i.uom_code "Unit", l.required_qty "Required",
        l.issued_qty "Issued", l.remarks "Remarks" from pm_order_material l join erp_items i on i.item_id = l.item_id
        where l.order_id = :id order by l.line_no';
      q.signs := 'Prepared By,Checked By,Approved By,Production Supervisor';
    when 'PMI' then
      q.title := 'Material Issue Note'; q.page_no := 145;
      q.head := 'select h.txn_no, h.txn_date, h.status, h.branch_id, h.created_by, h.posted_by, null, null,
        (select base_currency from erp_companies c where c.company_id = h.company_id),
        (select order_no from pm_order o where o.order_id = h.order_id) "Production Order",
        (select wh_name from erp_warehouses w where w.warehouse_id = h.warehouse_id) "From Warehouse", h.remarks "Remarks"
        from pm_txn h where h.txn_id = :id and h.company_id = :co and h.txn_type = ''ISSUE''';
      q.lines := 'select l.line_no "#", i.item_code "Item", i.item_name "Material", i.uom_code "Unit", l.qty "Quantity", l.cost "Cost"
        from pm_txn_line l join erp_items i on i.item_id = l.item_id where l.txn_id = :id order by l.line_no';
      q.totals := 'select h.material_cost "Total Cost" from pm_txn h where h.txn_id = :id';
      q.signs := 'Prepared By,Issued By,Approved By,Received By';
    when 'PFG' then
      q.title := 'Finished Goods Receipt'; q.page_no := 147;
      q.head := 'select h.txn_no, h.txn_date, h.status, h.branch_id, h.created_by, h.posted_by, null, null,
        (select base_currency from erp_companies c where c.company_id = h.company_id),
        (select order_no from pm_order o where o.order_id = h.order_id) "Production Order",
        (select wh_name from erp_warehouses w where w.warehouse_id = h.warehouse_id) "Into Warehouse", h.remarks "Remarks"
        from pm_txn h where h.txn_id = :id and h.company_id = :co and h.txn_type = ''OUTPUT''';
      q.lines := 'select 1 "#", i.item_code "Item", i.item_name "Product", i.uom_code "Unit", h.qty "Quantity"
        from pm_txn h join pm_order o on o.order_id = h.order_id join erp_items i on i.item_id = o.item_id where h.txn_id = :id';
      q.totals := 'select h.material_cost "Material Cost", h.labour_cost "Labour Cost", h.overhead_cost "Overhead Cost",
        h.total_cost "Total Cost" from pm_txn h where h.txn_id = :id';
      q.signs := 'Prepared By,Checked By,Approved By,Store Keeper';
    when 'PSL' then
      q.title := 'Salary Slip'; q.page_no := 167;
      q.head := 'select r.run_no || ''/'' || e.emp_code, last_day(r.pay_month), r.status, r.branch_id, r.created_by, r.approved_by,
        null, null, (select base_currency from erp_companies c where c.company_id = r.company_id), e.full_name "Employee",
        e.emp_code "Employee Code", (select dept_name from erp_departments d where d.dept_id = e.dept_id) "Department",
        (select name from hr_setup g where g.setup_id = e.designation_id) "Designation", to_char(r.pay_month, ''FMMonth YYYY'') "Month",
        s.paid_days "Paid Days", s.month_days "Month Days", e.bank_name "Bank", e.bank_account "Account No."
        from hr_payslip s join hr_payrun r on r.payrun_id = s.payrun_id join hr_employee e on e.employee_id = s.employee_id
        where s.payslip_id = :id and r.company_id = :co';
      q.lines := 'select case j.kind when ''E'' then ''Earning'' else ''Deduction'' end "Type", j.name "Description", j.amt "Amount"
        from hr_payslip p, json_table(p.pay_lines, ''$[*]'' columns (ord for ordinality, kind varchar2(1) path ''$.k'',
        name varchar2(100) path ''$.n'', amt number path ''$.a'')) j where p.payslip_id = :id order by j.ord';
      q.totals := 'select s.gross "Gross Pay", s.deductions + s.income_tax + s.eobi + s.advance "Total Deductions", s.net_pay "Net Pay"
        from hr_payslip s where s.payslip_id = :id';
      q.signs := 'Prepared By,Checked By,Approved By,Employee';
    when 'PRUN' then
      q.title := 'Salary Sheet'; q.page_no := 167; q.land := true;
      q.head := 'select h.run_no, last_day(h.pay_month), h.status, h.branch_id, h.created_by, h.approved_by, null, null,
        (select base_currency from erp_companies c where c.company_id = h.company_id), to_char(h.pay_month, ''FMMonth YYYY'') "Month",
        h.pay_date "Payment Date", h.remarks "Remarks" from hr_payrun h where h.payrun_id = :id and h.company_id = :co';
      q.lines := 'select e.emp_code "Code", e.full_name "Employee", s.paid_days "Days", s.basic "Basic", s.allowances "Allowances",
        s.overtime "Overtime", s.gross "Gross", s.deductions "Deductions", s.income_tax "Income Tax", s.eobi "EOBI",
        s.advance "Advance", s.net_pay "Net Pay" from hr_payslip s join hr_employee e on e.employee_id = s.employee_id
        where s.payrun_id = :id order by e.emp_code';
      q.totals := 'select sum(s.gross) "Total Gross", sum(s.gross - s.net_pay) "Total Deductions", sum(s.net_pay) "Total Net Pay"
        from hr_payslip s where s.payrun_id = :id';
    when 'ADV' then
      q.title := 'Staff Advance Voucher'; q.page_no := 165;
      q.head := 'select h.advance_no, h.advance_date, h.status, h.branch_id, h.created_by, null, null, null,
        (select base_currency from erp_companies c where c.company_id = h.company_id), e.full_name "Employee",
        e.emp_code "Employee Code", (select account_title from erp_bank_accounts b where b.bank_account_id = h.bank_account_id) "Paid From",
        h.remarks "Remarks" from hr_advance h join hr_employee e on e.employee_id = h.employee_id
        where h.advance_id = :id and h.company_id = :co';
      q.totals := 'select h.installment "Monthly Installment", h.recovered "Recovered", h.amount - h.recovered "Balance",
        h.amount "Advance Amount" from hr_advance h where h.advance_id = :id';
      q.signs := 'Prepared By,Checked By,Approved By,Received By';
    else
      null;
    end case;
    return q;
  end template;

  function not_found return clob is
  begin
    return '<div class="erp-empty">The document was not found in the current company, or you may not open it.</div>';
  end not_found;

  function document (p_doc_type in varchar2, p_id in number, p_company_id in number) return clob is
    q      t_query := template(p_doc_type);
    l_html clob;
    n t_vals; t t_vals; r t_rows;
    h t_vals;
    l_checked varchar2(200);
    l_notes   varchar2(4000);
    l_n    pls_integer := 0;
  begin
    if q.head is null then return not_found; end if;
    run(q.head, p_id, p_company_id, n, t, r);
    if r.count = 0 then return not_found; end if;
    h := r(1);
    open_page(l_html, p_company_id, to_number(replace(h(4), ',')), q.title, h(1), h(2), h(3), q.land);

    put(l_html, '<div class="xp-blocks">');
    if q.party = 'SUPPLIER' then
      for s in (select * from erp_suppliers where supplier_id = to_number(replace(h(7), ',')) and company_id = p_company_id) loop
        put(l_html, '<div class="xp-box"><div class="xp-cap">Supplier</div><b>' || esc(s.supplier_name) || '</b> (' || esc(s.supplier_code) || ')'
          || case when s.contact_person is not null then '<div>Attn: ' || esc(s.contact_person) || '</div>' end
          || case when s.address is not null or s.city is not null then '<div>' || esc(trim(both ',' from s.address || ',' || s.city)) || '</div>' end
          || case when s.phone is not null then '<div>Phone: ' || esc(s.phone) || '</div>' end
          || case when s.email is not null then '<div>' || esc(s.email) || '</div>' end
          || case when s.tax_reg_no is not null then '<div>NTN: ' || esc(s.tax_reg_no) || '</div>' end
          || case when s.sales_tax_no is not null then '<div>STRN: ' || esc(s.sales_tax_no) || '</div>' end || '</div>');
      end loop;
    elsif q.party = 'CUSTOMER' then
      for c in (select customer_id, customer_name, tax_reg_no, sales_tax_no from sm_customers
                 where customer_id = to_number(replace(h(7), ',')) and company_id = p_company_id) loop
        put(l_html, '<div class="xp-box"><div class="xp-cap">Customer</div><b>' || esc(c.customer_name) || '</b>');
        for a in (select address_line, city, country from sm_customer_addresses
                   where customer_id = c.customer_id
                     and (address_id = to_number(replace(h(8), ',')) or (h(8) is null and is_default = 'Y' and address_type = 'BILLING'))
                   fetch first 1 row only) loop
          put(l_html, '<div>' || esc(a.address_line || case when a.city is not null then ', ' || a.city end
                                     || case when a.country is not null then ', ' || a.country end) || '</div>');
        end loop;
        put(l_html, case when c.tax_reg_no is not null then '<div>NTN: ' || esc(c.tax_reg_no) || '</div>' end
          || case when c.sales_tax_no is not null then '<div>STRN: ' || esc(c.sales_tax_no) || '</div>' end || '</div>');
      end loop;
    end if;

    put(l_html, '<div class="xp-box"' || case when q.party is null or h(7) is null then ' style="grid-column:1/-1"' end
      || '><div class="xp-cap">Details</div><div class="xp-meta">');
    for i in 10 .. n.count loop
      if n(i) = 'Remarks' then
        l_notes := h(i);
      elsif h(i) is not null then
        put(l_html, '<div><span>' || esc(n(i)) || '</span>' || esc(h(i)) || '</div>');
      end if;
    end loop;
    put(l_html, '</div></div></div>');

    add_table(l_html, q.lines, p_id, p_company_id);

    if q.totals is not null then
      run(q.totals, p_id, p_company_id, n, t, r);
      if r.count > 0 then
        put(l_html, '<table class="xp-totals">');
        for i in 1 .. n.count loop
          put(l_html, '<tr><td>' || esc(n(i)) || case when i = n.count and h(9) is not null then ' (' || esc(h(9)) || ')' end
            || '</td><td class="xp-num">' || esc(r(1)(i)) || '</td></tr>');
        end loop;
        put(l_html, '</table>');
      end if;
    end if;

    add_table(l_html, q.extra, p_id, p_company_id, q.extra_title);

    if l_notes is not null then
      put(l_html, '<div class="xp-cap">Remarks and terms</div><div class="xp-notes">' || esc(l_notes) || '</div>');
    end if;

    -- checked by: the first level of a multi-level approval
    select max(action_by) keep (dense_rank last order by action_at) into l_checked
      from erp_approval_history_v a
     where a.doc_type = p_doc_type and a.doc_id = p_id and a.level_no = 1 and upper(a.action) like 'APPROV%'
       and exists (select 1 from erp_approval_history_v b
                    where b.doc_type = a.doc_type and b.doc_id = a.doc_id and b.level_no > 1 and upper(b.action) like 'APPROV%');

    put(l_html, '<div class="xp-sign">');
    loop
      l_n := l_n + 1;
      exit when regexp_substr(q.signs, '[^,]+', 1, l_n) is null;
      declare
        l_role varchar2(60) := regexp_substr(q.signs, '[^,]+', 1, l_n);
      begin
        put(l_html, '<div><b>' || esc(lower(case l_role when 'Prepared By' then h(5)
                                                        when 'Checked By' then l_checked
                                                        when 'Approved By' then h(6) end))
          || '</b><span>' || esc(l_role) || '</span></div>');
      end;
    end loop;
    put(l_html, '</div>');
    close_page(l_html);
    return l_html;
  end document;

  -- ---------------------------------------------------------------------------
  -- lists, reports and master data: every data region of the page, with the
  -- user's filters and sorting
  -- ---------------------------------------------------------------------------
  -- one value of a region query as plain text; p_label decides the number format
  function cell (p_ctx in apex_exec.t_context, p_pos in pls_integer, p_type in apex_exec.t_data_type,
                 p_label in varchar2) return varchar2 is
  begin
    if p_type = apex_exec.c_data_type_number then
      return case when p_label is null then to_char(apex_exec.get_number(p_ctx, p_pos))
                  else fmt_num(apex_exec.get_number(p_ctx, p_pos), p_label) end;
    elsif p_type = apex_exec.c_data_type_date then
      return to_char(apex_exec.get_date(p_ctx, p_pos), c_date);
    elsif p_type = apex_exec.c_data_type_timestamp then
      return to_char(apex_exec.get_timestamp(p_ctx, p_pos), c_date || ' HH24:MI');
    elsif p_type = apex_exec.c_data_type_timestamp_tz then
      return to_char(apex_exec.get_timestamp_tz(p_ctx, p_pos), c_date || ' HH24:MI');
    elsif p_type = apex_exec.c_data_type_timestamp_ltz then
      return to_char(apex_exec.get_timestamp_ltz(p_ctx, p_pos), c_date || ' HH24:MI');
    elsif p_type = apex_exec.c_data_type_clob then
      return dbms_lob.substr(apex_exec.get_clob(p_ctx, p_pos), 4000, 1);
    end if;
    return apex_exec.get_varchar2(p_ctx, p_pos);
  end cell;

  -- the display texts of a grid's select list, so ids print as names
  function lov_map (p_type in varchar2, p_source in varchar2) return t_map is
    m     t_map;
    c     apex_exec.t_context;
    l_ret varchar2(4000);
    l_txt varchar2(4000);
    l_n   pls_integer := 0;
    l_row varchar2(4000);
  begin
    if p_type = 'SQL Query' then
      c := apex_exec.open_query_context(p_location => apex_exec.c_location_local_db, p_sql_query => p_source);
      while apex_exec.next_row(c) loop
        l_ret := cell(c, 2, apex_exec.get_column(c, 2).data_type, null);
        if l_ret is not null then
          m(l_ret) := cell(c, 1, apex_exec.get_column(c, 1).data_type, null);
        end if;
      end loop;
      apex_exec.close(c);
    elsif p_type = 'Static Values' then
      l_txt := regexp_replace(p_source, '^STATIC2?:', '');
      loop
        l_n := l_n + 1;
        l_row := regexp_substr(l_txt, '[^,]+', 1, l_n);
        exit when l_row is null;
        if instr(l_row, ';') > 0 then
          m(substr(l_row, instr(l_row, ';') + 1)) := substr(l_row, 1, instr(l_row, ';') - 1);
        end if;
      end loop;
    end if;
    return m;
  exception
    when others then
      apex_exec.close(c);
      return m;       -- an unreadable list leaves the stored values
  end lov_map;

  function report (p_page in number) return clob is
    type t_col is record (name varchar2(255), heading varchar2(4000), lov_type varchar2(100), lov_source varchar2(4000),
                          pos pls_integer, data_type apex_exec.t_data_type);
    type t_cols is table of t_col index by pls_integer;
    type t_maps is table of t_map index by pls_integer;
    l_app   number := nv('APP_ID');
    l_html  clob;
    l_title apex_application_pages.page_name%type;
    l_max   number;
    l_n     pls_integer := 0;

    function columns_of (p_region in number, p_source in varchar2) return t_cols is
      l t_cols;
    begin
      for c in (
        select column_alias name, report_label heading, display_order seq, null lov_type, null lov_source
          from apex_application_page_ir_col
         where p_source = 'Interactive Report' and application_id = l_app and region_id = p_region
           and display_text_as <> 'HIDDEN'
        union all
        select name, heading, display_sequence, lov_type, to_char(substr(lov_source, 1, 4000))
          from apex_appl_page_ig_columns
         where p_source = 'Interactive Grid' and application_id = l_app and region_id = p_region
           and nvl(is_visible, 'Yes') <> 'No' and name not like 'APEX$%'
           and item_type not in ('NATIVE_HIDDEN', 'NATIVE_ROW_ACTION', 'NATIVE_ROW_SELECTOR')
         order by 3) loop
        l(l.count + 1).name := c.name;
        l(l.count).heading := regexp_replace(nvl(c.heading, initcap(replace(c.name, '_', ' '))), '<[^>]*>', ' ');
        l(l.count).lov_type := c.lov_type;
        l(l.count).lov_source := c.lov_source;
      end loop;
      return l;
    end columns_of;

    procedure region (p_region in number, p_name in varchar2, p_source in varchar2, p_show_name in boolean) is
      l_cols t_cols := columns_of(p_region, p_source);
      l_maps t_maps;
      l_ctx  apex_exec.t_context;
      l_text varchar2(4000);
      l_rows pls_integer := 0;
    begin
      if l_cols.count = 0 then return; end if;
      l_ctx := apex_region.open_query_context(p_page_id => p_page, p_region_id => p_region, p_max_rows => 5000);
      for i in 1 .. apex_exec.get_column_count(l_ctx) loop
        for k in 1 .. l_cols.count loop
          if l_cols(k).name = apex_exec.get_column(l_ctx, i).name then
            l_cols(k).pos := i;
            l_cols(k).data_type := apex_exec.get_column(l_ctx, i).data_type;
          end if;
        end loop;
      end loop;
      for k in 1 .. l_cols.count loop
        if l_cols(k).lov_type is not null then
          l_maps(k) := lov_map(l_cols(k).lov_type, l_cols(k).lov_source);
        end if;
      end loop;

      if p_show_name then put(l_html, '<div class="xp-cap">' || esc(p_name) || '</div>'); end if;
      put(l_html, '<div class="xp-scroll"><table class="xp-t"><thead><tr>');
      for k in 1 .. l_cols.count loop
        if l_cols(k).pos is not null then
          put(l_html, '<th' || case when l_cols(k).data_type = apex_exec.c_data_type_number and l_cols(k).lov_type is null
                                    then ' class="xp-num"' end || '>' || esc(l_cols(k).heading) || '</th>');
        end if;
      end loop;
      put(l_html, '</tr></thead><tbody>');
      while apex_exec.next_row(l_ctx) loop
        l_rows := l_rows + 1;
        put(l_html, '<tr>');
        for k in 1 .. l_cols.count loop
          if l_cols(k).pos is not null then
            if l_cols(k).lov_type is not null then
              l_text := cell(l_ctx, l_cols(k).pos, l_cols(k).data_type, null);
              if l_text is not null and l_maps(k).exists(l_text) then l_text := l_maps(k)(l_text); end if;
              put(l_html, '<td>' || esc(l_text) || '</td>');
            else
              l_text := cell(l_ctx, l_cols(k).pos, l_cols(k).data_type, l_cols(k).heading);
              if instr(l_text, '<') > 0 then      -- links and badges print as their text
                l_text := utl_i18n.unescape_reference(regexp_replace(l_text, '<[^>]*>', ''));
              end if;
              put(l_html, '<td' || case when l_cols(k).data_type = apex_exec.c_data_type_number then ' class="xp-num"' end
                          || '>' || esc(l_text) || '</td>');
            end if;
          end if;
        end loop;
        put(l_html, '</tr>');
      end loop;
      apex_exec.close(l_ctx);
      put(l_html, '</tbody></table></div><div class="xp-cap">' || l_rows || case when l_rows = 1 then ' record' else ' records' end
          || case when l_rows = 5000 then ' (first 5000 only)' end || '</div>');
    exception
      when others then
        apex_exec.close(l_ctx);
        raise;
    end region;
  begin
    if not allowed(p_page) then return not_found; end if;
    select page_name into l_title from apex_application_pages where application_id = l_app and page_id = p_page;
    select nvl(max(cnt), 0) into l_max from (
      select count(*) cnt from apex_application_page_ir_col
       where application_id = l_app and page_id = p_page and display_text_as <> 'HIDDEN' group by region_id
      union all
      select count(*) from apex_appl_page_ig_columns
       where application_id = l_app and page_id = p_page and nvl(is_visible, 'Yes') <> 'No'
         and item_type not in ('NATIVE_HIDDEN', 'NATIVE_ROW_ACTION', 'NATIVE_ROW_SELECTOR') group by region_id);

    open_page(l_html, nv('G_COMPANY_ID'), nv('G_BRANCH_ID'), l_title, null, to_char(sysdate, c_date), null, l_max > 7);
    for r in (select region_id, region_name, source_type, count(*) over () regions
                from apex_application_page_regions
               where application_id = l_app and page_id = p_page
                 and source_type in ('Interactive Report', 'Interactive Grid')
               order by display_sequence) loop
      region(r.region_id, r.region_name, r.source_type, r.regions > 1);
    end loop;
    put(l_html, '<div class="xp-sign"><div><b>' || esc(lower(v('APP_USER'))) || '</b><span>Prepared By</span></div>'
        || '<div><b></b><span>Checked By</span></div><div><b></b><span>Approved By</span></div>'
        || '<div><b></b><span>Authorised Signature</span></div></div>');
    close_page(l_html);
    return l_html;
  end report;

  -- ---------------------------------------------------------------------------
  -- logo in the application header and the print buttons
  -- ---------------------------------------------------------------------------
  procedure page_script is
    l_page number := nv('APP_PAGE_ID');
    l_type varchar2(10);
    l_item varchar2(60);
    l_id   varchar2(40);
    l_url  varchar2(4000);
    l_n    number := 0;
    l_list boolean := false;
  begin
    apex_css.add(
      p_css => '.t-Header-logo-link::before{content:"";display:inline-block;flex:none;width:30px;height:30px;margin-right:8px;'
            || 'vertical-align:middle;background:url("data:image/svg+xml,'
            || replace(replace(logo_svg, '"', ''''), '#', '%23') || '") center/contain no-repeat}',
      p_key => 'erp-logo');

    case l_page
      when 11 then l_type := 'PR';    l_item := 'P11_PR_ID';
      when 13 then l_type := 'QUO';   l_item := 'P13_QUOTE_ID';
      when 15 then l_type := 'QCS';   l_item := 'P15_QCS_ID';
      when 17 then l_type := 'PO';    l_item := 'P17_PO_ID';
      when 19 then l_type := 'IGP';   l_item := 'P19_IGP_ID';
      when 21 then l_type := 'IRN';   l_item := 'P21_IRN_ID';
      when 23 then l_type := 'GRN';   l_item := 'P23_GRN_ID';
      when 25 then l_type := 'PINV';  l_item := 'P25_INV_ID';
      when 27 then l_type := 'PAY';   l_item := 'P27_PAY_ID';
      when 29 then l_type := 'PRTN';  l_item := 'P29_RET_ID';
      when 121 then l_type := 'INQ';  l_item := 'P121_INQUIRY_ID';
      when 123 then l_type := 'SQ';   l_item := 'P123_QUOTATION_ID';
      when 125 then l_type := 'SO';   l_item := 'P125_ORDER_ID';
      when 131 then l_type := 'SDC';  l_item := 'P131_CHALLAN_ID';
      when 133 then l_type := 'SOGP'; l_item := 'P133_GATEPASS_ID';
      when 141 then l_type := 'BOM';  l_item := 'P141_BOM_ID';
      when 143 then l_type := 'PRD';  l_item := 'P143_ORDER_ID';
      when 145 then l_type := 'PMI';  l_item := 'P145_TXN_ID';
      when 147 then l_type := 'PFG';  l_item := 'P147_TXN_ID';
      when 165 then l_type := 'ADV';  l_item := 'P165_ADVANCE_ID';
      when 167 then l_type := 'PRUN'; l_item := 'P167_PAYRUN_ID';
      else null;
    end case;

    if l_type is not null then
      l_id := v(l_item);
    elsif l_page not in (129, 161) then   -- an employee record is not a list
      select count(*) into l_n from apex_application_page_regions
       where application_id = nv('APP_ID') and page_id = l_page
         and source_type in ('Interactive Report', 'Interactive Grid');
      if l_n > 0 then
        l_type := 'RPT'; l_id := l_page; l_list := true;
      end if;
    end if;

    if l_type is not null and l_id is not null then
      l_url := apex_page.get_url(p_page => 129, p_clear_cache => '129', p_items => 'P129_DOC_TYPE,P129_DOC_ID',
                                 p_values => l_type || ',' || l_id);
    end if;

    apex_javascript.add_onload_code(
      p_code => 'var erpUrl=' || case when l_url is null then 'null' else apex_escape.js_literal(l_url) end || ',$=apex.jQuery;'
             || '$(document).off("click",".js-erp-print").on("click",".js-erp-print",function(e){e.preventDefault();'
             || 'if(erpUrl){apex.navigation.redirect(erpUrl);}else{window.print();}});'
             || case when l_url is not null and (l_list or l_page = 121) then
                  'var b=''<button type="button" class="t-Button t-Button--icon t-Button--iconLeft js-erp-print">'
                  || '<span class="t-Icon t-Icon--left fa fa-print" aria-hidden="true"></span><span class="t-Button-label">Print</span></button>'';'
                  || case when l_list then
                       'if(!$(".erp-listprint").length){$(".t-Body-contentInner").first().prepend(''<div class="erp-listprint" style="text-align:right;margin:0 0 8px">''+b+''</div>'');}'
                     else 'if(!$(".js-erp-print").length){$(".erp-banner-side").first().append(b);}' end
                end,
      p_key  => 'erp-print');
  end page_script;

  function render (p_doc_type in varchar2, p_id in number) return clob is
    q t_query;
  begin
    if p_doc_type = 'RPT' then
      return report(p_id);
    end if;
    q := template(p_doc_type);
    if q.head is null or not allowed(q.page_no) then
      return not_found;
    end if;
    return document(p_doc_type, p_id, nv('G_COMPANY_ID'));
  end render;
end erp_print;
/
