-- =============================================================================
-- Sales module - 11: approvals and views
--   PKG_SALES_APPROVAL  approve / reject through the existing ERP_APPROVAL,
--                       adding the branch check it does not make
--   SM_SALES_ORDER_APPROVAL, SM_SALES_AUDIT_LOG   views over existing tables
--   SM_STOCK_AVAILABILITY_V                       on hand, reserved, free
-- A quotation needs SQ. An order needs SO, plus SDISC when a discount is
-- outside policy and SCRED when the credit limit is exceeded.
-- =============================================================================
create or replace package pkg_sales_approval as
  -- p_doc_type is the document (SQ or SO); approves every pending request of
  -- the document that the current user may decide
  procedure approve (p_doc_type in varchar2, p_doc_id in number, p_remarks in varchar2 default null);
  procedure reject (p_doc_type in varchar2, p_doc_id in number, p_remarks in varchar2);
  function  can_act_yn (p_doc_type in varchar2, p_doc_id in number) return varchar2;
  -- "Sales Manager (order), Finance Manager (credit limit)", null when nothing is pending
  function  pending_text (p_doc_type in varchar2, p_doc_id in number) return varchar2;
end pkg_sales_approval;
/

create or replace package body pkg_sales_approval as
  -- the requests of the document that the current user may decide
  function actionable (p_doc_type in varchar2, p_doc_id in number) return sys.odcivarchar2list is
    l_out    sys.odcivarchar2list := sys.odcivarchar2list();
    l_company number;
    l_branch  number;
  begin
    if p_doc_type = 'SQ' then
      select max(company_id), max(branch_id) into l_company, l_branch
        from sm_sales_quotation_mast where quotation_id = p_doc_id;
    elsif p_doc_type = 'SO' then
      select max(company_id), max(branch_id) into l_company, l_branch
        from sm_sales_order_mast where order_id = p_doc_id;
    end if;
    for r in (select q.doc_type, q.submitted_by, l.role_code
                from erp_approval_requests q
                join erp_approval_levels l
                  on l.company_id = q.company_id and l.doc_type = q.doc_type and l.level_no = q.current_level
               where q.doc_id = p_doc_id and q.status = 'PENDING' and q.company_id = l_company
                 and ((p_doc_type = 'SQ' and q.doc_type = 'SQ')
                      or (p_doc_type = 'SO' and q.doc_type in ('SO', 'SDISC', 'SCRED')))
               order by q.request_id) loop
      if erp_sec.has_role(r.role_code, l_company, l_branch)
         and (upper(r.submitted_by) <> erp_util.app_user or erp_sec.has_role('ERP_ADMIN', l_company, l_branch)) then
        l_out.extend;
        l_out(l_out.count) := r.doc_type;
      end if;
    end loop;
    return l_out;
  end actionable;

  function pending_text (p_doc_type in varchar2, p_doc_id in number) return varchar2 is
    l_text varchar2(1000);
  begin
    select listagg(r.role_name || case q.doc_type when 'SO' then ' (order)' when 'SDISC' then ' (discount)'
                                                  when 'SCRED' then ' (credit limit)' end, ', ')
             within group (order by q.request_id)
      into l_text
      from erp_approval_requests q
      join erp_approval_levels l
        on l.company_id = q.company_id and l.doc_type = q.doc_type and l.level_no = q.current_level
      join erp_roles r on r.role_code = l.role_code
     where q.doc_id = p_doc_id and q.status = 'PENDING'
       and ((p_doc_type = 'SQ' and q.doc_type = 'SQ')
            or (p_doc_type = 'SO' and q.doc_type in ('SO', 'SDISC', 'SCRED')));
    return l_text;
  end pending_text;

  function can_act_yn (p_doc_type in varchar2, p_doc_id in number) return varchar2 is
  begin
    return case when p_doc_id is not null and actionable(p_doc_type, p_doc_id).count > 0 then 'Y' else 'N' end;
  end can_act_yn;

  procedure lock_submitted (p_doc_type in varchar2, p_doc_id in number) is
    l_status varchar2(20);
  begin
    erp_util.assert(p_doc_type in ('SQ', 'SO'), 'Unknown sales document type ' || p_doc_type || '.');
    if p_doc_type = 'SQ' then
      select status into l_status from sm_sales_quotation_mast where quotation_id = p_doc_id for update;
    else
      select status into l_status from sm_sales_order_mast where order_id = p_doc_id for update;
    end if;
    erp_util.assert(l_status = 'SUBMITTED', 'This document is not waiting for approval.');
  end lock_submitted;

  procedure require_actionable (p_doc_type in varchar2, p_doc_id in number, p_list in sys.odcivarchar2list) is
  begin
    if p_list.count = 0 then
      erp_util.err('You cannot decide this document. It is waiting for ' || pending_text(p_doc_type, p_doc_id)
                   || ' of its branch, and you cannot approve your own submission.');
    end if;
  end require_actionable;

  procedure approve (p_doc_type in varchar2, p_doc_id in number, p_remarks in varchar2 default null) is
    l_list  sys.odcivarchar2list;
    l_res   varchar2(10);
    l_dummy varchar2(4000);
  begin
    lock_submitted(p_doc_type, p_doc_id);
    l_list := actionable(p_doc_type, p_doc_id);
    require_actionable(p_doc_type, p_doc_id, l_list);
    erp_util.api_begin;
    for i in 1 .. l_list.count loop
      l_res := erp_approval.act(l_list(i), p_doc_id, 'APPROVE', p_remarks);
    end loop;
    if pending_text(p_doc_type, p_doc_id) is null then
      if p_doc_type = 'SQ' then
        pkg_sales_quotation.finalize(p_doc_id, 'APPROVED');
      else
        l_dummy := pkg_sales_order.finalize(p_doc_id);
      end if;
    end if;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end approve;

  procedure reject (p_doc_type in varchar2, p_doc_id in number, p_remarks in varchar2) is
    l_list sys.odcivarchar2list;
    l_res  varchar2(10);
  begin
    lock_submitted(p_doc_type, p_doc_id);
    l_list := actionable(p_doc_type, p_doc_id);
    require_actionable(p_doc_type, p_doc_id, l_list);
    erp_util.api_begin;
    l_res := erp_approval.act(l_list(1), p_doc_id, 'REJECT', p_remarks);
    -- one rejection ends the whole request
    for t in (select doc_type from erp_approval_requests
               where doc_id = p_doc_id and status = 'PENDING'
                 and ((p_doc_type = 'SQ' and doc_type = 'SQ')
                      or (p_doc_type = 'SO' and doc_type in ('SO', 'SDISC', 'SCRED')))) loop
      erp_approval.cancel(t.doc_type, p_doc_id, 'Rejected: ' || p_remarks);
    end loop;
    if p_doc_type = 'SQ' then
      pkg_sales_quotation.finalize(p_doc_id, 'REJECTED');
    else
      pkg_sales_order.set_rejected(p_doc_id);
    end if;
    erp_util.api_end;
  exception
    when others then erp_util.api_reset; raise;
  end reject;
end pkg_sales_approval;
/

create or replace view sm_sales_order_approval as
select r.company_id, r.doc_id as order_id, r.doc_no as order_no, r.doc_type as approval_type, t.doc_name,
       r.doc_amount, r.status as request_status, r.submitted_by, r.submitted_at,
       a.action_id, a.level_no, a.action, a.action_by, a.action_at, a.remarks
  from erp_approval_requests r
  join erp_approval_actions a on a.request_id = r.request_id
  join erp_doc_types t on t.doc_type = r.doc_type
 where r.doc_type in ('SO', 'SDISC', 'SCRED')
/

create or replace view sm_sales_audit_log as
select * from erp_audit_log where table_name like 'SM\_%' escape '\'
/

create or replace view sm_stock_availability_v as
select s.company_id, w.branch_id, s.warehouse_id, w.wh_code, w.wh_name, s.item_id, i.item_code, i.item_name,
       i.uom_code, s.qty_on_hand, nvl(r.reserved_qty, 0) as reserved_qty,
       s.qty_on_hand - nvl(r.reserved_qty, 0) as available_qty
  from erp_item_stock s
  join erp_warehouses w on w.warehouse_id = s.warehouse_id
  join erp_items i on i.item_id = s.item_id
  left join (select warehouse_id, item_id, sum(reserved_qty - consumed_qty - released_qty) as reserved_qty
               from sm_stock_reservation
              group by warehouse_id, item_id) r
    on r.warehouse_id = s.warehouse_id and r.item_id = s.item_id
/
