-- =============================================================================
-- Purchase ERP - 11: APEX page generator
-- Builds the "Purchase ERP" application pages through the APEX import API
-- (wwv_flow_imp_page / wwv_flow_imp_shared), the same calls an application
-- export uses. Column types, lookups (foreign keys), value lists (check
-- constraints) and defaults are read from the data dictionary, so the screens
-- always match the tables. Re-running a page definition replaces the page.
--
-- Component ids are deterministic: C_BASE + page * 100000 + n, shared
-- components use page 999.
-- =============================================================================

create or replace package erp_apex_gen as
  c_app constant number := 110951;

  -- column specification used by FORM and IG (call RESET_COLS, then C per column)
  --   p_mode : E editable, R read only, H hidden
  --   p_lov  : SQL query (d, r) or STATIC2:Label;Value,... ; default from FK / check constraint
  --   p_default : PL/SQL expression for new records (forms) ; default from the column default
  --   p_expr : value expression written to the table instead of the bind (IG / form DML)
  procedure reset_cols;
  procedure c (p_name in varchar2, p_label in varchar2 default null, p_mode in varchar2 default 'E',
               p_lov in varchar2 default null, p_default in varchar2 default null, p_expr in varchar2 default null,
               p_width in number default null, p_required in boolean default null, p_help in varchar2 default null,
               p_type in varchar2 default null);
  -- starts a card of the header form; the columns that follow are placed in it
  --   p_span  : grid columns the card takes (cards of 8 + 4 sit side by side)
  --   p_style : null card, TOTALS amounts card (last field highlighted), FIGURES amounts card,
  --             OPEN collapsible card (expanded), CLOSED collapsible card (collapsed)
  procedure section (p_title in varchar2, p_icon in varchar2 default null, p_span in number default 12,
                     p_style in varchar2 default null);

  procedure start_app;
  procedure finish_app;
  -- show a title bar on the grids built after this call (off again at the next start_app)
  procedure grid_titles (p_on in boolean);

  -- shared components
  procedure auth_scheme (p_n in number, p_name in varchar2, p_body in varchar2, p_error in varchar2);
  procedure app_item (p_n in number, p_name in varchar2);
  procedure app_process (p_n in number, p_name in varchar2, p_code in varchar2);
  procedure nav (p_n in number, p_seq in number, p_label in varchar2, p_page in number default null,
                 p_icon in varchar2 default null, p_parent in number default null,
                 p_current in varchar2 default null, p_auth in varchar2 default null);

  -- pages and components
  procedure page (p_id in number, p_name in varchar2, p_auth in varchar2 default null,
                  p_parent in number default null, p_help in varchar2 default null,
                  p_css in varchar2 default null, p_js in varchar2 default null,
                  p_mode in varchar2 default null);   -- MODAL builds a dialog page
  -- ends a dialog page: closes it and hands the listed items back to the caller
  procedure close_dialog (p_page in number, p_seq in number, p_items in varchar2 default null);
  function  region (p_page in number, p_name in varchar2, p_seq in number,
                    p_type in varchar2 default 'NATIVE_STATIC', p_template in number default null,
                    p_source in varchar2 default null, p_cond in varchar2 default null,
                    p_options in varchar2 default null, p_static_id in varchar2 default null,
                    p_ro_cond in varchar2 default null, p_query_type in varchar2 default null,
                    p_items_submit in varchar2 default null, p_icon in varchar2 default null,
                    p_span in number default null, p_new_row in boolean default true,
                    p_parent in number default null, p_language in varchar2 default null,
                    p_css in varchar2 default null) return number;
  procedure item (p_page in number, p_region in number, p_name in varchar2, p_label in varchar2,
                  p_type in varchar2, p_seq in number, p_lov in varchar2 default null,
                  p_required in boolean default false, p_span in number default null,
                  p_new_line in boolean default false, p_ro_always in boolean default false,
                  p_format in varchar2 default null, p_default in varchar2 default null,
                  p_cascade in varchar2 default null, p_help in varchar2 default null,
                  p_html in boolean default false, p_max in number default null, p_height in number default null);

  -- UI building blocks (display only: they never write data)
  --   action_bar : toolbar region holding a document page's workflow buttons
  --   doc_banner : document header (number, status, workflow steps, key figures, print)
  --   kpi_strip  : summary cards above a document list
  function  action_bar (p_page in number, p_seq in number default 15) return number;
  procedure doc_banner (p_page in number, p_doc_type in varchar2, p_pk_item in varchar2);
  procedure kpi_strip (p_page in number, p_doc_type in varchar2);
  procedure button (p_page in number, p_region in number, p_name in varchar2, p_label in varchar2,
                    p_seq in number, p_hot in boolean default false, p_cond in varchar2 default null,
                    p_confirm in varchar2 default null, p_url in varchar2 default null,
                    p_icon in varchar2 default null, p_danger in boolean default false,
                    p_position in varchar2 default 'NEXT');
  procedure process (p_page in number, p_name in varchar2, p_code in varchar2, p_seq in number,
                     p_point in varchar2 default 'AFTER_SUBMIT', p_button in varchar2 default null,
                     p_cond in varchar2 default null, p_success in varchar2 default null,
                     p_region in number default null);
  procedure branch (p_page in number, p_url in varchar2, p_seq in number, p_button in varchar2 default null);

  -- interactive report on a query; columns ending in _ID are hidden unless listed in p_show
  function  ir (p_page in number, p_name in varchar2, p_sql in varchar2, p_seq in number,
                p_link_page in number default null, p_link_items in varchar2 default null,
                p_link_cols in varchar2 default null, p_show in varchar2 default null,
                p_labels in varchar2 default null, p_cond in varchar2 default null,
                p_search in boolean default true, p_static_id in varchar2 default null,
                p_sort in varchar2 default null, p_sort_dir in varchar2 default 'DESC',
                p_html_cols in varchar2 default null, p_rows in number default 15,
                p_items_submit in varchar2 default null, p_options in varchar2 default null,
                p_icon in varchar2 default null,
                p_collapse in varchar2 default null,   -- C collapsible (closed), E collapsible (open)
                p_sum in varchar2 default null         -- columns totalled at the bottom: A,B
               ) return number;

  -- editable interactive grid; uses the column specification
  function  ig (p_page in number, p_name in varchar2, p_table in varchar2, p_pk in varchar2,
                p_sql in varchar2, p_seq in number, p_fk in varchar2 default null,
                p_parent_item in varchar2 default null, p_ops in varchar2 default 'i:u:d',
                p_ro_cond in varchar2 default null, p_after in varchar2 default null,
                p_dml in varchar2 default null, p_cond in varchar2 default null,
                p_add_label in varchar2 default null, p_static_id in varchar2 default null,
                p_company in boolean default true, p_icon in varchar2 default null,
               p_recalc in varchar2 default null  -- PL/SQL run once after a grid save, before the header is re-read
              ) return number;

  -- header form: items, load process (before header) and save process; uses the column specification
  function  form (p_page in number, p_title in varchar2, p_table in varchar2, p_pk in varchar2,
                  p_seq in number, p_edit_status in varchar2 default null,
                  p_save_when in varchar2 default 'SAVE', p_icon in varchar2 default null) return number;

  procedure chart (p_page in number, p_name in varchar2, p_seq in number, p_type in varchar2,
                   p_sql in varchar2, p_label_col in varchar2, p_value_col in varchar2,
                   p_series in varchar2, p_span in number default 6, p_new_row in boolean default true,
                   p_orientation in varchar2 default 'vertical');

  function  last_id return number;
end erp_apex_gen;
/

create or replace package body erp_apex_gen as
  c_ws        constant number := 0;  -- set to your workspace id
  c_owner     constant varchar2(30) := 'WKSP_YOURWORKSPACE';
  c_base      constant number := 951100000000000000;
  t_page_std  constant number := 4075783602716660119;
  t_reg_std   constant number := 4075786578761660127;
  t_reg_ir    constant number := 2103954283454391425;
  t_reg_title constant number := 2534890969069732905;
  t_btn_text  constant number := 4075790603270660137;
  t_btn_icon  constant number := 2086257187394300437;
  t_lbl_opt   constant number := 1612549609962752680;
  t_lbl_req   constant number := 1612549789555753698;
  t_bc_tmpl   constant number := 4075790987805660140;
  c_bc_menu   constant number := 24800506375362803139;
  c_nav_list  constant number := 24800506816075803140;
  c_money     constant varchar2(40) := '999G999G999G999G990D00';
  c_qty       constant varchar2(40) := '999G999G999G990D9999';
  c_date      constant varchar2(20) := 'DD-MON-YYYY';  -- one date format for every page item and grid column

  -- the look and feel (colours, cards, grids, badges, print) is the ERP_UI theme, added to every page
  -- by the application process "ERP theme"; pages carry only page-specific CSS

  type t_col is record (
    name     varchar2(128),
    label    varchar2(200),
    cmode    varchar2(1),
    lov      varchar2(4000),
    dflt     varchar2(4000),
    expr     varchar2(4000),
    width    number,
    required varchar2(1),
    help     varchar2(4000),
    typ      varchar2(60));
  type t_cols is table of t_col index by pls_integer;
  type t_map  is table of number index by varchar2(300);

  g_cols    t_cols;
  g_page    number;
  g_n       number := 0;
  g_last    number;
  g_buttons t_map;
  g_titled  boolean := false;
  g_auth    t_map;
  -- last header form built (used by ig to refresh the header after a line grid saves)
  g_hdr_page    number;
  g_hdr_pk_item varchar2(128);
  g_hdr_code    varchar2(32767);
  g_hdr_done    number;

  -- ---------------------------------------------------------------------------
  -- helpers
  -- ---------------------------------------------------------------------------
  function nid return number is
  begin
    g_n := g_n + 1;
    g_last := c_base + g_page * 100000 + g_n;
    return g_last;
  end nid;

  function last_id return number is
  begin
    return g_last;
  end last_id;

  function sid (p_n in number) return number is
  begin
    return c_base + 999 * 100000 + p_n;
  end sid;

  function attrs (p_pairs in wwv_flow_t_varchar2) return clob is
  begin
    return wwv_flow_t_plugin_attributes(p_pairs).to_clob;
  end attrs;

  function plsql_cond_type (p_cond in varchar2) return varchar2 is
  begin
    return case when p_cond is not null then 'EXPRESSION' end;
  end plsql_cond_type;

  function plsql_lang (p_cond in varchar2) return varchar2 is
  begin
    return case when p_cond is not null then 'PLSQL' end;
  end plsql_lang;

  function auth_id (p_name in varchar2) return varchar2 is
    l_id number;
  begin
    if p_name is null then
      return null;
    end if;
    if g_auth.exists(p_name) then
      return to_char(wwv_flow_imp.id(g_auth(p_name)));
    end if;
    select authorization_scheme_id into l_id
      from apex_application_authorization
     where application_id = c_app and authorization_scheme_name = p_name;
    return to_char(l_id);
  end auth_id;

  function has_col (p_table in varchar2, p_col in varchar2) return boolean is
    l_count number;
  begin
    select count(*) into l_count from user_tab_columns
     where table_name = upper(p_table) and column_name = upper(p_col);
    return l_count > 0;
  end has_col;

  function pk_of (p_table in varchar2) return varchar2 is
    l_col varchar2(128);
  begin
    select cc.column_name into l_col
      from user_constraints c join user_cons_columns cc on cc.constraint_name = c.constraint_name
     where c.table_name = upper(p_table) and c.constraint_type = 'P' and rownum = 1;
    return l_col;
  exception
    when no_data_found then return null;
  end pk_of;

  function fk_table (p_table in varchar2, p_col in varchar2) return varchar2 is
    l_table varchar2(128);
  begin
    select r.table_name into l_table
      from user_constraints c
      join user_cons_columns cc on cc.constraint_name = c.constraint_name
      join user_constraints r on r.constraint_name = c.r_constraint_name
     where c.table_name = upper(p_table) and c.constraint_type = 'R'
       and cc.column_name = upper(p_col) and rownum = 1;
    return l_table;
  exception
    when no_data_found then return null;
  end fk_table;

  -- lookup query (d, r) for a referenced table
  function table_lov (p_ref in varchar2) return varchar2 is
    l_pk    varchar2(128) := lower(pk_of(p_ref));
    l_disp  varchar2(1000);
    l_where varchar2(200);
    l_no    varchar2(128);
  begin
    l_disp := case upper(p_ref)
      when 'ERP_ITEMS'           then 'item_code || '' - '' || item_name'
      when 'ERP_SUPPLIERS'       then 'supplier_code || '' - '' || supplier_name'
      when 'ERP_UOMS'            then 'uom_code || '' - '' || uom_name'
      when 'ERP_CURRENCIES'      then 'currency_code || '' - '' || currency_name'
      when 'ERP_DEPARTMENTS'     then 'dept_name'
      when 'ERP_WAREHOUSES'      then 'wh_code || '' - '' || wh_name'
      when 'ERP_TAXES'           then 'tax_code || '' - '' || tax_name'
      when 'ERP_ITEM_CATEGORIES' then 'category_code || '' - '' || category_name'
      when 'ERP_PAYMENT_TERMS'   then 'term_name'
      when 'ERP_GL_ACCOUNTS'     then 'account_code || '' - '' || account_name'
      when 'ERP_BANK_ACCOUNTS'   then 'account_title'
      when 'ERP_BRANCHES'        then 'branch_code || '' - '' || branch_name'
      when 'ERP_COMPANIES'       then 'company_code || '' - '' || company_name'
      when 'ERP_ROLES'           then 'role_name'
      when 'ERP_DOC_TYPES'       then 'doc_name'
    end;
    if l_disp is null then
      begin
        select lower(column_name) into l_no from user_tab_columns
         where table_name = upper(p_ref) and regexp_like(column_name, '^[A-Z]+_NO$') and rownum = 1;
        l_disp := l_no;
      exception
        when no_data_found then
          l_disp := l_pk;
      end;
    end if;
    if has_col(p_ref, 'COMPANY_ID') then
      l_where := ' where company_id = :G_COMPANY_ID';
    end if;
    return 'select ' || l_disp || ' d, ' || l_pk || ' r from ' || lower(p_ref) || l_where || ' order by 1';
  end table_lov;

  -- STATIC2 list from a "col in ('A','B')" check constraint
  function enum_lov (p_table in varchar2, p_col in varchar2) return varchar2 is
    l_vals varchar2(4000);
    l_v    varchar2(200);
    l_out  varchar2(4000);
    i      pls_integer := 1;
  begin
    for k in (select search_condition_vc s from user_constraints
               where table_name = upper(p_table) and constraint_type = 'C' and search_condition_vc is not null) loop
      if regexp_like(k.s, '^\s*"?' || p_col || '"?\s+in\s*\(', 'i') then
        l_vals := k.s;
        exit;
      end if;
    end loop;
    if l_vals is null then
      return null;
    end if;
    loop
      l_v := regexp_substr(l_vals, '''([^'']*)''', 1, i, null, 1);
      exit when l_v is null;
      l_out := l_out || case when i > 1 then ',' end
            || case l_v when 'Y' then 'Yes' when 'N' then 'No' else initcap(replace(l_v, '_', ' ')) end
            || ';' || l_v;
      i := i + 1;
    end loop;
    return 'STATIC2:' || l_out;
  end enum_lov;

  function nice_label (p_col in varchar2) return varchar2 is
    l varchar2(200) := initcap(replace(p_col, '_', ' '));
  begin
    l := regexp_replace(l, ' Id$', '');
    l := replace(l, ' Pct', ' %');
    l := regexp_replace(l, ' No$', ' No.');
    for w in (select column_value w from table(apex_t_varchar2('Uom','Pr','Po','Qcs','Igp','Irn','Grn','Gl','Wht','Fc','Dc','Ntn','Ap','Mtd','Grni'))) loop
      l := regexp_replace(l, '(^| )' || w.w || '( |$)', '\1' || upper(w.w) || '\2');
    end loop;
    return l;
  end nice_label;

  function is_money (p_col in varchar2) return boolean is
  begin
    return regexp_like(p_col, '(AMOUNT|VALUE|TOTAL|BALANCE|DEBIT|CREDIT|PAYABLE|CHARGES|_ALLOC$|LIMIT|GOODS|BASE_TAX|PURCHASES|PAYABLES|_FC$|UPLIFT)')
       and not regexp_like(p_col, '(_ID|_PCT|QTY|_NO)$');
  end is_money;

  function is_rate (p_col in varchar2) return boolean is
  begin
    return regexp_like(p_col, '(RATE|COST)$') and not regexp_like(p_col, '(EXCH_RATE|_PCT)$');
  end is_rate;

  function in_list (p_list in varchar2, p_val in varchar2) return boolean is
  begin
    return instr(',' || upper(replace(p_list, ' ')) || ',', ',' || upper(p_val) || ',') > 0;
  end in_list;

  function list_value (p_pairs in varchar2, p_key in varchar2) return varchar2 is
  begin
    -- p_pairs: KEY=Value;KEY2=Value2
    return regexp_substr(';' || p_pairs || ';', ';' || p_key || '=([^;]*);', 1, 1, 'i', 1);
  end list_value;

  function col_ident (p_n in number) return varchar2 is
  begin
    if p_n <= 26 then
      return chr(64 + p_n);
    end if;
    return chr(64 + trunc((p_n - 1) / 26)) || chr(65 + mod(p_n - 1, 26));
  end col_ident;

  function quoted_list (p_csv in varchar2) return varchar2 is
  begin
    return '''' || replace(replace(p_csv, ' '), ',', ''',''') || '''';
  end quoted_list;

  -- ---------------------------------------------------------------------------
  -- column specification
  -- ---------------------------------------------------------------------------
  procedure reset_cols is
  begin
    g_cols.delete;
  end reset_cols;

  procedure c (p_name in varchar2, p_label in varchar2 default null, p_mode in varchar2 default 'E',
               p_lov in varchar2 default null, p_default in varchar2 default null, p_expr in varchar2 default null,
               p_width in number default null, p_required in boolean default null, p_help in varchar2 default null,
               p_type in varchar2 default null) is
    l t_col;
  begin
    l.name     := upper(p_name);
    l.label    := coalesce(p_label, nice_label(upper(p_name)));
    l.cmode    := upper(p_mode);
    l.lov      := p_lov;
    l.dflt     := p_default;
    l.expr     := p_expr;
    l.width    := p_width;
    l.required := case when p_required then 'Y' when not p_required then 'N' end;
    l.help     := p_help;
    l.typ      := p_type;
    g_cols(g_cols.count + 1) := l;
  end c;

  procedure section (p_title in varchar2, p_icon in varchar2 default null, p_span in number default 12,
                     p_style in varchar2 default null) is
    l t_col;
  begin
    l.name  := '#SECTION';
    l.label := p_title;
    l.help  := p_icon;
    l.width := p_span;
    l.typ   := upper(p_style);
    g_cols(g_cols.count + 1) := l;
  end section;

  -- region template of the application's theme by name (Collapsible, Blank with Attributes ...)
  function region_template (p_name in varchar2) return number is
    l_id number;
  begin
    select region_template_id into l_id
      from apex_application_temp_region
     where application_id = c_app and template_name = p_name and rownum = 1;
    return l_id;
  exception
    when no_data_found then
      return t_reg_std;
  end region_template;

  -- ---------------------------------------------------------------------------
  -- import session
  -- ---------------------------------------------------------------------------
  procedure start_app is
  begin
    wwv_flow_imp.import_begin(
      p_version_yyyy_mm_dd => '2026.04.07',
      p_release            => '26.2.2',
      p_default_workspace_id => c_ws,
      p_default_application_id => c_app,
      p_default_id_offset  => 0,
      p_default_owner      => c_owner);
    wwv_flow_imp.g_mode := 'REPLACE';
    g_buttons.delete;
    g_titled := false;
  end start_app;

  procedure grid_titles (p_on in boolean) is
  begin
    g_titled := p_on;
  end grid_titles;

  procedure finish_app is
  begin
    wwv_flow_imp.import_end(p_auto_install_sup_obj => false);
    commit;
  end finish_app;

  -- ---------------------------------------------------------------------------
  -- shared components
  -- ---------------------------------------------------------------------------
  procedure auth_scheme (p_n in number, p_name in varchar2, p_body in varchar2, p_error in varchar2) is
  begin
    wwv_flow_imp_shared.create_security_scheme(
      p_id            => wwv_flow_imp.id(sid(30000 + p_n)),
      p_name          => p_name,
      p_scheme_type   => 'NATIVE_FUNCTION_BODY',
      p_attributes    => attrs(wwv_flow_t_varchar2('plsql_function_body', p_body)),
      p_error_message => p_error,
      p_caching       => 'BY_USER_BY_PAGE_VIEW');
    g_auth(p_name) := sid(30000 + p_n);
  end auth_scheme;

  procedure app_item (p_n in number, p_name in varchar2) is
  begin
    wwv_flow_imp_shared.create_flow_item(
      p_id               => wwv_flow_imp.id(sid(40000 + p_n)),
      p_name             => p_name,
      p_protection_level => 'I');
  end app_item;

  procedure app_process (p_n in number, p_name in varchar2, p_code in varchar2) is
  begin
    wwv_flow_imp_shared.create_flow_process(
      p_id                    => wwv_flow_imp.id(sid(50000 + p_n)),
      p_process_sequence      => p_n,
      p_process_point         => 'BEFORE_HEADER',
      p_process_type          => 'NATIVE_PLSQL',
      p_process_name          => p_name,
      p_process_sql_clob      => p_code,
      p_process_clob_language => 'PLSQL');
  end app_process;

  procedure nav (p_n in number, p_seq in number, p_label in varchar2, p_page in number default null,
                 p_icon in varchar2 default null, p_parent in number default null,
                 p_current in varchar2 default null, p_auth in varchar2 default null) is
  begin
    wwv_flow_imp_shared.create_list_item(
      p_id                          => wwv_flow_imp.id(sid(20000 + p_n)),
      p_list_id                     => wwv_flow_imp.id(c_nav_list),
      p_list_item_display_sequence  => p_seq,
      p_list_item_link_text         => p_label,
      p_list_item_link_target       => case when p_page is not null
                                         then 'f?p=&APP_ID.:' || p_page || ':&APP_SESSION.::&DEBUG.:::' end,
      p_list_item_icon              => p_icon,
      p_parent_list_item_id         => case when p_parent is not null then wwv_flow_imp.id(sid(20000 + p_parent)) end,
      p_list_item_current_type      => case when p_current is not null then 'COLON_DELIMITED_PAGE_LIST'
                                            when p_page is not null then 'TARGET_PAGE' end,
      p_list_item_current_for_pages => p_current,
      p_security_scheme             => auth_id(p_auth));
  end nav;

  -- ---------------------------------------------------------------------------
  -- pages
  -- ---------------------------------------------------------------------------
  procedure page (p_id in number, p_name in varchar2, p_auth in varchar2 default null,
                  p_parent in number default null, p_help in varchar2 default null,
                  p_css in varchar2 default null, p_js in varchar2 default null,
                  p_mode in varchar2 default null) is
    l_bc number;
  begin
    g_page := p_id;
    g_n    := 0;
    wwv_flow_imp_page.remove_page(p_flow_id => c_app, p_page_id => p_id);
    wwv_flow_imp_page.create_page(
      p_id                    => p_id,
      p_flow_id               => c_app,
      p_name                  => p_name,
      p_alias                 => lower(trim(both '-' from regexp_replace(p_name, '[^A-Za-z0-9]+', '-'))),
      p_step_title            => p_name,
      p_autocomplete_on_off   => 'OFF',
      p_step_template         => case when p_mode is null then t_page_std end,   -- dialogs use the theme default
      p_page_mode             => nvl(p_mode, 'NORMAL'),
      p_page_template_options => '#DEFAULT#',
      p_required_role         => auth_id(p_auth),
      p_protection_level      => 'C',   -- arguments must have checksum
      p_inline_css            => p_css,
      p_javascript_code_onload => p_js,
      p_help_text             => p_help);

    if p_mode is not null then
      return;                           -- a dialog has its own title bar, no breadcrumb
    end if;

    -- breadcrumb entry (also gives the page its title bar)
    wwv_flow_imp_shared.create_menu_option(
      p_id         => wwv_flow_imp.id(sid(10000 + p_id)),
      p_menu_id    => wwv_flow_imp.id(c_bc_menu),
      p_parent_id  => case when p_parent is not null then wwv_flow_imp.id(sid(10000 + p_parent)) end,
      p_short_name => p_name,
      p_link       => 'f?p=&APP_ID.:' || p_id || ':&APP_SESSION.::&DEBUG.:::',
      p_page_id    => p_id);

    l_bc := nid;
    wwv_flow_imp_page.create_page_plug(
      p_id                        => wwv_flow_imp.id(l_bc),
      p_flow_id                   => c_app,
      p_page_id                   => p_id,
      p_plug_name                 => 'Breadcrumb',
      p_region_template_options   => '#DEFAULT#:t-BreadcrumbRegion--useBreadcrumbTitle',
      p_component_template_options => '#DEFAULT#',
      p_plug_template             => t_reg_title,
      p_plug_display_sequence     => 1,
      p_plug_display_point        => 'REGION_POSITION_01',
      p_menu_id                   => wwv_flow_imp.id(c_bc_menu),
      p_plug_source_type          => 'NATIVE_BREADCRUMB',
      p_menu_template_id          => t_bc_tmpl);
  end page;

  procedure close_dialog (p_page in number, p_seq in number, p_items in varchar2 default null) is
    l_id number := nid;
  begin
    wwv_flow_imp_page.create_page_process(
      p_id               => wwv_flow_imp.id(l_id),
      p_flow_id          => c_app,
      p_flow_step_id     => p_page,
      p_process_sequence => p_seq,
      p_process_point    => 'AFTER_SUBMIT',
      p_process_type     => 'NATIVE_CLOSE_WINDOW',
      p_process_name     => 'Close Dialog',
      p_attributes       => attrs(wwv_flow_t_varchar2('items_to_return', p_items)),
      p_internal_uid     => l_id);
  end close_dialog;

  function region (p_page in number, p_name in varchar2, p_seq in number,
                   p_type in varchar2 default 'NATIVE_STATIC', p_template in number default null,
                   p_source in varchar2 default null, p_cond in varchar2 default null,
                   p_options in varchar2 default null, p_static_id in varchar2 default null,
                   p_ro_cond in varchar2 default null, p_query_type in varchar2 default null,
                   p_items_submit in varchar2 default null, p_icon in varchar2 default null,
                   p_span in number default null, p_new_row in boolean default true,
                   p_parent in number default null, p_language in varchar2 default null,
                   p_css in varchar2 default null) return number is
    l_id number := nid;
  begin
    wwv_flow_imp_page.create_page_plug(
      p_id                        => wwv_flow_imp.id(l_id),
      p_flow_id                   => c_app,
      p_page_id                   => p_page,
      p_plug_name                 => p_name,
      p_static_id                 => p_static_id,
      p_region_name               => p_static_id,   -- the DOM id that JavaScript uses
      p_region_css_classes        => p_css,
      p_parent_plug_id            => case when p_parent is not null then wwv_flow_imp.id(p_parent) end,
      p_region_template_options   => nvl(p_options, '#DEFAULT#')
                                     || case when p_icon is not null then ':t-Region--showIcon' end,
      p_component_template_options => '#DEFAULT#',
      p_plug_template             => nvl(p_template, t_reg_std),
      p_plug_display_sequence     => p_seq,
      p_plug_display_point        => case when p_parent is null then 'BODY' else 'SUB_REGIONS' end,
      p_plug_new_grid_row         => p_new_row,
      p_plug_grid_column_span     => p_span,
      p_icon_css_classes          => p_icon,
      p_query_type                => p_query_type,
      p_plug_source               => p_source,
      p_function_body_language    => p_language,
      p_plug_source_type          => p_type,
      p_plug_item_display_point   => 'BELOW',   -- without it APEX renders none of the region's items
      p_attributes                => case when p_type = 'NATIVE_STATIC'
                                       then attrs(wwv_flow_t_varchar2('output_as', 'HTML', 'expand_shortcuts', 'N')) end,
      p_ajax_items_to_submit      => p_items_submit,
      p_plug_display_condition_type => plsql_cond_type(p_cond),
      p_plug_display_when_condition => p_cond,
      p_plug_display_when_cond2   => plsql_lang(p_cond),
      p_plug_read_only_when_type  => plsql_cond_type(p_ro_cond),
      p_plug_read_only_when       => p_ro_cond,
      p_plug_read_only_when2      => plsql_lang(p_ro_cond));
    return l_id;
  end region;

  procedure item (p_page in number, p_region in number, p_name in varchar2, p_label in varchar2,
                  p_type in varchar2, p_seq in number, p_lov in varchar2 default null,
                  p_required in boolean default false, p_span in number default null,
                  p_new_line in boolean default false, p_ro_always in boolean default false,
                  p_format in varchar2 default null, p_default in varchar2 default null,
                  p_cascade in varchar2 default null, p_help in varchar2 default null,
                  p_html in boolean default false, p_max in number default null, p_height in number default null) is
    l_attr clob;
    l_hidden boolean := p_type = 'NATIVE_HIDDEN';
  begin
    l_attr := case p_type
      -- ROW_VERSION is refreshed in the browser after a line grid saves (see ig), so it
      -- cannot be value-protected; it is only an optimistic-lock token.
      when 'NATIVE_HIDDEN'       then attrs(wwv_flow_t_varchar2('value_protected',
                                                                  case when p_name like '%\_ROW\_VERSION' escape '\' then 'N' else 'Y' end))
      when 'NATIVE_TEXT_FIELD'   then attrs(wwv_flow_t_varchar2('disabled', 'N', 'submit_when_enter_pressed', 'N',
                                                                  'subtype', 'TEXT', 'trim_spaces', 'BOTH'))
      when 'NATIVE_DISPLAY_ONLY' then attrs(wwv_flow_t_varchar2('based_on', 'VALUE',
                                                                  'format', case when p_html then 'HTML' else 'PLAIN' end,
                                                                  'send_on_page_submit', 'N'))
    end;
    wwv_flow_imp_page.create_page_item(
      p_id                     => wwv_flow_imp.id(nid),
      p_flow_id                => c_app,
      p_flow_step_id           => p_page,
      p_name                   => p_name,
      p_item_sequence          => p_seq,
      p_item_plug_id           => wwv_flow_imp.id(p_region),
      p_prompt                 => p_label,
      p_display_as             => p_type,
      p_lov                    => p_lov,
      p_lov_display_null       => case when p_lov is not null then 'YES' end,
      p_lov_null_text          => case when p_lov is not null then '- Select -' end,
      p_lov_cascade_parent_items => p_cascade,
      p_ajax_items_to_submit   => p_cascade,
      p_ajax_optimize_refresh  => case when p_cascade is not null then 'Y' end,
      p_cSize                  => 30,
      p_cMaxlength             => p_max,
      p_cHeight                => case when p_type = 'NATIVE_TEXTAREA' then nvl(p_height, 3) end,
      p_begin_on_new_line      => case when p_new_line then 'Y' else 'N' end,
      p_colspan                => case when not l_hidden then p_span end,
      p_field_template         => case when l_hidden then null when p_required then t_lbl_req else t_lbl_opt end,
      p_item_template_options  => '#DEFAULT#',
      p_is_required            => p_required,
      p_format_mask            => coalesce(p_format, case when p_type = 'NATIVE_DATE_PICKER_APEX' then c_date end),
      p_item_default           => p_default,
      p_item_default_type      => case when p_default is not null then 'EXPRESSION' end,
      p_item_default_language  => case when p_default is not null then 'PLSQL' end,
      p_read_only_when_type    => case when p_ro_always then 'ALWAYS' end,
      p_is_persistent          => 'Y',
      p_protection_level       => 'N',
      p_help_text              => p_help,
      p_attributes             => l_attr);
  end item;

  procedure button (p_page in number, p_region in number, p_name in varchar2, p_label in varchar2,
                    p_seq in number, p_hot in boolean default false, p_cond in varchar2 default null,
                    p_confirm in varchar2 default null, p_url in varchar2 default null,
                    p_icon in varchar2 default null, p_danger in boolean default false,
                    p_position in varchar2 default 'NEXT') is
    l_id      number := nid;
    l_name    varchar2(100) := upper(p_name);
    -- one icon per action everywhere in the module, unless the page names its own
    l_icon    varchar2(100) := coalesce(p_icon, case
                                 when l_name in ('SAVE')                      then 'fa-save'
                                 when l_name in ('CREATE', 'ADD')             then 'fa-plus'
                                 when l_name in ('EDIT')                      then 'fa-pencil'
                                 when l_name in ('DELETE')                    then 'fa-trash-o'
                                 when l_name in ('APPROVE')                   then 'fa-check'
                                 when l_name in ('REJECT')                    then 'fa-times'
                                 when l_name in ('CANCEL_DOC', 'CANCEL')      then 'fa-ban'
                                 when l_name in ('SHORT_CLOSE')               then 'fa-minus-circle'
                                 when l_name in ('PRINT')                     then 'fa-print'
                                 when l_name in ('BACK')                      then 'fa-chevron-left'
                               end);
    -- approving and posting are the "go" actions: green; cancelling / rejecting stay red
    l_success boolean := l_name in ('APPROVE', 'POST_DOC');
  begin
    g_buttons(p_page || ':' || l_name) := l_id;
    wwv_flow_imp_page.create_page_button(
      p_id                      => wwv_flow_imp.id(l_id),
      p_flow_id                 => c_app,
      p_flow_step_id            => p_page,
      p_button_sequence         => p_seq,
      p_button_plug_id          => wwv_flow_imp.id(p_region),
      p_button_name             => l_name,
      p_button_action           => case when p_url is null then 'SUBMIT' else 'REDIRECT_URL' end,
      p_button_template_options => '#DEFAULT#' || case when p_danger then ':t-Button--danger'
                                                       when l_success then ':t-Button--success' end
                                   || case when l_icon is not null then ':t-Button--iconLeft' end,
      p_button_template_id      => case when l_icon is not null then t_btn_icon else t_btn_text end,
      p_button_is_hot           => case when p_hot and not l_success then 'Y' else 'N' end,
      p_button_image_alt        => p_label,
      p_button_position         => p_position,
      p_button_redirect_url     => p_url,
      p_icon_css_classes        => l_icon,
      p_confirm_message         => p_confirm,
      p_confirm_style           => case when p_confirm is not null then case when p_danger then 'danger' else 'information' end end,
      p_button_condition        => p_cond,
      p_button_condition2       => plsql_lang(p_cond),
      p_button_condition_type   => plsql_cond_type(p_cond));
  end button;

  procedure process (p_page in number, p_name in varchar2, p_code in varchar2, p_seq in number,
                     p_point in varchar2 default 'AFTER_SUBMIT', p_button in varchar2 default null,
                     p_cond in varchar2 default null, p_success in varchar2 default null,
                     p_region in number default null) is
    l_id number := nid;
  begin
    wwv_flow_imp_page.create_page_process(
      p_id                      => wwv_flow_imp.id(l_id),
      p_flow_id                 => c_app,
      p_flow_step_id            => p_page,
      p_process_sequence        => p_seq,
      p_process_point           => p_point,
      p_region_id               => case when p_region is not null then wwv_flow_imp.id(p_region) end,
      p_process_type            => 'NATIVE_PLSQL',
      p_process_name            => p_name,
      p_process_sql_clob        => p_code,
      p_process_clob_language   => 'PLSQL',
      p_error_display_location  => 'INLINE_IN_NOTIFICATION',
      p_process_when_button_id  => case when p_button is not null
                                     then wwv_flow_imp.id(g_buttons(p_page || ':' || upper(p_button))) end,
      p_process_when            => p_cond,
      p_process_when_type       => plsql_cond_type(p_cond),
      p_process_when2           => plsql_lang(p_cond),
      p_process_success_message => p_success,
      p_internal_uid            => l_id);
  end process;

  procedure branch (p_page in number, p_url in varchar2, p_seq in number, p_button in varchar2 default null) is
    l_id number := nid;
  begin
    wwv_flow_imp_page.create_page_branch(
      p_id                    => wwv_flow_imp.id(l_id),
      p_flow_id               => c_app,
      p_flow_step_id          => p_page,
      p_branch_name           => 'Go ' || p_seq,
      -- carry the processes' success message to the target page
      p_branch_action         => p_url || case when instr(p_url, 'success_msg') = 0 then '&success_msg=#SUCCESS_MSG#' end,
      p_branch_point          => 'AFTER_PROCESSING',
      p_branch_type           => 'REDIRECT_URL',
      p_branch_sequence       => p_seq,
      p_branch_when_button_id => case when p_button is not null
                                   then wwv_flow_imp.id(g_buttons(p_page || ':' || upper(p_button))) end);
  end branch;

  -- ---------------------------------------------------------------------------
  -- UI building blocks
  -- ---------------------------------------------------------------------------
  function action_bar (p_page in number, p_seq in number default 15) return number is
  begin
    return region(p_page, 'Actions', p_seq,
                  p_options => '#DEFAULT#:t-Region--removeHeader js-removeLandmark:t-Region--noBorder',
                  p_css => 'erp-actionbar');
  end action_bar;

  -- the header strip of a document page; refreshed by the line grids after they save
  procedure doc_banner (p_page in number, p_doc_type in varchar2, p_pk_item in varchar2) is
    l_reg number;
  begin
    l_reg := region(p_page, 'Document', 5, 'NATIVE_DYNAMIC_CONTENT',
                    p_source => 'return erp_ui.doc_banner(''' || p_doc_type || ''', :' || upper(p_pk_item) || ');',
                    p_language => 'PLSQL', p_static_id => 'erp_banner', p_items_submit => upper(p_pk_item),
                    p_options => '#DEFAULT#:t-Region--removeHeader js-removeLandmark:t-Region--noUI',
                    p_css => 'erp-banner-region');
  end doc_banner;

  procedure kpi_strip (p_page in number, p_doc_type in varchar2) is
    l_reg number;
  begin
    l_reg := region(p_page, 'Summary', 1, 'NATIVE_DYNAMIC_CONTENT',
                    p_source => 'return erp_ui.list_kpis(''' || p_doc_type || ''', :G_COMPANY_ID);',
                    p_language => 'PLSQL',
                    p_options => '#DEFAULT#:t-Region--removeHeader js-removeLandmark:t-Region--noUI',
                    p_css => 'erp-kpi-region');
  end kpi_strip;

  -- ---------------------------------------------------------------------------
  -- interactive report
  -- ---------------------------------------------------------------------------
  function ir (p_page in number, p_name in varchar2, p_sql in varchar2, p_seq in number,
               p_link_page in number default null, p_link_items in varchar2 default null,
               p_link_cols in varchar2 default null, p_show in varchar2 default null,
               p_labels in varchar2 default null, p_cond in varchar2 default null,
               p_search in boolean default true, p_static_id in varchar2 default null,
               p_sort in varchar2 default null, p_sort_dir in varchar2 default 'DESC',
               p_html_cols in varchar2 default null, p_rows in number default 15,
               p_items_submit in varchar2 default null, p_options in varchar2 default null,
               p_icon in varchar2 default null, p_collapse in varchar2 default null,
               p_sum in varchar2 default null) return number is
    l_reg   number;
    l_ws    number;
    l_sum   varchar2(4000);
    l_cur   integer;
    l_cnt   integer;
    l_desc  dbms_sql.desc_tab2;
    l_vis   varchar2(4000);
    l_link  varchar2(1000);
    l_name  varchar2(128);
    l_type  varchar2(10);
    l_fmt   varchar2(60);
    l_html  varchar2(400);
    l_hide  boolean;
    l_label varchar2(200);
  begin
    -- history / accounting reports below a document can fold away (C closed, E open)
    l_reg := region(p_page, p_name, p_seq, 'NATIVE_IR',
                    case when p_collapse is not null then region_template('Collapsible') else t_reg_ir end,
                    p_sql, p_cond,
                    coalesce(p_options, case upper(p_collapse) when 'C' then '#DEFAULT#:is-collapsed:t-Region--scrollBody'
                                                               when 'E' then '#DEFAULT#:is-expanded:t-Region--scrollBody' end,
                             '#DEFAULT#'),
                    p_static_id, p_query_type => 'SQL',
                    p_items_submit => p_items_submit, p_icon => p_icon,
                    p_css => case when p_collapse is not null then 'erp-fold' end);
    if p_link_page is not null then
      l_link := 'f?p=&APP_ID.:' || p_link_page || ':&APP_SESSION.::&DEBUG.:RP,' || p_link_page || ':'
             || p_link_items || ':' || regexp_replace(p_link_cols, '([A-Z0-9_]+)', '\\#\1#\\');
    end if;
    l_ws := nid;
    wwv_flow_imp_page.create_worksheet(
      p_id                     => wwv_flow_imp.id(l_ws),
      p_flow_id                => c_app,
      p_page_id                => p_page,
      p_region_id              => wwv_flow_imp.id(l_reg),
      p_max_row_count          => '1000000',
      p_pagination_type        => 'ROWS_X_TO_Y',
      p_pagination_display_pos => 'BOTTOM_RIGHT',
      p_report_list_mode       => 'TABS',
      p_lazy_loading           => false,
      p_show_search_bar        => case when p_search then 'Y' else 'N' end,
      p_show_detail_link       => case when l_link is not null then 'C' else 'N' end,
      p_detail_link            => l_link,
      p_detail_link_text       => case when l_link is not null then
                                    '<span role="img" aria-label="Open" class="fa fa-edit" title="Open"></span>' end,
      p_show_notify            => 'N',
      p_download_formats       => 'CSV:HTML:XLSX:PDF',
      p_enable_mail_download   => 'Y',
      p_owner                  => c_owner,
      p_internal_uid           => l_ws);

    l_cur := dbms_sql.open_cursor;
    dbms_sql.parse(l_cur, p_sql, dbms_sql.native);
    dbms_sql.describe_columns2(l_cur, l_cnt, l_desc);
    dbms_sql.close_cursor(l_cur);

    for i in 1 .. l_cnt loop
      l_name := l_desc(i).col_name;
      l_type := case when l_desc(i).col_type = 2 then 'NUMBER'
                     when l_desc(i).col_type in (12, 180, 181, 231) then 'DATE'
                     when l_desc(i).col_type = 112 then 'CLOB'
                     else 'STRING' end;
      l_hide := (p_show is not null and not in_list(p_show, l_name))
             or (p_show is null and (regexp_like(l_name, '_ID$') or l_name in ('ROW_VERSION')));
      l_fmt := case
                 when l_type = 'NUMBER' and is_money(l_name) then c_money
                 when l_type = 'NUMBER' and is_rate(l_name)  then '999G999G999G990D0000'
                 when l_type = 'NUMBER' and regexp_like(l_name, 'QTY') then c_qty
                 when l_desc(i).col_type = 12 then 'DD-MON-YYYY'
                 when l_desc(i).col_type in (180, 181, 231) then 'DD-MON-YYYY HH24:MI'
               end;
      l_html := case when regexp_like(l_name, '(^|_)STATUS$') and l_type = 'STRING'
                     then '<span class="erp-badge erp-#' || l_name || '#">#' || l_name || '#</span>' end;
      l_label := coalesce(list_value(p_labels, l_name), nice_label(l_name));
      wwv_flow_imp_page.create_worksheet_column(
        p_id                => wwv_flow_imp.id(nid),
        p_flow_id           => c_app,
        p_page_id           => p_page,
        p_worksheet_id      => wwv_flow_imp.id(l_ws),
        p_db_column_name    => l_name,
        p_display_order     => i * 10,
        p_column_identifier => col_ident(i),
        p_column_label      => l_label,
        p_column_type       => l_type,
        p_display_text_as   => case when l_hide then 'HIDDEN'
                                    when in_list(p_html_cols, l_name) then 'WITHOUT_MODIFICATION'
                                    else 'ESCAPE_SC' end,
        p_column_html_expression => l_html,
        p_heading_alignment => case when l_type = 'NUMBER' then 'RIGHT' else 'LEFT' end,
        p_column_alignment  => case when l_type = 'NUMBER' then 'RIGHT' else 'LEFT' end,
        p_format_mask       => l_fmt,
        p_tz_dependent      => 'N',
        p_use_as_row_header => 'N');
      if not l_hide then
        l_vis := l_vis || case when l_vis is not null then ':' end || l_name;
        if l_type = 'NUMBER' and in_list(p_sum, l_name) then
          l_sum := l_sum || case when l_sum is not null then ':' end || l_name;
        end if;
      end if;
    end loop;

    wwv_flow_imp_page.create_worksheet_rpt(
      p_id               => wwv_flow_imp.id(nid),
      p_flow_id          => c_app,
      p_page_id          => p_page,
      p_worksheet_id     => wwv_flow_imp.id(l_ws),
      p_application_user => 'APXWS_DEFAULT',
      p_report_seq       => 10,
      p_report_alias     => to_char(l_ws),
      p_status           => 'PUBLIC',
      p_is_default       => 'Y',
      p_display_rows     => p_rows,
      p_report_columns   => l_vis,
      p_sum_columns_on_break => l_sum,
      p_sort_column_1    => p_sort,
      p_sort_direction_1 => case when p_sort is not null then p_sort_dir end);
    return l_reg;
  end ir;

  -- ---------------------------------------------------------------------------
  -- interactive grid
  -- ---------------------------------------------------------------------------
  function ig (p_page in number, p_name in varchar2, p_table in varchar2, p_pk in varchar2,
               p_sql in varchar2, p_seq in number, p_fk in varchar2 default null,
               p_parent_item in varchar2 default null, p_ops in varchar2 default 'i:u:d',
               p_ro_cond in varchar2 default null, p_after in varchar2 default null,
               p_dml in varchar2 default null, p_cond in varchar2 default null,
               p_add_label in varchar2 default null, p_static_id in varchar2 default null,
               p_company in boolean default true, p_icon in varchar2 default null,
               p_recalc in varchar2 default null) return number is
    l_reg     number;
    l_grid    number;
    l_rpt     number;
    l_view    number;
    l_cur     integer;
    l_cnt     integer;
    l_desc    dbms_sql.desc_tab2;
    l_name    varchar2(128);
    l_k       pls_integer;
    l_col     t_col;
    l_empty   t_col;
    l_type    varchar2(60);
    l_dtype   varchar2(30);
    l_lov     varchar2(4000);
    l_lovtype varchar2(20);
    l_ref     varchar2(128);
    l_req     boolean;
    l_edit    boolean := p_ops is not null;
    l_colid   number;
    l_cols    t_map;
    l_ins_c   varchar2(32767);
    l_ins_v   varchar2(32767);
    l_upd     varchar2(32767);
    l_dml     varchar2(32767);
    l_scope   varchar2(200);
    l_identity varchar2(3);
    l_nullable varchar2(1);
    l_default varchar2(4000);
    l_tabtype varchar2(30);
    l_seq     number := 30;
    l_js      varchar2(4000);
    l_val     varchar2(4000);
    type t_ids is table of number index by pls_integer;
    l_ids     t_ids;
    l_sums    t_ids;   -- columns that get a grand total row (money columns of document lines)
  begin
    l_reg := region(p_page, p_name, p_seq, 'NATIVE_IG', case when g_titled then t_reg_std else t_reg_ir end, p_sql, p_cond,
                    case when g_titled then '#DEFAULT#:t-Region--noPadding:t-Region--scrollBody' else '#DEFAULT#' end, p_static_id,
                    p_ro_cond, 'SQL', p_parent_item, p_icon,
                    p_css => case when p_parent_item is not null then 'erp-lines' end);

    l_cur := dbms_sql.open_cursor;
    dbms_sql.parse(l_cur, p_sql, dbms_sql.native);
    dbms_sql.describe_columns2(l_cur, l_cnt, l_desc);
    dbms_sql.close_cursor(l_cur);

    if l_edit then
      l_colid := nid;
      l_ids(0) := l_colid;
      wwv_flow_imp_page.create_region_column(
        p_id => wwv_flow_imp.id(l_colid), p_flow_id => c_app, p_page_id => p_page, p_region_id => wwv_flow_imp.id(l_reg),
        p_name => 'APEX$ROW_ACTION', p_session_state_data_type => 'VARCHAR2',
        p_item_type => 'NATIVE_ROW_ACTION', p_display_sequence => 20);
      l_colid := nid;
      wwv_flow_imp_page.create_region_column(
        p_id => wwv_flow_imp.id(l_colid), p_flow_id => c_app, p_page_id => p_page, p_region_id => wwv_flow_imp.id(l_reg),
        p_name => 'APEX$ROW_SELECTOR', p_session_state_data_type => 'VARCHAR2',
        p_item_type => 'NATIVE_ROW_SELECTOR', p_display_sequence => 10,
        p_attributes => attrs(wwv_flow_t_varchar2('enable_multi_select', 'Y', 'hide_control', 'N', 'show_select_all', 'Y')));
    end if;

    for i in 1 .. l_cnt loop
      l_name := l_desc(i).col_name;
      l_k := null;
      for j in 1 .. g_cols.count loop
        if g_cols(j).name = l_name then
          l_k := j;
        end if;
      end loop;
      if l_k is not null then
        l_col := g_cols(l_k);
      else
        l_col := l_empty;
        l_col.name  := l_name;
        l_col.cmode := 'H';
        l_col.label := nice_label(l_name);
      end if;
      if l_name = upper(p_pk) then
        l_col.cmode := case when l_col.cmode = 'E' then 'E' else 'H' end;
      end if;

      l_dtype := case when l_desc(i).col_type = 2 then 'NUMBER'
                      when l_desc(i).col_type = 12 then 'DATE'
                      when l_desc(i).col_type = 180 then 'TIMESTAMP'
                      when l_desc(i).col_type = 181 then 'TIMESTAMP_TZ'
                      when l_desc(i).col_type = 231 then 'TIMESTAMP_LTZ'
                      when l_desc(i).col_type = 112 then 'CLOB'
                      else 'VARCHAR2' end;

      -- base-table facts
      l_tabtype := null; l_nullable := 'Y'; l_default := null; l_identity := 'NO';
      for t in (select data_type, nullable, data_default, identity_column, data_length, virtual_column
                  from user_tab_cols where table_name = upper(p_table) and column_name = l_name) loop
        l_tabtype  := t.data_type;
        l_nullable := t.nullable;
        l_default  := trim(t.data_default);
        l_identity := t.identity_column;
        if t.virtual_column = 'YES' and l_col.cmode = 'E' then
          l_col.cmode := 'R';
        end if;
      end loop;

      l_lov := l_col.lov;
      if l_lov is null and l_tabtype is not null and l_col.cmode in ('E', 'R') then
        l_ref := fk_table(p_table, l_name);
        if l_ref is not null then
          l_lov := table_lov(l_ref);
        else
          l_lov := enum_lov(p_table, l_name);
        end if;
      end if;
      l_lovtype := case when l_lov like 'STATIC%' then 'STATIC' when l_lov is not null then 'SQL_QUERY' end;

      l_type := case
        when l_col.cmode = 'H' then 'NATIVE_HIDDEN'
        when l_col.typ is not null then l_col.typ
        when l_lov is not null then 'NATIVE_SELECT_LIST'
        when l_col.cmode = 'R' then 'NATIVE_DISPLAY_ONLY'
        when l_dtype = 'NUMBER' then 'NATIVE_NUMBER_FIELD'
        when l_dtype like 'DATE%' or l_dtype like 'TIMESTAMP%' then 'NATIVE_DATE_PICKER_APEX'
        else 'NATIVE_TEXT_FIELD' end;

      l_req := l_col.cmode = 'E' and (l_col.required = 'Y'
               or (l_col.required is null and l_nullable = 'N' and l_default is null
                   and l_name not in ('LINE_NO', 'UOM_CODE', 'TAX_PCT') and l_identity = 'NO'));

      l_colid := nid;
      l_ids(i) := l_colid;
      if p_parent_item is not null and l_type <> 'NATIVE_HIDDEN' and l_dtype = 'NUMBER' and l_lov is null
         and is_money(l_name) and l_name <> 'CREDIT_LIMIT' then   -- limits over dates do not add up
        l_sums(i) := l_colid;
      end if;
      wwv_flow_imp_page.create_region_column(
        p_id                      => wwv_flow_imp.id(l_colid),
        p_flow_id                 => c_app,
        p_page_id                 => p_page,
        p_region_id               => wwv_flow_imp.id(l_reg),
        p_name                    => l_name,
        p_source_type             => 'DB_COLUMN',
        p_source_expression       => l_name,
        p_data_type               => l_dtype,
        p_session_state_data_type => 'VARCHAR2',
        p_is_query_only           => l_col.cmode <> 'E' and l_name <> upper(p_pk),
        p_item_type               => l_type,
        p_heading                 => case when l_type <> 'NATIVE_HIDDEN' then l_col.label end,
        p_heading_alignment       => case when l_dtype = 'NUMBER' and l_lov is null then 'RIGHT' else 'LEFT' end,
        p_display_sequence        => 30 + i * 10,
        p_value_alignment         => case when l_dtype = 'NUMBER' and l_lov is null then 'RIGHT' else 'LEFT' end,
        p_attributes              => case l_type
                                       when 'NATIVE_HIDDEN' then attrs(wwv_flow_t_varchar2('value_protected', 'Y'))
                                       when 'NATIVE_TEXT_FIELD' then attrs(wwv_flow_t_varchar2('trim_spaces', 'BOTH'))
                                       when 'NATIVE_DISPLAY_ONLY' then attrs(wwv_flow_t_varchar2('based_on', 'VALUE', 'format', 'PLAIN'))
                                     end,
        p_format_mask             => case when l_col.cmode = 'R' and l_dtype = 'NUMBER' and l_lov is null then
                                       case when is_money(l_name) then c_money
                                            when is_rate(l_name) then '999G999G999G990D0000'
                                            when regexp_like(l_name, 'QTY') then c_qty end
                                       when l_dtype = 'DATE' then c_date end,
        p_is_required             => l_req,
        p_lov_type                => l_lovtype,
        p_lov_source              => l_lov,
        p_lov_display_extra       => case when l_lov is not null then false end,
        p_lov_display_null        => case when l_lov is not null then true end,
        p_readonly_condition_type => case when l_col.cmode = 'R' and l_type <> 'NATIVE_DISPLAY_ONLY' then 'ALWAYS' end,
        p_readonly_for_each_row   => case when l_col.cmode = 'R' and l_type <> 'NATIVE_DISPLAY_ONLY' then false end,
        p_enable_filter           => l_type <> 'NATIVE_HIDDEN',
        p_filter_lov_type         => case when l_type = 'NATIVE_HIDDEN' then null when l_lov is not null then 'LOV' else 'DISTINCT' end,
        p_filter_exact_match      => case when l_type <> 'NATIVE_HIDDEN' then true end,
        p_use_as_row_header       => false,
        p_enable_sort_group       => l_type <> 'NATIVE_HIDDEN',
        p_enable_control_break    => l_type <> 'NATIVE_HIDDEN',
        p_enable_hide             => l_type <> 'NATIVE_HIDDEN',
        p_is_primary_key          => l_name = upper(p_pk),
        p_duplicate_value         => l_name <> upper(p_pk),
        p_include_in_export       => l_type <> 'NATIVE_HIDDEN',
        p_help_text               => l_col.help);

      -- DML pieces for editable base-table columns
      if l_edit and l_tabtype is not null and l_col.cmode = 'E' and not (l_name = upper(p_pk) and l_identity = 'YES') then
        -- grid values arrive as text in the column's format mask: convert explicitly,
        -- never through the session's NLS date format
        l_val := coalesce(l_col.expr, case when l_dtype = 'DATE' then 'to_date(:' || l_name || ', ''' || c_date || ''')'
                                           else ':' || l_name end);
        if l_nullable = 'N' and l_default is not null then
          l_val := 'nvl(' || l_val || ', ' || l_default || ')';
        end if;
        l_ins_c := l_ins_c || ', ' || lower(l_name);
        l_ins_v := l_ins_v || ', ' || l_val;
        if l_name <> upper(p_pk) then
          l_upd := l_upd || case when l_upd is not null then ', ' end || lower(l_name) || ' = ' || l_val;
        end if;
      end if;
    end loop;

    -- implicit columns
    if l_edit then
      if p_fk is not null then
        l_ins_c := ', ' || lower(p_fk) || l_ins_c;
        l_ins_v := ', :' || p_parent_item || l_ins_v;
      end if;
      if has_col(p_table, 'COMPANY_ID') and p_company and instr(l_ins_c, ', company_id') = 0 and p_fk is null then
        l_ins_c := ', company_id' || l_ins_c;
        l_ins_v := ', :G_COMPANY_ID' || l_ins_v;
        l_scope := ' and company_id = :G_COMPANY_ID';
      end if;
      l_ins_c := substr(l_ins_c, 3);
      l_ins_v := substr(l_ins_v, 3);
      select identity_column into l_identity from user_tab_columns
       where table_name = upper(p_table) and column_name = upper(p_pk);

      if p_dml is not null then
        l_dml := p_dml;
      else
        l_dml := 'begin' || chr(10) || '  case :APEX$ROW_STATUS' || chr(10);
        if instr(p_ops, 'i') > 0 then
          l_dml := l_dml || '  when ''C'' then' || chr(10)
                || '    insert into ' || lower(p_table) || ' (' || l_ins_c || ')' || chr(10)
                || '    values (' || l_ins_v || ')'
                || case when l_identity = 'YES' then chr(10) || '    returning ' || lower(p_pk) || ' into :' || upper(p_pk) end
                || ';' || chr(10);
        end if;
        if instr(p_ops, 'u') > 0 and l_upd is not null then
          l_dml := l_dml || '  when ''U'' then' || chr(10)
                || '    update ' || lower(p_table) || ' set ' || l_upd || chr(10)
                || '     where ' || lower(p_pk) || ' = :' || upper(p_pk) || l_scope || ';' || chr(10);
        end if;
        if instr(p_ops, 'd') > 0 then
          l_dml := l_dml || '  when ''D'' then' || chr(10)
                || '    delete from ' || lower(p_table) || ' where ' || lower(p_pk) || ' = :' || upper(p_pk) || l_scope || ';' || chr(10);
        end if;
        l_dml := l_dml || '  else null;' || chr(10) || '  end case;' || chr(10)
              || case when p_after is not null then '  ' || p_after || chr(10) end || 'end;';
      end if;
    end if;

    if p_add_label is not null then
      l_js := '  var t = $.apex.interactiveGrid.copyDefaultToolbar(), b = t.toolbarFind("selection-add-row");' || chr(10)
           || '  if (b) { b.label = "' || p_add_label || '"; b.icon = "icon-ig-add-row"; b.iconBeforeLabel = true; b.hot = true; }' || chr(10)
           || '  config.toolbarData = t;' || chr(10);
    end if;

    -- Saving lines changes the header (totals, row_version). Re-read those values so the
    -- header's Save / workflow buttons do not fail the optimistic-lock check afterwards.
    if l_edit and p_parent_item is not null and g_hdr_page = p_page and upper(p_parent_item) = g_hdr_pk_item then
      if g_hdr_done is null then
        process(p_page, 'ERP_HDR_REFRESH',
                case when p_recalc is not null then 'begin' || chr(10) || '  ' || p_recalc || substr(g_hdr_code, 6)
                     else g_hdr_code end, 10, p_point => 'ON_DEMAND');
        g_hdr_done := p_page;
      end if;
      l_js := l_js
           || '  $(document).off("interactivegridsave.erphdr").on("interactivegridsave.erphdr", function () {' || chr(10)
           || '    apex.server.process("ERP_HDR_REFRESH", {}, { dataType: "json", success: function (d) {' || chr(10)
           || '      for (var k in d) { if (apex.item(k).node) { apex.item(k).setValue(d[k], null, true); } }' || chr(10)
           -- after a recalculation the lines and the banner are read again once it has finished
           || case when p_recalc is not null then
                '      apex.region("' || p_static_id || '").refresh();' || chr(10)
                || '      if (apex.region("erp_banner")) { apex.region("erp_banner").refresh(); }' || chr(10) end
           || '    }});' || chr(10)
           || case when p_recalc is null then
                '    if (apex.region("erp_banner")) { apex.region("erp_banner").refresh(); }' || chr(10) end
           || '  });' || chr(10);
    end if;

    if l_js is not null then
      l_js := 'function(config) {' || chr(10) || l_js || '  return config;' || chr(10) || '}';
    end if;

    l_grid := nid;
    wwv_flow_imp_page.create_interactive_grid(
      p_id                     => wwv_flow_imp.id(l_grid),
      p_internal_uid           => l_grid,
      p_is_editable            => l_edit,
      p_edit_operations        => p_ops,
      p_lost_update_check_type => case when l_edit then 'VALUES' end,
      p_add_row_if_empty       => false,
      p_lazy_loading           => false,
      p_requires_filter        => false,
      p_select_first_row       => false,
      p_fixed_row_height       => true,
      p_pagination_type        => 'SCROLL',
      p_show_total_row_count   => true,
      p_show_toolbar           => true,
      p_enable_save_public_report => false,
      p_enable_subscriptions   => true,
      p_enable_flashback       => false,
      p_define_chart_view      => true,
      p_enable_download        => true,
      p_download_formats       => 'CSV:HTML:XLSX:PDF',
      p_enable_mail_download   => true,
      p_fixed_header           => 'NONE',
      p_show_icon_view         => false,
      p_show_detail_view       => false,
      p_javascript_code        => l_js);
    l_rpt := nid;
    wwv_flow_imp_page.create_ig_report(
      p_id                  => wwv_flow_imp.id(l_rpt),
      p_interactive_grid_id => wwv_flow_imp.id(l_grid),
      p_static_id           => 'primary',
      p_type                => 'PRIMARY',
      p_default_view        => 'GRID',
      p_show_row_number     => false,
      p_settings_area_expanded => false);
    l_view := nid;
    wwv_flow_imp_page.create_ig_report_view(
      p_id            => wwv_flow_imp.id(l_view),
      p_report_id     => wwv_flow_imp.id(l_rpt),
      p_view_type     => 'GRID',
      p_stretch_columns => true,
      p_srv_exclude_null_values => false,
      p_srv_only_display_columns => true,
      p_edit_mode     => false);
    if l_edit then
      wwv_flow_imp_page.create_ig_report_column(
        p_id => wwv_flow_imp.id(nid), p_view_id => wwv_flow_imp.id(l_view), p_display_seq => 0,
        p_column_id => wwv_flow_imp.id(l_ids(0)), p_is_visible => true, p_is_frozen => false);
    end if;
    for i in 1 .. l_cnt loop
      wwv_flow_imp_page.create_ig_report_column(
        p_id => wwv_flow_imp.id(nid), p_view_id => wwv_flow_imp.id(l_view), p_display_seq => i,
        p_column_id => wwv_flow_imp.id(l_ids(i)), p_is_visible => true, p_is_frozen => false);
      if l_sums.exists(i) then
        wwv_flow_imp_page.create_ig_report_aggregate(
          p_id               => wwv_flow_imp.id(nid),
          p_view_id          => wwv_flow_imp.id(l_view),
          p_tooltip          => 'Total',
          p_function         => 'SUM',
          p_column_id        => wwv_flow_imp.id(l_sums(i)),
          p_show_grand_total => true,
          p_is_enabled       => true);
      end if;
    end loop;

    if l_edit then
      process(p_page, p_name || ' - Save', l_dml, 20, p_region => l_reg, p_success => 'Changes saved.');
    end if;
    return l_reg;
  end ig;

  -- ---------------------------------------------------------------------------
  -- header form
  -- ---------------------------------------------------------------------------
  function form (p_page in number, p_title in varchar2, p_table in varchar2, p_pk in varchar2,
                 p_seq in number, p_edit_status in varchar2 default null,
                 p_save_when in varchar2 default 'SAVE', p_icon in varchar2 default null) return number is
    l_reg     number;
    l_pre     varchar2(30) := 'P' || p_page || '_';
    l_ro      varchar2(1000);
    l_sel     varchar2(32767);
    l_into    varchar2(32767);
    l_def     varchar2(32767);
    l_ins_c   varchar2(32767);
    l_ins_v   varchar2(32767);
    l_upd     varchar2(32767);
    l_scope   varchar2(200);
    l_code    varchar2(32767);
    l_acc     number := 0;
    l_span    number;
    l_new     boolean;
    l_seq     number := 100;
    l_type    varchar2(60);
    l_lov     varchar2(4000);
    l_ref     varchar2(128);
    l_req     boolean;
    l_col     t_col;
    l_dt      varchar2(128);
    l_len     number;
    l_null    varchar2(1);
    l_dflt    varchar2(4000);
    l_virtual varchar2(3);
    l_val     varchar2(4000);
    l_cond    varchar2(4000);
    l_found   boolean;
    l_expr    varchar2(4000);
    l_rsel    varchar2(32767);
    l_rw      varchar2(32767);
    l_rn      pls_integer := 1;
    l_cards   boolean := false;   -- the column specification is split into cards (SECTION)
    l_box     number;             -- region the next items go into (the form or its current card)
    l_style   varchar2(30);
    l_sacc    number := 0;        -- grid columns used by the cards on the current row
  begin
    if p_edit_status is not null then
      l_ro := 'nvl(:' || l_pre || 'STATUS, ''DRAFT'') not in (' || quoted_list(p_edit_status) || ')';
    end if;
    for i in 1 .. g_cols.count loop
      if g_cols(i).name = '#SECTION' then
        l_cards := true;
      end if;
    end loop;
    if l_cards then
      -- the cards carry the titles; the form region itself is only their container
      l_reg := region(p_page, p_title, p_seq, p_ro_cond => l_ro, p_icon => p_icon,
                      p_options => '#DEFAULT#:t-Region--removeHeader js-removeLandmark:t-Region--noUI',
                      p_css => 'erp-docform');
    else
      l_reg := region(p_page, p_title, p_seq, p_ro_cond => l_ro, p_icon => p_icon);
    end if;
    l_box := l_reg;

    item(p_page, l_reg, l_pre || upper(p_pk), null, 'NATIVE_HIDDEN', 1);
    l_sel := lower(p_pk); l_into := ':' || l_pre || upper(p_pk);
    if has_col(p_table, 'ROW_VERSION') then
      item(p_page, l_reg, l_pre || 'ROW_VERSION', null, 'NATIVE_HIDDEN', 2);
      l_sel := l_sel || ', row_version'; l_into := l_into || ', :' || l_pre || 'ROW_VERSION';
    end if;
    if has_col(p_table, 'STATUS') then
      item(p_page, l_reg, l_pre || 'STATUS', null, 'NATIVE_HIDDEN', 3);
      l_sel := l_sel || ', status'; l_into := l_into || ', :' || l_pre || 'STATUS';
      l_def := l_def || '    :' || l_pre || 'STATUS := ''DRAFT'';' || chr(10);
    end if;

    for i in 1 .. g_cols.count loop
      l_col := g_cols(i);
      l_seq := l_seq + 10;

      if l_col.name = '#SECTION' then
        l_style := l_col.typ;
        l_span  := nvl(l_col.width, 12);
        l_new   := l_sacc + l_span > 12;
        l_sacc  := case when l_new then l_span else l_sacc + l_span end;
        l_box := region(p_page, l_col.label, l_seq,
                        p_template => case when l_style in ('OPEN', 'CLOSED') then region_template('Collapsible') end,
                        p_options  => case l_style when 'OPEN'   then '#DEFAULT#:is-expanded:t-Region--scrollBody'
                                                   when 'CLOSED' then '#DEFAULT#:is-collapsed:t-Region--scrollBody'
                                                   else '#DEFAULT#:t-Region--scrollBody' end,
                        p_ro_cond  => l_ro, p_icon => l_col.help, p_span => l_span, p_new_row => l_new,
                        p_parent   => l_reg,
                        p_css      => 'erp-card' || case l_style when 'TOTALS' then ' erp-totals'
                                                                 when 'FIGURES' then ' erp-totals erp-figures'
                                                                 when 'OPEN' then ' erp-fold'
                                                                 when 'CLOSED' then ' erp-fold' end);
        l_acc := 0;
        continue;
      end if;

      if l_col.name = 'STATUS' then
        l_span := nvl(l_col.width, 4);
        l_new  := l_acc + l_span > 12;
        l_acc  := case when l_new then l_span else l_acc + l_span end;
        item(p_page, l_box, l_pre || 'STATUS_BADGE', l_col.label, 'NATIVE_DISPLAY_ONLY', l_seq,
             p_span => l_span, p_new_line => l_new, p_html => true);
        l_sel := l_sel || ', erp_app.badge(status)'; l_into := l_into || ', :' || l_pre || 'STATUS_BADGE';
        l_def := l_def || '    :' || l_pre || 'STATUS_BADGE := erp_app.badge(''DRAFT'');' || chr(10);
        continue;
      end if;

      l_found := false; l_dt := null; l_len := null; l_null := 'Y'; l_dflt := null; l_virtual := 'NO';
      for t in (select data_type, data_length, nullable, data_default, virtual_column
                  from user_tab_cols where table_name = upper(p_table) and column_name = l_col.name) loop
        l_found := true; l_dt := t.data_type; l_len := t.data_length; l_null := t.nullable;
        l_dflt := trim(t.data_default); l_virtual := t.virtual_column;
      end loop;
      if l_virtual = 'YES' and l_col.cmode = 'E' then
        l_col.cmode := 'R';
      end if;

      l_lov := l_col.lov;
      if l_lov is null and l_found and l_col.cmode in ('E', 'R') then
        l_ref := fk_table(p_table, l_col.name);
        l_lov := case when l_ref is not null then table_lov(l_ref) else enum_lov(p_table, l_col.name) end;
      end if;

      l_type := case
        when l_col.cmode = 'H' then 'NATIVE_HIDDEN'
        when l_col.typ is not null then l_col.typ
        when l_lov is not null then 'NATIVE_SELECT_LIST'
        when l_col.cmode = 'R' then 'NATIVE_DISPLAY_ONLY'
        when l_dt = 'NUMBER' then 'NATIVE_NUMBER_FIELD'
        when l_dt = 'DATE' or l_dt like 'TIMESTAMP%' then 'NATIVE_DATE_PICKER_APEX'
        when l_len > 300 then 'NATIVE_TEXTAREA'
        else 'NATIVE_TEXT_FIELD' end;

      l_req := l_col.cmode = 'E' and (l_col.required = 'Y'
               or (l_col.required is null and l_null = 'N' and l_dflt is null));
      -- amounts cards list one figure per line
      l_span := case when l_style in ('TOTALS', 'FIGURES') then 12
                     else nvl(l_col.width, case when l_type = 'NATIVE_TEXTAREA' then 12 else 4 end) end;
      l_new  := l_acc + l_span > 12;
      l_acc  := case when l_new then l_span else l_acc + l_span end;

      item(p_page, l_box, l_pre || l_col.name, l_col.label, l_type, l_seq,
           p_lov => l_lov, p_required => l_req, p_span => case when l_type <> 'NATIVE_HIDDEN' then l_span end,
           p_new_line => l_new, p_ro_always => l_col.cmode = 'R' and l_type = 'NATIVE_SELECT_LIST',
           p_help => l_col.help, p_max => case when l_dt = 'VARCHAR2' then l_len end);

      if l_found then
        l_expr := case when l_col.cmode = 'R' and l_dt = 'NUMBER' and l_lov is null and is_money(l_col.name)
                         then 'to_char(' || lower(l_col.name) || ', ''FM999G999G999G990D00'')'
                       when l_dt like 'TIMESTAMP%'
                         then 'to_char(' || lower(l_col.name) || ', ''DD-MON-YYYY HH24:MI'')'
                       when l_dt = 'DATE'
                         then 'to_char(' || lower(l_col.name) || ', ''' || c_date || ''')'
                       else lower(l_col.name) end;
        l_sel := l_sel || ', ' || l_expr;
        l_into := l_into || ', :' || l_pre || l_col.name;
        if l_col.cmode = 'R' and l_dt <> 'DATE' then
          -- read-only header values (totals) are re-read after a line grid saves
          l_rsel := l_rsel || ', ' || l_expr || ' c' || l_rn;
          l_rw   := l_rw || '      apex_json.write(''' || l_pre || l_col.name || ''', r.c' || l_rn || ');' || chr(10);
          l_rn   := l_rn + 1;
        end if;
        if l_col.dflt is not null then
          l_def := l_def || '    :' || l_pre || l_col.name || ' := ' || l_col.dflt || ';' || chr(10);
        elsif l_dflt is not null and l_virtual = 'NO'
              and lower(l_dflt) not like '%nextval%' and upper(l_dflt) not like '%ISEQ$$%' then
          l_def := l_def || '    :' || l_pre || l_col.name || ' := '
                || case when l_dt = 'DATE' then 'to_char(' || l_dflt || ', ''' || c_date || ''')' else l_dflt end
                || ';' || chr(10);
        end if;
      elsif l_col.dflt is not null then
        l_def := l_def || '    :' || l_pre || l_col.name || ' := ' || l_col.dflt || ';' || chr(10);
      end if;

      if l_found and l_col.cmode = 'E' then
        l_val := coalesce(l_col.expr, case when l_dt = 'DATE' then 'to_date(:' || l_pre || l_col.name || ', ''' || c_date || ''')'
                                           else ':' || l_pre || l_col.name end);
        if l_null = 'N' and l_dflt is not null then
          l_val := 'nvl(' || l_val || ', ' || l_dflt || ')';
        end if;
        l_ins_c := l_ins_c || ', ' || lower(l_col.name);
        l_ins_v := l_ins_v || ', ' || l_val;
        l_upd   := l_upd || case when l_upd is not null then ',' || chr(10) || '           ' end
                || lower(l_col.name) || ' = ' || l_val;
      end if;
    end loop;

    if has_col(p_table, 'COMPANY_ID') and instr(l_ins_c, ', company_id') = 0 then
      l_ins_c := ', company_id' || l_ins_c;
      l_ins_v := ', :G_COMPANY_ID' || l_ins_v;
      l_scope := ' and company_id = :G_COMPANY_ID';
    end if;
    if has_col(p_table, 'BRANCH_ID') and instr(l_ins_c, ', branch_id') = 0 then
      l_ins_c := ', branch_id' || l_ins_c;
      l_ins_v := ', :G_BRANCH_ID' || l_ins_v;
    end if;

    -- header refresh used by line grids on this page (on-demand process, created by ig)
    g_hdr_page    := p_page;
    g_hdr_done    := null;
    g_hdr_pk_item := l_pre || upper(p_pk);
    g_hdr_code    := 'begin' || chr(10)
           || '  apex_json.open_object;' || chr(10)
           || '  for r in (select '
           || case when has_col(p_table, 'ROW_VERSION') then 'row_version' else 'null' end || ' rv' || l_rsel || chr(10)
           || '              from ' || lower(p_table) || chr(10)
           || '             where ' || lower(p_pk) || ' = :' || l_pre || upper(p_pk) || l_scope || ') loop' || chr(10)
           || case when has_col(p_table, 'ROW_VERSION') then
                '      apex_json.write(''' || l_pre || 'ROW_VERSION'', r.rv);' || chr(10) end
           || l_rw
           || '  end loop;' || chr(10)
           || '  apex_json.close_object;' || chr(10)
           || 'end;';

    -- load
    l_code := 'begin' || chr(10)
           || '  if :' || l_pre || upper(p_pk) || ' is not null then' || chr(10)
           || '    select ' || l_sel || chr(10)
           || '      into ' || l_into || chr(10)
           || '      from ' || lower(p_table) || chr(10)
           || '     where ' || lower(p_pk) || ' = :' || l_pre || upper(p_pk) || l_scope || ';' || chr(10)
           || '  else' || chr(10) || nvl(l_def, '    null;' || chr(10))
           || '  end if;' || chr(10)
           || 'exception' || chr(10)
           || '  when no_data_found then' || chr(10)
           || '    raise_application_error(-20001, ''The record was not found in the current company.'');' || chr(10)
           || 'end;';
    process(p_page, 'Load ' || p_title, l_code, 10, p_point => 'BEFORE_HEADER', p_cond => ':REQUEST is null');

    -- save
    l_code := 'begin' || chr(10)
           || '  if :' || l_pre || upper(p_pk) || ' is null then' || chr(10)
           || '    insert into ' || lower(p_table) || ' (' || substr(l_ins_c, 3) || ')' || chr(10)
           || '    values (' || substr(l_ins_v, 3) || ')' || chr(10)
           || '    returning ' || lower(p_pk) || ' into :' || l_pre || upper(p_pk) || ';' || chr(10)
           || '  else' || chr(10)
           || '    update ' || lower(p_table) || chr(10)
           || '       set ' || l_upd || chr(10)
           || '     where ' || lower(p_pk) || ' = :' || l_pre || upper(p_pk) || l_scope
           || case when has_col(p_table, 'ROW_VERSION') then chr(10) || '       and row_version = :' || l_pre || 'ROW_VERSION' end
           || ';' || chr(10)
           || '    if sql%rowcount = 0 then' || chr(10)
           || '      raise_application_error(-20001, ''This record was changed by another user or session. Reload the page and try again.'');' || chr(10)
           || '    end if;' || chr(10)
           || '  end if;' || chr(10)
           || 'end;';
    l_cond := ':REQUEST in (' || quoted_list(p_save_when) || ')'
           || case when p_edit_status is not null then
                ' and nvl(:' || l_pre || 'STATUS, ''DRAFT'') in (' || quoted_list(p_edit_status) || ')' end;
    process(p_page, 'Save ' || p_title, l_code, 10, p_cond => l_cond, p_success => 'Saved.');
    return l_reg;
  end form;

  -- ---------------------------------------------------------------------------
  -- chart
  -- ---------------------------------------------------------------------------
  procedure chart (p_page in number, p_name in varchar2, p_seq in number, p_type in varchar2,
                   p_sql in varchar2, p_label_col in varchar2, p_value_col in varchar2,
                   p_series in varchar2, p_span in number default 6, p_new_row in boolean default true,
                   p_orientation in varchar2 default 'vertical') is
    l_reg   number;
    l_chart number;
  begin
    l_reg := region(p_page, p_name, p_seq, 'NATIVE_JET_CHART', t_reg_std, p_span => p_span, p_new_row => p_new_row);
    l_chart := nid;
    wwv_flow_imp_page.create_jet_chart(
      p_id                       => wwv_flow_imp.id(l_chart),
      p_region_id                => wwv_flow_imp.id(l_reg),
      p_chart_type               => p_type,
      p_height                   => '320',
      p_animation_on_display     => 'auto',
      p_animation_on_data_change => 'auto',
      p_orientation              => p_orientation,
      p_data_cursor              => 'auto',
      p_data_cursor_behavior     => 'auto',
      p_hide_and_show_behavior   => 'none',
      p_hover_behavior           => 'dim',
      p_stack                    => 'off',
      p_connect_nulls            => 'Y',
      p_value_position           => 'auto',
      p_sorting                  => 'label-asc',
      p_fill_multi_series_gaps   => true,
      p_zoom_and_scroll          => 'off',
      p_tooltip_rendered         => 'Y',
      p_show_series_name         => true,
      p_show_group_name          => true,
      p_show_value               => true,
      p_legend_rendered          => case when p_type in ('pie', 'donut') then 'on' else 'off' end,
      p_legend_position          => 'auto',
      p_pie_other_threshold      => case when p_type in ('pie', 'donut') then 0 end,
      p_pie_selection_effect     => case when p_type in ('pie', 'donut') then 'highlight' end,
      p_no_data_found_message    => 'No data yet.');
    wwv_flow_imp_page.create_jet_chart_series(
      p_id                        => wwv_flow_imp.id(nid),
      p_chart_id                  => wwv_flow_imp.id(l_chart),
      p_seq                       => 10,
      p_name                      => p_series,
      p_data_source_type          => 'SQL',
      p_data_source               => p_sql,
      p_items_value_column_name   => p_value_col,
      p_items_label_column_name   => p_label_col,
      p_items_label_rendered      => false,
      p_assigned_to_y2            => 'off',
      p_line_type                 => 'auto',
      p_marker_rendered           => 'auto',
      p_marker_shape              => 'auto');
    if p_type not in ('pie', 'donut') then
      wwv_flow_imp_page.create_jet_chart_axis(
        p_id => wwv_flow_imp.id(nid), p_chart_id => wwv_flow_imp.id(l_chart), p_axis => 'x',
        p_is_rendered => 'on', p_format_scaling => 'auto', p_scaling => 'linear', p_baseline_scaling => 'zero',
        p_major_tick_rendered => 'on', p_minor_tick_rendered => 'off', p_tick_label_rendered => 'on',
        p_tick_label_rotation => 'auto', p_tick_label_position => 'outside');
      wwv_flow_imp_page.create_jet_chart_axis(
        p_id => wwv_flow_imp.id(nid), p_chart_id => wwv_flow_imp.id(l_chart), p_axis => 'y',
        p_is_rendered => 'on', p_format_type => 'decimal', p_decimal_places => 0, p_format_scaling => 'auto',
        p_scaling => 'linear', p_baseline_scaling => 'zero', p_position => 'auto',
        p_major_tick_rendered => 'on', p_minor_tick_rendered => 'off', p_tick_label_rendered => 'on');
    end if;
  end chart;

end erp_apex_gen;
/
