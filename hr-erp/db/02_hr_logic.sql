-- =============================================================================
-- VisionFlow ERP - HR and Payroll 02: triggers, business logic, view, setup
-- Postings go through ERP_GL. Re-runnable.
-- =============================================================================
begin
  for t in (select table_name from user_tables where table_name like 'HR\_%' escape '\') loop
    erp_framework.add_who_columns(t.table_name);
    erp_framework.who_trigger(t.table_name);
  end loop;
  erp_framework.docno_trigger('HR_ADVANCE', 'ADVANCE_NO', 'ADVANCE_DATE', 'ADV');
  erp_framework.docno_trigger('HR_PAYRUN', 'RUN_NO', 'PAY_MONTH', 'PAYR');
  erp_framework.docno_trigger('HR_EMPLOYEE', 'EMP_CODE', 'JOIN_DATE', 'EMP');
end;
/
-- employee code and CNIC are unique within a company
create or replace trigger hr_employee_uk
for insert or update of emp_code, cnic on hr_employee
compound trigger
  after statement is
    l_n number;
  begin
    select count(*) into l_n from (select 1 from hr_employee group by company_id, upper(emp_code) having count(*) > 1);
    if l_n > 0 then erp_util.err('This employee code is already used.'); end if;
    select count(*) into l_n from (select 1 from hr_employee where cnic is not null group by company_id, cnic having count(*) > 1);
    if l_n > 0 then erp_util.err('An employee with this CNIC already exists.'); end if;
  end after statement;
end;
/
create or replace trigger hr_entry_lock
before update or delete on hr_entry for each row
begin
  if not erp_util.in_api and :old.entry_type = 'LEAVE' then
    if :old.status not in ('DRAFT', 'REJECTED') then
      erp_util.err('This leave request is ' || lower(:old.status) || ' and can no longer be changed.');
    elsif updating and :new.status <> :old.status then
      erp_util.err('The status changes only through Submit, Approve, Reject and Cancel.');
    end if;
  end if;
end;
/
create or replace trigger hr_advance_lock
before update or delete on hr_advance for each row
begin
  if not erp_util.in_api and (:old.status <> 'DRAFT' or (updating and :new.status <> :old.status)) then
    erp_util.err('This advance is ' || lower(:old.status) || ' and can no longer be changed.');
  end if;
end;
/
create or replace trigger hr_payrun_lock
before update or delete on hr_payrun for each row
begin
  if not erp_util.in_api then
    if deleting or :new.status <> :old.status or :old.status <> 'DRAFT' then
      erp_util.err('A payroll run changes only through its Approve, Post, Pay and Cancel actions.');
    end if;
  end if;
end;
/
create or replace trigger hr_payslip_lock
before insert or update or delete on hr_payslip for each row
begin
  if not erp_util.in_api then
    erp_util.err('Payslips are produced by the payroll run. Change the employee or attendance and recalculate.');
  end if;
end;
/
create or replace package pkg_hr authid definer as
  procedure install_company (p_company_id in number);
  procedure leave_submit (p_entry_id in number);
  procedure leave_approve (p_entry_id in number);
  procedure leave_reject (p_entry_id in number);
  procedure leave_cancel (p_entry_id in number);
  function  leave_balance (p_employee_id in number, p_leave_type_id in number, p_year in number) return number;
  procedure advance_pay (p_advance_id in number, p_bank_account_id in number);
  procedure advance_cancel (p_advance_id in number);
  function  payrun_create (p_month in date, p_company_id in number default null, p_branch_id in number default null) return number;
  procedure payrun_calculate (p_payrun_id in number);
  procedure payrun_approve (p_payrun_id in number);
  procedure payrun_post (p_payrun_id in number);
  procedure payrun_pay (p_payrun_id in number, p_bank_account_id in number, p_date in date);
  procedure payrun_cancel (p_payrun_id in number, p_reason in varchar2);
end pkg_hr;
/
create or replace package body pkg_hr as

  procedure hr_manager (p_company_id in number) is
  begin
    erp_sec.require_role('HR_MANAGER', p_company_id);
  end hr_manager;

  procedure finance (p_company_id in number) is
  begin
    erp_util.assert(erp_sec.has_role('ACCOUNTANT', p_company_id) or erp_sec.has_role('FINANCE_MANAGER', p_company_id),
                    'This needs the Accountant or Finance Manager role.');
  end finance;

  function account_of (p_company_id in number, p_code in varchar2, p_name in varchar2, p_type in varchar2) return number is
    l_id number;
  begin
    select min(account_id) into l_id from erp_gl_accounts
     where company_id = p_company_id and upper(account_name) = upper(p_name);
    if l_id is null then
      insert into erp_gl_accounts (company_id, account_code, account_name, account_type, is_postable, is_active)
      values (p_company_id, p_code, p_name, p_type, 'Y', 'Y')
      returning account_id into l_id;
    end if;
    return l_id;
  end account_of;

  -- posting account chosen on the HR Setup page
  function acct (p_company_id in number, p_key in varchar2) return number is
    l_id number;
  begin
    select max(account_id) into l_id from hr_setup where company_id = p_company_id and kind = 'ACCOUNT' and code = p_key;
    erp_util.assert(l_id is not null, 'Choose the posting account for ' || replace(p_key, '_', ' ') || ' on the HR Setup page.');
    return l_id;
  end acct;

  function stat (p_company_id in number, p_code in varchar2, p_second in boolean default false) return number is
    l1 number;
    l2 number;
  begin
    select max(value1), max(value2) into l1, l2 from hr_setup
     where company_id = p_company_id and kind = 'STATUTORY' and code = p_code and is_active = 'Y';
    return nvl(case when p_second then l2 else l1 end, 0);
  end stat;

  procedure add_setup (p_company_id in number, p_kind in varchar2, p_code in varchar2, p_name in varchar2,
                       p_value1 in number default null, p_value2 in number default null,
                       p_flag in varchar2 default 'Y', p_account in number default null) is
    l_n number;
  begin
    select count(*) into l_n from hr_setup where company_id = p_company_id and kind = p_kind and code = p_code;
    if l_n = 0 then
      insert into hr_setup (company_id, kind, code, name, value1, value2, flag, account_id)
      values (p_company_id, p_kind, p_code, p_name, p_value1, p_value2, p_flag, p_account);
    end if;
  end add_setup;

  -- starting lists; tax slabs and EOBI amounts stay empty for the company to enter
  procedure install_company (p_company_id in number) is
    l_id number;
  begin
    add_setup(p_company_id, 'DESIGNATION', 'MGR', 'Manager');
    add_setup(p_company_id, 'DESIGNATION', 'OFF', 'Officer');
    add_setup(p_company_id, 'DESIGNATION', 'WKR', 'Worker');
    add_setup(p_company_id, 'LEAVE_TYPE', 'ANNUAL', 'Annual Leave', 14);
    add_setup(p_company_id, 'LEAVE_TYPE', 'CASUAL', 'Casual Leave', 10);
    add_setup(p_company_id, 'LEAVE_TYPE', 'SICK', 'Sick Leave', 8);
    add_setup(p_company_id, 'LEAVE_TYPE', 'UNPAID', 'Leave Without Pay', null, null, 'N');
    add_setup(p_company_id, 'EARNING', 'HRA', 'House Rent Allowance');
    add_setup(p_company_id, 'EARNING', 'CONV', 'Conveyance Allowance');
    add_setup(p_company_id, 'EARNING', 'MED', 'Medical Allowance', null, null, 'N');
    add_setup(p_company_id, 'DEDUCTION', 'OTHER', 'Other Deduction');
    add_setup(p_company_id, 'STATUTORY', 'EOBI', 'EOBI monthly (employee, employer)', 0, 0);
    add_setup(p_company_id, 'STATUTORY', 'OT_RATE', 'Overtime rate (times basic hourly pay)', 2);
    l_id := account_of(p_company_id, '5600', 'Salaries and Wages', 'EXPENSE');
    add_setup(p_company_id, 'ACCOUNT', 'SALARY_EXPENSE', 'Salaries and wages', p_account => l_id);
    l_id := account_of(p_company_id, '5610', 'Employer Contributions', 'EXPENSE');
    add_setup(p_company_id, 'ACCOUNT', 'EMPLOYER_EXPENSE', 'Employer contributions', p_account => l_id);
    l_id := account_of(p_company_id, '2230', 'Salaries Payable', 'LIABILITY');
    add_setup(p_company_id, 'ACCOUNT', 'SALARIES_PAYABLE', 'Salaries payable', p_account => l_id);
    l_id := account_of(p_company_id, '2240', 'Income Tax Payable - Salaries', 'LIABILITY');
    add_setup(p_company_id, 'ACCOUNT', 'TAX_PAYABLE', 'Income tax payable', p_account => l_id);
    l_id := account_of(p_company_id, '2250', 'EOBI Payable', 'LIABILITY');
    add_setup(p_company_id, 'ACCOUNT', 'EOBI_PAYABLE', 'EOBI payable', p_account => l_id);
    l_id := account_of(p_company_id, '2260', 'Salary Deductions Payable', 'LIABILITY');
    add_setup(p_company_id, 'ACCOUNT', 'DEDUCTION_PAYABLE', 'Other deductions payable', p_account => l_id);
    l_id := account_of(p_company_id, '1430', 'Staff Loans and Advances', 'ASSET');
    add_setup(p_company_id, 'ACCOUNT', 'STAFF_ADVANCE', 'Staff loans and advances', p_account => l_id);
  end install_company;

  -- ---------------------------------------------------------------- leave
  function days_between (p_from in date, p_to in date) return number is
  begin
    return trunc(nvl(p_to, p_from)) - trunc(p_from) + 1;
  end days_between;

  function leave_balance (p_employee_id in number, p_leave_type_id in number, p_year in number) return number is
    l_allowed number;
    l_used    number;
  begin
    select max(value1) into l_allowed from hr_setup where setup_id = p_leave_type_id;
    select nvl(sum(trunc(nvl(date_to, date_from)) - trunc(date_from) + 1), 0) into l_used
      from hr_entry
     where employee_id = p_employee_id and leave_type_id = p_leave_type_id and entry_type = 'LEAVE'
       and status = 'APPROVED' and extract(year from date_from) = p_year;
    return case when l_allowed is not null then l_allowed - l_used end;
  end leave_balance;

  function get_leave (p_entry_id in number) return hr_entry%rowtype is
    e hr_entry%rowtype;
  begin
    select * into e from hr_entry where entry_id = p_entry_id and entry_type = 'LEAVE' for update;
    return e;
  end get_leave;

  procedure set_leave (p_entry_id in number, p_status in varchar2) is
  begin
    erp_util.api_begin;
    update hr_entry set status = p_status,
                        approved_by = case when p_status = 'APPROVED' then erp_util.app_user end
     where entry_id = p_entry_id;
    erp_util.api_end;
  end set_leave;

  procedure leave_submit (p_entry_id in number) is
    e   hr_entry%rowtype := get_leave(p_entry_id);
    l_n number;
  begin
    erp_util.assert(e.status in ('DRAFT', 'REJECTED'), 'Only a draft request can be submitted.');
    erp_util.assert(e.leave_type_id is not null, 'Pick the type of leave.');
    select count(*) into l_n from hr_entry x
     where x.employee_id = e.employee_id and x.entry_type = 'LEAVE' and x.entry_id <> e.entry_id
       and x.status in ('SUBMITTED', 'APPROVED')
       and x.date_from <= nvl(e.date_to, e.date_from) and nvl(x.date_to, x.date_from) >= e.date_from;
    erp_util.assert(l_n = 0, 'These dates overlap another leave request of this employee.');
    set_leave(p_entry_id, 'SUBMITTED');
  end leave_submit;

  procedure leave_approve (p_entry_id in number) is
    e     hr_entry%rowtype := get_leave(p_entry_id);
    l_bal number;
  begin
    hr_manager(e.company_id);
    erp_util.assert(e.status = 'SUBMITTED', 'Only a submitted request can be approved.');
    l_bal := leave_balance(e.employee_id, e.leave_type_id, extract(year from e.date_from));
    erp_util.assert(l_bal is null or l_bal >= days_between(e.date_from, e.date_to),
                    'Only ' || l_bal || ' days of this leave are left this year.');
    set_leave(p_entry_id, 'APPROVED');
  end leave_approve;

  procedure leave_reject (p_entry_id in number) is
    e hr_entry%rowtype := get_leave(p_entry_id);
  begin
    hr_manager(e.company_id);
    erp_util.assert(e.status = 'SUBMITTED', 'Only a submitted request can be rejected.');
    set_leave(p_entry_id, 'REJECTED');
  end leave_reject;

  procedure leave_cancel (p_entry_id in number) is
    e hr_entry%rowtype := get_leave(p_entry_id);
  begin
    hr_manager(e.company_id);
    erp_util.assert(e.status in ('DRAFT', 'SUBMITTED', 'APPROVED', 'REJECTED'), 'This request is already cancelled.');
    set_leave(p_entry_id, 'CANCELLED');
  end leave_cancel;

  -- ---------------------------------------------------------------- loans and advances
  function bank_gl (p_company_id in number, p_bank_account_id in number) return number is
    l_id number;
  begin
    select max(gl_account_id) into l_id from erp_bank_accounts
     where bank_account_id = p_bank_account_id and company_id = p_company_id and is_active = 'Y';
    erp_util.assert(l_id is not null, 'Pick the bank or cash account to pay from.');
    return l_id;
  end bank_gl;

  procedure advance_pay (p_advance_id in number, p_bank_account_id in number) is
    a     hr_advance%rowtype;
    l_bgl number;
    l_adv number;
    l_v   number;
  begin
    select * into a from hr_advance where advance_id = p_advance_id for update;
    finance(a.company_id);
    erp_util.assert(a.status = 'DRAFT', 'Only a draft advance can be paid.');
    l_bgl := bank_gl(a.company_id, p_bank_account_id);
    l_adv := acct(a.company_id, 'STAFF_ADVANCE');
    erp_gl.reset;
    erp_gl.add_line(l_adv, a.amount, 0);
    erp_gl.add_line(l_bgl, 0, a.amount);
    l_v := erp_gl.post(a.company_id, a.branch_id, a.advance_date, 'ADV', a.advance_id, a.advance_no, 'Staff advance ' || a.advance_no);
    erp_util.api_begin;
    update hr_advance set status = 'PAID', voucher_id = l_v, bank_account_id = p_bank_account_id where advance_id = p_advance_id;
    erp_util.api_end;
  end advance_pay;

  procedure advance_cancel (p_advance_id in number) is
    a     hr_advance%rowtype;
    l_bgl number;
    l_adv number;
    l_v   number;
  begin
    select * into a from hr_advance where advance_id = p_advance_id for update;
    finance(a.company_id);
    erp_util.assert(a.status in ('DRAFT', 'PAID'), 'This advance is already cancelled.');
    erp_util.assert(a.recovered = 0, 'Part of this advance has been recovered from salary; cancel that payroll first.');
    if a.status = 'PAID' then
      l_bgl := bank_gl(a.company_id, a.bank_account_id);
      l_adv := acct(a.company_id, 'STAFF_ADVANCE');
      erp_gl.reset;
      erp_gl.add_line(l_bgl, a.amount, 0);
      erp_gl.add_line(l_adv, 0, a.amount);
      l_v := erp_gl.post(a.company_id, a.branch_id, trunc(sysdate), 'HREV', a.advance_id, a.advance_no,
                         'Cancelled advance ' || a.advance_no);
    end if;
    erp_util.api_begin;
    update hr_advance set status = 'CANCELLED' where advance_id = p_advance_id;
    erp_util.api_end;
  end advance_cancel;

  -- ---------------------------------------------------------------- payroll
  function get_run (p_payrun_id in number) return hr_payrun%rowtype is
    r hr_payrun%rowtype;
  begin
    select * into r from hr_payrun where payrun_id = p_payrun_id for update;
    return r;
  exception
    when no_data_found then
      erp_util.err('Payroll run not found.');
      return r;
  end get_run;

  function income_tax (p_company_id in number, p_taxable_month in number) return number is
    l_year number := p_taxable_month * 12;
    l_tax  number := 0;
  begin
    for s in (select value1, value3, rate_pct from hr_setup
               where company_id = p_company_id and kind = 'TAX_SLAB' and is_active = 'Y'
                 and l_year > value1 and (value2 is null or l_year <= value2)
               order by value1 desc fetch first 1 row only) loop
      l_tax := nvl(s.value3, 0) + (l_year - s.value1) * nvl(s.rate_pct, 0) / 100;
    end loop;
    return round(l_tax / 12);
  end income_tax;

  procedure add_pay_line (p_lines in out nocopy json_array_t, p_kind in varchar2, p_name in varchar2,
                          p_amount in number, p_ref in number default null) is
    o json_object_t := json_object_t();
  begin
    if nvl(p_amount, 0) = 0 then return; end if;
    o.put('k', p_kind);
    o.put('n', p_name);
    o.put('a', p_amount);
    if p_ref is not null then o.put('i', p_ref); end if;
    p_lines.append(o);
  end add_pay_line;

  procedure build_payslips (r in hr_payrun%rowtype) is
    c_start  constant date := trunc(r.pay_month, 'MM');
    c_end    constant date := last_day(trunc(r.pay_month, 'MM'));
    c_days   constant number := c_end - c_start + 1;
    l_from   date;
    l_to     date;
    l_unpaid number;
    l_ot     number;
    l_factor number;
    l_paid   number;
    l_basic  number;
    l_allow  number;
    l_otpay  number;
    l_taxable number;
    l_ded    number;
    l_amt    number;
    l_tax    number;
    l_eobi   number;
    l_emp    number;
    l_adv    number;
    l_lines  json_array_t;
    l_text   varchar2(4000);
    l_ot_rate number := stat(r.company_id, 'OT_RATE');
    l_eobi_e number := stat(r.company_id, 'EOBI');
    l_eobi_r number := stat(r.company_id, 'EOBI', true);
  begin
    delete from hr_payslip where payrun_id = r.payrun_id;
    for e in (select * from hr_employee
               where company_id = r.company_id and branch_id = r.branch_id and join_date <= c_end
                 and (emp_status = 'ACTIVE' or leave_date >= c_start)
                 and (leave_date is null or leave_date >= c_start)
               order by emp_code) loop
      l_from := greatest(e.join_date, c_start);
      l_to := least(nvl(e.leave_date, c_end), c_end);

      -- absences, half days and unpaid leave reduce the paid days
      select nvl(sum(case when entry_type = 'ATTEND' and att_code = 'ABSENT'
                          then least(nvl(date_to, date_from), l_to) - greatest(date_from, l_from) + 1
                          when entry_type = 'ATTEND' and att_code = 'HALF_DAY' then 0.5
                          when entry_type = 'LEAVE' and status = 'APPROVED' and lt.flag = 'N'
                          then least(nvl(date_to, date_from), l_to) - greatest(date_from, l_from) + 1
                          else 0 end), 0),
             nvl(sum(case when entry_type = 'ATTEND' and att_code = 'OVERTIME' then ot_hours else 0 end), 0)
        into l_unpaid, l_ot
        from hr_entry x left join hr_setup lt on lt.setup_id = x.leave_type_id
       where x.employee_id = e.employee_id and x.date_from <= l_to and nvl(x.date_to, x.date_from) >= l_from;

      l_paid := greatest(l_to - l_from + 1 - l_unpaid, 0);
      l_factor := l_paid / c_days;
      l_lines := json_array_t();
      l_basic := round(e.basic_salary * l_factor, 2);
      add_pay_line(l_lines, 'E', 'Basic Salary', l_basic);
      l_allow := 0; l_ded := 0; l_taxable := l_basic;

      for c in (select s.kind, s.name, s.value1, s.rate_pct, s.flag, s.account_id, c.amount
                  from hr_emp_component c join hr_setup s on s.setup_id = c.component_id
                 where c.employee_id = e.employee_id and s.is_active = 'Y'
                 order by s.kind desc, s.name) loop
        l_amt := coalesce(c.amount, case when c.rate_pct is not null then round(e.basic_salary * c.rate_pct / 100, 2) end, c.value1, 0);
        if c.kind = 'EARNING' then
          l_amt := round(l_amt * l_factor, 2);
          l_allow := l_allow + l_amt;
          if c.flag = 'Y' then l_taxable := l_taxable + l_amt; end if;
          add_pay_line(l_lines, 'E', c.name, l_amt);
        else
          l_ded := l_ded + l_amt;
          add_pay_line(l_lines, 'D', c.name, l_amt, c.account_id);
        end if;
      end loop;

      l_otpay := round(l_ot * (e.basic_salary / (c_days * 8)) * l_ot_rate, 2);
      add_pay_line(l_lines, 'E', 'Overtime (' || l_ot || ' hours)', l_otpay);
      l_taxable := l_taxable + l_otpay;

      l_tax := income_tax(r.company_id, l_taxable);
      add_pay_line(l_lines, 'T', 'Income Tax', l_tax);
      l_eobi := case when e.eobi_member = 'Y' and l_paid > 0 then l_eobi_e else 0 end;
      l_emp := case when e.eobi_member = 'Y' and l_paid > 0 then l_eobi_r else 0 end;
      add_pay_line(l_lines, 'B', 'EOBI (employee)', l_eobi);

      -- advance instalments, never more than what is left of the pay
      l_adv := 0;
      for a in (select advance_id, advance_no, least(installment, amount - recovered) due from hr_advance
                 where employee_id = e.employee_id and status = 'PAID' and recovered < amount and advance_date <= c_end
                 order by advance_date, advance_id) loop
        l_amt := least(a.due, greatest(l_basic + l_allow + l_otpay - l_ded - l_tax - l_eobi - l_adv, 0));
        l_adv := l_adv + l_amt;
        add_pay_line(l_lines, 'A', 'Advance ' || a.advance_no, l_amt, a.advance_id);
      end loop;

      l_text := l_lines.to_string;
      erp_util.assert(length(l_text) <= 2000, e.full_name || ': too many pay components for one payslip.');
      insert into hr_payslip (payrun_id, employee_id, month_days, paid_days, basic, allowances, overtime, gross, deductions,
                              income_tax, eobi, advance, net_pay, employer_cost, pay_lines)
      values (r.payrun_id, e.employee_id, c_days, l_paid, l_basic, l_allow, l_otpay, l_basic + l_allow + l_otpay, l_ded,
              l_tax, l_eobi, l_adv, l_basic + l_allow + l_otpay - l_ded - l_tax - l_eobi - l_adv, l_emp, l_text);
    end loop;
  end build_payslips;

  procedure payrun_calculate (p_payrun_id in number) is
    r hr_payrun%rowtype := get_run(p_payrun_id);
  begin
    hr_manager(r.company_id);
    erp_util.assert(r.status = 'DRAFT', 'Only a draft payroll can be recalculated.');
    erp_util.api_begin;
    build_payslips(r);
    erp_util.api_end;
  end payrun_calculate;

  function payrun_create (p_month in date, p_company_id in number default null, p_branch_id in number default null) return number is
    l_co  number := nvl(p_company_id, nv('G_COMPANY_ID'));
    l_br  number := nvl(p_branch_id, nv('G_BRANCH_ID'));
    l_id  number;
    l_n   number;
  begin
    erp_util.assert(p_month is not null, 'Pick the month.');
    if l_co is null or l_co = 0 then
      erp_util.err('No company is selected.');
    end if;
    hr_manager(l_co);
    select count(*) into l_n from hr_payrun
     where company_id = l_co and branch_id = l_br and pay_month = trunc(p_month, 'MM') and status <> 'CANCELLED';
    erp_util.assert(l_n = 0, 'A payroll for ' || to_char(p_month, 'MON YYYY') || ' already exists.');
    insert into hr_payrun (company_id, branch_id, pay_month) values (l_co, l_br, trunc(p_month, 'MM'))
    returning payrun_id into l_id;
    payrun_calculate(l_id);
    return l_id;
  end payrun_create;

  procedure set_run (p_payrun_id in number, p_status in varchar2) is
  begin
    erp_util.api_begin;
    update hr_payrun set status = p_status,
           approved_by = case when p_status = 'APPROVED' then erp_util.app_user else approved_by end
     where payrun_id = p_payrun_id;
    erp_util.api_end;
  end set_run;

  procedure payrun_approve (p_payrun_id in number) is
    r     hr_payrun%rowtype := get_run(p_payrun_id);
    l_n   number;
    l_neg number;
  begin
    hr_manager(r.company_id);
    erp_util.assert(r.status = 'DRAFT', 'Only a draft payroll can be approved.');
    select count(*), count(case when net_pay < 0 then 1 end) into l_n, l_neg from hr_payslip where payrun_id = p_payrun_id;
    erp_util.assert(l_n > 0, 'There are no payslips in this run.');
    erp_util.assert(l_neg = 0, 'A payslip has deductions larger than the pay. Correct it and recalculate.');
    set_run(p_payrun_id, 'APPROVED');
  end payrun_approve;

  -- accrues the month's salaries and recovers advances
  procedure payrun_post (p_payrun_id in number) is
    r       hr_payrun%rowtype := get_run(p_payrun_id);
    l_gross number;
    l_emp   number;
    l_net   number;
    l_tax   number;
    l_eobi  number;
    l_adv   number;
    l_other number := 0;
    l_v     number;
    l_date  date;
    l_a1 number; l_a2 number; l_a3 number; l_a4 number; l_a5 number; l_a6 number; l_a7 number;
  begin
    finance(r.company_id);
    erp_util.assert(r.status = 'APPROVED', 'Approve the payroll before posting it.');
    l_date := last_day(r.pay_month);
    select sum(gross), sum(employer_cost), sum(net_pay), sum(income_tax), sum(eobi), sum(advance)
      into l_gross, l_emp, l_net, l_tax, l_eobi, l_adv
      from hr_payslip where payrun_id = p_payrun_id;
    l_a1 := acct(r.company_id, 'SALARY_EXPENSE');
    l_a2 := acct(r.company_id, 'EMPLOYER_EXPENSE');
    l_a3 := acct(r.company_id, 'SALARIES_PAYABLE');
    l_a4 := acct(r.company_id, 'TAX_PAYABLE');
    l_a5 := acct(r.company_id, 'EOBI_PAYABLE');
    l_a6 := acct(r.company_id, 'DEDUCTION_PAYABLE');
    l_a7 := acct(r.company_id, 'STAFF_ADVANCE');
    erp_gl.reset;
    erp_gl.add_line(l_a1, l_gross, 0);
    erp_gl.add_line(l_a2, l_emp, 0);
    erp_gl.add_line(l_a3, 0, l_net);
    erp_gl.add_line(l_a4, 0, l_tax);
    erp_gl.add_line(l_a5, 0, l_eobi + l_emp);
    erp_gl.add_line(l_a7, 0, l_adv);
    -- other deductions go to the component's own account when it has one
    for d in (select j.ref acc, sum(j.amt) amt
                from hr_payslip p,
                     json_table(p.pay_lines, '$[*]' columns (kind varchar2(1) path '$.k', amt number path '$.a', ref number path '$.i')) j
               where p.payrun_id = p_payrun_id and j.kind = 'D'
               group by j.ref) loop
      erp_gl.add_line(nvl(d.acc, l_a6), 0, d.amt);
      l_other := l_other + d.amt;
    end loop;
    if l_gross + l_emp > 0 then
      l_v := erp_gl.post(r.company_id, r.branch_id, l_date, 'PAYR', r.payrun_id, r.run_no,
                         'Payroll ' || to_char(r.pay_month, 'MON YYYY'));
    else
      erp_gl.reset;
    end if;
    erp_util.api_begin;
    for a in (select j.ref advance_id, sum(j.amt) amt
                from hr_payslip p,
                     json_table(p.pay_lines, '$[*]' columns (kind varchar2(1) path '$.k', amt number path '$.a', ref number path '$.i')) j
               where p.payrun_id = p_payrun_id and j.kind = 'A'
               group by j.ref) loop
      update hr_advance set recovered = recovered + a.amt where advance_id = a.advance_id and recovered + a.amt <= amount;
      erp_util.assert(sql%rowcount = 1, 'An advance balance changed since the calculation. Return the run to draft and recalculate.');
    end loop;
    update hr_payrun set status = 'POSTED', voucher_id = l_v, posted_by = erp_util.app_user where payrun_id = p_payrun_id;
    erp_util.api_end;
  end payrun_post;

  procedure payrun_pay (p_payrun_id in number, p_bank_account_id in number, p_date in date) is
    r     hr_payrun%rowtype := get_run(p_payrun_id);
    l_net number;
    l_bgl number;
    l_pay number;
    l_v   number;
  begin
    finance(r.company_id);
    erp_util.assert(r.status = 'POSTED', 'Post the payroll before paying it.');
    l_bgl := bank_gl(r.company_id, p_bank_account_id);
    l_pay := acct(r.company_id, 'SALARIES_PAYABLE');
    select sum(net_pay) into l_net from hr_payslip where payrun_id = p_payrun_id;
    if l_net > 0 then
      erp_gl.reset;
      erp_gl.add_line(l_pay, l_net, 0);
      erp_gl.add_line(l_bgl, 0, l_net);
      l_v := erp_gl.post(r.company_id, r.branch_id, nvl(p_date, trunc(sysdate)), 'PAYP', r.payrun_id, r.run_no,
                         'Salaries paid ' || r.run_no);
    end if;
    erp_util.api_begin;
    update hr_payrun set status = 'PAID', payment_voucher_id = l_v, bank_account_id = p_bank_account_id,
           pay_date = nvl(p_date, trunc(sysdate))
     where payrun_id = p_payrun_id;
    erp_util.api_end;
  end payrun_pay;

  -- contra entry of a voucher: debits and credits swapped
  function reverse_voucher (p_voucher_id in number, p_source_id in number, p_no in varchar2, p_text in varchar2) return number is
    v erp_gl_vouchers%rowtype;
  begin
    if p_voucher_id is null then return null; end if;
    select * into v from erp_gl_vouchers where voucher_id = p_voucher_id;
    erp_gl.reset;
    for l in (select account_id, debit, credit from erp_gl_lines where voucher_id = p_voucher_id order by line_no) loop
      erp_gl.add_line(l.account_id, l.credit, l.debit);
    end loop;
    return erp_gl.post(v.company_id, v.branch_id, trunc(sysdate), 'HREV', p_source_id, p_no, p_text);
  end reverse_voucher;

  procedure payrun_cancel (p_payrun_id in number, p_reason in varchar2) is
    r    hr_payrun%rowtype := get_run(p_payrun_id);
    l_v  number;
  begin
    erp_util.assert(r.status <> 'CANCELLED', 'This payroll is already cancelled.');
    erp_util.assert(trim(p_reason) is not null, 'Give a reason for cancelling.');
    if r.status in ('POSTED', 'PAID') then
      finance(r.company_id);
      if r.status = 'PAID' then
        l_v := reverse_voucher(r.payment_voucher_id, -r.payrun_id, r.run_no, 'Cancelled salary payment ' || r.run_no);
      end if;
      l_v := reverse_voucher(r.voucher_id, -r.payrun_id - 1000000000, r.run_no, 'Cancelled payroll ' || r.run_no);
    else
      hr_manager(r.company_id);
    end if;
    erp_util.api_begin;
    if r.status in ('POSTED', 'PAID') then
      for a in (select j.ref advance_id, sum(j.amt) amt
                  from hr_payslip p,
                       json_table(p.pay_lines, '$[*]' columns (kind varchar2(1) path '$.k', amt number path '$.a', ref number path '$.i')) j
                 where p.payrun_id = p_payrun_id and j.kind = 'A'
                 group by j.ref) loop
        update hr_advance set recovered = greatest(recovered - a.amt, 0) where advance_id = a.advance_id;
      end loop;
    end if;
    update hr_payrun set status = 'CANCELLED', cancel_reason = p_reason where payrun_id = p_payrun_id;
    erp_util.api_end;
  end payrun_cancel;

end pkg_hr;
/
create or replace view hr_payroll_register_v as
select r.company_id, r.branch_id, r.payrun_id, r.run_no, to_char(r.pay_month, 'YYYY-MM') month, r.status,
       s.payslip_id, e.emp_code, e.full_name, d.dept_name, g.name designation, s.paid_days, s.basic, s.allowances,
       s.overtime, s.gross, s.deductions, s.income_tax, s.eobi, s.advance, s.net_pay, s.employer_cost
  from hr_payslip s
  join hr_payrun r on r.payrun_id = s.payrun_id
  join hr_employee e on e.employee_id = s.employee_id
  left join erp_departments d on d.dept_id = e.dept_id
  left join hr_setup g on g.setup_id = e.designation_id
/
begin
  merge into erp_roles t
  using (select 'HR_MANAGER' c, 'HR Manager' n, 'Maintains employees, approves leave and prepares payroll' d from dual
         union all select 'HR_USER', 'HR User', 'Enters leave and attendance' from dual) s
     on (t.role_code = s.c)
   when not matched then insert (role_code, role_name, description) values (s.c, s.n, s.d);
  merge into erp_doc_types t
  using (select 'EMP' c, 'Employee' n, 'EMP' p from dual union all
         select 'ADV', 'Staff Advance', 'ADV' from dual union all
         select 'PAYR', 'Payroll Run', 'PR-RUN' from dual union all
         select 'PAYP', 'Salary Payment', 'SAL' from dual union all
         select 'HREV', 'Payroll Cancellation', 'HRV' from dual) s
     on (t.doc_type = s.c)
   when not matched then insert (doc_type, doc_name, prefix) values (s.c, s.n, s.p);
  for c in (select company_id from erp_companies where is_active = 'Y') loop
    pkg_hr.install_company(c.company_id);
  end loop;
  commit;
end;
/
