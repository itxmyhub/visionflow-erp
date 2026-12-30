-- =============================================================================
-- Purchase ERP - 07: reporting / dashboard views (read-only)
-- =============================================================================

-- Requisition lines and how much is still to be ordered
create or replace view pur_pr_status_v as
select h.company_id, h.branch_id, h.pr_id, h.pr_no, h.pr_date, h.required_date, h.priority, h.status as pr_status,
       d.dept_name, h.requested_by, l.pr_line_id, l.line_no, i.item_code, i.item_name, l.uom_code,
       l.qty, l.ordered_qty, greatest(l.qty - l.ordered_qty, 0) as pending_qty, l.est_rate, l.est_amount, l.line_status
  from pur_pr_headers h
  join pur_pr_lines l on l.pr_id = h.pr_id
  join erp_items i on i.item_id = l.item_id
  left join erp_departments d on d.dept_id = h.dept_id;

-- Quotation comparison: every quoted line ranked per requisition line (base currency)
create or replace view pur_quote_compare_v as
select q.company_id, q.pr_id, pr.pr_no, ql.pr_line_id, pl.line_no as pr_line_no, i.item_code, i.item_name,
       q.quote_id, q.quote_no, q.quote_date, q.valid_until, q.status as quote_status,
       s.supplier_id, s.supplier_name, q.currency_code, q.exch_rate,
       ql.quote_line_id, ql.qty, ql.rate, ql.discount_pct, ql.tax_pct,
       round(ql.taxable_amount / ql.qty * q.exch_rate, 6) as base_unit_cost,
       round(ql.net_amount * q.exch_rate, 2) as base_net_amount,
       nvl(ql.delivery_days, q.delivery_days) as delivery_days,
       dense_rank() over (partition by ql.pr_line_id
                          order by case when q.status in ('RECEIVED','SELECTED') then 0 else 1 end,
                                   round(ql.taxable_amount / ql.qty * q.exch_rate, 6)) as price_rank
  from pur_quotations q
  join pur_quotation_lines ql on ql.quote_id = q.quote_id
  join pur_pr_headers pr on pr.pr_id = q.pr_id
  join pur_pr_lines pl on pl.pr_line_id = ql.pr_line_id
  join erp_items i on i.item_id = ql.item_id
  join erp_suppliers s on s.supplier_id = q.supplier_id
 where q.status <> 'CANCELLED';

-- PO lines with every quantity counter and what is still outstanding
create or replace view pur_po_status_v as
select h.company_id, h.branch_id, h.po_id, h.po_no, h.po_date, h.delivery_date, h.status as po_status,
       s.supplier_id, s.supplier_name, h.currency_code, h.exch_rate, w.wh_name,
       l.po_line_id, l.line_no, i.item_id, i.item_code, i.item_name, l.uom_code,
       l.qty, l.rate, l.net_amount, l.gate_qty, l.accepted_qty, l.rejected_qty, l.received_qty,
       l.returned_qty, l.invoiced_qty,
       case when l.line_status in ('CLOSED','CANCELLED') then 0
            else greatest(l.qty - (l.received_qty - l.returned_qty), 0) end as pending_qty,
       case when l.line_status in ('CLOSED','CANCELLED') then 0
            else round(greatest(l.qty - (l.received_qty - l.returned_qty), 0) * l.rate * (1 - l.discount_pct / 100)
                       * (1 + l.tax_pct / 100) * h.exch_rate, 2) end as pending_value_base,
       case when h.delivery_date < trunc(sysdate) and l.line_status in ('OPEN','PARTIAL') then 'Y' else 'N' end as is_overdue,
       l.line_status
  from pur_po_headers h
  join pur_po_lines l on l.po_id = h.po_id
  join erp_suppliers s on s.supplier_id = h.supplier_id
  join erp_items i on i.item_id = l.item_id
  join erp_warehouses w on w.warehouse_id = h.warehouse_id;

-- Goods received not invoiced (the GRNI account, line by line)
create or replace view pur_grni_v as
select g.company_id, g.branch_id, g.grn_id, g.grn_no, g.grn_date, g.po_id, po.po_no,
       s.supplier_id, s.supplier_name, gl.grn_line_id, i.item_code, i.item_name,
       gl.qty, gl.invoiced_qty, gl.returned_qty, gl.qty - gl.invoiced_qty - gl.returned_qty as uninvoiced_qty,
       gl.unit_cost, round((gl.qty - gl.invoiced_qty - gl.returned_qty) * gl.unit_cost, 2) as uninvoiced_value,
       trunc(sysdate) - g.grn_date as age_days
  from pur_grn_headers g
  join pur_grn_lines gl on gl.grn_id = g.grn_id
  join pur_po_headers po on po.po_id = g.po_id
  join erp_suppliers s on s.supplier_id = g.supplier_id
  join erp_items i on i.item_id = gl.item_id
 where g.status = 'POSTED'
   and gl.qty - gl.invoiced_qty - gl.returned_qty > 0;

-- Posted invoices with balance and ageing bucket
create or replace view pur_inv_outstanding_v as
select h.company_id, h.branch_id, h.inv_id, h.inv_no, h.inv_date, h.supplier_inv_no, h.supplier_inv_date, h.due_date,
       s.supplier_id, s.supplier_name, h.net_payable, h.paid_amount, h.returned_amount,
       h.net_payable - h.paid_amount - h.returned_amount as balance,
       greatest(trunc(sysdate) - h.due_date, 0) as overdue_days,
       case when h.due_date is null or h.due_date >= trunc(sysdate) then 'Not due'
            when trunc(sysdate) - h.due_date <= 30 then '1-30'
            when trunc(sysdate) - h.due_date <= 60 then '31-60'
            when trunc(sysdate) - h.due_date <= 90 then '61-90'
            else '90+' end as aging_bucket
  from pur_inv_headers h
  join erp_suppliers s on s.supplier_id = h.supplier_id
 where h.status = 'POSTED';

-- Supplier ledger with running balance (credit = payable)
create or replace view pur_supplier_ledger_v as
select l.company_id, l.branch_id, l.supplier_id, s.supplier_code, s.supplier_name, l.entry_id, l.entry_date,
       l.doc_type, t.doc_name, l.doc_id, l.doc_no, l.ref_no, l.narration, l.debit, l.credit,
       sum(l.credit - l.debit) over (partition by l.company_id, l.supplier_id
                                     order by l.entry_date, l.entry_id
                                     rows between unbounded preceding and current row) as running_balance,
       l.currency_code, l.fc_debit, l.fc_credit, l.voucher_id
  from erp_supplier_ledger l
  join erp_suppliers s on s.supplier_id = l.supplier_id
  join erp_doc_types t on t.doc_type = l.doc_type;

create or replace view pur_supplier_balance_v as
select s.company_id, s.supplier_id, s.supplier_code, s.supplier_name, s.is_blocked,
       nvl(sum(l.credit), 0) as total_credit, nvl(sum(l.debit), 0) as total_debit,
       nvl(sum(l.credit), 0) - nvl(sum(l.debit), 0) as balance
  from erp_suppliers s
  left join erp_supplier_ledger l on l.supplier_id = s.supplier_id
 group by s.company_id, s.supplier_id, s.supplier_code, s.supplier_name, s.is_blocked;

-- Stock on hand by warehouse
create or replace view erp_stock_v as
select st.company_id, w.branch_id, st.warehouse_id, w.wh_code, w.wh_name, i.item_id, i.item_code, i.item_name,
       c.category_name, i.uom_code, st.qty_on_hand, st.avg_cost, st.stock_value, i.reorder_level,
       case when st.qty_on_hand <= i.reorder_level then 'Y' else 'N' end as below_reorder
  from erp_item_stock st
  join erp_warehouses w on w.warehouse_id = st.warehouse_id
  join erp_items i on i.item_id = st.item_id
  join erp_item_categories c on c.category_id = i.category_id;

-- Stock card (item movement history with balances)
create or replace view erp_stock_card_v as
select t.company_id, t.branch_id, t.warehouse_id, w.wh_name, t.item_id, i.item_code, i.item_name,
       t.txn_id, t.txn_date, t.txn_type, t.doc_type, t.doc_id, t.doc_no, t.qty_in, t.qty_out, t.unit_cost,
       t.value_in, t.value_out, t.balance_qty, t.balance_value
  from erp_stock_txns t
  join erp_warehouses w on w.warehouse_id = t.warehouse_id
  join erp_items i on i.item_id = t.item_id;

-- Landed cost sheet per invoice line
create or replace view pur_landed_cost_v as
select h.company_id, h.branch_id, h.inv_id, h.inv_no, h.inv_date, h.status as inv_status, s.supplier_name,
       h.supplier_inv_no, h.currency_code, h.exch_rate, l.inv_line_id, l.line_no, i.item_code, i.item_name,
       l.qty, l.rate, l.base_goods, l.base_tax, l.freight_alloc, l.finance_alloc, l.overhead_alloc, l.other_alloc,
       l.freight_alloc + l.finance_alloc + l.overhead_alloc + l.other_alloc as total_charges,
       l.landed_value, l.landed_unit_cost, l.grn_unit_cost,
       l.landed_unit_cost - l.grn_unit_cost as unit_cost_uplift
  from pur_inv_headers h
  join pur_inv_lines l on l.inv_id = h.inv_id
  join erp_suppliers s on s.supplier_id = h.supplier_id
  join erp_items i on i.item_id = l.item_id;

-- Purchase register (posted invoices less debit notes)
create or replace view pur_purchase_register_v as
select h.company_id, h.branch_id, 'PINV' as doc_type, h.inv_id as doc_id, h.inv_no as doc_no, h.inv_date as doc_date,
       s.supplier_id, s.supplier_name, h.supplier_inv_no as ref_no, h.goods_amount, h.tax_amount,
       h.total_charges as charges, h.net_payable as net_amount
  from pur_inv_headers h join erp_suppliers s on s.supplier_id = h.supplier_id
 where h.status = 'POSTED'
union all
select r.company_id, r.branch_id, 'PRTN', r.ret_id, r.ret_no, r.ret_date, s.supplier_id, s.supplier_name,
       i.inv_no, -r.total_value, -r.tax_amount, 0, -(r.total_value + r.tax_amount)
  from pur_returns r
  join erp_suppliers s on s.supplier_id = r.supplier_id
  join pur_inv_headers i on i.inv_id = r.inv_id
 where r.status = 'POSTED';

-- Approval inbox and history
create or replace view erp_approval_inbox_v as
select r.request_id, r.company_id, r.doc_type, t.doc_name, r.doc_id, r.doc_no, r.doc_amount, r.current_level,
       lv.role_code as pending_role, r.submitted_by, r.submitted_at,
       erp_approval.can_act_yn(r.doc_type, r.doc_id) as can_act
  from erp_approval_requests r
  join erp_doc_types t on t.doc_type = r.doc_type
  join erp_approval_levels lv on lv.company_id = r.company_id and lv.doc_type = r.doc_type and lv.level_no = r.current_level
 where r.status = 'PENDING';

create or replace view erp_approval_history_v as
select r.company_id, r.doc_type, r.doc_id, r.doc_no, r.doc_amount, r.status as request_status,
       a.action_id, a.level_no, a.action, a.action_by, a.action_at, a.remarks
  from erp_approval_requests r
  join erp_approval_actions a on a.request_id = r.request_id;

-- GL
create or replace view erp_gl_lines_v as
select v.company_id, v.branch_id, v.voucher_id, v.voucher_no, v.voucher_date, v.source_doc_type, v.source_doc_no,
       v.narration as voucher_narration, l.line_no, a.account_code, a.account_name, a.account_type,
       l.debit, l.credit, s.supplier_name, i.item_code, l.narration
  from erp_gl_vouchers v
  join erp_gl_lines l on l.voucher_id = v.voucher_id
  join erp_gl_accounts a on a.account_id = l.account_id
  left join erp_suppliers s on s.supplier_id = l.supplier_id
  left join erp_items i on i.item_id = l.item_id
 where v.status = 'POSTED';

create or replace view erp_trial_balance_v as
select a.company_id, a.account_id, a.account_code, a.account_name, a.account_type,
       nvl(sum(l.debit), 0) as debit, nvl(sum(l.credit), 0) as credit,
       nvl(sum(l.debit), 0) - nvl(sum(l.credit), 0) as balance
  from erp_gl_accounts a
  left join (select gl.account_id, gl.debit, gl.credit
               from erp_gl_lines gl join erp_gl_vouchers v on v.voucher_id = gl.voucher_id
              where v.status = 'POSTED') l on l.account_id = a.account_id
 where a.is_postable = 'Y'
 group by a.company_id, a.account_id, a.account_code, a.account_name, a.account_type;

-- Dashboard KPIs, one row per company
create or replace view pur_dashboard_v as
select c.company_id, c.company_name,
       (select count(*) from pur_pr_headers x where x.company_id = c.company_id and x.status = 'SUBMITTED') as prs_pending_approval,
       (select count(*) from pur_pr_headers x where x.company_id = c.company_id and x.status = 'APPROVED') as prs_open,
       (select count(*) from pur_po_headers x where x.company_id = c.company_id and x.status = 'SUBMITTED') as pos_pending_approval,
       (select count(*) from pur_po_headers x where x.company_id = c.company_id and x.status in ('APPROVED','PARTIAL')) as pos_open,
       (select nvl(sum(pending_value_base), 0) from pur_po_status_v x
         where x.company_id = c.company_id and x.po_status in ('APPROVED','PARTIAL')) as po_outstanding_value,
       (select count(*) from pur_po_status_v x where x.company_id = c.company_id and x.is_overdue = 'Y') as po_lines_overdue,
       (select count(*) from pur_igp_headers x where x.company_id = c.company_id and x.status = 'POSTED'
           and exists (select 1 from pur_igp_lines y where y.igp_id = x.igp_id and y.inspected_qty < y.qty)) as igps_awaiting_qc,
       (select nvl(sum(uninvoiced_value), 0) from pur_grni_v x where x.company_id = c.company_id) as grni_value,
       (select nvl(sum(balance), 0) from pur_inv_outstanding_v x where x.company_id = c.company_id) as payables,
       (select nvl(sum(balance), 0) from pur_inv_outstanding_v x
         where x.company_id = c.company_id and x.overdue_days > 0) as payables_overdue,
       (select nvl(sum(net_payable), 0) from pur_inv_headers x
         where x.company_id = c.company_id and x.status = 'POSTED' and x.inv_date >= trunc(sysdate, 'MM')) as purchases_mtd,
       (select nvl(sum(stock_value), 0) from erp_item_stock x where x.company_id = c.company_id) as stock_value,
       (select count(*) from erp_approval_requests x where x.company_id = c.company_id and x.status = 'PENDING') as approvals_pending
  from erp_companies c;

-- Monthly purchases by supplier (charts)
create or replace view pur_monthly_purchases_v as
select company_id, trunc(doc_date, 'MM') as month, supplier_id, supplier_name, sum(net_amount) as net_amount
  from pur_purchase_register_v
 group by company_id, trunc(doc_date, 'MM'), supplier_id, supplier_name;

-- Audit trail with readable change lines
create or replace view erp_audit_trail_v as
select audit_id, table_name, pk_value,
       case action when 'I' then 'Insert' when 'U' then 'Update' else 'Delete' end as action,
       changed_by, changed_at, old_values, new_values
  from erp_audit_log;
