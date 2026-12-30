-- =============================================================================
-- Purchase ERP - 13: dashboard, approval inbox, company switch, requisitions
-- =============================================================================

-- 1 Dashboard ---------------------------------------------------------------
declare
  r number;
begin
  gen.start_app;
  gen.page(1, 'Dashboard', 'ERP User',
           p_help => 'Key figures for the current company. Click a tile to open the matching list or report.');
  r := gen.region(1, 'Key Figures', 10, 'NATIVE_DYNAMIC_CONTENT',
                  p_source => 'return erp_app.dashboard_html(:G_COMPANY_ID);', p_language => 'PLSQL',
                  p_options => '#DEFAULT#:t-Region--removeHeader js-removeLandmark:t-Region--noUI');
  gen.chart(1, 'Purchases by Month (last 12 months)', 20, 'bar',
    'select to_char(month, ''YYYY-MM'') label, sum(net_amount) value' || chr(10) ||
    '  from pur_monthly_purchases_v' || chr(10) ||
    ' where company_id = :G_COMPANY_ID and month >= add_months(trunc(sysdate, ''MM''), -11)' || chr(10) ||
    ' group by month order by month',
    'LABEL', 'VALUE', 'Net purchases', 7, true);
  gen.chart(1, 'Top Suppliers (this year)', 30, 'donut',
    'select supplier_name label, sum(net_amount) value' || chr(10) ||
    '  from pur_monthly_purchases_v' || chr(10) ||
    ' where company_id = :G_COMPANY_ID and month >= trunc(sysdate, ''YYYY'')' || chr(10) ||
    ' group by supplier_name order by 2 desc fetch first 8 rows only',
    'LABEL', 'VALUE', 'Net purchases', 5, false);
  r := gen.ir(1, 'Waiting for My Approval',
    'select doc_type, doc_id, doc_name,' || chr(10) ||
    '       ''<a href="'' || erp_app.doc_url(doc_type, doc_id) || ''">'' || apex_escape.html(doc_no) || ''</a>'' document,' || chr(10) ||
    '       doc_amount, current_level, pending_role, submitted_by, submitted_at' || chr(10) ||
    '  from erp_approval_inbox_v' || chr(10) ||
    ' where company_id = :G_COMPANY_ID and can_act = ''Y''',
    40, p_search => false, p_html_cols => 'DOCUMENT', p_sort => 'SUBMITTED_AT', p_sort_dir => 'ASC',
    p_labels => 'DOC_NAME=Document Type;CURRENT_LEVEL=Level', p_rows => 10, p_icon => 'fa-check-square-o');
  r := gen.ir(1, 'Overdue Purchase Order Lines',
    'select po_id, po_no, supplier_name, item_code, item_name, delivery_date, pending_qty, pending_value_base' || chr(10) ||
    '  from pur_po_status_v' || chr(10) ||
    ' where company_id = :G_COMPANY_ID and is_overdue = ''Y''',
    50, p_link_page => 17, p_link_items => 'P17_PO_ID', p_link_cols => 'PO_ID', p_search => false,
    p_sort => 'DELIVERY_DATE', p_sort_dir => 'ASC', p_labels => 'PENDING_VALUE_BASE=Pending Value', p_rows => 10,
    p_sum => 'PENDING_VALUE_BASE', p_icon => 'fa-exclamation-triangle');
  gen.finish_app;
end;
/

-- 2 Approval Inbox ------------------------------------------------------------
declare
  r number;
begin
  gen.start_app;
  gen.page(2, 'Approval Inbox', 'ERP User',
           p_help => 'Documents waiting for approval in the current company. "Can Act" shows the ones your roles let you approve. Open a document to approve or reject it.');
  r := gen.ir(2, 'Pending Approvals',
    'select doc_type, doc_id, doc_name,' || chr(10) ||
    '       ''<a href="'' || erp_app.doc_url(doc_type, doc_id) || ''">'' || apex_escape.html(doc_no) || ''</a>'' document,' || chr(10) ||
    '       doc_amount, current_level, pending_role, submitted_by, submitted_at,' || chr(10) ||
    '       case can_act when ''Y'' then ''Yes'' else ''No'' end can_act' || chr(10) ||
    '  from erp_approval_inbox_v' || chr(10) ||
    ' where company_id = :G_COMPANY_ID',
    10, p_html_cols => 'DOCUMENT', p_sort => 'SUBMITTED_AT', p_sort_dir => 'ASC',
    p_labels => 'DOC_NAME=Document Type;CURRENT_LEVEL=Level;CAN_ACT=I Can Act');
  r := gen.ir(2, 'Approval History',
    'select doc_type, doc_id,' || chr(10) ||
    '       ''<a href="'' || erp_app.doc_url(doc_type, doc_id) || ''">'' || apex_escape.html(doc_no) || ''</a>'' document,' || chr(10) ||
    '       doc_amount, request_status, level_no, action, action_by, action_at, remarks' || chr(10) ||
    '  from erp_approval_history_v' || chr(10) ||
    ' where company_id = :G_COMPANY_ID',
    20, p_html_cols => 'DOCUMENT', p_sort => 'ACTION_AT', p_show => 'DOC_TYPE,DOCUMENT,DOC_AMOUNT,REQUEST_STATUS,LEVEL_NO,ACTION,ACTION_BY,ACTION_AT,REMARKS');
  gen.finish_app;
end;
/

-- 3 Switch Company -------------------------------------------------------------
declare
  r number;
begin
  gen.start_app;
  gen.page(3, 'Switch Company', 'ERP User',
           p_help => 'Choose the company and branch you work in. Only companies where you hold a role are listed.');
  r := gen.region(3, 'Working Company and Branch', 10, p_icon => 'fa-exchange');
  gen.item(3, r, 'P3_CURRENT', 'Current', 'NATIVE_DISPLAY_ONLY', 10, p_span => 12, p_new_line => true,
           p_default => 'v(''G_COMPANY_NAME'') || '' / '' || v(''G_BRANCH_NAME'')');
  gen.item(3, r, 'P3_COMPANY_ID', 'Company', 'NATIVE_SELECT_LIST', 20,
           p_lov => 'select c.company_code || '' - '' || c.company_name d, c.company_id r from erp_companies c' || chr(10) ||
                    ' where erp_app.has_access_yn(c.company_id) = ''Y'' order by 1',
           p_required => true, p_span => 6, p_new_line => true, p_default => 'v(''G_COMPANY_ID'')');
  gen.item(3, r, 'P3_BRANCH_ID', 'Branch', 'NATIVE_SELECT_LIST', 30,
           p_lov => 'select branch_code || '' - '' || branch_name d, branch_id r from erp_branches' || chr(10) ||
                    ' where company_id = :P3_COMPANY_ID and is_active = ''Y'' order by 1',
           p_required => true, p_span => 6, p_cascade => 'P3_COMPANY_ID', p_default => 'v(''G_BRANCH_ID'')');
  gen.button(3, r, 'SWITCH', 'Switch', 10, p_hot => true, p_icon => 'fa-exchange');
  gen.process(3, 'Switch context', 'erp_app.switch_context(:P3_COMPANY_ID, :P3_BRANCH_ID);', 10,
              p_button => 'SWITCH', p_success => 'You are now working in the selected company and branch.');
  gen.branch(3, 'f?p=&APP_ID.:1:&APP_SESSION.::&DEBUG.:::', 10);
  gen.finish_app;
end;
/

-- 10 Purchase Requisitions (list) --------------------------------------------------
declare
  r number;
begin
  gen.start_app;
  gen.page(10, 'Purchase Requisitions', 'ERP User',
           p_help => 'All purchase requisitions of the current company. Click New Requisition to raise one, or the edit icon to open one.');
  gen.kpi_strip(10, 'PR');
  r := gen.ir(10, 'Purchase Requisitions',
    'select h.pr_id, h.pr_no, h.pr_date, d.dept_name department, h.requested_by, h.required_date,' || chr(10) ||
    '       h.priority, h.est_total, h.status, h.approved_by, h.created_by' || chr(10) ||
    '  from pur_pr_headers h left join erp_departments d on d.dept_id = h.dept_id' || chr(10) ||
    ' where h.company_id = :G_COMPANY_ID',
    10, p_link_page => 11, p_link_items => 'P11_PR_ID', p_link_cols => 'PR_ID', p_sort => 'PR_NO',
    p_labels => 'PR_NO=PR No.;PR_DATE=Date;EST_TOTAL=Estimated Total', p_icon => 'fa-file-text-o',
    p_sum => 'EST_TOTAL');
  gen.button(10, r, 'CREATE', 'New Requisition', 10, p_hot => true, p_icon => 'fa-plus',
             p_url => 'f?p=&APP_ID.:11:&APP_SESSION.::&DEBUG.:RP,11::', p_position => 'RIGHT_OF_IR_SEARCH_BAR');
  gen.finish_app;
end;
/

-- 11 Purchase Requisition (document) ----------------------------------------------
declare
  r  number;
  a  number;
  c_edit constant varchar2(200) := 'nvl(:P11_STATUS, ''DRAFT'') in (''DRAFT'', ''REJECTED'')';
  c_ro   constant varchar2(200) := 'nvl(:P11_STATUS, ''DRAFT'') not in (''DRAFT'', ''REJECTED'')';
  c_act  constant varchar2(200) := ':P11_STATUS = ''SUBMITTED'' and erp_approval.can_act_yn(''PR'', :P11_PR_ID) = ''Y''';
begin
  gen.start_app;
  gen.page(11, 'Purchase Requisition', 'ERP User', p_parent => 10,
           p_help => 'Enter the header, click Save, then add the items in the grid and Save again. Submit for Approval sends the requisition to the approvers set for PR documents. Draft and rejected requisitions can be changed.');

  gen.doc_banner(11, 'PR', 'P11_PR_ID');
  gen.reset_cols;
  gen.section('Requisition Details', 'fa-file-text-o', 8);
  gen.c('PR_NO', 'PR No.', 'R');
  gen.c('PR_DATE', 'Date');
  gen.c('STATUS', 'Status', 'R');
  gen.c('DEPT_ID', 'Department');
  gen.c('REQUESTED_BY', 'Requested By', p_default => 'v(''APP_USER'')');
  gen.c('REQUIRED_DATE', 'Required By');
  gen.c('PRIORITY', 'Priority');
  gen.c('APPROVED_BY', 'Approved By', 'R');
  gen.section('Estimate', 'fa-calculator', 4, 'TOTALS');
  gen.c('EST_TOTAL', 'Estimated Total', 'R');
  gen.section('Purpose / Justification', 'fa-align-left', 12, 'OPEN');
  gen.c('PURPOSE', 'Purpose / Justification');
  r := gen.form(11, 'Requisition', 'PUR_PR_HEADERS', 'PR_ID', 10, 'DRAFT,REJECTED', 'SAVE,SUBMIT_DOC', 'fa-file-text-o');

  a := gen.action_bar(11);
  gen.item(11, a, 'P11_ACTION_REMARKS', 'Remarks (approval / rejection / cancellation reason)', 'NATIVE_TEXTAREA', 10,
           p_span => 12, p_new_line => true, p_height => 2);
  gen.button(11, a, 'BACK', 'Back to List', 10, p_url => 'f?p=&APP_ID.:10:&APP_SESSION.::&DEBUG.:::', p_position => 'PREVIOUS', p_icon => 'fa-chevron-left');
  gen.button(11, a, 'SAVE', 'Save', 20, p_hot => true, p_cond => c_edit, p_icon => 'fa-save');
  gen.button(11, a, 'SUBMIT_DOC', 'Submit for Approval', 30, p_cond => ':P11_PR_ID is not null and ' || c_edit, p_icon => 'fa-send');
  gen.button(11, a, 'APPROVE', 'Approve', 40, p_hot => true, p_cond => c_act, p_icon => 'fa-check');
  gen.button(11, a, 'REJECT', 'Reject', 50, p_danger => true, p_cond => c_act, p_icon => 'fa-times');
  gen.button(11, a, 'CANCEL_DOC', 'Cancel Requisition', 60, p_danger => true,
             p_cond => ':P11_STATUS in (''DRAFT'', ''SUBMITTED'', ''APPROVED'', ''REJECTED'')',
             p_confirm => 'Cancel this requisition?');

  gen.reset_cols;
  gen.c('LINE_NO', '#', 'R');
  gen.c('ITEM_ID', 'Item');
  gen.c('DESCRIPTION', 'Description');
  gen.c('UOM_CODE', 'UOM', p_required => false);
  gen.c('QTY', 'Quantity');
  gen.c('EST_RATE', 'Est. Rate', p_required => false);
  gen.c('EST_AMOUNT', 'Est. Amount', 'R');
  gen.c('REQUIRED_DATE', 'Required By');
  gen.c('ORDERED_QTY', 'Ordered', 'R');
  gen.c('LINE_STATUS', 'Line Status', 'R');
  r := gen.ig(11, 'Items', 'PUR_PR_LINES', 'PR_LINE_ID',
    'select pr_line_id, line_no, item_id, description, uom_code, qty, est_rate, est_amount,' || chr(10) ||
    '       required_date, ordered_qty, line_status' || chr(10) ||
    '  from pur_pr_lines where pr_id = :P11_PR_ID order by line_no',
    20, 'PR_ID', 'P11_PR_ID', 'i:u:d', c_ro, 'pur_pr.recalc(:P11_PR_ID);',
    p_cond => ':P11_PR_ID is not null', p_add_label => 'Add Item', p_icon => 'fa-list');

  r := gen.ir(11, 'Approval History',
    'select level_no, action, action_by, action_at, remarks from erp_approval_history_v' || chr(10) ||
    ' where doc_type = ''PR'' and doc_id = :P11_PR_ID',
    40, p_cond => ':P11_PR_ID is not null', p_search => false, p_sort => 'ACTION_AT', p_sort_dir => 'ASC',
    p_items_submit => 'P11_PR_ID', p_rows => 10, p_icon => 'fa-history', p_collapse => 'E');

  gen.process(11, 'Submit', 'pur_pr.submit(:P11_PR_ID);', 30, p_button => 'SUBMIT_DOC', p_success => 'Requisition submitted.');
  gen.process(11, 'Approve', 'pur_pr.approve(:P11_PR_ID, :P11_ACTION_REMARKS);', 30, p_button => 'APPROVE', p_success => 'Requisition approved.');
  gen.process(11, 'Reject', 'pur_pr.reject(:P11_PR_ID, :P11_ACTION_REMARKS);', 30, p_button => 'REJECT', p_success => 'Requisition rejected.');
  gen.process(11, 'Cancel', 'pur_pr.cancel(:P11_PR_ID, :P11_ACTION_REMARKS);', 30, p_button => 'CANCEL_DOC', p_success => 'Requisition cancelled.');
  gen.branch(11, 'f?p=&APP_ID.:11:&APP_SESSION.::&DEBUG.:RP,11:P11_PR_ID:&P11_PR_ID.', 100);
  gen.finish_app;
end;
/
