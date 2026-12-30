-- =============================================================================
-- Purchase ERP - 10: database support for the APEX application
--   * line-default triggers (UOM, tax %, last purchase rate) for rows keyed in
--     on screens; rows written by the PL/SQL packages are left untouched
--   * ERP_APP: session context (company / branch), status badges, document
--     links and the dashboard KPI tiles
--   * ERP_UI: the enterprise theme, document banners and list summary cards
-- Run after scripts 01-08. Every statement ends with a line holding "/".
-- =============================================================================

create or replace trigger pur_prl_defaults
before insert or update of item_id on pur_pr_lines for each row
begin
  if not erp_util.in_api then
    if :new.uom_code is null or (updating and :new.item_id <> :old.item_id) then
      select uom_code into :new.uom_code from erp_items where item_id = :new.item_id;
    end if;
    if inserting and nvl(:new.est_rate, 0) = 0 then
      select nvl(last_purchase_rate, 0) into :new.est_rate from erp_items where item_id = :new.item_id;
    end if;
  end if;
end;
/

create or replace trigger pur_ql_defaults
before insert or update of item_id, tax_id on pur_quotation_lines for each row
begin
  if not erp_util.in_api then
    if :new.uom_code is null or (updating('ITEM_ID') and :new.item_id <> :old.item_id) then
      select uom_code into :new.uom_code from erp_items where item_id = :new.item_id;
    end if;
    if :new.tax_id is not null and (inserting or :new.tax_id <> nvl(:old.tax_id, -1)) then
      select rate_pct into :new.tax_pct from erp_taxes where tax_id = :new.tax_id;
    elsif :new.tax_id is null then
      :new.tax_pct := 0;
    end if;
  end if;
end;
/

create or replace trigger pur_pol_defaults
before insert or update of item_id, tax_id on pur_po_lines for each row
begin
  if not erp_util.in_api then
    if :new.uom_code is null or (updating('ITEM_ID') and :new.item_id <> :old.item_id) then
      select uom_code into :new.uom_code from erp_items where item_id = :new.item_id;
    end if;
    if inserting and :new.tax_id is null then
      select default_tax_id into :new.tax_id from erp_items where item_id = :new.item_id;
    end if;
    if inserting and nvl(:new.rate, 0) = 0 then
      select nvl(last_purchase_rate, 0) into :new.rate from erp_items where item_id = :new.item_id;
    end if;
    if :new.tax_id is not null and (inserting or :new.tax_id <> nvl(:old.tax_id, -1)) then
      select rate_pct into :new.tax_pct from erp_taxes where tax_id = :new.tax_id;
    elsif :new.tax_id is null then
      :new.tax_pct := 0;
    end if;
  end if;
end;
/

create or replace trigger pur_invl_defaults
before update of tax_id on pur_inv_lines for each row
begin
  if not erp_util.in_api then
    if :new.tax_id is not null and :new.tax_id <> nvl(:old.tax_id, -1) then
      select rate_pct into :new.tax_pct from erp_taxes where tax_id = :new.tax_id;
    elsif :new.tax_id is null then
      :new.tax_pct := 0;
    end if;
  end if;
end;
/

create or replace package erp_app as
  -- sets the application items G_COMPANY_ID, G_BRANCH_ID, G_COMPANY_NAME, G_BRANCH_NAME
  procedure load_context;
  procedure switch_context (p_company_id in number, p_branch_id in number);
  function  has_access_yn (p_company_id in number) return varchar2;
  function  badge (p_status in varchar2) return varchar2;
  function  doc_page (p_doc_type in varchar2) return number;
  function  doc_url (p_doc_type in varchar2, p_doc_id in number) return varchar2;
  function  dashboard_html (p_company_id in number) return clob;
  function  default_warehouse (p_company_id in number, p_branch_id in number) return number;
end erp_app;
/

create or replace package body erp_app as

  procedure put_context (p_company_id in number, p_branch_id in number) is
  begin
    apex_util.set_session_state('G_COMPANY_ID', p_company_id);
    apex_util.set_session_state('G_BRANCH_ID', p_branch_id);
    apex_util.set_session_state('G_COMPANY_NAME', null);
    apex_util.set_session_state('G_BRANCH_NAME', null);
    for r in (select c.company_code || ' - ' || c.company_name company_name, b.branch_name
                from erp_companies c join erp_branches b on b.company_id = c.company_id
               where c.company_id = p_company_id and b.branch_id = p_branch_id) loop
      apex_util.set_session_state('G_COMPANY_NAME', r.company_name);
      apex_util.set_session_state('G_BRANCH_NAME', r.branch_name);
    end loop;
  end put_context;

  procedure load_context is
    l_user varchar2(100) := erp_util.app_user;
    l_co   number;
    l_br   number;
  begin
    begin
      select company_id, branch_id into l_co, l_br from erp_user_context where user_name = l_user;
    exception
      when no_data_found then
        -- first company the user holds an active role in
        select company_id, branch_id into l_co, l_br
          from (select r.company_id,
                       coalesce(r.branch_id, (select min(b.branch_id) from erp_branches b
                                               where b.company_id = r.company_id and b.is_active = 'Y')) branch_id
                  from erp_user_roles r
                 where upper(r.user_name) = l_user and r.is_active = 'Y'
                 order by r.company_id, r.branch_id nulls last)
         where rownum = 1 and branch_id is not null;
        erp_setup.set_context(l_user, l_co, l_br);
    end;
    put_context(l_co, l_br);
  exception
    when no_data_found then
      null;   -- no role yet: the pages show an empty company
  end load_context;

  function has_access_yn (p_company_id in number) return varchar2 is
    l_count number;
  begin
    select count(*) into l_count
      from erp_user_roles
     where upper(user_name) = erp_util.app_user and company_id = p_company_id and is_active = 'Y';
    return case when l_count > 0 then 'Y' else 'N' end;
  end has_access_yn;

  procedure switch_context (p_company_id in number, p_branch_id in number) is
  begin
    erp_util.assert(has_access_yn(p_company_id) = 'Y', 'You hold no role in that company.');
    erp_setup.set_context(erp_util.app_user, p_company_id, p_branch_id);
    put_context(p_company_id, p_branch_id);
  end switch_context;

  function badge (p_status in varchar2) return varchar2 is
  begin
    if p_status is null then
      return null;
    end if;
    return '<span class="erp-badge erp-' || apex_escape.html_attribute(p_status) || '">'
        || apex_escape.html(initcap(replace(p_status, '_', ' '))) || '</span>';
  end badge;

  function doc_page (p_doc_type in varchar2) return number is
  begin
    return case p_doc_type
             when 'PR'   then 11 when 'QUO' then 13 when 'QCS'  then 15 when 'PO'   then 17
             when 'IGP'  then 19 when 'IRN' then 21 when 'GRN'  then 23 when 'PINV' then 25
             when 'PAY'  then 27 when 'PRTN' then 29
             -- sales: discount and credit approvals belong to the sales order page
             when 'SINQ' then 121 when 'SQ'  then 123 when 'SO'   then 125 when 'SDISC' then 125
             when 'SCRED' then 125
             -- delivery challan, its reversal voucher and the gate pass
             when 'SDC' then 131 when 'SREV' then 131 when 'SOGP' then 133
           end;
  end doc_page;

  function doc_url (p_doc_type in varchar2, p_doc_id in number) return varchar2 is
    l_page number := doc_page(p_doc_type);
    l_item varchar2(30);
    l_id   number := p_doc_id;
  begin
    if l_page is null or p_doc_id is null then
      return null;
    end if;
    l_item := 'P' || l_page || '_' ||
              case p_doc_type
                when 'PR' then 'PR_ID' when 'QUO' then 'QUOTE_ID' when 'QCS' then 'QCS_ID' when 'PO' then 'PO_ID'
                when 'IGP' then 'IGP_ID' when 'IRN' then 'IRN_ID' when 'GRN' then 'GRN_ID' when 'PINV' then 'INV_ID'
                when 'PAY' then 'PAY_ID' when 'PRTN' then 'RET_ID' when 'SINQ' then 'INQUIRY_ID'
                when 'SQ' then 'QUOTATION_ID' when 'SO' then 'ORDER_ID' when 'SDISC' then 'ORDER_ID'
                when 'SCRED' then 'ORDER_ID' when 'SDC' then 'CHALLAN_ID' when 'SREV' then 'CHALLAN_ID'
                when 'SOGP' then 'GATEPASS_ID'
              end;
    -- stock and ledger entries of a delivery carry the posting (or reversed voucher) id
    if p_doc_type = 'SDC' then
      select max(challan_id) into l_id from sm_delivery_posting where posting_id = p_doc_id;
    elsif p_doc_type = 'SREV' then
      select max(challan_id) into l_id from sm_delivery_posting where voucher_id = p_doc_id;
    end if;
    if l_id is null then
      return null;
    end if;
    return apex_page.get_url(p_page => l_page, p_clear_cache => to_char(l_page),
                             p_items => l_item, p_values => to_char(l_id));
  end doc_url;

  function dashboard_html (p_company_id in number) return clob is
    l_html  clob;
    l_base  varchar2(10);
    l_ytd   number;
    l_grn_n number;
    l_grn_v number;
    -- headline card: big figure, one line of context, opens the matching list
    procedure hero (p_label in varchar2, p_value in varchar2, p_unit in varchar2, p_sub in varchar2,
                    p_icon in varchar2, p_page in number, p_tone in varchar2) is
    begin
      l_html := l_html
        || '<a class="erp-hero-card erp-hero-card--' || p_tone || '" href="' || apex_page.get_url(p_page => p_page) || '">'
        || '<div class="erp-hero-top"><span class="erp-hero-label">' || apex_escape.html(p_label) || '</span>'
        || '<span class="erp-hero-icon fa ' || p_icon || '" aria-hidden="true"></span></div>'
        || '<div class="erp-hero-value">'
        || case when p_unit is not null then '<span class="erp-hero-unit">' || apex_escape.html(p_unit) || '</span>' end
        || apex_escape.html(p_value) || '</div>'
        || '<div class="erp-hero-sub">' || apex_escape.html(p_sub) || '</div></a>';
    end hero;
    procedure tile (p_label in varchar2, p_value in number, p_money in boolean, p_icon in varchar2,
                    p_page in number, p_tone in varchar2) is
    begin
      l_html := l_html
        || '<a class="erp-kpi erp-kpi--' || p_tone || '" href="' || apex_page.get_url(p_page => p_page) || '">'
        || '<span class="erp-kpi-icon fa ' || p_icon || '" aria-hidden="true"></span>'
        || '<span class="erp-kpi-body"><span class="erp-kpi-value">'
        || case when p_money then to_char(nvl(p_value, 0), 'FM999G999G999G990') else to_char(nvl(p_value, 0)) end
        || '</span><span class="erp-kpi-label">' || apex_escape.html(p_label) || '</span></span></a>';
    end tile;
  begin
    for d in (select * from pur_dashboard_v where company_id = p_company_id) loop
      l_base := erp_util.base_currency(p_company_id);
      -- purchases booked this year: posted invoices, the same basis as "Purchases this month"
      select nvl(sum(net_payable), 0) into l_ytd
        from pur_inv_headers
       where company_id = p_company_id and status = 'POSTED' and inv_date >= trunc(sysdate, 'YYYY');
      select count(*), nvl(sum(total_value), 0) into l_grn_n, l_grn_v
        from pur_grn_headers
       where company_id = p_company_id and status = 'POSTED' and grn_date >= trunc(sysdate, 'MM');
      l_html := '<div class="erp-hero">';
      hero('Total Purchases', to_char(l_ytd, 'FM999G999G999G990'), l_base,
           'This year - ' || to_char(d.purchases_mtd, 'FM999G999G999G990') || ' this month', 'fa-line-chart', 48, 'blue');
      hero('Pending Requisitions', to_char(d.prs_pending_approval), null,
           d.prs_open || ' approved, waiting for a PO', 'fa-file-text-o', 10, 'amber');
      hero('Pending Purchase Orders', to_char(d.pos_pending_approval), null,
           d.pos_open || ' open, ' || l_base || ' ' || to_char(d.po_outstanding_value, 'FM999G999G999G990') || ' to receive',
           'fa-shopping-cart', 16, 'violet');
      hero('Goods Received', to_char(l_grn_v, 'FM999G999G999G990'), l_base,
           l_grn_n || ' GRN' || case when l_grn_n <> 1 then 's' end || ' posted this month', 'fa-inbox', 22, 'green');
      l_html := l_html || '</div><div class="erp-section-title">Operations at a glance</div><div class="erp-kpis">';
      tile('Approvals waiting',        d.approvals_pending,    false, 'fa-check-square-o',  2,  'warn');
      tile('PRs pending approval',     d.prs_pending_approval, false, 'fa-file-text-o',     10, 'info');
      tile('Open requisitions',        d.prs_open,             false, 'fa-list-alt',        10, 'info');
      tile('POs pending approval',     d.pos_pending_approval, false, 'fa-shopping-cart',   16, 'warn');
      tile('Open purchase orders',     d.pos_open,             false, 'fa-truck',           16, 'info');
      tile('PO value to receive',      d.po_outstanding_value, true,  'fa-hourglass-half',  45, 'info');
      tile('Overdue PO lines',         d.po_lines_overdue,     false, 'fa-exclamation-triangle', 45, 'danger');
      tile('Gate passes awaiting QC',  d.igps_awaiting_qc,     false, 'fa-search',          18, 'warn');
      tile('Received, not invoiced',   d.grni_value,           true,  'fa-inbox',           46, 'info');
      tile('Supplier payables',        d.payables,             true,  'fa-money',           43, 'ok');
      tile('Payables overdue',         d.payables_overdue,     true,  'fa-clock-o',         44, 'danger');
      tile('Purchases this month',     d.purchases_mtd,        true,  'fa-line-chart',      48, 'ok');
      tile('Stock value',              d.stock_value,          true,  'fa-cubes',           40, 'ok');
      l_html := l_html || '</div>';
    end loop;
    if l_html is null then
      l_html := '<div class="erp-empty">Your login has no ERP role yet. Ask an ERP administrator to grant you a role '
             || '(Administration &gt; Users &amp; Roles).</div>';
    end if;
    return l_html;
  end dashboard_html;

  function default_warehouse (p_company_id in number, p_branch_id in number) return number is
    l_id number;
  begin
    select min(warehouse_id) keep (dense_rank first order by case when branch_id = p_branch_id then 0 else 1 end, warehouse_id)
      into l_id
      from erp_warehouses
     where company_id = p_company_id and is_active = 'Y';
    return l_id;
  end default_warehouse;

end erp_app;
/

-- =============================================================================
-- ERP_UI: look and feel of the application (display only, reads data, never writes)
--   theme_css / add_theme : the enterprise theme over Universal Theme, added to every
--                           page by the application process "ERP theme"
--   doc_banner            : header strip of a document page (number, status, workflow
--                           steps, party, dates, key amounts, print)
--   list_kpis             : summary cards above each document list
-- =============================================================================
create or replace package erp_ui as
  function  theme_css return varchar2;
  procedure add_theme;
  function  doc_banner (p_doc_type in varchar2, p_doc_id in number) return clob;
  function  list_kpis (p_doc_type in varchar2, p_company_id in number) return clob;
  function  money (p_value in number, p_currency in varchar2 default null) return varchar2;
end erp_ui;
/

create or replace package body erp_ui as

  function esc (p_text in varchar2) return varchar2 is
  begin
    return apex_escape.html(p_text);
  end esc;

  function money (p_value in number, p_currency in varchar2 default null) return varchar2 is
  begin
    return case when p_currency is not null then p_currency || ' ' end
        || to_char(nvl(p_value, 0), 'FM999G999G999G999G990D00');
  end money;

  function theme_css return varchar2 is
    l varchar2(32767);
  begin
    -- palette ---------------------------------------------------------------
    l := q'[:root{--erp-primary:#0a5fc2;--erp-primary-600:#084c9c;--erp-primary-50:#eef5fd;--erp-primary-100:#d6e6fa;]'
      || q'[--erp-navy:#0f2a4a;--erp-canvas:#f3f5f9;--erp-border:#e3e8ef;--erp-border-strong:#cdd5e0;]'
      || q'[--erp-text:#1d2939;--erp-muted:#5d6b7e;--erp-label:#344054;]'
      || q'[--erp-ok:#127a3e;--erp-ok-bg:#e4f5ea;--erp-warn:#8f5b00;--erp-warn-bg:#fff3d6;--erp-bad:#b42318;--erp-bad-bg:#fdecea;]'
      || q'[--erp-radius:10px;--erp-shadow:0 1px 2px rgba(16,24,40,.05);--erp-shadow-lg:0 8px 22px rgba(16,24,40,.09);]'
      || q'[--erp-font:"Segoe UI",-apple-system,BlinkMacSystemFont,Roboto,"Helvetica Neue",Arial,sans-serif;]'
      || q'[--ut-palette-primary:var(--erp-primary);--ut-palette-primary-contrast:#fff;--ut-palette-primary-shade:var(--erp-primary-50);]'
      || q'[--ut-palette-success:#12823f;--ut-palette-success-contrast:#fff;--ut-palette-danger:#c4321f;--ut-palette-danger-contrast:#fff;]'
      || q'[--ut-palette-warning:#f0a500;--ut-palette-info:var(--erp-primary);]'
      || q'[--ut-body-background-color:var(--erp-canvas);--ut-body-text-color:var(--erp-text);]'
      || q'[--ut-header-background-color:var(--erp-navy);--ut-header-text-color:#fff;]'
      || q'[--ut-component-border-radius:8px;--ut-region-border-radius:var(--erp-radius);--a-base-font-family:var(--erp-font);]'
      || q'[--a-button-border-radius:6px;--a-field-input-border-radius:6px;--a-field-input-border-color:var(--erp-border-strong);]'
      || q'[--a-field-input-focus-border-color:var(--erp-primary)}]';
    -- page frame ----------------------------------------------------------
    l := l
      || q'[body,.t-PageBody{font-family:var(--erp-font);color:var(--erp-text);background:var(--erp-canvas);-webkit-font-smoothing:antialiased}]'
      || q'[.t-Body,.t-Body-main,.t-Body-content{background:var(--erp-canvas)}]'
      || q'[.t-Header{background:linear-gradient(90deg,#0d2440,#14406f);box-shadow:0 1px 3px rgba(0,0,0,.15)}]'
      || q'[.t-Header-logo,.t-Header-logo-link,.t-Header .t-Button--header,.t-Header .t-Button--header .t-Icon,]'
      || q'[.t-Header .t-NavigationBar .t-Button-label{color:#fff}]'
      || q'[.t-Header-logo-link{font-weight:600;letter-spacing:.2px}]'
      || q'[.t-Body-title{background:#fff;border-bottom:1px solid var(--erp-border);box-shadow:none}]'
      || q'[.t-BreadcrumbRegion-title,.t-BreadcrumbRegion-titleText{font-size:20px;font-weight:650;color:var(--erp-text);letter-spacing:-.01em}]'
      || q'[.t-Breadcrumb-label,.t-Breadcrumb-item a{font-size:12px;color:var(--erp-muted)}]'
      || q'[.t-Body-contentInner{padding-top:16px}]';
    -- regions and cards ---------------------------------------------------
    l := l
      || q'[.t-Region:not(.t-Region--noUI):not(.t-Region--noBorder){border:1px solid var(--erp-border);border-radius:var(--erp-radius);box-shadow:var(--erp-shadow);background:#fff}]'
      || q'[.t-Region-header{background:#fff;border-bottom:1px solid var(--erp-border);border-radius:var(--erp-radius) var(--erp-radius) 0 0}]'
      || q'[.t-Region-title{font-size:15px;font-weight:600;color:var(--erp-text)}]'
      || q'[.t-Region--showIcon .t-Region-headerIcon .t-Icon{color:var(--erp-primary)}]'
      || q'[.t-Region--hideShow>.t-Region-header{cursor:pointer}]'
      || q'[.erp-docform>.t-Region-bodyWrap>.t-Region-body{padding:0}]'
      || q'[.erp-card{margin-bottom:16px}]'
      || q'[.erp-card>.t-Region-header{background:#fafbfd;padding-top:4px;padding-bottom:4px}]'
      || q'[.erp-card>.t-Region-header .t-Region-title{font-size:12px;font-weight:700;text-transform:uppercase;letter-spacing:.06em;color:var(--erp-muted)}]'
      || q'[.erp-card .t-Region-headerIcon .t-Icon{font-size:14px}]';
    -- form fields ---------------------------------------------------------
    l := l
      || q'[.t-Form-label{font-weight:600;color:var(--erp-label)}]'
      || q'[.apex-item-text,.apex-item-select,.apex-item-textarea,.apex-item-number{border-radius:6px}]'
      || q'[.apex-item-text:focus,.apex-item-select:focus,.apex-item-textarea:focus{box-shadow:0 0 0 3px rgba(10,95,194,.16)}]'
      || q'[.t-Form-fieldContainer.is-required .t-Form-inputContainer .apex-item-text,]'
      || q'[.t-Form-fieldContainer.is-required .t-Form-inputContainer .apex-item-select,]'
      || q'[.t-Form-fieldContainer.is-required .t-Form-inputContainer .apex-item-textarea{box-shadow:inset 3px 0 0 var(--erp-primary)}]'
      || q'[.t-Form-fieldContainer.is-required .t-Form-label::after{content:" *";color:var(--erp-bad);font-weight:700}]'
      || q'[.apex-item-display-only{font-weight:600;color:var(--erp-text)}]'
      -- amounts cards: label left, figure right, last figure is the total
      || q'[.erp-totals>.t-Region-bodyWrap>.t-Region-body{padding-top:4px;padding-bottom:8px}]'
      || q'[.erp-totals .t-Form-fieldContainer{display:flex;flex-wrap:wrap;align-items:center;justify-content:space-between;gap:4px 12px;]'
      || q'[padding:9px 2px;margin:0;border-bottom:1px dashed var(--erp-border);min-height:0}]'
      || q'[.erp-totals .t-Form-labelContainer,.erp-totals .t-Form-inputContainer{padding:0;width:auto;flex:1 1 auto;min-height:0}]'
      || q'[.erp-totals .t-Form-label{position:static;transform:none;font-size:13px;font-weight:500;color:var(--erp-muted);padding:0;margin:0;white-space:normal;overflow:visible;text-overflow:clip}]'
      || q'[.erp-totals .t-Form-inputContainer{text-align:right}]'
      || q'[.erp-totals .t-Form-itemWrapper{justify-content:flex-end}]'
      || q'[.erp-totals .apex-item-display-only,.erp-totals .display_only{display:block;text-align:right;padding:0;min-height:0;]'
      || q'[font-size:14px;font-weight:600;font-variant-numeric:tabular-nums;white-space:nowrap;color:var(--erp-text);background:none;border:0}]'
      || q'[.erp-totals .apex-item-text,.erp-totals .apex-item-number,.erp-totals .apex-item-select{text-align:right;max-width:220px;margin-left:auto}]'
      || q'[.erp-totals:not(.erp-figures) .t-Region-body .row:last-child .t-Form-fieldContainer{margin:8px -8px 0;padding:12px 10px;]'
      || q'[border:0;border-radius:8px;background:var(--erp-primary-50)}]'
      || q'[.erp-totals:not(.erp-figures) .t-Region-body .row:last-child .t-Form-label{color:var(--erp-primary-600);font-weight:700;font-size:13px;text-transform:uppercase;letter-spacing:.04em}]'
      || q'[.erp-totals:not(.erp-figures) .t-Region-body .row:last-child .apex-item-display-only{font-size:20px;font-weight:700;color:var(--erp-primary-600)}]';
    -- buttons ---------------------------------------------------------------
    l := l
      || q'[.t-Button:not(.t-Button--header):not(.t-Button--noUI):not(.t-Button--link){border-radius:6px;font-weight:600}]'
      || q'[.t-Button.t-Button--hot:not(.t-Button--simple){background-color:var(--erp-primary);border-color:var(--erp-primary);color:#fff}]'
      || q'[.t-Button.t-Button--hot:not(.t-Button--simple):hover{background-color:var(--erp-primary-600)}]'
      || q'[.t-Button.t-Button--success:not(.t-Button--simple){background-color:#12823f;color:#fff}]'
      || q'[.t-Button.t-Button--success:not(.t-Button--simple):hover{background-color:#0d6a32}]'
      || q'[.t-Button.t-Button--danger:not(.t-Button--simple){background-color:#fff;color:var(--erp-bad);box-shadow:inset 0 0 0 1px #efb3ab}]'
      || q'[.t-Button.t-Button--danger:not(.t-Button--simple):hover{background-color:var(--erp-bad);color:#fff}]'
      || q'[.t-Button--hot .t-Icon,.t-Button--success .t-Icon{color:inherit}]'
      || q'[.a-Toolbar .a-Button--hot{background-color:var(--erp-primary);border-color:var(--erp-primary);color:#fff}]'
      -- action bar of a document page
      || q'[.erp-actionbar{background:#fff;border:1px solid var(--erp-border);border-radius:var(--erp-radius);box-shadow:var(--erp-shadow);margin-bottom:16px}]'
      || q'[.erp-actionbar>.t-Region-bodyWrap>.t-Region-body:empty{display:none}]'
      || q'[.erp-actionbar .t-Region-buttons{display:flex;flex-wrap:wrap;gap:8px;align-items:center;padding:12px 16px;margin:0;]'
      || q'[background:#f8fafc;border-top:1px solid var(--erp-border);border-radius:0 0 var(--erp-radius) var(--erp-radius)}]'
      || q'[.erp-actionbar .t-Region-buttons-left,.erp-actionbar .t-Region-buttons-right{display:flex;flex-wrap:wrap;gap:8px}]'
      || q'[.erp-actionbar .t-Region-buttons-right{margin-left:auto;justify-content:flex-end}]'
      || q'[.erp-actionbar .t-Region-buttons .t-Button{margin:0}]';
    -- status badges -----------------------------------------------------------
    l := l
      || q'[.erp-badge{display:inline-flex;align-items:center;gap:6px;padding:3px 10px;border-radius:999px;font-size:11.5px;font-weight:600;]'
      || q'[line-height:1.5;letter-spacing:.02em;background:#eef1f5;color:#475467;white-space:nowrap;vertical-align:middle}]'
      || q'[.erp-badge::before{content:"";width:6px;height:6px;border-radius:50%;background:currentColor}]'
      || q'[.erp-SUBMITTED,.erp-PENDING,.erp-PARTIAL{background:var(--erp-warn-bg);color:var(--erp-warn)}]'
      || q'[.erp-APPROVED,.erp-POSTED,.erp-RECEIVED,.erp-SELECTED,.erp-ORDERED,.erp-OPEN{background:var(--erp-ok-bg);color:var(--erp-ok)}]'
      || q'[.erp-PO_CREATED{background:var(--erp-primary-50);color:var(--erp-primary-600)}]'
      || q'[.erp-REJECTED,.erp-CANCELLED{background:var(--erp-bad-bg);color:var(--erp-bad)}]'
      || q'[.erp-CLOSED{background:#e9ecf1;color:#344054}]';
    -- summary cards (dashboard tiles and list pages) ---------------------------
    l := l
      || q'[.erp-kpis{display:grid;grid-template-columns:repeat(auto-fill,minmax(210px,1fr));gap:12px;margin:0 0 4px}]'
      || q'[.erp-kpi{display:flex;align-items:center;gap:14px;padding:15px 16px;border-radius:var(--erp-radius);background:#fff;]'
      || q'[border:1px solid var(--erp-border);box-shadow:var(--erp-shadow);color:inherit;text-decoration:none;transition:box-shadow .15s,transform .15s}]'
      || q'[a.erp-kpi:hover{box-shadow:var(--erp-shadow-lg);transform:translateY(-1px);text-decoration:none}]'
      || q'[.erp-kpi-icon{flex:none;width:40px;height:40px;border-radius:10px;display:flex;align-items:center;justify-content:center;]'
      || q'[font-size:17px;background:var(--erp-primary-50);color:var(--erp-primary)}]'
      || q'[.erp-kpi--warn .erp-kpi-icon{background:var(--erp-warn-bg);color:var(--erp-warn)}]'
      || q'[.erp-kpi--danger .erp-kpi-icon{background:var(--erp-bad-bg);color:var(--erp-bad)}]'
      || q'[.erp-kpi--ok .erp-kpi-icon{background:var(--erp-ok-bg);color:var(--erp-ok)}]'
      || q'[.erp-kpi--neutral .erp-kpi-icon{background:#eef1f5;color:#475467}]'
      || q'[.erp-kpi-body{display:flex;flex-direction:column;min-width:0}]'
      || q'[.erp-kpi-value{font-size:22px;font-weight:700;line-height:1.2;font-variant-numeric:tabular-nums;color:var(--erp-text);white-space:nowrap;overflow:hidden;text-overflow:ellipsis}]'
      || q'[.erp-kpi-label{font-size:12px;color:var(--erp-muted);margin-top:2px}]'
      || q'[.erp-kpi-region{margin-bottom:4px}]'
      || q'[.erp-hero{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:16px;margin-bottom:22px}]'
      || q'[.erp-hero-card{position:relative;display:block;padding:18px 20px;border-radius:12px;background:#fff;border:1px solid var(--erp-border);]'
      || q'[box-shadow:var(--erp-shadow);color:var(--erp-text);text-decoration:none;overflow:hidden;transition:box-shadow .15s,transform .15s}]'
      || q'[.erp-hero-card::before{content:"";position:absolute;left:0;top:0;bottom:0;width:4px;background:var(--tone)}]'
      || q'[.erp-hero-card:hover{box-shadow:var(--erp-shadow-lg);transform:translateY(-1px);text-decoration:none;color:var(--erp-text)}]'
      || q'[.erp-hero-top{display:flex;justify-content:space-between;align-items:flex-start;gap:12px}]'
      || q'[.erp-hero-label{font-size:13px;font-weight:600;color:var(--erp-muted)}]'
      || q'[.erp-hero-icon{flex:none;width:42px;height:42px;border-radius:11px;display:flex;align-items:center;justify-content:center;font-size:18px;background:var(--tone-bg);color:var(--tone)}]'
      || q'[.erp-hero-value{font-size:28px;font-weight:700;line-height:1.15;margin-top:6px;font-variant-numeric:tabular-nums;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}]'
      || q'[.erp-hero-unit{font-size:14px;font-weight:600;color:var(--erp-muted);margin-right:4px}]'
      || q'[.erp-hero-sub{font-size:12px;color:var(--erp-muted);margin-top:8px}]'
      || q'[.erp-hero-card--blue{--tone:#0a5fc2;--tone-bg:#eef5fd}.erp-hero-card--amber{--tone:#b26b00;--tone-bg:#fff3d6}]'
      || q'[.erp-hero-card--violet{--tone:#5b3cc4;--tone-bg:#f1edfd}.erp-hero-card--green{--tone:#127a3e;--tone-bg:#e4f5ea}]'
      || q'[.erp-section-title{font-size:12px;font-weight:700;text-transform:uppercase;letter-spacing:.06em;color:var(--erp-muted);margin:2px 0 10px}]'
      || q'[.erp-empty{padding:24px;border:1px dashed var(--erp-border-strong);border-radius:var(--erp-radius);color:var(--erp-muted);background:#fff}]'
      || q'[.erp-note{font-size:12px;color:var(--erp-muted);margin:0 0 8px}]';
    -- document banner -----------------------------------------------------------
    l := l
      || q'[.erp-banner{position:relative;background:#fff;border:1px solid var(--erp-border);border-radius:12px;box-shadow:var(--erp-shadow);]'
      || q'[padding:18px 20px 14px;overflow:hidden}]'
      || q'[.erp-banner::before{content:"";position:absolute;left:0;right:0;top:0;height:3px;background:linear-gradient(90deg,var(--erp-primary),#62a8f2)}]'
      || q'[.erp-banner-head{display:flex;flex-wrap:wrap;justify-content:space-between;align-items:flex-start;gap:16px}]'
      || q'[.erp-banner-id{display:flex;gap:14px;align-items:flex-start;min-width:0}]'
      || q'[.erp-banner-icon{flex:none;width:48px;height:48px;border-radius:12px;display:flex;align-items:center;justify-content:center;]'
      || q'[font-size:20px;background:var(--erp-primary-50);color:var(--erp-primary)}]'
      || q'[.erp-banner-type{font-size:11.5px;font-weight:700;text-transform:uppercase;letter-spacing:.07em;color:var(--erp-muted)}]'
      || q'[.erp-banner-no{display:flex;flex-wrap:wrap;align-items:center;gap:10px;margin-top:2px;font-size:22px;font-weight:700;color:var(--erp-text);letter-spacing:-.01em}]'
      || q'[.erp-banner-meta{display:flex;flex-wrap:wrap;gap:6px 18px;margin-top:6px;font-size:13px;color:var(--erp-muted)}]'
      || q'[.erp-banner-meta .fa{margin-right:6px;color:#98a2b3}]'
      || q'[.erp-banner-meta b{font-weight:600;color:var(--erp-label)}]'
      || q'[.erp-banner-side{display:flex;flex-wrap:wrap;gap:10px;align-items:stretch;justify-content:flex-end}]'
      || q'[.erp-fig{display:flex;flex-direction:column;justify-content:center;min-width:132px;padding:8px 14px;border-radius:10px;]'
      || q'[background:#f7f9fc;border:1px solid var(--erp-border);text-align:right}]'
      || q'[.erp-fig--main{background:var(--erp-primary-50);border-color:var(--erp-primary-100)}]'
      || q'[.erp-fig-label{font-size:11px;font-weight:700;text-transform:uppercase;letter-spacing:.05em;color:var(--erp-muted)}]'
      || q'[.erp-fig-value{font-size:18px;font-weight:700;font-variant-numeric:tabular-nums;white-space:nowrap;color:var(--erp-text)}]'
      || q'[.erp-fig--main .erp-fig-value{color:var(--erp-primary-600)}]'
      || q'[.erp-print{align-self:center}]'
      || q'[.erp-steps{display:flex;list-style:none;margin:16px 0 0;padding:0;counter-reset:erpstep;overflow-x:auto}]'
      || q'[.erp-steps li{flex:1 1 0;min-width:92px;position:relative;margin:0;padding-top:24px;text-align:center;font-size:12px;font-weight:600;color:#98a2b3}]'
      || q'[.erp-steps li::before{counter-increment:erpstep;content:counter(erpstep);position:absolute;top:0;left:50%;transform:translateX(-50%);z-index:1;]'
      || q'[width:20px;height:20px;border-radius:50%;box-sizing:border-box;border:2px solid #d0d5dd;background:#fff;font-size:10px;line-height:16px;color:#98a2b3}]'
      || q'[.erp-steps li::after{content:"";position:absolute;top:9px;left:-50%;width:100%;height:2px;background:#e4e7ec}]'
      || q'[.erp-steps li:first-child::after{display:none}]'
      || q'[.erp-steps li.is-done{color:var(--erp-ok)}]'
      || q'[.erp-steps li.is-done::before{content:"\2713";background:var(--erp-ok);border-color:var(--erp-ok);color:#fff}]'
      || q'[.erp-steps li.is-done::after,.erp-steps li.is-current::after{background:var(--erp-ok)}]'
      || q'[.erp-steps li.is-current{color:var(--erp-primary)}]'
      || q'[.erp-steps li.is-current::before{background:var(--erp-primary);border-color:var(--erp-primary);color:#fff;box-shadow:0 0 0 4px var(--erp-primary-100)}]'
      || q'[.erp-steps li.is-bad{color:var(--erp-bad)}]'
      || q'[.erp-steps li.is-bad::before{content:"\00D7";background:var(--erp-bad);border-color:var(--erp-bad);color:#fff;font-size:13px}]'
      || q'[.erp-banner-region{margin-bottom:16px}]';
    -- reports and grids ---------------------------------------------------------------
    l := l
      || q'[.a-IRR-toolbar{background:#fff;border-bottom:1px solid var(--erp-border)}]'
      || q'[.a-IRR-table th.a-IRR-header,.a-GV-hdr .a-GV-header{background:#f5f7fa;border-bottom:1px solid var(--erp-border-strong)}]'
      || q'[.a-IRR-headerLink,.a-IRR-headerLabel,.a-GV-headerLabel{font-size:11.5px;font-weight:700;text-transform:uppercase;letter-spacing:.04em;color:#475467}]'
      || q'[.a-IRR-table td{font-size:13px;font-variant-numeric:tabular-nums;border-color:#edf0f4;white-space:nowrap;max-width:280px;overflow:hidden;text-overflow:ellipsis}]'
      || q'[.a-IRR-table th.a-IRR-header{white-space:nowrap}]'
      || q'[.a-IRR-table tr:nth-child(even) td{background-color:#fafbfd}]'
      || q'[.a-IRR-table tr:hover td{background-color:var(--erp-primary-50)}]'
      || q'[.a-IRR-table .a-IRR-aggregate,.a-IRR-table tr.a-IRR-row--aggregate td{font-weight:700;background-color:var(--erp-primary-50);]'
      || q'[border-top:2px solid var(--erp-primary-100);color:var(--erp-primary-600)}]'
      || q'[.a-IRR-table td .fa-edit{color:var(--erp-primary)}]'
      || q'[.a-GV-cell{font-size:13px;font-variant-numeric:tabular-nums}]'
      || q'[.a-GV-row.is-grandTotal .a-GV-cell,.a-GV-row.is-aggregate .a-GV-cell,.a-GV-aggregate{font-weight:700;color:var(--erp-primary-600)}]'
      || q'[.a-GV-row.is-grandTotal .a-GV-cell,.a-GV-row.is-aggregate .a-GV-cell{background-color:var(--erp-primary-50);border-top:2px solid var(--erp-primary-100)}]'
      || q'[.erp-lines .a-IG{border-radius:0 0 var(--erp-radius) var(--erp-radius)}]'
      || q'[.t-Alert--page{border-radius:var(--erp-radius)}]'
      || q'[.t-PageBody--login{background:linear-gradient(135deg,#0d2440 0%,#0a5fc2 100%)}]'
      || q'[.t-Login-region{border-radius:14px;box-shadow:0 20px 50px rgba(0,0,0,.25);border:0}]';
    -- tablet and mobile -------------------------------------------------------------------
    l := l
      || q'[@media (max-width:1100px){.erp-hero{grid-template-columns:repeat(2,minmax(0,1fr))}]'
      || q'[.erp-docform>.t-Region-bodyWrap>.t-Region-body>.container>.row>.col{flex:0 0 100%;max-width:100%}}]'
      || q'[@media (max-width:768px){]'
      || q'[.t-Body-contentInner{padding-top:10px}]'
      || q'[.t-BreadcrumbRegion-title,.t-BreadcrumbRegion-titleText{font-size:17px}]'
      || q'[.erp-banner{padding:14px}.erp-banner-head{flex-direction:column}.erp-banner-no{font-size:18px}]'
      || q'[.erp-banner-side{width:100%;justify-content:stretch}.erp-fig{flex:1 1 calc(50% - 10px);min-width:0;text-align:left}]'
      || q'[.erp-print{flex:1 1 100%}]'
      || q'[.erp-kpis{grid-template-columns:repeat(2,minmax(0,1fr));gap:10px}]'
      || q'[.erp-kpi{padding:12px;gap:10px}.erp-kpi-value{font-size:18px}.erp-kpi-icon{width:34px;height:34px;font-size:15px}]'
      || q'[.erp-hero{gap:10px}.erp-hero-card{padding:14px 16px}.erp-hero-value{font-size:22px}]'
      || q'[.erp-actionbar .t-Region-buttons-left,.erp-actionbar .t-Region-buttons-right{width:100%;margin-left:0}]'
      || q'[.erp-actionbar .t-Region-buttons .t-Button{flex:1 1 auto}]'
      || q'[.erp-totals .apex-item-text,.erp-totals .apex-item-number,.erp-totals .apex-item-select{max-width:none}}]'
      || q'[@media (max-width:480px){.erp-hero{grid-template-columns:1fr}.erp-steps li{min-width:70px;font-size:11px}}]';
    -- print ------------------------------------------------------------------------------------
    l := l
      || q'[@media print{]'
      || q'[.t-Header,.t-Body-nav,.t-Body-actions,.t-Body-title,.t-Footer,.erp-actionbar,.erp-kpi-region,.js-erp-print,]'
      || q'[.a-IRR-toolbar,.a-IRR-paginationWrap,.a-IRR-pagination,.a-IG-header,.a-IG-footer,.t-Button--hideShow,.t-Region-headerItems--buttons]'
      || q'[{display:none!important}]'
      || q'[body,.t-PageBody,.t-Body,.t-Body-main,.t-Body-content{background:#fff!important}]'
      || q'[.t-Body-main,.t-Body-content,.t-Body-contentInner{margin:0!important;padding:0!important;width:auto!important;max-width:none!important}]'
      || q'[.t-Region,.erp-banner,.erp-card{box-shadow:none!important;break-inside:avoid}]'
      || q'[.t-Region--hideShow .t-Region-bodyWrap,.t-Region--hideShow.is-collapsed .t-Region-bodyWrap{display:block!important}]'
      || q'[.erp-banner::before{display:none}a{color:inherit;text-decoration:none}}]';
    return l;
  end theme_css;

  procedure add_theme is
  begin
    apex_css.add(p_css => theme_css, p_key => 'erp-theme');
    apex_javascript.add_onload_code(
      p_code => 'apex.jQuery(document).on("click", ".js-erp-print", function (e) { e.preventDefault(); window.print(); });',
      p_key  => 'erp-theme');
  end add_theme;

  -- ---------------------------------------------------------------------------
  -- document banner
  -- ---------------------------------------------------------------------------
  function doc_banner (p_doc_type in varchar2, p_doc_id in number) return clob is
    l_company number := nv('G_COMPANY_ID');
    l_base    varchar2(10);
    l_title   varchar2(100);
    l_icon    varchar2(60);
    l_steps   varchar2(400);   -- the statuses of the normal flow, in order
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
               || '" aria-hidden="true"></span>' || case when p_label is not null then esc(p_label) || ': ' end
               || '<b>' || esc(p_text) || '</b></span>';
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
      when 'PR' then
        l_title := 'Purchase Requisition'; l_icon := 'fa-file-text-o'; l_steps := 'DRAFT,SUBMITTED,APPROVED,CLOSED';
        for r in (select h.pr_no, h.status, h.pr_date, d.dept_name, h.requested_by, h.required_date, h.priority, h.est_total
                    from pur_pr_headers h left join erp_departments d on d.dept_id = h.dept_id
                   where h.pr_id = p_doc_id and h.company_id = l_company) loop
          l_found := true; l_no := r.pr_no; l_status := r.status;
          meta('fa-calendar-o', 'Date', to_char(r.pr_date, 'DD-MON-YYYY'));
          meta('fa-sitemap', 'Department', r.dept_name);
          meta('fa-user-o', 'Requested by', r.requested_by);
          meta('fa-clock-o', 'Required by', to_char(r.required_date, 'DD-MON-YYYY'));
          meta('fa-flag-o', 'Priority', initcap(r.priority));
          fig('Estimated Total', money(r.est_total, l_base), true);
        end loop;
      when 'QUO' then
        l_title := 'Supplier Quotation'; l_icon := 'fa-envelope-o'; l_steps := 'DRAFT,RECEIVED,SELECTED';
        for r in (select q.quote_no, q.status, q.quote_date, s.supplier_name, p.pr_no, q.valid_until, q.currency_code, q.net_amount
                    from pur_quotations q
                    join erp_suppliers s on s.supplier_id = q.supplier_id
                    left join pur_pr_headers p on p.pr_id = q.pr_id
                   where q.quote_id = p_doc_id and q.company_id = l_company) loop
          l_found := true; l_no := r.quote_no; l_status := r.status;
          meta('fa-building-o', 'Supplier', r.supplier_name);
          meta('fa-calendar-o', 'Date', to_char(r.quote_date, 'DD-MON-YYYY'));
          meta('fa-file-text-o', 'Requisition', r.pr_no);
          meta('fa-clock-o', 'Valid until', to_char(r.valid_until, 'DD-MON-YYYY'));
          fig('Net Amount', money(r.net_amount, r.currency_code), true);
        end loop;
      when 'QCS' then
        l_title := 'Quotation Comparison'; l_icon := 'fa-balance-scale'; l_steps := 'DRAFT,SUBMITTED,APPROVED,PO_CREATED';
        for r in (select c.qcs_no, c.status, c.qcs_date, p.pr_no, c.selected_total, c.approved_by,
                         (select count(distinct q.supplier_id) from pur_quotations q where q.pr_id = c.pr_id and q.status in ('RECEIVED', 'SELECTED')) suppliers
                    from pur_qcs_headers c join pur_pr_headers p on p.pr_id = c.pr_id
                   where c.qcs_id = p_doc_id and c.company_id = l_company) loop
          l_found := true; l_no := r.qcs_no; l_status := r.status;
          meta('fa-calendar-o', 'Date', to_char(r.qcs_date, 'DD-MON-YYYY'));
          meta('fa-file-text-o', 'Requisition', r.pr_no);
          meta('fa-check', 'Approved by', r.approved_by);
          fig('Suppliers Compared', to_char(r.suppliers));
          fig('Selected Total', money(r.selected_total, l_base), true);
        end loop;
      when 'PO' then
        l_title := 'Purchase Order'; l_icon := 'fa-shopping-cart'; l_steps := 'DRAFT,SUBMITTED,APPROVED,PARTIAL,RECEIVED,CLOSED';
        for r in (select h.po_no, h.status, h.po_date, s.supplier_name, p.pr_no, h.delivery_date, h.currency_code,
                         h.gross_amount, h.tax_amount, h.net_amount, w.wh_name
                    from pur_po_headers h
                    join erp_suppliers s on s.supplier_id = h.supplier_id
                    left join pur_pr_headers p on p.pr_id = h.pr_id
                    left join erp_warehouses w on w.warehouse_id = h.warehouse_id
                   where h.po_id = p_doc_id and h.company_id = l_company) loop
          l_found := true; l_no := r.po_no; l_status := r.status;
          meta('fa-building-o', 'Supplier', r.supplier_name);
          meta('fa-calendar-o', 'Date', to_char(r.po_date, 'DD-MON-YYYY'));
          meta('fa-truck', 'Delivery', to_char(r.delivery_date, 'DD-MON-YYYY'));
          meta('fa-home', 'Warehouse', r.wh_name);
          meta('fa-file-text-o', 'Requisition', r.pr_no);
          fig('Gross', money(r.gross_amount, r.currency_code));
          fig('Tax', money(r.tax_amount, r.currency_code));
          fig('Net Amount', money(r.net_amount, r.currency_code), true);
        end loop;
      when 'IGP' then
        l_title := 'Inward Gate Pass'; l_icon := 'fa-truck'; l_steps := 'DRAFT,POSTED';
        for r in (select g.igp_no, g.status, g.igp_date, s.supplier_name, p.po_no, g.vehicle_no, g.supplier_dc_no,
                         (select count(*) from pur_igp_lines l where l.igp_id = g.igp_id) lines
                    from pur_igp_headers g
                    join erp_suppliers s on s.supplier_id = g.supplier_id
                    join pur_po_headers p on p.po_id = g.po_id
                   where g.igp_id = p_doc_id and g.company_id = l_company) loop
          l_found := true; l_no := r.igp_no; l_status := r.status;
          meta('fa-building-o', 'Supplier', r.supplier_name);
          meta('fa-calendar-o', 'Date', to_char(r.igp_date, 'DD-MON-YYYY'));
          meta('fa-shopping-cart', 'PO', r.po_no);
          meta('fa-file-o', 'Challan', r.supplier_dc_no);
          meta('fa-car', 'Vehicle', r.vehicle_no);
          fig('Items', to_char(r.lines), true);
        end loop;
      when 'IRN' then
        l_title := 'Inspection Report'; l_icon := 'fa-search'; l_steps := 'DRAFT,POSTED';
        for r in (select n.irn_no, n.status, n.irn_date, s.supplier_name, g.igp_no, p.po_no, n.inspected_by,
                         (select count(*) from pur_irn_lines l where l.irn_id = n.irn_id) lines,
                         (select count(*) from pur_irn_lines l where l.irn_id = n.irn_id and l.rejected_qty > 0) rejected
                    from pur_irn_headers n
                    join erp_suppliers s on s.supplier_id = n.supplier_id
                    join pur_igp_headers g on g.igp_id = n.igp_id
                    join pur_po_headers p on p.po_id = n.po_id
                   where n.irn_id = p_doc_id and n.company_id = l_company) loop
          l_found := true; l_no := r.irn_no; l_status := r.status;
          meta('fa-building-o', 'Supplier', r.supplier_name);
          meta('fa-calendar-o', 'Date', to_char(r.irn_date, 'DD-MON-YYYY'));
          meta('fa-truck', 'Gate pass', r.igp_no);
          meta('fa-shopping-cart', 'PO', r.po_no);
          meta('fa-user-o', 'Inspected by', r.inspected_by);
          fig('Items', to_char(r.lines));
          fig('With Rejections', to_char(r.rejected), true);
        end loop;
      when 'GRN' then
        l_title := 'Goods Received Note'; l_icon := 'fa-inbox'; l_steps := 'DRAFT,POSTED';
        for r in (select g.grn_no, g.status, g.grn_date, s.supplier_name, p.po_no, w.wh_name, g.total_value,
                         (select count(*) from pur_grn_lines l where l.grn_id = g.grn_id) lines
                    from pur_grn_headers g
                    join erp_suppliers s on s.supplier_id = g.supplier_id
                    join pur_po_headers p on p.po_id = g.po_id
                    left join erp_warehouses w on w.warehouse_id = g.warehouse_id
                   where g.grn_id = p_doc_id and g.company_id = l_company) loop
          l_found := true; l_no := r.grn_no; l_status := r.status;
          meta('fa-building-o', 'Supplier', r.supplier_name);
          meta('fa-calendar-o', 'Date', to_char(r.grn_date, 'DD-MON-YYYY'));
          meta('fa-shopping-cart', 'PO', r.po_no);
          meta('fa-home', 'Warehouse', r.wh_name);
          fig('Items', to_char(r.lines));
          fig('Total Value', money(r.total_value, l_base), true);
        end loop;
      when 'PINV' then
        l_title := 'Purchase Invoice'; l_icon := 'fa-file-o'; l_steps := 'DRAFT,POSTED';
        for r in (select h.inv_no, h.status, h.inv_date, s.supplier_name, h.supplier_inv_no, p.po_no, h.due_date,
                         h.net_payable, h.paid_amount, h.returned_amount, h.landed_total
                    from pur_inv_headers h
                    join erp_suppliers s on s.supplier_id = h.supplier_id
                    left join pur_po_headers p on p.po_id = h.po_id
                   where h.inv_id = p_doc_id and h.company_id = l_company) loop
          l_found := true; l_no := r.inv_no; l_status := r.status;
          meta('fa-building-o', 'Supplier', r.supplier_name);
          meta('fa-hashtag', 'Supplier invoice', r.supplier_inv_no);
          meta('fa-calendar-o', 'Posting date', to_char(r.inv_date, 'DD-MON-YYYY'));
          meta('fa-clock-o', 'Due', to_char(r.due_date, 'DD-MON-YYYY'));
          meta('fa-shopping-cart', 'PO', r.po_no);
          fig('Landed Cost', money(r.landed_total, l_base));
          if r.status = 'POSTED' then
            fig('Balance', money(r.net_payable - r.paid_amount - r.returned_amount, l_base));
          end if;
          fig('Net Payable', money(r.net_payable, l_base), true);
        end loop;
      when 'PAY' then
        l_title := 'Supplier Payment'; l_icon := 'fa-money'; l_steps := 'DRAFT,SUBMITTED,APPROVED,POSTED';
        for r in (select p.pay_no, p.status, p.pay_date, s.supplier_name, b.account_title, p.pay_mode, p.cheque_no,
                         p.currency_code, p.amount, p.wht_amount, p.bank_amount
                    from pur_payments p
                    join erp_suppliers s on s.supplier_id = p.supplier_id
                    left join erp_bank_accounts b on b.bank_account_id = p.bank_account_id
                   where p.pay_id = p_doc_id and p.company_id = l_company) loop
          l_found := true; l_no := r.pay_no; l_status := r.status;
          meta('fa-building-o', 'Supplier', r.supplier_name);
          meta('fa-calendar-o', 'Date', to_char(r.pay_date, 'DD-MON-YYYY'));
          meta('fa-university', 'Paid from', r.account_title);
          meta('fa-credit-card', 'Mode', initcap(replace(r.pay_mode, '_', ' ')));
          meta('fa-hashtag', 'Cheque', r.cheque_no);
          fig('Amount', money(r.amount, r.currency_code));
          fig('WHT', money(r.wht_amount, r.currency_code));
          fig('Bank Amount', money(r.bank_amount, r.currency_code), true);
        end loop;
      when 'PRTN' then
        l_title := 'Purchase Return'; l_icon := 'fa-undo'; l_steps := 'DRAFT,POSTED';
        for r in (select t.ret_no, t.status, t.ret_date, s.supplier_name, t.return_type, p.po_no, t.total_value, t.tax_amount
                    from pur_returns t
                    join erp_suppliers s on s.supplier_id = t.supplier_id
                    left join pur_po_headers p on p.po_id = t.po_id
                   where t.ret_id = p_doc_id and t.company_id = l_company) loop
          l_found := true; l_no := r.ret_no; l_status := r.status;
          meta('fa-building-o', 'Supplier', r.supplier_name);
          meta('fa-calendar-o', 'Date', to_char(r.ret_date, 'DD-MON-YYYY'));
          meta('fa-tag', 'Type', initcap(replace(r.return_type, '_', ' ')));
          meta('fa-shopping-cart', 'PO', r.po_no);
          fig('Tax', money(r.tax_amount, l_base));
          fig('Return Value', money(r.total_value, l_base), true);
        end loop;
      else
        return null;
    end case;

    if not l_found then
      l_no := 'New ' || l_title;
      l_meta := '<span><span class="fa fa-info-circle" aria-hidden="true"></span>Fill in the details below and click Save to create the document.</span>';
    end if;

    l_html := '<div class="erp-banner"><div class="erp-banner-head"><div class="erp-banner-id">'
           || '<span class="erp-banner-icon fa ' || l_icon || '" aria-hidden="true"></span><div>'
           || '<div class="erp-banner-type">' || esc(l_title) || '</div>'
           || '<div class="erp-banner-no">' || esc(l_no) || ' ' || erp_app.badge(l_status) || '</div>'
           || '<div class="erp-banner-meta">' || l_meta || '</div></div></div>'
           || '<div class="erp-banner-side">' || l_figs
           || case when l_found then
                '<button type="button" class="t-Button t-Button--icon t-Button--iconLeft js-erp-print erp-print" title="Print this document">'
                || '<span class="t-Icon t-Icon--left fa fa-print" aria-hidden="true"></span><span class="t-Button-label">Print</span>'
                || '<span class="t-Icon t-Icon--right fa fa-print" aria-hidden="true"></span></button>' end
           || '</div></div>';

    -- workflow steps: done / current / still to come; a rejected or cancelled document ends in red
    l_pos := instr(',' || l_steps || ',', ',' || l_status || ',');
    l_html := l_html || '<ol class="erp-steps" aria-label="Workflow">';
    l_n := regexp_count(l_steps, ',') + 1;
    for i in 1 .. l_n loop
      l_step := regexp_substr(l_steps, '[^,]+', 1, i);
      if l_pos > 0 then
        l_cls := case when instr(',' || l_steps || ',', ',' || l_step || ',') < l_pos then 'is-done'
                      when l_step = l_status then 'is-current' end;
        -- a closed or fully received document has nothing left to do
        if l_step = l_status and i = l_n then
          l_cls := 'is-done';
        end if;
      else
        -- off the normal flow (rejected / cancelled): steps up to submission count as done
        l_cls := case when l_status = 'REJECTED' and l_step in ('DRAFT', 'SUBMITTED') then 'is-done' end;
      end if;
      l_html := l_html || '<li' || case when l_cls is not null then ' class="' || l_cls || '"' end
             || case when l_cls = 'is-current' then ' aria-current="step"' end || '>'
             || esc(initcap(replace(l_step, '_', ' '))) || '</li>';
    end loop;
    if l_pos = 0 then
      l_html := l_html || '<li class="is-bad" aria-current="step">' || esc(initcap(replace(l_status, '_', ' '))) || '</li>';
    end if;
    l_html := l_html || '</ol></div>';
    return l_html;
  end doc_banner;

  -- ---------------------------------------------------------------------------
  -- summary cards above the document lists
  -- ---------------------------------------------------------------------------
  function list_kpis (p_doc_type in varchar2, p_company_id in number) return clob is
    l_html  clob;
    l_table varchar2(30);
    l_base  varchar2(10);
    l_n     number;
    l_v     number;
    l_v2    number;

    function cnt (p_statuses in varchar2 default null) return number is
      l_count number;
    begin
      -- l_table and p_statuses are constants of this package, never user input
      execute immediate 'select count(*) from ' || l_table || ' where company_id = :1'
                        || case when p_statuses is not null then ' and status in (' || p_statuses || ')' end
        into l_count using p_company_id;
      return l_count;
    end cnt;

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
      when 'PR' then
        l_table := 'pur_pr_headers';
        card('All requisitions', cnt, 'fa-file-text-o', 'info');
        card('Draft / returned', cnt(q'['DRAFT','REJECTED']'), 'fa-pencil', 'neutral');
        card('Pending approval', cnt(q'['SUBMITTED']'), 'fa-hourglass-half', 'warn');
        card('Approved, open', cnt(q'['APPROVED']'), 'fa-check-circle', 'ok');
        select nvl(sum(est_total), 0) into l_v from pur_pr_headers where company_id = p_company_id and status = 'APPROVED';
        card('Open requisition value', money(l_v, l_base), 'fa-money', 'info');
      when 'QUO' then
        l_table := 'pur_quotations';
        card('All quotations', cnt, 'fa-envelope-o', 'info');
        card('Awaiting rates', cnt(q'['DRAFT']'), 'fa-pencil', 'neutral');
        card('Received', cnt(q'['RECEIVED']'), 'fa-inbox', 'warn');
        card('Selected', cnt(q'['SELECTED']'), 'fa-check-circle', 'ok');
      when 'QCS' then
        l_table := 'pur_qcs_headers';
        card('All comparisons', cnt, 'fa-balance-scale', 'info');
        card('Draft / returned', cnt(q'['DRAFT','REJECTED']'), 'fa-pencil', 'neutral');
        card('Pending approval', cnt(q'['SUBMITTED']'), 'fa-hourglass-half', 'warn');
        card('Approved', cnt(q'['APPROVED']'), 'fa-check-circle', 'ok');
        card('POs created', cnt(q'['PO_CREATED']'), 'fa-shopping-cart', 'ok');
      when 'PO' then
        l_table := 'pur_po_headers';
        card('All purchase orders', cnt, 'fa-shopping-cart', 'info');
        card('Draft / returned', cnt(q'['DRAFT','REJECTED']'), 'fa-pencil', 'neutral');
        card('Pending approval', cnt(q'['SUBMITTED']'), 'fa-hourglass-half', 'warn');
        card('Open (to receive)', cnt(q'['APPROVED','PARTIAL']'), 'fa-truck', 'ok');
        select nvl(max(po_outstanding_value), 0) into l_v from pur_dashboard_v where company_id = p_company_id;
        card('Value to receive', money(l_v, l_base), 'fa-money', 'info');
      when 'IGP' then
        l_table := 'pur_igp_headers';
        card('All gate passes', cnt, 'fa-truck', 'info');
        card('Draft', cnt(q'['DRAFT']'), 'fa-pencil', 'neutral');
        select nvl(max(igps_awaiting_qc), 0) into l_n from pur_dashboard_v where company_id = p_company_id;
        card('Awaiting inspection', to_char(l_n), 'fa-search', 'warn');
        card('Posted', cnt(q'['POSTED']'), 'fa-check-circle', 'ok');
      when 'IRN' then
        l_table := 'pur_irn_headers';
        card('All inspections', cnt, 'fa-search', 'info');
        card('Draft', cnt(q'['DRAFT']'), 'fa-pencil', 'neutral');
        card('Posted', cnt(q'['POSTED']'), 'fa-check-circle', 'ok');
        select count(distinct n.irn_id) into l_n
          from pur_irn_headers n join pur_irn_lines l on l.irn_id = n.irn_id
         where n.company_id = p_company_id and n.status = 'POSTED' and l.returned_qty < l.rejected_qty;
        card('Rejections to return', to_char(l_n), 'fa-undo', 'danger');
      when 'GRN' then
        l_table := 'pur_grn_headers';
        card('All GRNs', cnt, 'fa-inbox', 'info');
        card('Draft', cnt(q'['DRAFT']'), 'fa-pencil', 'neutral');
        card('Posted', cnt(q'['POSTED']'), 'fa-check-circle', 'ok');
        select nvl(sum(total_value), 0) into l_v from pur_grn_headers
         where company_id = p_company_id and status = 'POSTED' and grn_date >= trunc(sysdate, 'MM');
        card('Received this month', money(l_v, l_base), 'fa-cubes', 'info');
      when 'PINV' then
        l_table := 'pur_inv_headers';
        card('All invoices', cnt, 'fa-file-o', 'info');
        card('Draft', cnt(q'['DRAFT']'), 'fa-pencil', 'neutral');
        card('Posted', cnt(q'['POSTED']'), 'fa-check-circle', 'ok');
        select nvl(max(payables), 0), nvl(max(payables_overdue), 0) into l_v, l_v2
          from pur_dashboard_v where company_id = p_company_id;
        card('Outstanding payables', money(l_v, l_base), 'fa-money', 'info');
        card('Overdue', money(l_v2, l_base), 'fa-clock-o', 'danger');
      when 'PAY' then
        l_table := 'pur_payments';
        card('All payments', cnt, 'fa-money', 'info');
        card('Draft / returned', cnt(q'['DRAFT','REJECTED']'), 'fa-pencil', 'neutral');
        card('Pending approval', cnt(q'['SUBMITTED']'), 'fa-hourglass-half', 'warn');
        card('Approved, to post', cnt(q'['APPROVED']'), 'fa-check', 'info');
        card('Posted', cnt(q'['POSTED']'), 'fa-check-circle', 'ok');
      when 'PRTN' then
        l_table := 'pur_returns';
        card('All returns', cnt, 'fa-undo', 'info');
        card('Draft', cnt(q'['DRAFT']'), 'fa-pencil', 'neutral');
        card('Posted', cnt(q'['POSTED']'), 'fa-check-circle', 'ok');
        select nvl(sum(total_value), 0) into l_v from pur_returns where company_id = p_company_id and status = 'POSTED';
        card('Value returned', money(l_v, l_base), 'fa-money', 'danger');
      else
        return null;
    end case;
    return l_html || '</div>';
  end list_kpis;

end erp_ui;
/

-- loader used to run uploaded scripts statement by statement (statements end
-- with a line holding only "/"); prints one line per statement and any errors
create or replace procedure erp_run_script (p_file_name in varchar2) is
  l_blob  blob;
  l_clob  clob;
  l_dest  integer := 1;
  l_src   integer := 1;
  l_lang  integer := 0;
  l_warn  integer;
  l_pos   integer := 1;
  l_next  integer;
  l_stmt  clob;
  l_n     integer := 0;
  l_ok    integer := 0;
  l_bad   integer := 0;
  l_sep   varchar2(3) := chr(10) || '/' || chr(10);
  l_name  varchar2(128);
  l_type  varchar2(30);
begin
  select document into l_blob from apex_workspace_files where file_name = p_file_name;
  dbms_lob.createtemporary(l_clob, true);
  dbms_lob.converttoclob(l_clob, l_blob, dbms_lob.lobmaxsize, l_dest, l_src, dbms_lob.default_csid, l_lang, l_warn);
  l_clob := replace(l_clob, chr(13), '') || chr(10);
  loop
    l_next := dbms_lob.instr(l_clob, l_sep, l_pos);
    exit when l_next = 0 or l_next is null;
    l_stmt := null;
    if l_next > l_pos then
      dbms_lob.createtemporary(l_stmt, true);
      dbms_lob.copy(l_stmt, l_clob, l_next - l_pos, 1, l_pos);
    end if;
    l_pos := l_next + length(l_sep);
    -- strip leading comment lines and blanks
    l_stmt := regexp_replace(l_stmt, '^(\s*(--[^' || chr(10) || ']*)?' || chr(10) || ')*', '');
    continue when l_stmt is null or trim(l_stmt) is null;
    l_n := l_n + 1;
    l_name := upper(regexp_substr(l_stmt, '^create\s+or\s+replace\s+(package\s+body|package|trigger|procedure|function|view)\s+(\w+)', 1, 1, 'i', 2));
    l_type := upper(regexp_replace(regexp_substr(l_stmt, '^create\s+or\s+replace\s+(package\s+body|package|trigger|procedure|function|view)', 1, 1, 'i', 1), '\s+', ' '));
    begin
      execute immediate l_stmt;
      l_ok := l_ok + 1;
      dbms_output.put_line(l_n || ' ok ' || nvl(l_name, substr(regexp_replace(l_stmt, '\s+', ' '), 1, 60)));
    exception
      when others then
        l_bad := l_bad + 1;
        dbms_output.put_line(l_n || ' FAILED ' || nvl(l_name, substr(regexp_replace(l_stmt, '\s+', ' '), 1, 60)) || ': ' || sqlerrm);
        if l_name is not null then
          for e in (select line, position, text from user_errors
                     where name = l_name and type = l_type and attribute = 'ERROR'
                     order by sequence fetch first 15 rows only) loop
            dbms_output.put_line('   ' || e.line || ':' || e.position || ' ' || e.text);
          end loop;
        end if;
        dbms_output.put_line('   ' || replace(dbms_utility.format_error_backtrace, chr(10), ' | '));
    end;
  end loop;
  dbms_output.put_line('statements ' || l_n || ', ok ' || l_ok || ', failed ' || l_bad);
end erp_run_script;
/
