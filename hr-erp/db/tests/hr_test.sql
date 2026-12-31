-- =============================================================================
-- HR and payroll test: its own throw-away company, ROLLS BACK everything.
-- Employees, leave, attendance, advance, payroll calculate / approve / post /
-- pay / cancel, reconciled to the ledger. Results go to ERP_SCRIPT_LOG.
-- =============================================================================
declare
  l_co number; l_br number; l_bank number; l_e1 number; l_e2 number; l_hra number; l_ded number;
  l_unpaid number; l_annual number; l_lv number; l_lv2 number; l_adv number; l_run number; l_run2 number;
  l_num number; l_num2 number; l_txt varchar2(400);
  l_month constant date := trunc(sysdate, 'MM');
  l_days  constant number := last_day(trunc(sysdate, 'MM')) - trunc(sysdate, 'MM') + 1;
  l_basic number; l_allow number;
  l_pass pls_integer := 0; l_fail pls_integer := 0;
  l_log  varchar2(32767);

  procedure chk (p_ok in boolean, p_msg in varchar2) is
  begin
    if nvl(p_ok, false) then
      l_pass := l_pass + 1;
    else
      l_fail := l_fail + 1;
      l_log := l_log || 'FAIL ' || p_msg || chr(10);
    end if;
  end chk;

  procedure expect_err (p_block in varchar2, p_like in varchar2, p_msg in varchar2) is
  begin
    execute immediate p_block;
    chk(false, p_msg || ' (no error)');
  exception
    when others then
      erp_util.api_reset;
      erp_gl.reset;
      chk(instr(lower(sqlerrm), lower(p_like)) > 0, p_msg || ' -> ' || substr(sqlerrm, 1, 200));
  end expect_err;

  function bal (p_code in varchar2) return number is  -- debit - credit
    l number;
  begin
    select nvl(sum(l.debit - l.credit), 0) into l
      from erp_gl_lines l join erp_gl_vouchers v on v.voucher_id = l.voucher_id
      join erp_gl_accounts a on a.account_id = l.account_id
     where v.company_id = l_co and a.account_code = p_code;
    return l;
  end bal;

  procedure say (p in varchar2) is
    pragma autonomous_transaction;
  begin
    insert into erp_script_log (line) values (substr(p, 1, 3900));
    commit;
  end say;
begin
  savepoint start_test;
  erp_util.set_user_override('ZZ_TESTER');
  l_co := erp_setup.create_company('ZZH', 'ZZ HR Test Co', 'PKR', 'HO', 'Head Office', 'ZZ_TESTER');
  pkg_hr.install_company(l_co);
  select branch_id into l_br from erp_branches where company_id = l_co;
  select bank_account_id into l_bank from erp_bank_accounts where company_id = l_co and account_title = 'Main Bank Account';
  select setup_id into l_hra from hr_setup where company_id = l_co and kind = 'EARNING' and code = 'HRA';
  select setup_id into l_ded from hr_setup where company_id = l_co and kind = 'DEDUCTION' and code = 'OTHER';
  select setup_id into l_unpaid from hr_setup where company_id = l_co and kind = 'LEAVE_TYPE' and code = 'UNPAID';
  select setup_id into l_annual from hr_setup where company_id = l_co and kind = 'LEAVE_TYPE' and code = 'ANNUAL';
  update hr_setup set rate_pct = 40 where setup_id = l_hra;
  update hr_setup set value1 = 100, value2 = 500 where company_id = l_co and kind = 'STATUTORY' and code = 'EOBI';
  -- test slab: yearly pay above 600,000 is taxed at 10 percent of the excess
  insert into hr_setup (company_id, kind, code, name, value1, value2, value3, rate_pct)
  values (l_co, 'TAX_SLAB', 'S1', 'Test slab', 600000, null, 0, 10);

  insert into hr_employee (company_id, branch_id, full_name, cnic, join_date, basic_salary)
  values (l_co, l_br, 'ZZ One', '11111-1111111-1', l_month - 400, 100000) returning employee_id into l_e1;
  insert into hr_employee (company_id, branch_id, full_name, join_date, basic_salary, eobi_member)
  values (l_co, l_br, 'ZZ Two', l_month - 100, 30000, 'N') returning employee_id into l_e2;
  select emp_code into l_txt from hr_employee where employee_id = l_e1;
  chk(l_txt like 'EMP-HO-%', 'employee numbered ' || l_txt);
  expect_err('begin insert into hr_employee (company_id, branch_id, full_name, cnic, join_date) values (' || l_co || ',' || l_br
             || ', ''Dup'', ''11111-1111111-1'', sysdate); end;', 'CNIC already exists', 'duplicate CNIC blocked');
  insert into hr_emp_component (employee_id, component_id) values (l_e1, l_hra);
  insert into hr_emp_component (employee_id, component_id, amount) values (l_e1, l_ded, 1000);

  -- leave: two unpaid days approved, too much annual leave refused
  insert into hr_entry (company_id, employee_id, entry_type, leave_type_id, date_from, date_to)
  values (l_co, l_e1, 'LEAVE', l_unpaid, l_month + 1, l_month + 2) returning entry_id into l_lv;
  pkg_hr.leave_submit(l_lv);
  pkg_hr.leave_approve(l_lv);
  expect_err('begin update hr_entry set reason = ''x'' where entry_id = ' || l_lv || '; end;', 'can no longer be changed', 'approved leave locked');
  insert into hr_entry (company_id, employee_id, entry_type, leave_type_id, date_from, date_to)
  values (l_co, l_e1, 'LEAVE', l_annual, l_month + 10, l_month + 27) returning entry_id into l_lv2;
  pkg_hr.leave_submit(l_lv2);
  expect_err('begin pkg_hr.leave_approve(' || l_lv2 || '); end;', 'days of this leave', 'leave beyond the yearly allowance refused');
  pkg_hr.leave_reject(l_lv2);
  chk(pkg_hr.leave_balance(l_e1, l_annual, extract(year from l_month)) = 14, 'annual leave balance 14');
  -- one absence, one half day, 8 overtime hours
  insert into hr_entry (company_id, employee_id, entry_type, att_code, date_from, status)
  values (l_co, l_e1, 'ATTEND', 'ABSENT', l_month + 4, 'APPROVED');
  insert into hr_entry (company_id, employee_id, entry_type, att_code, date_from, status)
  values (l_co, l_e1, 'ATTEND', 'HALF_DAY', l_month + 5, 'APPROVED');
  insert into hr_entry (company_id, employee_id, entry_type, att_code, date_from, ot_hours, status)
  values (l_co, l_e1, 'ATTEND', 'OVERTIME', l_month + 6, 8, 'APPROVED');

  -- advance of 30,000 recovered 10,000 a month
  insert into hr_advance (company_id, branch_id, advance_date, employee_id, amount, installment)
  values (l_co, l_br, l_month, l_e1, 30000, 10000) returning advance_id into l_adv;
  pkg_hr.advance_pay(l_adv, l_bank);
  chk(bal('1430') = 30000, 'advance in the books ' || bal('1430'));

  l_run := pkg_hr.payrun_create(l_month, l_co, l_br);
  l_basic := round(100000 * (l_days - 3.5) / l_days, 2);
  l_allow := round(40000 * (l_days - 3.5) / l_days, 2);
  select basic, allowances, deductions, advance, eobi, paid_days into l_num, l_num2, l_txt, l_txt, l_txt, l_txt
    from hr_payslip where payrun_id = l_run and employee_id = l_e1;
  chk(l_num = l_basic and l_num2 = l_allow and to_number(l_txt) = l_days - 3.5, 'pay prorated for 3.5 unpaid days: ' || l_num || ' / ' || l_num2);
  for s in (select * from hr_payslip where payrun_id = l_run and employee_id = l_e1) loop
    chk(s.overtime = round(8 * 100000 / (l_days * 8) * 2, 2), 'overtime ' || s.overtime);
    chk(s.gross = s.basic + s.allowances + s.overtime, 'gross adds up');
    chk(s.income_tax = round(((s.gross * 12) - 600000) * 0.10 / 12), 'income tax from slab ' || s.income_tax);
    chk(s.eobi = 100 and s.employer_cost = 500 and s.deductions = 1000 and s.advance = 10000, 'EOBI, deduction and instalment');
    chk(s.net_pay = s.gross - s.deductions - s.income_tax - s.eobi - s.advance, 'net adds up ' || s.net_pay);
  end loop;
  for s in (select * from hr_payslip where payrun_id = l_run and employee_id = l_e2) loop
    chk(s.net_pay = 30000 and s.income_tax = 0 and s.eobi = 0, 'second employee: no tax, no EOBI ' || s.net_pay);
  end loop;
  expect_err('declare n number; begin n := pkg_hr.payrun_create(date ''' || to_char(l_month, 'YYYY-MM-DD') || ''', ' || l_co || ', ' || l_br || '); end;',
             'already exists', 'one payroll a month');
  expect_err('begin update hr_payslip set net_pay = 1 where payrun_id = ' || l_run || '; end;', 'produced by the payroll run', 'payslips locked');
  expect_err('begin pkg_hr.payrun_post(' || l_run || '); end;', 'approve the payroll', 'no posting before approval');

  pkg_hr.payrun_approve(l_run);
  pkg_hr.payrun_post(l_run);
  select sum(gross), sum(net_pay) into l_num, l_num2 from hr_payslip where payrun_id = l_run;
  chk(bal('5600') = l_num and bal('2230') = -l_num2, 'expense and payable posted ' || bal('5600') || ' / ' || bal('2230'));
  chk(bal('5610') = 500 and bal('2250') = -600 and bal('2260') = -1000 and bal('1430') = 20000, 'EOBI, deductions and advance recovery');
  select recovered into l_num from hr_advance where advance_id = l_adv;
  chk(l_num = 10000, 'advance recovered ' || l_num);
  expect_err('begin pkg_hr.advance_cancel(' || l_adv || '); end;', 'recovered from salary', 'recovered advance cannot be cancelled');
  pkg_hr.payrun_pay(l_run, l_bank, trunc(sysdate));
  chk(bal('2230') = 0, 'salaries payable cleared');

  -- printouts
  for d in (select 'PSL' k, payslip_id id, e.full_name no from hr_payslip p join hr_employee e on e.employee_id = p.employee_id where payrun_id = l_run
            union all select 'PRUN', payrun_id, run_no from hr_payrun where payrun_id = l_run
            union all select 'ADV', advance_id, advance_no from hr_advance where advance_id = l_adv) loop
    chk(instr(erp_print.document(d.k, d.id, l_co), d.no) > 0, 'printout ' || d.k || ' ' || d.no);
  end loop;

  pkg_hr.payrun_cancel(l_run, 'test');
  chk(bal('5600') = 0 and bal('2230') = 0 and bal('2240') = 0 and bal('2250') = 0 and bal('2260') = 0 and bal('5610') = 0
      and bal('1430') = 30000, 'cancel reverses everything but the advance');
  select recovered into l_num from hr_advance where advance_id = l_adv;
  chk(l_num = 0, 'advance balance restored');
  pkg_hr.advance_cancel(l_adv);
  chk(bal('1430') = 0, 'advance cancelled');
  l_run2 := pkg_hr.payrun_create(l_month, l_co, l_br);
  select count(*), sum(advance) into l_num, l_num2 from hr_payslip where payrun_id = l_run2;
  chk(l_num = 2 and l_num2 = 0, 'a new run after cancellation');
  select sum(total_debit - total_credit) into l_num from erp_gl_vouchers where company_id = l_co;
  chk(l_num = 0, 'vouchers balance');

  rollback to start_test;
  erp_util.set_user_override(null);
  say(l_log);
  say('statements hr checks passed ' || l_pass || ' failed ' || l_fail);
exception
  when others then
    rollback to start_test;
    erp_util.api_reset;
    erp_util.set_user_override(null);
    say(l_log);
    say('FAILED crashed after ' || l_pass || ' checks: ' || substr(sqlerrm || ' ' || dbms_utility.format_error_backtrace, 1, 900));
end;
/
