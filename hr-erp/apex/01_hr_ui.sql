-- =============================================================================
-- VisionFlow ERP - HR and Payroll: document banners (display only). Re-runnable.
-- =============================================================================
create or replace package pkg_hr_ui authid definer as
  function banner (p_kind in varchar2, p_id in number) return clob;
end pkg_hr_ui;
/
create or replace package body pkg_hr_ui as

  function money (p in number) return varchar2 is
  begin
    return to_char(nvl(p, 0), 'FM999G999G999G990D00');
  end money;

  function banner (p_kind in varchar2, p_id in number) return clob is
    l_company number := nv('G_COMPANY_ID');
    l_title   varchar2(60);
    l_icon    varchar2(40);
    l_steps   varchar2(200);
    l_no      varchar2(200);
    l_status  varchar2(20);
    l_meta    varchar2(4000);
    l_figs    varchar2(4000);
    l_html    varchar2(32767);
    l_found   boolean := false;
    l_print   boolean := false;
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
    case p_kind
    when 'EMP' then
      l_title := 'Employee'; l_icon := 'fa-user';
      for r in (select e.*, d.dept_name, g.name designation from hr_employee e
                  left join erp_departments d on d.dept_id = e.dept_id
                  left join hr_setup g on g.setup_id = e.designation_id
                 where e.employee_id = p_id and e.company_id = l_company) loop
        l_found := true; l_no := r.full_name; l_status := r.emp_status;
        meta('fa-id-card-o', 'Code', r.emp_code);
        meta('fa-building-o', 'Department', r.dept_name);
        meta('fa-briefcase', 'Designation', r.designation);
        meta('fa-calendar-o', 'Joined', to_char(r.join_date, 'DD-MON-YYYY'));
        fig('Basic Salary', money(r.basic_salary), true);
      end loop;
    when 'LEAVE' then
      l_title := 'Leave Request'; l_icon := 'fa-plane'; l_steps := 'DRAFT,SUBMITTED,APPROVED';
      for r in (select x.*, e.full_name, t.name leave_name from hr_entry x
                  join hr_employee e on e.employee_id = x.employee_id
                  left join hr_setup t on t.setup_id = x.leave_type_id
                 where x.entry_id = p_id and x.company_id = l_company) loop
        l_found := true; l_no := r.full_name; l_status := r.status;
        meta('fa-tag', 'Type', r.leave_name);
        meta('fa-calendar-o', 'From', to_char(r.date_from, 'DD-MON-YYYY'));
        meta('fa-calendar-o', 'To', to_char(nvl(r.date_to, r.date_from), 'DD-MON-YYYY'));
        fig('Days', to_char(nvl(r.date_to, r.date_from) - r.date_from + 1), true);
        if r.leave_type_id is not null then
          fig('Left This Year', nvl(to_char(pkg_hr.leave_balance(r.employee_id, r.leave_type_id, extract(year from r.date_from))), '-'));
        end if;
      end loop;
    when 'ADV' then
      l_title := 'Loan / Advance'; l_icon := 'fa-money'; l_steps := 'DRAFT,PAID';
      for r in (select a.*, e.full_name from hr_advance a join hr_employee e on e.employee_id = a.employee_id
                 where a.advance_id = p_id and a.company_id = l_company) loop
        l_found := true; l_print := true; l_no := r.advance_no; l_status := r.status;
        meta('fa-user', 'Employee', r.full_name);
        fig('Amount', money(r.amount), true);
        fig('Balance', money(case when r.status = 'PAID' then r.amount - r.recovered else 0 end));
      end loop;
    when 'RUN' then
      l_title := 'Payroll Run'; l_icon := 'fa-users'; l_steps := 'DRAFT,APPROVED,POSTED,PAID';
      for r in (select p.*, s.n, s.gross, s.net from hr_payrun p
                  left join (select payrun_id, count(*) n, sum(gross) gross, sum(net_pay) net from hr_payslip group by payrun_id) s
                    on s.payrun_id = p.payrun_id
                 where p.payrun_id = p_id and p.company_id = l_company) loop
        l_found := true; l_print := true; l_no := r.run_no; l_status := r.status;
        meta('fa-calendar-o', 'Month', to_char(r.pay_month, 'FMMonth YYYY'));
        meta('fa-users', 'Employees', to_char(nvl(r.n, 0)));
        fig('Gross', money(r.gross));
        fig('Net Pay', money(r.net), true);
      end loop;
    end case;

    if not l_found then
      l_no := 'New ' || l_title;
      l_status := case when p_kind = 'EMP' then 'ACTIVE' else 'DRAFT' end;
      l_meta := '<span><span class="fa fa-info-circle" aria-hidden="true"></span>Fill in the details below and click Save.</span>';
    end if;

    l_html := '<div class="erp-banner"><div class="erp-banner-head"><div class="erp-banner-id"><span class="erp-banner-icon fa ' || l_icon
              || '" aria-hidden="true"></span><div><div class="erp-banner-type">' || l_title || '</div><div class="erp-banner-no">'
              || apex_escape.html(l_no) || ' ' || erp_app.badge(l_status) || '</div><div class="erp-banner-meta">' || l_meta
              || '</div></div></div><div class="erp-banner-side">' || l_figs
              || case when l_print then '<button type="button" class="t-Button t-Button--icon t-Button--iconLeft js-erp-print erp-print">'
                   || '<span class="t-Icon t-Icon--left fa fa-print" aria-hidden="true"></span><span class="t-Button-label">Print</span></button>' end
              || '</div></div>';
    if l_steps is not null then
      l_html := l_html || '<ol class="erp-steps" aria-label="Workflow">';
      l_pos := instr(',' || l_steps || ',', ',' || l_status || ',');
      for i in 1 .. regexp_count(l_steps, ',') + 1 loop
        l_step := regexp_substr(l_steps, '[^,]+', 1, i);
        l_html := l_html || '<li' || case when l_pos > 0 and instr(',' || l_steps || ',', ',' || l_step || ',') < l_pos then ' class="is-done"'
                                          when l_step = l_status then ' class="' || case when i = regexp_count(l_steps, ',') + 1 then 'is-done' else 'is-current' end || '"' end
                  || '>' || initcap(l_step) || '</li>';
      end loop;
      if l_pos = 0 then
        l_html := l_html || '<li class="is-bad">' || initcap(l_status) || '</li>';
      end if;
      l_html := l_html || '</ol>';
    end if;
    return l_html || '</div>';
  end banner;
end pkg_hr_ui;
/
