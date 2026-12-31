-- =============================================================================
-- VisionFlow ERP - HR and Payroll: security, menu and pages 160-170 of app 110951.
-- Uses the Purchase page generator (GEN). Re-runnable.
-- =============================================================================
declare
  procedure scheme (p_n in number, p_name in varchar2, p_roles in varchar2, p_error in varchar2) is
  begin
    gen.auth_scheme(p_n, p_name,
      'if v(''G_COMPANY_ID'') is null then erp_app.load_context; end if;' || chr(10) ||
      'for r in (select column_value role_code from table(apex_string.split(''' || p_roles || ''', '',''))) loop' || chr(10) ||
      '  if erp_sec.has_role_yn(r.role_code, v(''G_COMPANY_ID'')) = ''Y'' then return true; end if;' || chr(10) ||
      'end loop;' || chr(10) ||
      'return false;',
      p_error);
  end scheme;
begin
  gen.start_app;
  scheme(17, 'HR User', 'HR_USER,HR_MANAGER,ACCOUNTANT,FINANCE_MANAGER,ERP_ADMIN', 'You need an HR role to open this page.');
  scheme(18, 'HR Payroll', 'HR_MANAGER,ACCOUNTANT,FINANCE_MANAGER,ERP_ADMIN', 'Salary information is for HR managers and accounts.');
  gen.nav(290, 45, 'HR & Payroll', null, 'fa-users', p_auth => 'HR User');
  gen.nav(291, 1, 'Employees',        160, null, 290, '160,161', 'HR Payroll');
  gen.nav(292, 2, 'Attendance',       170, null, 290, p_auth => 'HR User');
  gen.nav(293, 3, 'Leave Requests',   162, null, 290, '162,163', 'HR User');
  gen.nav(294, 4, 'Loans & Advances', 164, null, 290, '164,165', 'HR Payroll');
  gen.nav(295, 5, 'Payroll Runs',     166, null, 290, '166,167', 'HR Payroll');
  gen.nav(296, 6, 'Payroll Register', 168, null, 290, p_auth => 'HR Payroll');
  gen.nav(297, 7, 'HR Setup',         169, null, 290, p_auth => 'HR Payroll');
  gen.finish_app;
end;
/

-- 160 / 161 Employees --------------------------------------------------------------
declare
  r number;
  a number;
  c_dept constant varchar2(300) := 'select dept_code || '' - '' || dept_name d, dept_id r from erp_departments where company_id = :G_COMPANY_ID and is_active = ''Y'' order by 1';
  c_des  constant varchar2(300) := 'select name d, setup_id r from hr_setup where company_id = :G_COMPANY_ID and kind = ''DESIGNATION'' and is_active = ''Y'' order by 1';
  c_cmp  constant varchar2(400) := 'select case kind when ''EARNING'' then ''Earning: '' else ''Deduction: '' end || name d, setup_id r from hr_setup where company_id = :G_COMPANY_ID and kind in (''EARNING'', ''DEDUCTION'') and is_active = ''Y'' order by 1';
  c_gen  constant varchar2(200) := 'select ''Male'' d, ''M'' r from dual union all select ''Female'', ''F'' from dual union all select ''Other'', ''O'' from dual';
  c_st   constant varchar2(200) := 'select ''Active'' d, ''ACTIVE'' r from dual union all select ''Left'', ''LEFT'' from dual';
  c_pm   constant varchar2(200) := 'select ''Bank'' d, ''BANK'' r from dual union all select ''Cash'', ''CASH'' from dual';
  c_yn   constant varchar2(100) := 'select ''Yes'' d, ''Y'' r from dual union all select ''No'', ''N'' from dual';
  c_ban  constant varchar2(100) := '#DEFAULT#:t-Region--removeHeader js-removeLandmark:t-Region--noUI';
begin
  gen.start_app;
  gen.page(160, 'Employees', 'HR Payroll', p_help => 'Employee records with their salary details.');
  r := gen.ir(160, 'Employees',
    'select e.employee_id, e.emp_code, e.full_name, d.dept_name, g.name designation, e.join_date, e.basic_salary, e.phone,' || chr(10) ||
    '       erp_app.badge(e.emp_status) state' || chr(10) ||
    '  from hr_employee e left join erp_departments d on d.dept_id = e.dept_id left join hr_setup g on g.setup_id = e.designation_id' || chr(10) ||
    ' where e.company_id = :G_COMPANY_ID',
    10, p_link_page => 161, p_link_items => 'P161_EMPLOYEE_ID', p_link_cols => 'EMPLOYEE_ID', p_sort => 'EMP_CODE', p_html_cols => 'STATE',
    p_labels => 'EMP_CODE=Code;FULL_NAME=Name;DEPT_NAME=Department;JOIN_DATE=Joined;BASIC_SALARY=Basic Salary;STATE=Status',
    p_icon => 'fa-users');
  gen.button(160, r, 'CREATE', 'New Employee', 10, p_icon => 'fa-plus',
             p_url => 'f?p=&APP_ID.:161:&APP_SESSION.::&DEBUG.:RP,161::', p_position => 'RIGHT_OF_IR_SEARCH_BAR');

  gen.page(161, 'Employee', 'HR Payroll', p_parent => 160,
           p_help => 'Save the employee, then add the allowances and deductions paid every month.');
  r := gen.region(161, 'Document', 5, 'NATIVE_DYNAMIC_CONTENT', p_source => 'return pkg_hr_ui.banner(''EMP'', :P161_EMPLOYEE_ID);',
                  p_language => 'PLSQL', p_static_id => 'erp_banner', p_items_submit => 'P161_EMPLOYEE_ID', p_options => c_ban, p_css => 'erp-banner-region');
  gen.reset_cols;
  gen.section('Person', 'fa-user', 12);
  gen.c('EMP_CODE', 'Employee Code', p_help => 'Left empty, a code is given automatically.');
  gen.c('FULL_NAME', 'Full Name', p_width => 8);
  gen.c('FATHER_NAME', 'Father''s Name');
  gen.c('CNIC', 'CNIC');
  gen.c('DATE_OF_BIRTH', 'Date of Birth');
  gen.c('GENDER', 'Gender', p_lov => c_gen);
  gen.c('PHONE', 'Phone');
  gen.c('EMAIL', 'Email');
  gen.c('ADDRESS', 'Address', p_width => 12);
  gen.section('Job and Pay', 'fa-briefcase', 12);
  gen.c('DEPT_ID', 'Department', p_lov => c_dept);
  gen.c('DESIGNATION_ID', 'Designation', p_lov => c_des);
  gen.c('EMP_STATUS', 'Status', p_lov => c_st);
  gen.c('JOIN_DATE', 'Joining Date');
  gen.c('LEAVE_DATE', 'Leaving Date');
  gen.c('BASIC_SALARY', 'Basic Salary (monthly)');
  gen.c('PAY_MODE', 'Paid By', p_lov => c_pm);
  gen.c('BANK_NAME', 'Bank');
  gen.c('BANK_ACCOUNT', 'Account No.');
  gen.c('EOBI_MEMBER', 'EOBI Member', p_lov => c_yn);
  r := gen.form(161, 'Employee', 'HR_EMPLOYEE', 'EMPLOYEE_ID', 10, null, 'SAVE', 'fa-user');

  a := gen.action_bar(161);
  gen.button(161, a, 'BACK', 'Back to List', 10, p_url => 'f?p=&APP_ID.:160:&APP_SESSION.::&DEBUG.:::', p_position => 'PREVIOUS');
  gen.button(161, a, 'SAVE', 'Save', 20, p_hot => true);

  gen.reset_cols;
  gen.c('COMPONENT_ID', 'Allowance or Deduction', p_lov => c_cmp);
  gen.c('AMOUNT', 'Amount (empty = standard)');
  r := gen.ig(161, 'Monthly Allowances and Deductions', 'HR_EMP_COMPONENT', 'EMP_COMPONENT_ID',
    'select emp_component_id, component_id, amount from hr_emp_component where employee_id = :P161_EMPLOYEE_ID order by emp_component_id',
    20, 'EMPLOYEE_ID', 'P161_EMPLOYEE_ID', p_cond => ':P161_EMPLOYEE_ID is not null', p_add_label => 'Add', p_icon => 'fa-list');
  gen.branch(161, 'f?p=&APP_ID.:161:&APP_SESSION.::&DEBUG.:RP,161:P161_EMPLOYEE_ID:&P161_EMPLOYEE_ID.', 100);
  gen.finish_app;
end;
/

-- 162 / 163 Leave requests ------------------------------------------------------------
declare
  r number;
  a number;
  c_emp  constant varchar2(300) := 'select emp_code || '' - '' || full_name d, employee_id r from hr_employee where company_id = :G_COMPANY_ID order by 1';
  c_lt   constant varchar2(300) := 'select name d, setup_id r from hr_setup where company_id = :G_COMPANY_ID and kind = ''LEAVE_TYPE'' and is_active = ''Y'' order by 1';
  c_mgr  constant varchar2(100) := 'erp_sec.has_role_yn(''HR_MANAGER'', :G_COMPANY_ID) = ''Y''';
  c_edit constant varchar2(100) := ':P163_ENTRY_ID is not null and :P163_STATUS in (''DRAFT'', ''REJECTED'')';
  c_ban  constant varchar2(100) := '#DEFAULT#:t-Region--removeHeader js-removeLandmark:t-Region--noUI';
begin
  gen.start_app;
  gen.page(162, 'Leave Requests', 'HR User', p_help => 'Leave is counted in calendar days. Leave without pay reduces the salary of its month.');
  r := gen.ir(162, 'Leave Requests',
    'select x.entry_id, e.emp_code, e.full_name, t.name leave_type, x.date_from, nvl(x.date_to, x.date_from) date_to,' || chr(10) ||
    '       nvl(x.date_to, x.date_from) - x.date_from + 1 days, x.approved_by, erp_app.badge(x.status) state' || chr(10) ||
    '  from hr_entry x join hr_employee e on e.employee_id = x.employee_id left join hr_setup t on t.setup_id = x.leave_type_id' || chr(10) ||
    ' where x.company_id = :G_COMPANY_ID and x.entry_type = ''LEAVE''',
    10, p_link_page => 163, p_link_items => 'P163_ENTRY_ID', p_link_cols => 'ENTRY_ID', p_sort => 'DATE_FROM', p_html_cols => 'STATE',
    p_labels => 'EMP_CODE=Code;FULL_NAME=Employee;LEAVE_TYPE=Leave Type;DATE_FROM=From;DATE_TO=To;APPROVED_BY=Approved By;STATE=Status',
    p_icon => 'fa-plane');
  gen.button(162, r, 'CREATE', 'New Leave Request', 10, p_icon => 'fa-plus',
             p_url => 'f?p=&APP_ID.:163:&APP_SESSION.::&DEBUG.:RP,163::', p_position => 'RIGHT_OF_IR_SEARCH_BAR');

  gen.page(163, 'Leave Request', 'HR User', p_parent => 162, p_help => 'Save, then Submit. An HR manager approves or rejects.');
  r := gen.region(163, 'Document', 5, 'NATIVE_DYNAMIC_CONTENT', p_source => 'return pkg_hr_ui.banner(''LEAVE'', :P163_ENTRY_ID);',
                  p_language => 'PLSQL', p_static_id => 'erp_banner', p_items_submit => 'P163_ENTRY_ID', p_options => c_ban, p_css => 'erp-banner-region');
  gen.reset_cols;
  gen.section('Leave', 'fa-plane', 12);
  gen.c('EMPLOYEE_ID', 'Employee', p_lov => c_emp, p_width => 8);
  gen.c('STATUS', 'Status', 'R');
  gen.c('LEAVE_TYPE_ID', 'Leave Type', p_lov => c_lt);
  gen.c('DATE_FROM', 'From');
  gen.c('DATE_TO', 'To');
  gen.c('REASON', 'Reason', p_width => 12);
  gen.c('APPROVED_BY', 'Approved By', 'R');
  r := gen.form(163, 'Leave Request', 'HR_ENTRY', 'ENTRY_ID', 10, 'DRAFT,REJECTED', 'SAVE,SUBMIT_DOC', 'fa-plane');

  a := gen.action_bar(163);
  gen.button(163, a, 'BACK', 'Back to List', 10, p_url => 'f?p=&APP_ID.:162:&APP_SESSION.::&DEBUG.:::', p_position => 'PREVIOUS');
  gen.button(163, a, 'SAVE', 'Save', 20, p_hot => true, p_cond => ':P163_ENTRY_ID is null or (' || c_edit || ')');
  gen.button(163, a, 'SUBMIT_DOC', 'Submit', 30, p_cond => c_edit, p_icon => 'fa-send');
  gen.button(163, a, 'APPROVE', 'Approve', 40, p_hot => true, p_icon => 'fa-check', p_cond => ':P163_STATUS = ''SUBMITTED'' and ' || c_mgr);
  gen.button(163, a, 'REJECT', 'Reject', 50, p_danger => true, p_cond => ':P163_STATUS = ''SUBMITTED'' and ' || c_mgr);
  gen.button(163, a, 'CANCEL_DOC', 'Cancel Leave', 90, p_danger => true, p_confirm => 'Cancel this leave?',
             p_cond => ':P163_ENTRY_ID is not null and :P163_STATUS <> ''CANCELLED'' and ' || c_mgr);
  gen.process(163, 'Submit', 'pkg_hr.leave_submit(:P163_ENTRY_ID);', 30, p_button => 'SUBMIT_DOC', p_success => 'Leave submitted.');
  gen.process(163, 'Approve', 'pkg_hr.leave_approve(:P163_ENTRY_ID);', 30, p_button => 'APPROVE', p_success => 'Leave approved.');
  gen.process(163, 'Reject', 'pkg_hr.leave_reject(:P163_ENTRY_ID);', 30, p_button => 'REJECT', p_success => 'Leave rejected.');
  gen.process(163, 'Cancel', 'pkg_hr.leave_cancel(:P163_ENTRY_ID);', 30, p_button => 'CANCEL_DOC', p_success => 'Leave cancelled.');
  gen.branch(163, 'f?p=&APP_ID.:163:&APP_SESSION.::&DEBUG.:RP,163:P163_ENTRY_ID:&P163_ENTRY_ID.', 100);
  gen.finish_app;
end;
/

-- 164 / 165 Loans and advances -------------------------------------------------------------
declare
  r number;
  a number;
  c_emp  constant varchar2(300) := 'select emp_code || '' - '' || full_name d, employee_id r from hr_employee where company_id = :G_COMPANY_ID order by 1';
  c_bank constant varchar2(300) := 'select account_title d, bank_account_id r from erp_bank_accounts where company_id = :G_COMPANY_ID and is_active = ''Y'' order by 1';
  c_fin  constant varchar2(200) := '(erp_sec.has_role_yn(''ACCOUNTANT'', :G_COMPANY_ID) = ''Y'' or erp_sec.has_role_yn(''FINANCE_MANAGER'', :G_COMPANY_ID) = ''Y'')';
  c_edit constant varchar2(100) := ':P165_ADVANCE_ID is not null and :P165_STATUS = ''DRAFT''';
  c_ban  constant varchar2(100) := '#DEFAULT#:t-Region--removeHeader js-removeLandmark:t-Region--noUI';
begin
  gen.start_app;
  gen.page(164, 'Loans and Advances', 'HR Payroll', p_help => 'A paid advance is recovered from salary by monthly instalments.');
  r := gen.ir(164, 'Loans and Advances',
    'select a.advance_id, a.advance_no, a.advance_date, e.full_name, a.amount, a.installment, a.recovered,' || chr(10) ||
    '       case when a.status = ''PAID'' then a.amount - a.recovered end balance, erp_app.badge(a.status) state' || chr(10) ||
    '  from hr_advance a join hr_employee e on e.employee_id = a.employee_id where a.company_id = :G_COMPANY_ID',
    10, p_link_page => 165, p_link_items => 'P165_ADVANCE_ID', p_link_cols => 'ADVANCE_ID', p_sort => 'ADVANCE_NO', p_html_cols => 'STATE',
    p_labels => 'ADVANCE_NO=No.;ADVANCE_DATE=Date;FULL_NAME=Employee;INSTALLMENT=Instalment;STATE=Status', p_icon => 'fa-money');
  gen.button(164, r, 'CREATE', 'New Advance', 10, p_icon => 'fa-plus',
             p_url => 'f?p=&APP_ID.:165:&APP_SESSION.::&DEBUG.:RP,165::', p_position => 'RIGHT_OF_IR_SEARCH_BAR');

  gen.page(165, 'Loan / Advance', 'HR Payroll', p_parent => 164, p_help => 'Save, then an accountant pays it from a bank or cash account.');
  r := gen.region(165, 'Document', 5, 'NATIVE_DYNAMIC_CONTENT', p_source => 'return pkg_hr_ui.banner(''ADV'', :P165_ADVANCE_ID);',
                  p_language => 'PLSQL', p_static_id => 'erp_banner', p_items_submit => 'P165_ADVANCE_ID', p_options => c_ban, p_css => 'erp-banner-region');
  gen.reset_cols;
  gen.section('Advance', 'fa-money', 12);
  gen.c('ADVANCE_NO', 'No.', 'R');
  gen.c('ADVANCE_DATE', 'Date');
  gen.c('STATUS', 'Status', 'R');
  gen.c('EMPLOYEE_ID', 'Employee', p_lov => c_emp, p_width => 8);
  gen.c('AMOUNT', 'Amount');
  gen.c('INSTALLMENT', 'Monthly Instalment');
  gen.c('RECOVERED', 'Recovered So Far', 'R');
  gen.c('REMARKS', 'Remarks', p_width => 12);
  r := gen.form(165, 'Loan / Advance', 'HR_ADVANCE', 'ADVANCE_ID', 10, 'DRAFT', 'SAVE', 'fa-money');

  a := gen.action_bar(165);
  gen.item(165, a, 'P165_BANK_ID', 'Pay From', 'NATIVE_SELECT_LIST', 10, p_lov => c_bank, p_span => 4, p_new_line => true);
  gen.button(165, a, 'BACK', 'Back to List', 10, p_url => 'f?p=&APP_ID.:164:&APP_SESSION.::&DEBUG.:::', p_position => 'PREVIOUS');
  gen.button(165, a, 'SAVE', 'Save', 20, p_hot => true, p_cond => ':P165_ADVANCE_ID is null or (' || c_edit || ')');
  gen.button(165, a, 'PAY', 'Pay Advance', 30, p_icon => 'fa-check', p_cond => c_edit || ' and ' || c_fin, p_confirm => 'Pay this advance?');
  gen.button(165, a, 'CANCEL_DOC', 'Cancel Advance', 90, p_danger => true, p_confirm => 'Cancel this advance?',
             p_cond => ':P165_ADVANCE_ID is not null and :P165_STATUS <> ''CANCELLED'' and ' || c_fin);
  gen.process(165, 'Pay', 'pkg_hr.advance_pay(:P165_ADVANCE_ID, :P165_BANK_ID);', 30, p_button => 'PAY', p_success => 'Advance paid.');
  gen.process(165, 'Cancel', 'pkg_hr.advance_cancel(:P165_ADVANCE_ID);', 30, p_button => 'CANCEL_DOC', p_success => 'Advance cancelled.');
  gen.branch(165, 'f?p=&APP_ID.:165:&APP_SESSION.::&DEBUG.:RP,165:P165_ADVANCE_ID:&P165_ADVANCE_ID.', 100);
  gen.finish_app;
end;
/

-- 166 / 167 Payroll runs ---------------------------------------------------------------------
declare
  r number;
  a number;
  c_month constant varchar2(300) := 'select to_char(add_months(trunc(sysdate, ''MM''), 2 - level), ''FMMonth YYYY'') d, to_char(add_months(trunc(sysdate, ''MM''), 2 - level), ''YYYY-MM-DD'') r from dual connect by level <= 14';
  c_bank constant varchar2(300) := 'select account_title d, bank_account_id r from erp_bank_accounts where company_id = :G_COMPANY_ID and is_active = ''Y'' order by 1';
  c_mgr  constant varchar2(100) := 'erp_sec.has_role_yn(''HR_MANAGER'', :G_COMPANY_ID) = ''Y''';
  c_fin  constant varchar2(200) := '(erp_sec.has_role_yn(''ACCOUNTANT'', :G_COMPANY_ID) = ''Y'' or erp_sec.has_role_yn(''FINANCE_MANAGER'', :G_COMPANY_ID) = ''Y'')';
  c_ban  constant varchar2(100) := '#DEFAULT#:t-Region--removeHeader js-removeLandmark:t-Region--noUI';
begin
  gen.start_app;
  gen.page(166, 'Payroll Runs', 'HR Payroll',
           p_help => 'One payroll a month for the branch. Enter attendance, leave and advances first, then create the run.');
  r := gen.region(166, 'New Payroll', 5, p_cond => c_mgr, p_icon => 'fa-plus');
  gen.item(166, r, 'P166_MONTH', 'Salary Month', 'NATIVE_SELECT_LIST', 10, p_lov => c_month, p_span => 4, p_new_line => true);
  gen.item(166, r, 'P166_NEW_ID', null, 'NATIVE_HIDDEN', 20);
  gen.button(166, r, 'CREATE_RUN', 'Calculate Payroll', 10, p_hot => true, p_icon => 'fa-calculator');
  r := gen.ir(166, 'Payroll Runs',
    'select p.payrun_id, p.run_no, to_char(p.pay_month, ''FMMonth YYYY'') month,' || chr(10) ||
    '       (select count(*) from hr_payslip s where s.payrun_id = p.payrun_id) employees,' || chr(10) ||
    '       (select sum(gross) from hr_payslip s where s.payrun_id = p.payrun_id) gross,' || chr(10) ||
    '       (select sum(net_pay) from hr_payslip s where s.payrun_id = p.payrun_id) net_pay, erp_app.badge(p.status) state' || chr(10) ||
    '  from hr_payrun p where p.company_id = :G_COMPANY_ID',
    10, p_link_page => 167, p_link_items => 'P167_PAYRUN_ID', p_link_cols => 'PAYRUN_ID', p_sort => 'RUN_NO', p_html_cols => 'STATE',
    p_labels => 'RUN_NO=Run No.;NET_PAY=Net Pay;STATE=Status', p_icon => 'fa-users');
  gen.process(166, 'Create run', ':P166_NEW_ID := pkg_hr.payrun_create(to_date(:P166_MONTH, ''YYYY-MM-DD''));', 30, p_button => 'CREATE_RUN');
  gen.branch(166, 'f?p=&APP_ID.:167:&APP_SESSION.::&DEBUG.:RP,167:P167_PAYRUN_ID:&P166_NEW_ID.', 10, p_button => 'CREATE_RUN');

  gen.page(167, 'Payroll Run', 'HR Payroll', p_parent => 166,
           p_help => 'Check the payslips, Approve, Post to the ledger, then Pay. Recalculate while the run is still a draft.');
  r := gen.region(167, 'Document', 5, 'NATIVE_DYNAMIC_CONTENT', p_source => 'return pkg_hr_ui.banner(''RUN'', :P167_PAYRUN_ID);',
                  p_language => 'PLSQL', p_static_id => 'erp_banner', p_items_submit => 'P167_PAYRUN_ID', p_options => c_ban, p_css => 'erp-banner-region');
  gen.reset_cols;
  gen.section('Run', 'fa-users', 12);
  gen.c('RUN_NO', 'Run No.', 'R');
  gen.c('PAY_MONTH', 'Salary Month', 'R');
  gen.c('STATUS', 'Status', 'R');
  gen.c('PAY_DATE', 'Paid On', 'R');
  gen.c('APPROVED_BY', 'Approved By', 'R');
  gen.c('REMARKS', 'Remarks', p_width => 12);
  gen.c('CANCEL_REASON', 'Reason for Cancelling', 'R', p_width => 12);
  r := gen.form(167, 'Payroll Run', 'HR_PAYRUN', 'PAYRUN_ID', 10, 'DRAFT', 'SAVE', 'fa-users');

  a := gen.action_bar(167);
  gen.item(167, a, 'P167_BANK_ID', 'Pay Salaries From', 'NATIVE_SELECT_LIST', 10, p_lov => c_bank, p_span => 4, p_new_line => true);
  gen.item(167, a, 'P167_PAID_ON', 'Payment Date', 'NATIVE_DATE_PICKER_APEX', 20, p_span => 3);
  gen.item(167, a, 'P167_REASON', 'Reason (needed to cancel)', 'NATIVE_TEXTAREA', 30, p_span => 12, p_new_line => true, p_height => 2);
  gen.button(167, a, 'BACK', 'Back to List', 10, p_url => 'f?p=&APP_ID.:166:&APP_SESSION.::&DEBUG.:::', p_position => 'PREVIOUS');
  gen.button(167, a, 'SAVE', 'Save', 20, p_cond => ':P167_PAYRUN_ID is not null and :P167_STATUS = ''DRAFT''');
  gen.button(167, a, 'RECALC', 'Recalculate', 30, p_icon => 'fa-refresh', p_cond => ':P167_STATUS = ''DRAFT'' and :P167_PAYRUN_ID is not null and ' || c_mgr);
  gen.button(167, a, 'APPROVE', 'Approve', 40, p_hot => true, p_icon => 'fa-check', p_cond => ':P167_STATUS = ''DRAFT'' and :P167_PAYRUN_ID is not null and ' || c_mgr);
  gen.button(167, a, 'POST_DOC', 'Post to Ledger', 50, p_hot => true, p_cond => ':P167_STATUS = ''APPROVED'' and ' || c_fin, p_confirm => 'Post this payroll to the ledger?');
  gen.button(167, a, 'PAY', 'Pay Salaries', 60, p_hot => true, p_icon => 'fa-money', p_cond => ':P167_STATUS = ''POSTED'' and ' || c_fin, p_confirm => 'Record the salary payment?');
  gen.button(167, a, 'CANCEL_DOC', 'Cancel Run', 90, p_danger => true, p_confirm => 'Cancel this payroll run?',
             p_cond => ':P167_PAYRUN_ID is not null and :P167_STATUS <> ''CANCELLED''');
  r := gen.ir(167, 'Payslips',
    'select e.emp_code, e.full_name, s.paid_days, s.basic, s.allowances, s.overtime, s.gross, s.deductions, s.income_tax, s.eobi,' || chr(10) ||
    '       s.advance, s.net_pay,' || chr(10) ||
    '       ''<a href="'' || apex_page.get_url(p_page => 129, p_clear_cache => ''129'', p_items => ''P129_DOC_TYPE,P129_DOC_ID'',' || chr(10) ||
    '         p_values => ''PSL,'' || s.payslip_id) || ''">Salary slip</a>'' slip' || chr(10) ||
    '  from hr_payslip s join hr_employee e on e.employee_id = s.employee_id where s.payrun_id = :P167_PAYRUN_ID',
    20, p_sort => 'EMP_CODE', p_sort_dir => 'ASC', p_html_cols => 'SLIP',
    p_labels => 'EMP_CODE=Code;FULL_NAME=Employee;PAID_DAYS=Days;INCOME_TAX=Income Tax;EOBI=EOBI;NET_PAY=Net Pay;SLIP=Print',
    p_sum => 'GROSS,DEDUCTIONS,INCOME_TAX,EOBI,ADVANCE,NET_PAY', p_items_submit => 'P167_PAYRUN_ID', p_rows => 50,
    p_cond => ':P167_PAYRUN_ID is not null');
  gen.process(167, 'Recalculate', 'pkg_hr.payrun_calculate(:P167_PAYRUN_ID);', 30, p_button => 'RECALC', p_success => 'Payroll recalculated.');
  gen.process(167, 'Approve', 'pkg_hr.payrun_approve(:P167_PAYRUN_ID);', 30, p_button => 'APPROVE', p_success => 'Payroll approved.');
  gen.process(167, 'Post', 'pkg_hr.payrun_post(:P167_PAYRUN_ID);', 30, p_button => 'POST_DOC', p_success => 'Payroll posted.');
  gen.process(167, 'Pay', 'pkg_hr.payrun_pay(:P167_PAYRUN_ID, :P167_BANK_ID, to_date(:P167_PAID_ON, ''DD-MON-YYYY''));', 30, p_button => 'PAY', p_success => 'Salaries paid.');
  gen.process(167, 'Cancel', 'pkg_hr.payrun_cancel(:P167_PAYRUN_ID, :P167_REASON);', 30, p_button => 'CANCEL_DOC', p_success => 'Payroll cancelled.');
  gen.branch(167, 'f?p=&APP_ID.:167:&APP_SESSION.::&DEBUG.:RP,167:P167_PAYRUN_ID:&P167_PAYRUN_ID.', 100);
  gen.finish_app;
end;
/

-- 168 Payroll register, 169 HR setup, 170 Attendance --------------------------------------------
declare
  r number;
  c_acc  constant varchar2(300) := 'select account_code || '' - '' || account_name d, account_id r from erp_gl_accounts where company_id = :G_COMPANY_ID and is_postable = ''Y'' and is_active = ''Y'' order by 1';
  c_yn   constant varchar2(100) := 'select ''Yes'' d, ''Y'' r from dual union all select ''No'', ''N'' from dual';
  c_emp  constant varchar2(300) := 'select emp_code || '' - '' || full_name d, employee_id r from hr_employee where company_id = :G_COMPANY_ID order by 1';
  c_att  constant varchar2(300) := 'select ''Absent'' d, ''ABSENT'' r from dual union all select ''Half Day'', ''HALF_DAY'' from dual union all select ''Late'', ''LATE'' from dual union all select ''Overtime'', ''OVERTIME'' from dual';

  -- insert / update / delete of one kind of setup row
  function dml (p_kind in varchar2, p_cols in varchar2) return varchar2 is
    l_c varchar2(4000);
    l_v varchar2(4000);
    l_u varchar2(4000);
  begin
    for c in (select column_value col from table(apex_string.split(p_cols, ','))) loop
      declare
        l_bind varchar2(200) := case when c.col in ('VALUE1', 'VALUE2', 'VALUE3', 'RATE_PCT') then 'to_number(replace(:' || c.col || ', '',''))'
                                     when c.col in ('FLAG', 'IS_ACTIVE') then 'nvl(:' || c.col || ', ''Y'')'
                                     else ':' || c.col end;
      begin
        l_c := l_c || ', ' || lower(c.col);
        l_v := l_v || ', ' || l_bind;
        l_u := l_u || case when l_u is not null then ', ' end || lower(c.col) || ' = ' || l_bind;
      end;
    end loop;
    return 'begin' || chr(10) ||
           '  if :APEX$ROW_STATUS = ''C'' then' || chr(10) ||
           '    insert into hr_setup (company_id, kind' || l_c || ') values (:G_COMPANY_ID, ''' || p_kind || '''' || l_v || ') returning setup_id into :SETUP_ID;' || chr(10) ||
           '  elsif :APEX$ROW_STATUS = ''U'' then' || chr(10) ||
           '    update hr_setup set ' || l_u || ' where setup_id = :SETUP_ID and company_id = :G_COMPANY_ID;' || chr(10) ||
           '  else' || chr(10) ||
           '    delete from hr_setup where setup_id = :SETUP_ID and company_id = :G_COMPANY_ID;' || chr(10) ||
           '  end if;' || chr(10) ||
           'end;';
  end dml;

  procedure grid (p_title in varchar2, p_kind in varchar2, p_cols in varchar2, p_seq in number, p_ops in varchar2 default 'i:u:d') is
    l number;
  begin
    l := gen.ig(169, p_title, 'HR_SETUP', 'SETUP_ID',
      'select setup_id, ' || lower(p_cols) || ' from hr_setup where company_id = :G_COMPANY_ID and kind = ''' || p_kind || ''' order by setup_id',
      p_seq, p_ops => p_ops, p_dml => dml(p_kind, p_cols), p_company => false, p_add_label => 'Add');
  end grid;
begin
  gen.start_app;
  gen.page(168, 'Payroll Register', 'HR Payroll', p_help => 'Every payslip, by month.');
  r := gen.ir(168, 'Payroll Register',
    'select month, run_no, emp_code, full_name, dept_name, designation, paid_days, basic, allowances, overtime, gross, deductions,' || chr(10) ||
    '       income_tax, eobi, advance, net_pay, employer_cost, status from hr_payroll_register_v where company_id = :G_COMPANY_ID',
    10, p_sort => 'MONTH', p_sum => 'GROSS,DEDUCTIONS,INCOME_TAX,EOBI,ADVANCE,NET_PAY,EMPLOYER_COST',
    p_labels => 'RUN_NO=Run No.;EMP_CODE=Code;FULL_NAME=Employee;DEPT_NAME=Department;PAID_DAYS=Days;INCOME_TAX=Income Tax;EOBI=EOBI;NET_PAY=Net Pay;EMPLOYER_COST=Employer Cost',
    p_icon => 'fa-bar-chart');

  gen.page(169, 'HR Setup', 'HR Payroll',
           p_help => 'Tax slabs are yearly amounts: tax = fixed tax plus the rate on income above the lower limit. Enter your current statutory rates.');
  gen.grid_titles(true);
  gen.reset_cols;
  gen.c('CODE', 'Code');
  gen.c('NAME', 'Designation');
  grid('Designations', 'DESIGNATION', 'CODE,NAME', 10);
  gen.reset_cols;
  gen.c('CODE', 'Code');
  gen.c('NAME', 'Leave Type');
  gen.c('VALUE1', 'Days a Year');
  gen.c('FLAG', 'Paid', p_lov => c_yn);
  grid('Leave Types', 'LEAVE_TYPE', 'CODE,NAME,VALUE1,FLAG', 20);
  gen.reset_cols;
  gen.c('CODE', 'Code');
  gen.c('NAME', 'Allowance');
  gen.c('VALUE1', 'Fixed Amount');
  gen.c('RATE_PCT', '% of Basic');
  gen.c('FLAG', 'Taxable', p_lov => c_yn);
  gen.c('IS_ACTIVE', 'Active', p_lov => c_yn);
  grid('Allowances', 'EARNING', 'CODE,NAME,VALUE1,RATE_PCT,FLAG,IS_ACTIVE', 30);
  gen.reset_cols;
  gen.c('CODE', 'Code');
  gen.c('NAME', 'Deduction');
  gen.c('VALUE1', 'Fixed Amount');
  gen.c('RATE_PCT', '% of Basic');
  gen.c('ACCOUNT_ID', 'Posting Account (optional)', p_lov => c_acc);
  gen.c('IS_ACTIVE', 'Active', p_lov => c_yn);
  grid('Deductions', 'DEDUCTION', 'CODE,NAME,VALUE1,RATE_PCT,ACCOUNT_ID,IS_ACTIVE', 40);
  gen.reset_cols;
  gen.c('NAME', 'Slab');
  gen.c('VALUE1', 'Yearly Income Above');
  gen.c('VALUE2', 'Up To (empty = no limit)');
  gen.c('VALUE3', 'Fixed Tax');
  gen.c('RATE_PCT', 'Rate % on Excess');
  grid('Income Tax Slabs (yearly)', 'TAX_SLAB', 'NAME,VALUE1,VALUE2,VALUE3,RATE_PCT', 50);
  gen.reset_cols;
  gen.c('NAME', 'Item', 'R');
  gen.c('VALUE1', 'Employee / Rate');
  gen.c('VALUE2', 'Employer');
  grid('EOBI and Overtime', 'STATUTORY', 'NAME,VALUE1,VALUE2', 60, 'u');
  gen.reset_cols;
  gen.c('NAME', 'Posting', 'R');
  gen.c('ACCOUNT_ID', 'Ledger Account', p_lov => c_acc);
  grid('Posting Accounts', 'ACCOUNT', 'NAME,ACCOUNT_ID', 70, 'u');
  gen.grid_titles(false);

  gen.page(170, 'Attendance', 'HR User',
           p_help => 'Everyone is present unless recorded here: enter only absences, half days, late arrivals and overtime.');
  gen.reset_cols;
  gen.c('EMPLOYEE_ID', 'Employee', p_lov => c_emp);
  gen.c('DATE_FROM', 'Date');
  gen.c('DATE_TO', 'Until (absence)');
  gen.c('ATT_CODE', 'Record', p_lov => c_att);
  gen.c('OT_HOURS', 'Overtime Hours');
  gen.c('REASON', 'Remarks');
  r := gen.ig(170, 'Attendance Exceptions', 'HR_ENTRY', 'ENTRY_ID',
    'select entry_id, employee_id, date_from, date_to, att_code, ot_hours, reason from hr_entry' || chr(10) ||
    ' where company_id = :G_COMPANY_ID and entry_type = ''ATTEND'' and date_from >= add_months(trunc(sysdate, ''MM''), -3) order by date_from desc, entry_id desc',
    10, p_company => false, p_add_label => 'Add Record', p_icon => 'fa-calendar-check-o',
    p_dml => 'begin' || chr(10) ||
             '  if :APEX$ROW_STATUS = ''D'' then' || chr(10) ||
             '    delete from hr_entry where entry_id = :ENTRY_ID and company_id = :G_COMPANY_ID and entry_type = ''ATTEND'';' || chr(10) ||
             '  else' || chr(10) ||
             '    if :EMPLOYEE_ID is null or :DATE_FROM is null or :ATT_CODE is null then' || chr(10) ||
             '      raise_application_error(-20001, ''Pick the employee, the date and what to record.'');' || chr(10) ||
             '    end if;' || chr(10) ||
             '    if :APEX$ROW_STATUS = ''C'' then' || chr(10) ||
             '      insert into hr_entry (company_id, employee_id, entry_type, att_code, date_from, date_to, ot_hours, reason, status)' || chr(10) ||
             '      values (:G_COMPANY_ID, :EMPLOYEE_ID, ''ATTEND'', :ATT_CODE, to_date(:DATE_FROM, ''DD-MON-YYYY''), to_date(:DATE_TO, ''DD-MON-YYYY''),' || chr(10) ||
             '              to_number(replace(:OT_HOURS, '','')), :REASON, ''APPROVED'') returning entry_id into :ENTRY_ID;' || chr(10) ||
             '    else' || chr(10) ||
             '      update hr_entry set employee_id = :EMPLOYEE_ID, att_code = :ATT_CODE, date_from = to_date(:DATE_FROM, ''DD-MON-YYYY''),' || chr(10) ||
             '             date_to = to_date(:DATE_TO, ''DD-MON-YYYY''), ot_hours = to_number(replace(:OT_HOURS, '','')), reason = :REASON' || chr(10) ||
             '       where entry_id = :ENTRY_ID and company_id = :G_COMPANY_ID and entry_type = ''ATTEND'';' || chr(10) ||
             '    end if;' || chr(10) ||
             '  end if;' || chr(10) ||
             'end;');
  gen.finish_app;
end;
/
