-- =============================================================================
-- Purchase ERP - 05: core packages
--   ERP_UTIL      session user, errors, API mode, account lookup, period check
--   ERP_DOC       automatic document numbering
--   ERP_SEC       role checks
--   ERP_APPROVAL  multi-level approval engine
--   ERP_STOCK     weighted-average inventory
--   ERP_GL        balanced voucher posting
--   ERP_FRAMEWORK generates who / audit / lock / numbering triggers
-- The script ends with ERP_FRAMEWORK.INSTALL_ALL.
-- =============================================================================

create or replace package erp_util as
  -- set by a header's delete trigger while it removes the document's lines
  g_cascade boolean := false;

  function  app_user return varchar2;
  procedure set_user_override (p_user in varchar2);   -- scripts / tests only
  procedure err (p_msg in varchar2);
  procedure assert (p_condition in boolean, p_msg in varchar2);

  -- Posting packages wrap their work in api_begin / api_end. While in API mode
  -- the lock triggers allow changes to submitted / posted documents.
  procedure api_begin;
  procedure api_end;
  procedure api_reset;
  function  in_api return boolean;

  function  account_for (p_company_id in number, p_key in varchar2) return number;
  procedure check_period_open (p_company_id in number, p_date in date);
  function  base_currency (p_company_id in number) return varchar2;
end erp_util;
/

create or replace package body erp_util as
  g_user      varchar2(100);
  g_api_depth pls_integer := 0;

  function app_user return varchar2 is
  begin
    return upper(coalesce(g_user,
                          sys_context('APEX$SESSION', 'APP_USER'),
                          sys_context('USERENV', 'SESSION_USER')));
  end app_user;

  procedure set_user_override (p_user in varchar2) is
  begin
    g_user := p_user;
  end set_user_override;

  procedure err (p_msg in varchar2) is
  begin
    raise_application_error(-20100, p_msg);
  end err;

  procedure assert (p_condition in boolean, p_msg in varchar2) is
  begin
    if p_condition is null or not p_condition then
      err(p_msg);
    end if;
  end assert;

  procedure api_begin is
  begin
    g_api_depth := g_api_depth + 1;
  end api_begin;

  procedure api_end is
  begin
    g_api_depth := greatest(g_api_depth - 1, 0);
  end api_end;

  procedure api_reset is
  begin
    g_api_depth := 0;
    g_cascade   := false;
  end api_reset;

  function in_api return boolean is
  begin
    return g_api_depth > 0;
  end in_api;

  function account_for (p_company_id in number, p_key in varchar2) return number is
    l_id number;
  begin
    select account_id into l_id
      from erp_account_setup
     where company_id = p_company_id
       and setup_key  = p_key;
    return l_id;
  exception
    when no_data_found then
      err('Posting account "' || p_key || '" is not set up for this company (Account Setup).');
      return null;
  end account_for;

  procedure check_period_open (p_company_id in number, p_date in date) is
    l_count number;
  begin
    select count(*) into l_count
      from erp_periods
     where company_id = p_company_id
       and trunc(p_date) between start_date and end_date
       and status = 'OPEN';
    if l_count = 0 then
      err('The accounting period for ' || to_char(p_date, 'DD-MON-YYYY') || ' is not open.');
    end if;
  end check_period_open;

  function base_currency (p_company_id in number) return varchar2 is
    l_curr varchar2(3);
  begin
    select base_currency into l_curr from erp_companies where company_id = p_company_id;
    return l_curr;
  end base_currency;
end erp_util;
/

-- -----------------------------------------------------------------------------
create or replace package erp_doc as
  -- PREFIX-BRANCH-YYYY-00001, gap-free per company / branch / type / year
  function next_no (p_company_id in number, p_branch_id in number,
                    p_doc_type in varchar2, p_date in date) return varchar2;
end erp_doc;
/

create or replace package body erp_doc as
  function next_no (p_company_id in number, p_branch_id in number,
                    p_doc_type in varchar2, p_date in date) return varchar2 is
    l_year   number := extract(year from nvl(p_date, sysdate));
    l_prefix erp_doc_types.prefix%type;
    l_branch erp_branches.branch_code%type;
    l_no     number;
    l_pad    number;
  begin
    erp_util.assert(p_company_id is not null and p_branch_id is not null,
                    'Company and branch are required to number a document.');
    begin
      select prefix into l_prefix from erp_doc_types where doc_type = p_doc_type;
      select branch_code into l_branch
        from erp_branches
       where branch_id = p_branch_id and company_id = p_company_id;
    exception
      when no_data_found then
        erp_util.err('Unknown document type or branch for numbering (' || p_doc_type || ').');
    end;

    begin
      select next_no, pad_length into l_no, l_pad
        from erp_doc_sequences
       where company_id = p_company_id and branch_id = p_branch_id
         and doc_type = p_doc_type and fiscal_year = l_year
         for update;
    exception
      when no_data_found then
        begin
          insert into erp_doc_sequences (company_id, branch_id, doc_type, fiscal_year, next_no)
          values (p_company_id, p_branch_id, p_doc_type, l_year, 1);
        exception
          when dup_val_on_index then null;   -- created by a concurrent session
        end;
        select next_no, pad_length into l_no, l_pad
          from erp_doc_sequences
         where company_id = p_company_id and branch_id = p_branch_id
           and doc_type = p_doc_type and fiscal_year = l_year
           for update;
    end;

    update erp_doc_sequences
       set next_no = next_no + 1
     where company_id = p_company_id and branch_id = p_branch_id
       and doc_type = p_doc_type and fiscal_year = l_year;

    return l_prefix || '-' || l_branch || '-' || l_year || '-' || lpad(l_no, l_pad, '0');
  end next_no;
end erp_doc;
/

-- -----------------------------------------------------------------------------
create or replace package erp_sec as
  -- ERP_ADMIN implies every role. Branch-less grants cover all branches.
  function  has_role (p_role in varchar2, p_company_id in number,
                      p_branch_id in number default null, p_user in varchar2 default null) return boolean;
  function  has_role_yn (p_role in varchar2, p_company_id in number,
                         p_branch_id in number default null, p_user in varchar2 default null) return varchar2;
  procedure require_role (p_role in varchar2, p_company_id in number, p_branch_id in number default null);
end erp_sec;
/

create or replace package body erp_sec as
  function has_role (p_role in varchar2, p_company_id in number,
                     p_branch_id in number default null, p_user in varchar2 default null) return boolean is
    l_count number;
  begin
    select count(*) into l_count
      from erp_user_roles
     where upper(user_name) = nvl(upper(p_user), erp_util.app_user)
       and company_id = p_company_id
       and is_active = 'Y'
       and role_code in (p_role, 'ERP_ADMIN')
       and (branch_id is null or p_branch_id is null or branch_id = p_branch_id);
    return l_count > 0;
  end has_role;

  function has_role_yn (p_role in varchar2, p_company_id in number,
                        p_branch_id in number default null, p_user in varchar2 default null) return varchar2 is
  begin
    return case when has_role(p_role, p_company_id, p_branch_id, p_user) then 'Y' else 'N' end;
  end has_role_yn;

  procedure require_role (p_role in varchar2, p_company_id in number, p_branch_id in number default null) is
  begin
    if not has_role(p_role, p_company_id, p_branch_id) then
      erp_util.err('Access denied: this action needs the ' || p_role || ' role for this company / branch.');
    end if;
  end require_role;
end erp_sec;
/

-- -----------------------------------------------------------------------------
create or replace package erp_approval as
  -- returns APPROVED (no level applies to the amount) or PENDING
  function submit (p_company_id in number, p_doc_type in varchar2, p_doc_id in number,
                   p_doc_no in varchar2, p_amount in number) return varchar2;
  -- p_action APPROVE / REJECT; returns APPROVED, PENDING (next level) or REJECTED
  function act (p_doc_type in varchar2, p_doc_id in number, p_action in varchar2,
                p_remarks in varchar2 default null) return varchar2;
  procedure cancel (p_doc_type in varchar2, p_doc_id in number, p_remarks in varchar2 default null);
  -- role needed for the pending level (null when nothing is pending)
  function pending_role (p_doc_type in varchar2, p_doc_id in number) return varchar2;
  function can_act_yn (p_doc_type in varchar2, p_doc_id in number) return varchar2;
end erp_approval;
/

create or replace package body erp_approval as
  function submit (p_company_id in number, p_doc_type in varchar2, p_doc_id in number,
                   p_doc_no in varchar2, p_amount in number) return varchar2 is
    l_first number;
    l_req   number;
  begin
    select min(level_no) into l_first
      from erp_approval_levels
     where company_id = p_company_id and doc_type = p_doc_type
       and is_active = 'Y' and min_amount <= nvl(p_amount, 0);

    insert into erp_approval_requests
      (company_id, doc_type, doc_id, doc_no, doc_amount, current_level, status, submitted_by,
       closed_at)
    values
      (p_company_id, p_doc_type, p_doc_id, p_doc_no, nvl(p_amount, 0), l_first,
       case when l_first is null then 'APPROVED' else 'PENDING' end, erp_util.app_user,
       case when l_first is null then systimestamp end)
    returning request_id into l_req;

    insert into erp_approval_actions (request_id, level_no, action, action_by, remarks)
    values (l_req, null, 'SUBMIT', erp_util.app_user, null);

    if l_first is null then
      insert into erp_approval_actions (request_id, level_no, action, action_by, remarks)
      values (l_req, null, 'APPROVE', erp_util.app_user, 'Auto-approved: no approval level applies to this amount.');
      return 'APPROVED';
    end if;
    return 'PENDING';
  exception
    when dup_val_on_index then
      erp_util.err('This document is already waiting for approval.');
      return null;
  end submit;

  function act (p_doc_type in varchar2, p_doc_id in number, p_action in varchar2,
                p_remarks in varchar2 default null) return varchar2 is
    r      erp_approval_requests%rowtype;
    l_role erp_approval_levels.role_code%type;
    l_next number;
  begin
    erp_util.assert(p_action in ('APPROVE', 'REJECT'), 'Unknown approval action ' || p_action);
    begin
      select * into r
        from erp_approval_requests
       where doc_type = p_doc_type and doc_id = p_doc_id and status = 'PENDING'
         for update;
    exception
      when no_data_found then erp_util.err('This document is not waiting for approval.');
    end;

    select role_code into l_role
      from erp_approval_levels
     where company_id = r.company_id and doc_type = r.doc_type and level_no = r.current_level;

    if not erp_sec.has_role(l_role, r.company_id) then
      erp_util.err('Approval level ' || r.current_level || ' needs the ' || l_role || ' role.');
    end if;
    if upper(r.submitted_by) = erp_util.app_user and not erp_sec.has_role('ERP_ADMIN', r.company_id) then
      erp_util.err('You cannot approve or reject a document you submitted.');
    end if;
    if p_action = 'REJECT' and p_remarks is null then
      erp_util.err('Please enter the reason for rejection.');
    end if;

    insert into erp_approval_actions (request_id, level_no, action, action_by, remarks)
    values (r.request_id, r.current_level, p_action, erp_util.app_user, p_remarks);

    if p_action = 'REJECT' then
      update erp_approval_requests set status = 'REJECTED', closed_at = systimestamp
       where request_id = r.request_id;
      return 'REJECTED';
    end if;

    select min(level_no) into l_next
      from erp_approval_levels
     where company_id = r.company_id and doc_type = r.doc_type and is_active = 'Y'
       and min_amount <= r.doc_amount and level_no > r.current_level;

    if l_next is null then
      update erp_approval_requests set status = 'APPROVED', closed_at = systimestamp
       where request_id = r.request_id;
      return 'APPROVED';
    end if;

    update erp_approval_requests set current_level = l_next where request_id = r.request_id;
    return 'PENDING';
  end act;

  procedure cancel (p_doc_type in varchar2, p_doc_id in number, p_remarks in varchar2 default null) is
  begin
    for r in (select request_id, current_level from erp_approval_requests
               where doc_type = p_doc_type and doc_id = p_doc_id and status = 'PENDING' for update) loop
      insert into erp_approval_actions (request_id, level_no, action, action_by, remarks)
      values (r.request_id, r.current_level, 'CANCEL', erp_util.app_user, p_remarks);
      update erp_approval_requests set status = 'CANCELLED', closed_at = systimestamp
       where request_id = r.request_id;
    end loop;
  end cancel;

  function pending_role (p_doc_type in varchar2, p_doc_id in number) return varchar2 is
    l_role varchar2(30);
  begin
    select l.role_code into l_role
      from erp_approval_requests r
      join erp_approval_levels l
        on l.company_id = r.company_id and l.doc_type = r.doc_type and l.level_no = r.current_level
     where r.doc_type = p_doc_type and r.doc_id = p_doc_id and r.status = 'PENDING';
    return l_role;
  exception
    when no_data_found then return null;
  end pending_role;

  function can_act_yn (p_doc_type in varchar2, p_doc_id in number) return varchar2 is
    l_company number;
    l_by      varchar2(100);
    l_role    varchar2(30) := pending_role(p_doc_type, p_doc_id);
  begin
    if l_role is null then
      return 'N';
    end if;
    select company_id, submitted_by into l_company, l_by
      from erp_approval_requests
     where doc_type = p_doc_type and doc_id = p_doc_id and status = 'PENDING';
    if erp_sec.has_role('ERP_ADMIN', l_company) then
      return 'Y';
    end if;
    return case when erp_sec.has_role(l_role, l_company) and upper(l_by) <> erp_util.app_user then 'Y' else 'N' end;
  end can_act_yn;
end erp_approval;
/

-- -----------------------------------------------------------------------------
create or replace package erp_stock as
  procedure receive (p_company_id in number, p_branch_id in number, p_warehouse_id in number,
                     p_item_id in number, p_date in date, p_qty in number, p_value in number,
                     p_doc_type in varchar2, p_doc_id in number, p_doc_line_id in number, p_doc_no in varchar2);
  -- issues at weighted-average cost; returns the value taken out of stock
  function issue (p_company_id in number, p_branch_id in number, p_warehouse_id in number,
                  p_item_id in number, p_date in date, p_qty in number, p_txn_type in varchar2,
                  p_doc_type in varchar2, p_doc_id in number, p_doc_line_id in number, p_doc_no in varchar2) return number;
  -- value-only adjustment for quantity p_ref_qty; capitalises the share still on hand
  -- and returns the capitalised amount (the rest must go to price variance)
  function revalue (p_company_id in number, p_branch_id in number, p_warehouse_id in number,
                    p_item_id in number, p_date in date, p_value_delta in number, p_ref_qty in number,
                    p_doc_type in varchar2, p_doc_id in number, p_doc_line_id in number, p_doc_no in varchar2) return number;
  function on_hand (p_warehouse_id in number, p_item_id in number) return number;
end erp_stock;
/

create or replace package body erp_stock as
  procedure lock_balance (p_company_id in number, p_warehouse_id in number, p_item_id in number,
                          p_qty out number, p_value out number, p_create in boolean) is
  begin
    if p_create then
      merge into erp_item_stock s
      using (select p_warehouse_id warehouse_id, p_item_id item_id from dual) x
         on (s.warehouse_id = x.warehouse_id and s.item_id = x.item_id)
       when not matched then
        insert (company_id, warehouse_id, item_id, qty_on_hand, stock_value)
        values (p_company_id, x.warehouse_id, x.item_id, 0, 0);
    end if;
    select qty_on_hand, stock_value into p_qty, p_value
      from erp_item_stock
     where warehouse_id = p_warehouse_id and item_id = p_item_id
       for update;
  exception
    when no_data_found then
      p_qty := 0;
      p_value := 0;
  end lock_balance;

  procedure write_txn (p_company_id in number, p_branch_id in number, p_warehouse_id in number,
                       p_item_id in number, p_date in date, p_type in varchar2,
                       p_doc_type in varchar2, p_doc_id in number, p_doc_line_id in number, p_doc_no in varchar2,
                       p_qty_in in number, p_qty_out in number, p_unit_cost in number,
                       p_value_in in number, p_value_out in number, p_bal_qty in number, p_bal_value in number) is
  begin
    update erp_item_stock
       set qty_on_hand = p_bal_qty, stock_value = p_bal_value
     where warehouse_id = p_warehouse_id and item_id = p_item_id;
    insert into erp_stock_txns
      (company_id, branch_id, warehouse_id, item_id, txn_date, txn_type, doc_type, doc_id, doc_line_id, doc_no,
       qty_in, qty_out, unit_cost, value_in, value_out, balance_qty, balance_value)
    values
      (p_company_id, p_branch_id, p_warehouse_id, p_item_id, trunc(p_date), p_type, p_doc_type, p_doc_id,
       p_doc_line_id, p_doc_no, p_qty_in, p_qty_out, p_unit_cost, p_value_in, p_value_out, p_bal_qty, p_bal_value);
  exception
    when dup_val_on_index then
      erp_util.err('This document line has already been posted to stock.');
  end write_txn;

  procedure receive (p_company_id in number, p_branch_id in number, p_warehouse_id in number,
                     p_item_id in number, p_date in date, p_qty in number, p_value in number,
                     p_doc_type in varchar2, p_doc_id in number, p_doc_line_id in number, p_doc_no in varchar2) is
    l_qty number;
    l_val number;
  begin
    erp_util.assert(p_qty > 0 and p_value >= 0, 'Stock receipt needs a positive quantity and value.');
    lock_balance(p_company_id, p_warehouse_id, p_item_id, l_qty, l_val, true);
    write_txn(p_company_id, p_branch_id, p_warehouse_id, p_item_id, p_date, 'RECEIPT',
              p_doc_type, p_doc_id, p_doc_line_id, p_doc_no,
              p_qty, 0, round(p_value / p_qty, 6), round(p_value, 2), 0,
              l_qty + p_qty, l_val + round(p_value, 2));
  end receive;

  function issue (p_company_id in number, p_branch_id in number, p_warehouse_id in number,
                  p_item_id in number, p_date in date, p_qty in number, p_txn_type in varchar2,
                  p_doc_type in varchar2, p_doc_id in number, p_doc_line_id in number, p_doc_no in varchar2) return number is
    l_qty   number;
    l_val   number;
    l_out   number;
    l_code  erp_items.item_code%type;
  begin
    erp_util.assert(p_qty > 0, 'Stock issue needs a positive quantity.');
    lock_balance(p_company_id, p_warehouse_id, p_item_id, l_qty, l_val, false);
    if l_qty < p_qty then
      select item_code into l_code from erp_items where item_id = p_item_id;
      erp_util.err('Insufficient stock for item ' || l_code || ': on hand ' || l_qty || ', required ' || p_qty || '.');
    end if;
    l_out := case when p_qty = l_qty then l_val else round(l_val / l_qty * p_qty, 2) end;
    write_txn(p_company_id, p_branch_id, p_warehouse_id, p_item_id, p_date, p_txn_type,
              p_doc_type, p_doc_id, p_doc_line_id, p_doc_no,
              0, p_qty, round(l_out / p_qty, 6), 0, l_out, l_qty - p_qty, l_val - l_out);
    return l_out;
  end issue;

  function revalue (p_company_id in number, p_branch_id in number, p_warehouse_id in number,
                    p_item_id in number, p_date in date, p_value_delta in number, p_ref_qty in number,
                    p_doc_type in varchar2, p_doc_id in number, p_doc_line_id in number, p_doc_no in varchar2) return number is
    l_qty number;
    l_val number;
    l_cap number;
  begin
    if nvl(p_value_delta, 0) = 0 or nvl(p_ref_qty, 0) <= 0 then
      return 0;
    end if;
    lock_balance(p_company_id, p_warehouse_id, p_item_id, l_qty, l_val, false);
    if l_qty <= 0 then
      return 0;
    end if;
    l_cap := round(p_value_delta * least(l_qty, p_ref_qty) / p_ref_qty, 2);
    if l_val + l_cap < 0 then
      l_cap := -l_val;
    end if;
    if l_cap = 0 then
      return 0;
    end if;
    write_txn(p_company_id, p_branch_id, p_warehouse_id, p_item_id, p_date, 'COST_ADJ',
              p_doc_type, p_doc_id, p_doc_line_id, p_doc_no,
              0, 0, 0, greatest(l_cap, 0), greatest(-l_cap, 0), l_qty, l_val + l_cap);
    return l_cap;
  end revalue;

  function on_hand (p_warehouse_id in number, p_item_id in number) return number is
    l_qty number;
  begin
    select qty_on_hand into l_qty from erp_item_stock
     where warehouse_id = p_warehouse_id and item_id = p_item_id;
    return l_qty;
  exception
    when no_data_found then return 0;
  end on_hand;
end erp_stock;
/

-- -----------------------------------------------------------------------------
create or replace package erp_gl as
  procedure reset;
  -- signed: a negative debit is booked as a credit and vice versa; zero lines are skipped
  procedure add_line (p_account_id in number, p_debit in number, p_credit in number,
                      p_supplier_id in number default null, p_item_id in number default null,
                      p_narration in varchar2 default null);
  function post (p_company_id in number, p_branch_id in number, p_date in date,
                 p_doc_type in varchar2, p_doc_id in number, p_doc_no in varchar2,
                 p_narration in varchar2) return number;
end erp_gl;
/

create or replace package body erp_gl as
  type t_line is record (
    account_id  number,
    debit       number,
    credit      number,
    supplier_id number,
    item_id     number,
    narration   varchar2(500));
  type t_lines is table of t_line index by pls_integer;
  g_lines t_lines;

  procedure reset is
  begin
    g_lines.delete;
  end reset;

  procedure add_line (p_account_id in number, p_debit in number, p_credit in number,
                      p_supplier_id in number default null, p_item_id in number default null,
                      p_narration in varchar2 default null) is
    l     t_line;
    l_amt number := round(nvl(p_debit, 0) - nvl(p_credit, 0), 2);
  begin
    if l_amt = 0 then
      return;
    end if;
    erp_util.assert(p_account_id is not null, 'A GL account is missing for posting (check Account Setup).');
    l.account_id  := p_account_id;
    l.debit       := greatest(l_amt, 0);
    l.credit      := greatest(-l_amt, 0);
    l.supplier_id := p_supplier_id;
    l.item_id     := p_item_id;
    l.narration   := substr(p_narration, 1, 500);
    g_lines(g_lines.count + 1) := l;
  end add_line;

  function post (p_company_id in number, p_branch_id in number, p_date in date,
                 p_doc_type in varchar2, p_doc_id in number, p_doc_no in varchar2,
                 p_narration in varchar2) return number is
    l_dr    number := 0;
    l_cr    number := 0;
    l_id    number;
    l_count number;
  begin
    erp_util.check_period_open(p_company_id, p_date);
    if g_lines.count < 2 then
      reset;
      erp_util.err('A voucher needs at least two lines.');
    end if;
    for i in 1 .. g_lines.count loop
      select count(*) into l_count
        from erp_gl_accounts
       where account_id = g_lines(i).account_id and company_id = p_company_id
         and is_postable = 'Y' and is_active = 'Y';
      if l_count = 0 then
        reset;
        erp_util.err('GL account ' || g_lines(i).account_id || ' is not an active postable account of this company.');
      end if;
      l_dr := l_dr + g_lines(i).debit;
      l_cr := l_cr + g_lines(i).credit;
    end loop;
    if l_dr <> l_cr then
      reset;
      erp_util.err('Voucher is not balanced (debit ' || l_dr || ', credit ' || l_cr || ').');
    end if;

    insert into erp_gl_vouchers
      (company_id, branch_id, voucher_no, voucher_date, source_doc_type, source_doc_id, source_doc_no,
       narration, total_debit, total_credit)
    values
      (p_company_id, p_branch_id, erp_doc.next_no(p_company_id, p_branch_id, 'JV', p_date), trunc(p_date),
       p_doc_type, p_doc_id, p_doc_no, substr(p_narration, 1, 1000), l_dr, l_cr)
    returning voucher_id into l_id;

    for i in 1 .. g_lines.count loop
      insert into erp_gl_lines (voucher_id, line_no, account_id, debit, credit, supplier_id, item_id, narration)
      values (l_id, i, g_lines(i).account_id, g_lines(i).debit, g_lines(i).credit,
              g_lines(i).supplier_id, g_lines(i).item_id, g_lines(i).narration);
    end loop;
    reset;
    return l_id;
  exception
    when dup_val_on_index then
      reset;
      erp_util.err('This document has already been posted to the general ledger.');
      return null;
  end post;
end erp_gl;
/

-- -----------------------------------------------------------------------------
create or replace package erp_framework as
  procedure add_who_columns (p_table in varchar2);
  procedure who_trigger (p_table in varchar2);
  procedure audit_trigger (p_table in varchar2);
  procedure lock_triggers (p_header in varchar2, p_pk in varchar2, p_lines in varchar2, p_editable in varchar2);
  procedure docno_trigger (p_table in varchar2, p_no_col in varchar2, p_date_col in varchar2, p_doc_type in varchar2);
  procedure install_all;
end erp_framework;
/

create or replace package body erp_framework as
  procedure exec (p_sql in varchar2) is
  begin
    execute immediate p_sql;
  end exec;

  procedure add_who_columns (p_table in varchar2) is
    procedure add_col (p_col in varchar2, p_def in varchar2) is
      l_count number;
    begin
      select count(*) into l_count from user_tab_cols
       where table_name = upper(p_table) and column_name = p_col;
      if l_count = 0 then
        exec('alter table ' || p_table || ' add (' || p_col || ' ' || p_def || ')');
      end if;
    end add_col;
  begin
    add_col('CREATED_BY',  'varchar2(100)');
    add_col('CREATED_AT',  'timestamp with local time zone');
    add_col('UPDATED_BY',  'varchar2(100)');
    add_col('UPDATED_AT',  'timestamp with local time zone');
    add_col('ROW_VERSION', 'number default 1 not null');
  end add_who_columns;

  procedure who_trigger (p_table in varchar2) is
  begin
    exec(replace(q'[
create or replace trigger #T#_who
before insert or update on #T# for each row
begin
  if inserting then
    :new.created_by  := erp_util.app_user;
    :new.created_at  := systimestamp;
    :new.row_version := 1;
  else
    :new.created_by  := :old.created_by;
    :new.created_at  := :old.created_at;
    :new.row_version := nvl(:old.row_version, 0) + 1;
  end if;
  :new.updated_by := erp_util.app_user;
  :new.updated_at := systimestamp;
end;]', '#T#', lower(p_table)));
  end who_trigger;

  procedure audit_trigger (p_table in varchar2) is
    l_pk   varchar2(128);
    l_old  varchar2(32767);
    l_new  varchar2(32767);
  begin
    begin
      select max(cc.column_name) into l_pk
        from user_constraints c
        join user_cons_columns cc on cc.constraint_name = c.constraint_name
       where c.table_name = upper(p_table) and c.constraint_type = 'P'
      having count(*) = 1;
    exception
      when no_data_found then return;   -- composite key: not audited
    end;
    for c in (select column_name from user_tab_cols
               where table_name = upper(p_table) and virtual_column = 'NO' and hidden_column = 'NO'
                 and data_type not in ('CLOB', 'BLOB', 'NCLOB')
                 and column_name not in ('CREATED_BY', 'CREATED_AT', 'UPDATED_BY', 'UPDATED_AT', 'ROW_VERSION')
               order by column_id) loop
      l_old := l_old || case when l_old is not null then ', ' end || '''' || c.column_name || ''' value :old.' || c.column_name;
      l_new := l_new || case when l_new is not null then ', ' end || '''' || c.column_name || ''' value :new.' || c.column_name;
    end loop;
    exec(replace(replace(replace(replace(q'[
create or replace trigger #T#_aud
after insert or update or delete on #T# for each row
declare
  -- trigger predicates (inserting / deleting) are PL/SQL only: resolve them before any SQL
  l_old    clob;
  l_new    clob;
  l_pk     varchar2(100);
  l_action varchar2(1);
begin
  if inserting then
    l_action := 'I';
    l_pk     := to_char(:new.#PK#);
  elsif deleting then
    l_action := 'D';
    l_pk     := to_char(:old.#PK#);
  else
    l_action := 'U';
    l_pk     := to_char(:new.#PK#);
  end if;
  if l_action <> 'I' then
    select json_object(#OLD# returning clob) into l_old from dual;
  end if;
  if l_action <> 'D' then
    select json_object(#NEW# returning clob) into l_new from dual;
  end if;
  insert into erp_audit_log (table_name, pk_value, action, old_values, new_values, changed_by)
  values (upper('#T#'), l_pk, l_action, l_old, l_new, erp_util.app_user);
end;]', '#OLD#', l_old), '#NEW#', l_new), '#PK#', l_pk), '#T#', lower(p_table)));
  end audit_trigger;

  procedure lock_triggers (p_header in varchar2, p_pk in varchar2, p_lines in varchar2, p_editable in varchar2) is
    l_list varchar2(400) := '''' || replace(p_editable, ',', ''',''') || '''';
    l_del  varchar2(4000);
  begin
    for t in (select trim(regexp_substr(p_lines, '[^,]+', 1, level)) tab
                from dual connect by regexp_substr(p_lines, '[^,]+', 1, level) is not null) loop
      l_del := l_del || '    delete from ' || lower(t.tab) || ' where ' || lower(p_pk) || ' = :old.' || lower(p_pk) || ';' || chr(10);
      exec(replace(replace(replace(replace(q'[
create or replace trigger #LT#_lock
before insert or update or delete on #LT# for each row
declare
  l_status varchar2(20);
  l_parent number;
begin
  -- single-row inserts from forms; the packages always supply line_no
  if inserting and :new.line_no is null then
    select nvl(max(line_no), 0) + 1 into :new.line_no from #LT# where #PK# = :new.#PK#;
  end if;
  if deleting then
    l_parent := :old.#PK#;
  else
    l_parent := :new.#PK#;
  end if;
  if not erp_util.in_api and not erp_util.g_cascade then
    select status into l_status from #HT# where #PK# = l_parent;
    if l_status not in (#LIST#) then
      erp_util.err('This document is ' || lower(l_status) || '; its lines can no longer be changed.');
    end if;
  end if;
end;]', '#LIST#', l_list), '#HT#', lower(p_header)), '#PK#', lower(p_pk)), '#LT#', lower(t.tab)));
    end loop;

    exec(replace(replace(replace(q'[
create or replace trigger #HT#_lock
before update or delete on #HT# for each row
begin
  if erp_util.in_api then
    null;
  elsif deleting then
    if :old.status not in (#LIST#) then
      erp_util.err('Only draft documents can be deleted.');
    end if;
    erp_util.g_cascade := true;
#DEL#    erp_util.g_cascade := false;
  elsif :old.status not in (#LIST#) then
    erp_util.err('This document is ' || lower(:old.status) || ' and can no longer be changed.');
  elsif :new.status <> :old.status then
    erp_util.err('The status changes only through the document''s Submit / Approve / Post actions.');
  end if;
exception
  when others then
    erp_util.g_cascade := false;
    raise;
end;]', '#DEL#', l_del), '#LIST#', l_list), '#HT#', lower(p_header)));
  end lock_triggers;

  procedure docno_trigger (p_table in varchar2, p_no_col in varchar2, p_date_col in varchar2, p_doc_type in varchar2) is
  begin
    exec(replace(replace(replace(replace(q'[
create or replace trigger #T#_docno
before insert on #T# for each row
begin
  if :new.#NO# is null then
    :new.#NO# := erp_doc.next_no(:new.company_id, :new.branch_id, '#DT#', nvl(:new.#DT_COL#, trunc(sysdate)));
  end if;
end;]', '#DT_COL#', lower(p_date_col)), '#DT#', p_doc_type), '#NO#', lower(p_no_col)), '#T#', lower(p_table)));
  end docno_trigger;

  procedure install_all is
  begin
    for t in (select table_name from user_tables
               where (table_name like 'ERP\_%' escape '\' or table_name like 'PUR\_%' escape '\')
                 and table_name <> 'ERP_AUDIT_LOG'
               order by table_name) loop
      add_who_columns(t.table_name);
      who_trigger(t.table_name);
      if t.table_name not in ('ERP_STOCK_TXNS', 'ERP_GL_VOUCHERS', 'ERP_GL_LINES', 'ERP_SUPPLIER_LEDGER',
                              'ERP_ITEM_STOCK', 'ERP_APPROVAL_ACTIONS', 'ERP_DOC_SEQUENCES') then
        audit_trigger(t.table_name);
      end if;
    end loop;

    lock_triggers('PUR_PR_HEADERS',  'PR_ID',    'PUR_PR_LINES',                    'DRAFT,REJECTED');
    lock_triggers('PUR_QUOTATIONS',  'QUOTE_ID', 'PUR_QUOTATION_LINES',             'DRAFT');
    lock_triggers('PUR_QCS_HEADERS', 'QCS_ID',   'PUR_QCS_LINES',                   'DRAFT,REJECTED');
    lock_triggers('PUR_PO_HEADERS',  'PO_ID',    'PUR_PO_LINES',                    'DRAFT,REJECTED');
    lock_triggers('PUR_IGP_HEADERS', 'IGP_ID',   'PUR_IGP_LINES',                   'DRAFT');
    lock_triggers('PUR_IRN_HEADERS', 'IRN_ID',   'PUR_IRN_LINES',                   'DRAFT');
    lock_triggers('PUR_GRN_HEADERS', 'GRN_ID',   'PUR_GRN_LINES',                   'DRAFT');
    lock_triggers('PUR_INV_HEADERS', 'INV_ID',   'PUR_INV_LINES,PUR_INV_CHARGES',   'DRAFT');
    lock_triggers('PUR_PAYMENTS',    'PAY_ID',   'PUR_PAYMENT_ALLOCS',              'DRAFT,REJECTED');
    lock_triggers('PUR_RETURNS',     'RET_ID',   'PUR_RETURN_LINES',                'DRAFT');

    docno_trigger('PUR_PR_HEADERS',  'PR_NO',    'PR_DATE',    'PR');
    docno_trigger('PUR_QUOTATIONS',  'QUOTE_NO', 'QUOTE_DATE', 'QUO');
    docno_trigger('PUR_QCS_HEADERS', 'QCS_NO',   'QCS_DATE',   'QCS');
    docno_trigger('PUR_PO_HEADERS',  'PO_NO',    'PO_DATE',    'PO');
    docno_trigger('PUR_IGP_HEADERS', 'IGP_NO',   'IGP_DATE',   'IGP');
    docno_trigger('PUR_IRN_HEADERS', 'IRN_NO',   'IRN_DATE',   'IRN');
    docno_trigger('PUR_GRN_HEADERS', 'GRN_NO',   'GRN_DATE',   'GRN');
    docno_trigger('PUR_INV_HEADERS', 'INV_NO',   'INV_DATE',   'PINV');
    docno_trigger('PUR_PAYMENTS',    'PAY_NO',   'PAY_DATE',   'PAY');
    docno_trigger('PUR_RETURNS',     'RET_NO',   'RET_DATE',   'PRTN');
  end install_all;
end erp_framework;
/

begin
  erp_framework.install_all;
end;
/
