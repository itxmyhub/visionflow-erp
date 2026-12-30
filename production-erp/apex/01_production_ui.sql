-- =============================================================================
-- VisionFlow ERP - Production: document banners (display only). Re-runnable.
-- =============================================================================
create or replace package pkg_production_ui authid definer as
  function banner (p_kind in varchar2, p_id in number) return clob;
end pkg_production_ui;
/
create or replace package body pkg_production_ui as

  function money (p in number) return varchar2 is
  begin
    return to_char(nvl(p, 0), 'FM999G999G999G990D00');
  end money;

  function qty (p in number) return varchar2 is
  begin
    return rtrim(to_char(nvl(p, 0), 'FM999G999G990D9999'), '.');
  end qty;

  function banner (p_kind in varchar2, p_id in number) return clob is
    l_company number := nv('G_COMPANY_ID');
    l_title   varchar2(60);
    l_icon    varchar2(40);
    l_steps   varchar2(200);
    l_no      varchar2(60);
    l_status  varchar2(20) := 'DRAFT';
    l_meta    varchar2(4000);
    l_figs    varchar2(4000);
    l_html    varchar2(32767);
    l_found   boolean := false;
    l_pos     pls_integer;
    l_step    varchar2(30);

    procedure meta (p_icon in varchar2, p_label in varchar2, p_text in varchar2) is
    begin
      if p_text is not null then
        l_meta := l_meta || '<span><span class="fa ' || p_icon || '" aria-hidden="true"></span>' || p_label || ': <b>'
                  || apex_escape.html(p_text) || '</b></span>';
      end if;
    end meta;

    procedure fig (p_label in varchar2, p_text in varchar2, p_main in boolean default false) is
    begin
      l_figs := l_figs || '<div class="erp-fig' || case when p_main then ' erp-fig--main' end || '"><span class="erp-fig-label">'
                || p_label || '</span><span class="erp-fig-value">' || p_text || '</span></div>';
    end fig;
  begin
    if p_kind = 'BOM' then
      l_title := 'Bill of Materials'; l_icon := 'fa-sitemap'; l_steps := 'DRAFT,ACTIVE';
      for r in (select b.*, i.item_code || ' - ' || i.item_name item,
                       (select count(*) from pm_bom_line l where l.bom_id = b.bom_id) lines
                  from pm_bom b join erp_items i on i.item_id = b.item_id
                 where b.bom_id = p_id and b.company_id = l_company) loop
        l_found := true; l_no := r.bom_no; l_status := r.status;
        meta('fa-cube', 'Product', r.item);
        meta('fa-balance-scale', 'Makes', qty(r.output_qty));
        fig('Components', r.lines, true);
      end loop;
    elsif p_kind = 'PRD' then
      l_title := 'Production Order'; l_icon := 'fa-industry'; l_steps := 'DRAFT,RELEASED,IN_PROGRESS,COMPLETED';
      for r in (select o.*, i.item_code || ' - ' || i.item_name item
                  from pm_order o join erp_items i on i.item_id = o.item_id
                 where o.order_id = p_id and o.company_id = l_company) loop
        l_found := true; l_no := r.order_no; l_status := r.status;
        meta('fa-cube', 'Product', r.item);
        meta('fa-calendar-o', 'Date', to_char(r.order_date, 'DD-MON-YYYY'));
        meta('fa-clock-o', 'Due', to_char(r.due_date, 'DD-MON-YYYY'));
        fig('Planned', qty(r.qty_planned));
        fig('Produced', qty(r.qty_produced), true);
        fig('Work in Progress', money(pkg_production.wip_balance(r.order_id)));
      end loop;
    else
      if p_kind = 'PMI' then
        l_title := 'Material Issue'; l_icon := 'fa-sign-out';
      else
        l_title := 'Finished Goods Receipt'; l_icon := 'fa-inbox';
      end if;
      l_steps := 'DRAFT,POSTED';
      for r in (select t.*, o.order_no, w.wh_name
                  from pm_txn t join pm_order o on o.order_id = t.order_id
                  join erp_warehouses w on w.warehouse_id = t.warehouse_id
                 where t.txn_id = p_id and t.company_id = l_company) loop
        l_found := true; l_no := r.txn_no; l_status := r.status;
        meta('fa-industry', 'Production order', r.order_no);
        meta('fa-calendar-o', 'Date', to_char(r.txn_date, 'DD-MON-YYYY'));
        meta('fa-home', 'Warehouse', r.wh_name);
        if p_kind = 'PFG' then fig('Quantity', qty(r.qty)); end if;
        if r.status = 'POSTED' then fig('Cost', money(r.total_cost), true); end if;
      end loop;
    end if;

    if not l_found then
      l_no := 'New ' || l_title;
      l_meta := '<span><span class="fa fa-info-circle" aria-hidden="true"></span>Fill in the details below and click Save.</span>';
    end if;

    l_html := '<div class="erp-banner"><div class="erp-banner-head"><div class="erp-banner-id"><span class="erp-banner-icon fa ' || l_icon
              || '" aria-hidden="true"></span><div><div class="erp-banner-type">' || l_title || '</div><div class="erp-banner-no">'
              || apex_escape.html(l_no) || ' ' || erp_app.badge(l_status) || '</div><div class="erp-banner-meta">' || l_meta
              || '</div></div></div><div class="erp-banner-side">' || l_figs
              || case when l_found then '<button type="button" class="t-Button t-Button--icon t-Button--iconLeft js-erp-print erp-print">'
                   || '<span class="t-Icon t-Icon--left fa fa-print" aria-hidden="true"></span><span class="t-Button-label">Print</span></button>' end
              || '</div></div><ol class="erp-steps" aria-label="Workflow">';
    l_pos := instr(',' || l_steps || ',', ',' || l_status || ',');
    for i in 1 .. regexp_count(l_steps, ',') + 1 loop
      l_step := regexp_substr(l_steps, '[^,]+', 1, i);
      l_html := l_html || '<li' || case when l_pos > 0 and instr(',' || l_steps || ',', ',' || l_step || ',') < l_pos then ' class="is-done"'
                                        when l_step = l_status then ' class="' || case when i = regexp_count(l_steps, ',') + 1 then 'is-done' else 'is-current' end || '"' end
                || '>' || initcap(replace(l_step, '_', ' ')) || '</li>';
    end loop;
    if l_pos = 0 then
      l_html := l_html || '<li class="is-bad">' || initcap(replace(l_status, '_', ' ')) || '</li>';
    end if;
    return l_html || '</ol></div>';
  end banner;
end pkg_production_ui;
/
