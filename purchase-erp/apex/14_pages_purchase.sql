-- =============================================================================
-- Purchase ERP - 14: purchase cycle pages (list + document page per step)
--   12/13 Quotations   14/15 Comparison (QCS)   16/17 Purchase Orders
--   18/19 Gate Passes  20/21 Inspections (IRN)  22/23 GRN
--   24/25 Invoices     26/27 Payments           28/29 Returns
-- Each document page: header form, lines grid, workflow buttons calling the
-- PUR_* packages, plus approval / accounting / stock history where it applies.
-- =============================================================================

-- 12 Supplier Quotations (list) ----------------------------------------------------
declare
  r number;
begin
  gen.start_app;
  gen.page(12, 'Supplier Quotations', 'ERP User',
           p_help => 'Pick an approved requisition and a supplier, then click Request Quotation. The quotation copies the requisition items; enter the supplier''s rates on the quotation page.');
  gen.kpi_strip(12, 'QUO');
  r := gen.region(12, 'Request a Quotation', 5, p_icon => 'fa-plus-circle');
  gen.item(12, r, 'P12_PR_ID', 'Approved Requisition', 'NATIVE_SELECT_LIST', 10,
    p_lov => 'select h.pr_no || nvl2(h.purpose, '' - '' || substr(h.purpose, 1, 60), null) d, h.pr_id r' || chr(10) ||
             '  from pur_pr_headers h where h.company_id = :G_COMPANY_ID and h.status = ''APPROVED'' order by h.pr_id desc',
    p_required => true, p_span => 5, p_new_line => true);
  gen.item(12, r, 'P12_SUPPLIER_ID', 'Supplier', 'NATIVE_SELECT_LIST', 20,
    p_lov => 'select supplier_code || '' - '' || supplier_name d, supplier_id r from erp_suppliers' || chr(10) ||
             ' where company_id = :G_COMPANY_ID and is_active = ''Y'' and is_blocked = ''N'' order by 1',
    p_required => true, p_span => 5);
  gen.button(12, r, 'CREATE_QUOTE', 'Request Quotation', 10, p_hot => true, p_icon => 'fa-plus');
  gen.process(12, 'Create quotation', ':G_NEW_ID := pur_quote.create_from_pr(:P12_PR_ID, :P12_SUPPLIER_ID);', 10,
              p_button => 'CREATE_QUOTE', p_success => 'Quotation created.');
  gen.branch(12, 'f?p=&APP_ID.:13:&APP_SESSION.::&DEBUG.:RP,13:P13_QUOTE_ID:&G_NEW_ID.', 10, 'CREATE_QUOTE');
  r := gen.ir(12, 'Supplier Quotations',
    'select q.quote_id, q.quote_no, q.quote_date, s.supplier_name, p.pr_no, q.supplier_ref, q.valid_until,' || chr(10) ||
    '       q.currency_code, q.net_amount, q.status' || chr(10) ||
    '  from pur_quotations q' || chr(10) ||
    '  join erp_suppliers s on s.supplier_id = q.supplier_id' || chr(10) ||
    '  join pur_pr_headers p on p.pr_id = q.pr_id' || chr(10) ||
    ' where q.company_id = :G_COMPANY_ID',
    10, 13, 'P13_QUOTE_ID', 'QUOTE_ID', p_sort => 'QUOTE_NO', p_labels => 'QUOTE_NO=Quotation No.;PR_NO=PR No.;SUPPLIER_REF=Supplier Ref.',
    p_icon => 'fa-envelope-o');
  gen.finish_app;
end;
/

-- 13 Supplier Quotation ------------------------------------------------------------
declare
  r number;
  a number;
  c_edit constant varchar2(200) := 'nvl(:P13_STATUS, ''DRAFT'') = ''DRAFT''';
  c_ro   constant varchar2(200) := 'nvl(:P13_STATUS, ''DRAFT'') <> ''DRAFT''';
  c_tax  constant varchar2(400) := 'select tax_code || '' - '' || tax_name d, tax_id r from erp_taxes where company_id = :G_COMPANY_ID and tax_type = ''INPUT'' order by 1';
begin
  gen.start_app;
  gen.page(13, 'Supplier Quotation', 'ERP User', p_parent => 12,
           p_help => 'Enter the supplier''s rates, discounts and taxes for each item, Save, then Mark as Received. Received quotations take part in the quotation comparison.');
  gen.doc_banner(13, 'QUO', 'P13_QUOTE_ID');
  gen.reset_cols;
  gen.section('Quotation Details', 'fa-envelope-o', 8);
  gen.c('QUOTE_NO', 'Quotation No.', 'R');
  gen.c('QUOTE_DATE', 'Date');
  gen.c('STATUS', 'Status', 'R');
  gen.c('SUPPLIER_ID', 'Supplier', 'R');
  gen.c('PR_ID', 'Requisition', 'R');
  gen.c('SUPPLIER_REF', 'Supplier Ref.');
  gen.section('Quoted Value', 'fa-calculator', 4, 'TOTALS');
  gen.c('NET_AMOUNT', 'Net Amount', 'R');
  gen.section('Commercial Terms', 'fa-handshake-o', 12);
  gen.c('VALID_UNTIL', 'Valid Until');
  gen.c('CURRENCY_CODE', 'Currency');
  gen.c('EXCH_RATE', 'Exchange Rate');
  gen.c('TERM_ID', 'Payment Terms');
  gen.c('DELIVERY_DAYS', 'Delivery (days)');
  gen.section('Notes', 'fa-sticky-note-o', 12, 'OPEN');
  gen.c('REMARKS', 'Remarks');
  r := gen.form(13, 'Quotation', 'PUR_QUOTATIONS', 'QUOTE_ID', 10, 'DRAFT', 'SAVE,MARK_RECEIVED', 'fa-envelope-o');

  a := gen.action_bar(13);
  gen.button(13, a, 'BACK', 'Back to List', 10, p_url => 'f?p=&APP_ID.:12:&APP_SESSION.::&DEBUG.:::', p_position => 'PREVIOUS', p_icon => 'fa-chevron-left');
  gen.button(13, a, 'SAVE', 'Save', 20, p_hot => true, p_cond => ':P13_QUOTE_ID is not null and ' || c_edit, p_icon => 'fa-save');
  gen.button(13, a, 'MARK_RECEIVED', 'Mark as Received', 30, p_cond => ':P13_QUOTE_ID is not null and ' || c_edit, p_icon => 'fa-check');
  gen.button(13, a, 'CANCEL_DOC', 'Cancel Quotation', 40, p_danger => true, p_cond => ':P13_STATUS in (''DRAFT'', ''RECEIVED'')',
             p_confirm => 'Cancel this quotation?');

  gen.reset_cols;
  gen.c('LINE_NO', '#', 'R');
  gen.c('ITEM_ID', 'Item', 'R');
  gen.c('DESCRIPTION', 'Description');
  gen.c('UOM_CODE', 'UOM', 'R');
  gen.c('QTY', 'Quantity');
  gen.c('RATE', 'Rate', p_required => true);
  gen.c('DISCOUNT_PCT', 'Disc. %', p_required => false);
  gen.c('TAX_ID', 'Tax', p_lov => c_tax);
  gen.c('TAX_PCT', 'Tax %', 'R');
  gen.c('NET_AMOUNT', 'Net Amount', 'R');
  gen.c('DELIVERY_DAYS', 'Delivery (days)');
  gen.c('REMARKS', 'Remarks');
  r := gen.ig(13, 'Quoted Items', 'PUR_QUOTATION_LINES', 'QUOTE_LINE_ID',
    'select quote_line_id, line_no, item_id, description, uom_code, qty, rate, discount_pct, tax_id, tax_pct,' || chr(10) ||
    '       net_amount, delivery_days, remarks' || chr(10) ||
    '  from pur_quotation_lines where quote_id = :P13_QUOTE_ID order by line_no',
    20, 'QUOTE_ID', 'P13_QUOTE_ID', 'u:d', c_ro, 'pur_quote.recalc(:P13_QUOTE_ID);',
    p_cond => ':P13_QUOTE_ID is not null', p_icon => 'fa-list');

  gen.process(13, 'Mark received', 'pur_quote.mark_received(:P13_QUOTE_ID);', 30, p_button => 'MARK_RECEIVED', p_success => 'Quotation marked as received.');
  gen.process(13, 'Cancel', 'pur_quote.cancel(:P13_QUOTE_ID);', 30, p_button => 'CANCEL_DOC', p_success => 'Quotation cancelled.');
  gen.branch(13, 'f?p=&APP_ID.:13:&APP_SESSION.::&DEBUG.:RP,13:P13_QUOTE_ID:&P13_QUOTE_ID.', 100);
  gen.finish_app;
end;
/

-- 14 Quotation Comparison (list) -----------------------------------------------------
declare
  r number;
begin
  gen.start_app;
  gen.page(14, 'Quotation Comparisons', 'ERP User',
           p_help => 'A comparison statement (QCS) ranks the received quotations of a requisition and picks the lowest landed cost per item. Review or change the selection on the QCS page, then submit it for approval.');
  gen.kpi_strip(14, 'QCS');
  r := gen.region(14, 'New Comparison Statement', 5, p_icon => 'fa-plus-circle');
  gen.item(14, r, 'P14_PR_ID', 'Requisition with received quotations', 'NATIVE_SELECT_LIST', 10,
    p_lov => 'select h.pr_no || nvl2(h.purpose, '' - '' || substr(h.purpose, 1, 60), null) d, h.pr_id r' || chr(10) ||
             '  from pur_pr_headers h' || chr(10) ||
             ' where h.company_id = :G_COMPANY_ID and h.status = ''APPROVED''' || chr(10) ||
             '   and exists (select 1 from pur_quotations q where q.pr_id = h.pr_id and q.status = ''RECEIVED'')' || chr(10) ||
             ' order by h.pr_id desc',
    p_required => true, p_span => 6, p_new_line => true);
  gen.button(14, r, 'CREATE_QCS', 'Compare Quotations', 10, p_hot => true, p_icon => 'fa-balance-scale');
  gen.process(14, 'Create QCS', ':G_NEW_ID := pur_quote.create_qcs(:P14_PR_ID);', 10,
              p_button => 'CREATE_QCS', p_success => 'Comparison statement created.');
  gen.branch(14, 'f?p=&APP_ID.:15:&APP_SESSION.::&DEBUG.:RP,15:P15_QCS_ID:&G_NEW_ID.', 10, 'CREATE_QCS');
  r := gen.ir(14, 'Comparison Statements',
    'select c.qcs_id, c.qcs_no, c.qcs_date, p.pr_no, c.selected_total, c.status, c.approved_by' || chr(10) ||
    '  from pur_qcs_headers c join pur_pr_headers p on p.pr_id = c.pr_id' || chr(10) ||
    ' where c.company_id = :G_COMPANY_ID',
    10, 15, 'P15_QCS_ID', 'QCS_ID', p_sort => 'QCS_NO', p_labels => 'QCS_NO=QCS No.;PR_NO=PR No.', p_icon => 'fa-balance-scale');
  gen.finish_app;
end;
/

-- 15 Quotation Comparison Statement --------------------------------------------------
declare
  r number;
  a number;
  c_edit constant varchar2(200) := 'nvl(:P15_STATUS, ''DRAFT'') in (''DRAFT'', ''REJECTED'')';
  c_ro   constant varchar2(200) := 'nvl(:P15_STATUS, ''DRAFT'') not in (''DRAFT'', ''REJECTED'')';
  c_act  constant varchar2(200) := ':P15_STATUS = ''SUBMITTED'' and erp_approval.can_act_yn(''QCS'', :P15_QCS_ID) = ''Y''';
begin
  gen.start_app;
  gen.page(15, 'Quotation Comparison Statement', 'ERP User', p_parent => 14,
           p_help => 'The selected supplier per item defaults to the lowest landed cost. Change it in the grid if needed (give a reason), Save, and Submit for Approval. When approved, Create Purchase Orders raises one PO per selected supplier.');
  gen.doc_banner(15, 'QCS', 'P15_QCS_ID');
  gen.reset_cols;
  gen.section('Comparison Details', 'fa-balance-scale', 8);
  gen.c('QCS_NO', 'QCS No.', 'R');
  gen.c('QCS_DATE', 'Date');
  gen.c('STATUS', 'Status', 'R');
  gen.c('PR_ID', 'Requisition', 'R');
  gen.c('APPROVED_BY', 'Approved By', 'R');
  gen.section('Selection', 'fa-calculator', 4, 'TOTALS');
  gen.c('SELECTED_TOTAL', 'Selected Total', 'R');
  gen.section('Notes', 'fa-sticky-note-o', 12, 'OPEN');
  gen.c('REMARKS', 'Remarks');
  r := gen.form(15, 'Comparison Statement', 'PUR_QCS_HEADERS', 'QCS_ID', 10, 'DRAFT,REJECTED', 'SAVE,SUBMIT_DOC', 'fa-balance-scale');

  a := gen.action_bar(15);
  gen.item(15, a, 'P15_ACTION_REMARKS', 'Remarks (approval / rejection reason)', 'NATIVE_TEXTAREA', 10, p_span => 8, p_new_line => true, p_height => 2);
  gen.item(15, a, 'P15_WAREHOUSE_ID', 'Deliver to Warehouse (for the POs)', 'NATIVE_SELECT_LIST', 20,
    p_lov => 'select wh_code || '' - '' || wh_name d, warehouse_id r from erp_warehouses where company_id = :G_COMPANY_ID and is_active = ''Y'' order by 1',
    p_span => 4, p_default => 'erp_app.default_warehouse(v(''G_COMPANY_ID''), v(''G_BRANCH_ID''))');
  gen.button(15, a, 'BACK', 'Back to List', 10, p_url => 'f?p=&APP_ID.:14:&APP_SESSION.::&DEBUG.:::', p_position => 'PREVIOUS', p_icon => 'fa-chevron-left');
  gen.button(15, a, 'SAVE', 'Save', 20, p_hot => true, p_cond => ':P15_QCS_ID is not null and ' || c_edit, p_icon => 'fa-save');
  gen.button(15, a, 'SUBMIT_DOC', 'Submit for Approval', 30, p_cond => ':P15_QCS_ID is not null and ' || c_edit, p_icon => 'fa-send');
  gen.button(15, a, 'APPROVE', 'Approve', 40, p_hot => true, p_cond => c_act, p_icon => 'fa-check');
  gen.button(15, a, 'REJECT', 'Reject', 50, p_danger => true, p_cond => c_act, p_icon => 'fa-times');
  gen.button(15, a, 'CREATE_POS', 'Create Purchase Orders', 60, p_hot => true, p_cond => ':P15_STATUS = ''APPROVED''',
             p_icon => 'fa-shopping-cart', p_confirm => 'Create one purchase order per selected supplier?');

  gen.reset_cols;
  gen.c('LINE_NO', '#', 'R');
  gen.c('ITEM', 'Item', 'R');
  gen.c('QTY', 'Quantity', 'R');
  gen.c('QUOTE_LINE_ID', 'Selected Quotation',
        p_lov => 'select s.supplier_name || '' | '' || q.quote_no || '' | '' || i.item_code || '' @ '' ||' || chr(10) ||
                 '       to_char(ql.rate, ''FM999G999G999G990D00'') || '' '' || q.currency_code d, ql.quote_line_id r' || chr(10) ||
                 '  from pur_quotation_lines ql' || chr(10) ||
                 '  join pur_quotations q on q.quote_id = ql.quote_id' || chr(10) ||
                 '  join erp_suppliers s on s.supplier_id = q.supplier_id' || chr(10) ||
                 '  join erp_items i on i.item_id = ql.item_id' || chr(10) ||
                 ' where q.pr_id = :P15_PR_ID and q.status in (''RECEIVED'', ''SELECTED'') order by 1');
  gen.c('SUPPLIER_ID', 'Supplier', 'R');
  gen.c('SELECTION_REASON', 'Selection Reason');
  r := gen.ig(15, 'Selected Supplier per Item', 'PUR_QCS_LINES', 'QCS_LINE_ID',
    'select l.qcs_line_id, l.line_no, i.item_code || '' - '' || i.item_name item, pl.qty,' || chr(10) ||
    '       l.quote_line_id, l.supplier_id, l.selection_reason' || chr(10) ||
    '  from pur_qcs_lines l' || chr(10) ||
    '  join pur_pr_lines pl on pl.pr_line_id = l.pr_line_id' || chr(10) ||
    '  join erp_items i on i.item_id = pl.item_id' || chr(10) ||
    ' where l.qcs_id = :P15_QCS_ID order by l.line_no',
    20, 'QCS_ID', 'P15_QCS_ID', 'u', c_ro,
    p_dml => 'declare' || chr(10) ||
             '  l_prl  number;' || chr(10) ||
             '  l_supp number;' || chr(10) ||
             'begin' || chr(10) ||
             '  if :APEX$ROW_STATUS = ''U'' then' || chr(10) ||
             '    select pr_line_id into l_prl from pur_qcs_lines where qcs_line_id = :QCS_LINE_ID;' || chr(10) ||
             '    begin' || chr(10) ||
             '      select q.supplier_id into l_supp' || chr(10) ||
             '        from pur_quotation_lines ql join pur_quotations q on q.quote_id = ql.quote_id' || chr(10) ||
             '       where ql.quote_line_id = :QUOTE_LINE_ID and ql.pr_line_id = l_prl;' || chr(10) ||
             '    exception' || chr(10) ||
             '      when no_data_found then' || chr(10) ||
             '        raise_application_error(-20001, ''The selected quotation line is for a different item.'');' || chr(10) ||
             '    end;' || chr(10) ||
             '    update pur_qcs_lines' || chr(10) ||
             '       set quote_line_id = :QUOTE_LINE_ID, supplier_id = l_supp, selection_reason = :SELECTION_REASON' || chr(10) ||
             '     where qcs_line_id = :QCS_LINE_ID;' || chr(10) ||
             '  end if;' || chr(10) ||
             'end;',
    p_cond => ':P15_QCS_ID is not null', p_icon => 'fa-check-square-o');

  r := gen.ir(15, 'Quotation Comparison',
    'select pr_line_no, item_code, item_name, supplier_name, quote_no, currency_code, qty, rate, discount_pct, tax_pct,' || chr(10) ||
    '       base_unit_cost, base_net_amount, delivery_days, price_rank' || chr(10) ||
    '  from pur_quote_compare_v where pr_id = :P15_PR_ID',
    30, p_cond => ':P15_QCS_ID is not null', p_sort => 'PR_LINE_NO', p_sort_dir => 'ASC', p_items_submit => 'P15_PR_ID',
    p_labels => 'PR_LINE_NO=Line;BASE_UNIT_COST=Landed Unit Cost (base);BASE_NET_AMOUNT=Net (base);PRICE_RANK=Rank', p_rows => 50,
    p_icon => 'fa-table', p_collapse => 'E');
  r := gen.ir(15, 'Approval History',
    'select level_no, action, action_by, action_at, remarks from erp_approval_history_v' || chr(10) ||
    ' where doc_type = ''QCS'' and doc_id = :P15_QCS_ID',
    40, p_cond => ':P15_QCS_ID is not null', p_search => false, p_sort => 'ACTION_AT', p_sort_dir => 'ASC',
    p_items_submit => 'P15_QCS_ID', p_rows => 10, p_icon => 'fa-history', p_collapse => 'E');

  gen.process(15, 'Submit', 'pur_quote.submit_qcs(:P15_QCS_ID);', 30, p_button => 'SUBMIT_DOC', p_success => 'Comparison statement submitted.');
  gen.process(15, 'Approve', 'pur_quote.approve_qcs(:P15_QCS_ID, :P15_ACTION_REMARKS);', 30, p_button => 'APPROVE', p_success => 'Comparison statement approved.');
  gen.process(15, 'Reject', 'pur_quote.reject_qcs(:P15_QCS_ID, :P15_ACTION_REMARKS);', 30, p_button => 'REJECT', p_success => 'Comparison statement rejected.');
  gen.process(15, 'Create POs',
    'declare' || chr(10) || '  n number;' || chr(10) || 'begin' || chr(10) ||
    '  n := pur_quote.create_pos(:P15_QCS_ID, :P15_WAREHOUSE_ID);' || chr(10) ||
    '  apex_application.g_print_success_message := n || '' purchase order(s) created as drafts.'';' || chr(10) ||
    'end;', 30, p_button => 'CREATE_POS');
  gen.branch(15, 'f?p=&APP_ID.:16:&APP_SESSION.::&DEBUG.:::', 10, 'CREATE_POS');
  gen.branch(15, 'f?p=&APP_ID.:15:&APP_SESSION.::&DEBUG.:RP,15:P15_QCS_ID:&P15_QCS_ID.', 100);
  gen.finish_app;
end;
/

-- 16 Purchase Orders (list) -------------------------------------------------------------
declare
  r number;
begin
  gen.start_app;
  gen.page(16, 'Purchase Orders', 'ERP User',
           p_help => 'Create a PO from an approved requisition (pick requisition, supplier and warehouse), raise a manual PO with New Purchase Order, or let an approved comparison statement create them.');
  gen.kpi_strip(16, 'PO');
  r := gen.region(16, 'Create PO from Requisition', 5, p_icon => 'fa-plus-circle');
  gen.item(16, r, 'P16_PR_ID', 'Approved Requisition', 'NATIVE_SELECT_LIST', 10,
    p_lov => 'select h.pr_no || nvl2(h.purpose, '' - '' || substr(h.purpose, 1, 50), null) d, h.pr_id r' || chr(10) ||
             '  from pur_pr_headers h' || chr(10) ||
             ' where h.company_id = :G_COMPANY_ID and h.status = ''APPROVED''' || chr(10) ||
             '   and exists (select 1 from pur_pr_lines l where l.pr_id = h.pr_id and l.line_status in (''OPEN'', ''PARTIAL''))' || chr(10) ||
             ' order by h.pr_id desc',
    p_required => true, p_span => 4, p_new_line => true);
  gen.item(16, r, 'P16_SUPPLIER_ID', 'Supplier', 'NATIVE_SELECT_LIST', 20,
    p_lov => 'select supplier_code || '' - '' || supplier_name d, supplier_id r from erp_suppliers' || chr(10) ||
             ' where company_id = :G_COMPANY_ID and is_active = ''Y'' and is_blocked = ''N'' order by 1',
    p_required => true, p_span => 4);
  gen.item(16, r, 'P16_WAREHOUSE_ID', 'Deliver to Warehouse', 'NATIVE_SELECT_LIST', 30,
    p_lov => 'select wh_code || '' - '' || wh_name d, warehouse_id r from erp_warehouses where company_id = :G_COMPANY_ID and is_active = ''Y'' order by 1',
    p_required => true, p_span => 4, p_default => 'erp_app.default_warehouse(v(''G_COMPANY_ID''), v(''G_BRANCH_ID''))');
  gen.button(16, r, 'CREATE_FROM_PR', 'Create Purchase Order', 10, p_hot => true, p_icon => 'fa-plus');
  gen.process(16, 'Create PO', ':G_NEW_ID := pur_po.create_from_pr(:P16_PR_ID, :P16_SUPPLIER_ID, :P16_WAREHOUSE_ID);', 10,
              p_button => 'CREATE_FROM_PR', p_success => 'Purchase order created.');
  gen.branch(16, 'f?p=&APP_ID.:17:&APP_SESSION.::&DEBUG.:RP,17:P17_PO_ID:&G_NEW_ID.', 10, 'CREATE_FROM_PR');
  r := gen.ir(16, 'Purchase Orders',
    'select h.po_id, h.po_no, h.po_date, s.supplier_name, p.pr_no, h.delivery_date, h.currency_code,' || chr(10) ||
    '       h.net_amount, h.status, h.approved_by' || chr(10) ||
    '  from pur_po_headers h' || chr(10) ||
    '  join erp_suppliers s on s.supplier_id = h.supplier_id' || chr(10) ||
    '  left join pur_pr_headers p on p.pr_id = h.pr_id' || chr(10) ||
    ' where h.company_id = :G_COMPANY_ID',
    10, 17, 'P17_PO_ID', 'PO_ID', p_sort => 'PO_NO', p_labels => 'PO_NO=PO No.;PR_NO=PR No.;CURRENCY_CODE=Currency', p_icon => 'fa-shopping-cart');
  gen.button(16, r, 'CREATE', 'New Purchase Order', 10, p_icon => 'fa-plus',
             p_url => 'f?p=&APP_ID.:17:&APP_SESSION.::&DEBUG.:RP,17::', p_position => 'RIGHT_OF_IR_SEARCH_BAR');
  gen.finish_app;
end;
/

-- 17 Purchase Order --------------------------------------------------------------------
declare
  r number;
  a number;
  c_edit constant varchar2(200) := 'nvl(:P17_STATUS, ''DRAFT'') in (''DRAFT'', ''REJECTED'')';
  c_ro   constant varchar2(200) := 'nvl(:P17_STATUS, ''DRAFT'') not in (''DRAFT'', ''REJECTED'')';
  c_act  constant varchar2(200) := ':P17_STATUS = ''SUBMITTED'' and erp_approval.can_act_yn(''PO'', :P17_PO_ID) = ''Y''';
  c_tax  constant varchar2(400) := 'select tax_code || '' - '' || tax_name d, tax_id r from erp_taxes where company_id = :G_COMPANY_ID and tax_type = ''INPUT'' order by 1';
begin
  gen.start_app;
  gen.page(17, 'Purchase Order', 'ERP User', p_parent => 16,
           p_help => 'Save the header, then add or adjust the items. Submit for Approval routes the PO through the approval levels (a second level applies from the amount set in Approval Levels). Once approved, Create Gate Pass records the material arriving at the gate.');
  gen.doc_banner(17, 'PO', 'P17_PO_ID');
  gen.reset_cols;
  gen.section('Order Details', 'fa-shopping-cart', 8);
  gen.c('PO_NO', 'PO No.', 'R');
  gen.c('PO_DATE', 'PO Date');
  gen.c('STATUS', 'Status', 'R');
  gen.c('SUPPLIER_ID', 'Supplier',
        p_lov => 'select supplier_code || '' - '' || supplier_name d, supplier_id r from erp_suppliers where company_id = :G_COMPANY_ID order by 1');
  gen.c('PR_ID', 'Requisition', 'R');
  gen.c('SUPPLIER_REF', 'Supplier Ref.');
  gen.c('APPROVED_BY', 'Approved By', 'R');
  gen.section('Order Value', 'fa-calculator', 4, 'TOTALS');
  gen.c('GROSS_AMOUNT', 'Gross', 'R', p_width => 3);
  gen.c('DISCOUNT_AMOUNT', 'Discount', 'R', p_width => 3);
  gen.c('TAX_AMOUNT', 'Tax', 'R', p_width => 3);
  gen.c('NET_AMOUNT', 'Net Amount', 'R', p_width => 3);
  gen.section('Commercial Terms and Delivery', 'fa-truck', 12);
  gen.c('CURRENCY_CODE', 'Currency', p_default => 'erp_util.base_currency(v(''G_COMPANY_ID''))');
  gen.c('EXCH_RATE', 'Exchange Rate');
  gen.c('TERM_ID', 'Payment Terms');
  gen.c('DELIVERY_DATE', 'Delivery Date');
  gen.c('WAREHOUSE_ID', 'Deliver to Warehouse', p_default => 'erp_app.default_warehouse(v(''G_COMPANY_ID''), v(''G_BRANCH_ID''))');
  gen.c('DELIVERY_TERMS', 'Delivery Terms');
  gen.section('Notes', 'fa-sticky-note-o', 12, 'OPEN');
  gen.c('REMARKS', 'Remarks');
  gen.c('CLOSED_REASON', 'Closing Reason', 'R', p_width => 12);
  r := gen.form(17, 'Purchase Order', 'PUR_PO_HEADERS', 'PO_ID', 10, 'DRAFT,REJECTED', 'SAVE,SUBMIT_DOC', 'fa-shopping-cart');

  a := gen.action_bar(17);
  gen.item(17, a, 'P17_ACTION_REMARKS', 'Remarks (approval / rejection / cancellation / short-close reason)', 'NATIVE_TEXTAREA', 10,
           p_span => 12, p_new_line => true, p_height => 2);
  gen.button(17, a, 'BACK', 'Back to List', 10, p_url => 'f?p=&APP_ID.:16:&APP_SESSION.::&DEBUG.:::', p_position => 'PREVIOUS', p_icon => 'fa-chevron-left');
  gen.button(17, a, 'SAVE', 'Save', 20, p_hot => true, p_cond => c_edit, p_icon => 'fa-save');
  gen.button(17, a, 'SUBMIT_DOC', 'Submit for Approval', 30, p_cond => ':P17_PO_ID is not null and ' || c_edit, p_icon => 'fa-send');
  gen.button(17, a, 'APPROVE', 'Approve', 40, p_hot => true, p_cond => c_act, p_icon => 'fa-check');
  gen.button(17, a, 'REJECT', 'Reject', 50, p_danger => true, p_cond => c_act, p_icon => 'fa-times');
  gen.button(17, a, 'CREATE_IGP', 'Create Gate Pass', 60, p_hot => true, p_cond => ':P17_STATUS in (''APPROVED'', ''PARTIAL'')', p_icon => 'fa-truck');
  gen.button(17, a, 'SHORT_CLOSE', 'Short Close', 70, p_cond => ':P17_STATUS in (''APPROVED'', ''PARTIAL'')',
             p_confirm => 'Close this PO for the quantities not received? Enter the reason in Remarks first.');
  gen.button(17, a, 'CANCEL_DOC', 'Cancel PO', 80, p_danger => true,
             p_cond => ':P17_STATUS in (''DRAFT'', ''SUBMITTED'', ''APPROVED'', ''REJECTED'')', p_confirm => 'Cancel this purchase order?');

  gen.reset_cols;
  gen.c('LINE_NO', '#', 'R');
  gen.c('ITEM_ID', 'Item');
  gen.c('DESCRIPTION', 'Description');
  gen.c('UOM_CODE', 'UOM', p_required => false);
  gen.c('QTY', 'Quantity');
  gen.c('RATE', 'Rate', p_required => false);
  gen.c('DISCOUNT_PCT', 'Disc. %', p_required => false);
  gen.c('TAX_ID', 'Tax', p_lov => c_tax);
  gen.c('TAX_PCT', 'Tax %', 'R');
  gen.c('NET_AMOUNT', 'Net Amount', 'R');
  gen.c('GATE_QTY', 'At Gate', 'R');
  gen.c('ACCEPTED_QTY', 'Accepted', 'R');
  gen.c('RECEIVED_QTY', 'Received (GRN)', 'R');
  gen.c('INVOICED_QTY', 'Invoiced', 'R');
  gen.c('LINE_STATUS', 'Line Status', 'R');
  r := gen.ig(17, 'Items', 'PUR_PO_LINES', 'PO_LINE_ID',
    'select po_line_id, line_no, item_id, description, uom_code, qty, rate, discount_pct, tax_id, tax_pct, net_amount,' || chr(10) ||
    '       gate_qty, accepted_qty, received_qty, invoiced_qty, line_status' || chr(10) ||
    '  from pur_po_lines where po_id = :P17_PO_ID order by line_no',
    20, 'PO_ID', 'P17_PO_ID', 'i:u:d', c_ro, 'pur_po.recalc(:P17_PO_ID);',
    p_cond => ':P17_PO_ID is not null', p_add_label => 'Add Item', p_icon => 'fa-list');

  r := gen.ir(17, 'Related Documents',
    'select doc_type, doc_id, ''<a href="'' || erp_app.doc_url(doc_type, doc_id) || ''">'' || apex_escape.html(doc_no) || ''</a>'' document,' || chr(10) ||
    '       doc_date, status' || chr(10) ||
    '  from (select ''IGP'' doc_type, igp_id doc_id, igp_no doc_no, igp_date doc_date, status from pur_igp_headers where po_id = :P17_PO_ID' || chr(10) ||
    '        union all select ''IRN'', irn_id, irn_no, irn_date, status from pur_irn_headers where po_id = :P17_PO_ID' || chr(10) ||
    '        union all select ''GRN'', grn_id, grn_no, grn_date, status from pur_grn_headers where po_id = :P17_PO_ID' || chr(10) ||
    '        union all select ''PINV'', inv_id, inv_no, inv_date, status from pur_inv_headers where po_id = :P17_PO_ID' || chr(10) ||
    '        union all select ''PRTN'', ret_id, ret_no, ret_date, status from pur_returns where po_id = :P17_PO_ID)',
    30, p_cond => ':P17_PO_ID is not null', p_search => false, p_html_cols => 'DOCUMENT', p_sort => 'DOC_DATE', p_sort_dir => 'ASC',
    p_items_submit => 'P17_PO_ID', p_rows => 20, p_show => 'DOC_TYPE,DOCUMENT,DOC_DATE,STATUS',
    p_icon => 'fa-sitemap', p_collapse => 'E');
  r := gen.ir(17, 'Approval History',
    'select level_no, action, action_by, action_at, remarks from erp_approval_history_v' || chr(10) ||
    ' where doc_type = ''PO'' and doc_id = :P17_PO_ID',
    40, p_cond => ':P17_PO_ID is not null', p_search => false, p_sort => 'ACTION_AT', p_sort_dir => 'ASC',
    p_items_submit => 'P17_PO_ID', p_rows => 10, p_icon => 'fa-history', p_collapse => 'E');

  gen.process(17, 'Submit', 'pur_po.submit(:P17_PO_ID);', 30, p_button => 'SUBMIT_DOC', p_success => 'Purchase order submitted.');
  gen.process(17, 'Approve', 'pur_po.approve(:P17_PO_ID, :P17_ACTION_REMARKS);', 30, p_button => 'APPROVE', p_success => 'Purchase order approved.');
  gen.process(17, 'Reject', 'pur_po.reject(:P17_PO_ID, :P17_ACTION_REMARKS);', 30, p_button => 'REJECT', p_success => 'Purchase order rejected.');
  gen.process(17, 'Short close', 'pur_po.short_close(:P17_PO_ID, :P17_ACTION_REMARKS);', 30, p_button => 'SHORT_CLOSE', p_success => 'Purchase order closed.');
  gen.process(17, 'Cancel', 'pur_po.cancel(:P17_PO_ID, :P17_ACTION_REMARKS);', 30, p_button => 'CANCEL_DOC', p_success => 'Purchase order cancelled.');
  gen.process(17, 'Create IGP', ':G_NEW_ID := pur_receipt.create_igp(:P17_PO_ID);', 30, p_button => 'CREATE_IGP', p_success => 'Gate pass created.');
  gen.branch(17, 'f?p=&APP_ID.:19:&APP_SESSION.::&DEBUG.:RP,19:P19_IGP_ID:&G_NEW_ID.', 10, 'CREATE_IGP');
  gen.branch(17, 'f?p=&APP_ID.:17:&APP_SESSION.::&DEBUG.:RP,17:P17_PO_ID:&P17_PO_ID.', 100);
  gen.finish_app;
end;
/

-- 18 Inward Gate Passes (list) -----------------------------------------------------------
declare
  r number;
begin
  gen.start_app;
  gen.page(18, 'Inward Gate Passes', 'ERP User',
           p_help => 'Record material arriving at the gate against an approved purchase order. Partial deliveries are allowed; over-delivery beyond the company''s receipt tolerance is blocked.');
  gen.kpi_strip(18, 'IGP');
  r := gen.region(18, 'Receive at Gate', 5, p_icon => 'fa-plus-circle');
  gen.item(18, r, 'P18_PO_ID', 'Approved Purchase Order', 'NATIVE_SELECT_LIST', 10,
    p_lov => 'select h.po_no || '' - '' || s.supplier_name d, h.po_id r' || chr(10) ||
             '  from pur_po_headers h join erp_suppliers s on s.supplier_id = h.supplier_id' || chr(10) ||
             ' where h.company_id = :G_COMPANY_ID and h.status in (''APPROVED'', ''PARTIAL'') order by h.po_id desc',
    p_required => true, p_span => 6, p_new_line => true);
  gen.button(18, r, 'CREATE_IGP', 'Create Gate Pass', 10, p_hot => true, p_icon => 'fa-truck');
  gen.process(18, 'Create IGP', ':G_NEW_ID := pur_receipt.create_igp(:P18_PO_ID);', 10, p_button => 'CREATE_IGP', p_success => 'Gate pass created.');
  gen.branch(18, 'f?p=&APP_ID.:19:&APP_SESSION.::&DEBUG.:RP,19:P19_IGP_ID:&G_NEW_ID.', 10, 'CREATE_IGP');
  r := gen.ir(18, 'Inward Gate Passes',
    'select g.igp_id, g.igp_no, g.igp_date, s.supplier_name, p.po_no, g.supplier_dc_no, g.vehicle_no, g.status, g.posted_by' || chr(10) ||
    '  from pur_igp_headers g' || chr(10) ||
    '  join erp_suppliers s on s.supplier_id = g.supplier_id' || chr(10) ||
    '  join pur_po_headers p on p.po_id = g.po_id' || chr(10) ||
    ' where g.company_id = :G_COMPANY_ID',
    10, 19, 'P19_IGP_ID', 'IGP_ID', p_sort => 'IGP_NO', p_labels => 'IGP_NO=IGP No.;PO_NO=PO No.;SUPPLIER_DC_NO=Delivery Challan', p_icon => 'fa-truck');
  gen.finish_app;
end;
/

-- 19 Inward Gate Pass ------------------------------------------------------------------
declare
  r number;
  a number;
begin
  gen.start_app;
  gen.page(19, 'Inward Gate Pass', 'ERP User', p_parent => 18,
           p_help => 'Enter the quantity that actually arrived for each item (delete lines that did not come), the delivery challan and vehicle, then Post. After posting, create the inspection (IRN), or receive directly into stock for items that need no QC.');
  gen.doc_banner(19, 'IGP', 'P19_IGP_ID');
  gen.reset_cols;
  gen.section('Gate Pass Details', 'fa-truck', 8);
  gen.c('IGP_NO', 'IGP No.', 'R');
  gen.c('IGP_DATE', 'Date');
  gen.c('STATUS', 'Status', 'R');
  gen.c('SUPPLIER_ID', 'Supplier', 'R');
  gen.c('PO_ID', 'Purchase Order', 'R');
  gen.c('WAREHOUSE_ID', 'Warehouse');
  gen.section('Supplier Delivery Challan', 'fa-file-o', 4);
  gen.c('SUPPLIER_DC_NO', 'Delivery Challan No.', p_width => 12);
  gen.c('SUPPLIER_DC_DATE', 'Challan Date', p_width => 12);
  gen.section('Transport', 'fa-car', 12);
  gen.c('VEHICLE_NO', 'Vehicle No.', p_width => 3);
  gen.c('DRIVER_NAME', 'Driver', p_width => 3);
  gen.c('TRANSPORTER', 'Transporter', p_width => 3);
  gen.c('BILTY_NO', 'Bilty No.', p_width => 3);
  gen.section('Notes and Posting', 'fa-sticky-note-o', 12, 'OPEN');
  gen.c('POSTED_BY', 'Posted By', 'R');
  gen.c('REMARKS', 'Remarks');
  r := gen.form(19, 'Gate Pass', 'PUR_IGP_HEADERS', 'IGP_ID', 10, 'DRAFT', 'SAVE,POST_DOC', 'fa-truck');

  a := gen.action_bar(19);
  gen.button(19, a, 'BACK', 'Back to List', 10, p_url => 'f?p=&APP_ID.:18:&APP_SESSION.::&DEBUG.:::', p_position => 'PREVIOUS', p_icon => 'fa-chevron-left');
  gen.button(19, a, 'SAVE', 'Save', 20, p_hot => true, p_cond => ':P19_STATUS = ''DRAFT''', p_icon => 'fa-save');
  gen.button(19, a, 'POST_DOC', 'Post Gate Pass', 30, p_cond => ':P19_STATUS = ''DRAFT''', p_icon => 'fa-check',
             p_confirm => 'Post this gate pass? The quantities can no longer be changed.');
  gen.button(19, a, 'CREATE_IRN', 'Create Inspection (IRN)', 40, p_hot => true, p_cond => ':P19_STATUS = ''POSTED''', p_icon => 'fa-search');
  gen.button(19, a, 'QUICK_RECEIVE', 'Receive without QC', 50, p_cond => ':P19_STATUS = ''POSTED''', p_icon => 'fa-inbox',
             p_confirm => 'Accept all quantities without inspection and post a GRN?');
  gen.button(19, a, 'CANCEL_DOC', 'Cancel Gate Pass', 60, p_danger => true, p_cond => ':P19_STATUS in (''DRAFT'', ''POSTED'')',
             p_confirm => 'Cancel this gate pass?');

  gen.reset_cols;
  gen.c('LINE_NO', '#', 'R');
  gen.c('ITEM', 'Item', 'R');
  gen.c('UOM_CODE', 'UOM', 'R');
  gen.c('PO_QTY', 'PO Qty', 'R');
  gen.c('GATE_QTY', 'Already at Gate', 'R');
  gen.c('QTY', 'Qty Arrived');
  gen.c('INSPECTED_QTY', 'Inspected', 'R');
  gen.c('REMARKS', 'Remarks');
  r := gen.ig(19, 'Items Arrived', 'PUR_IGP_LINES', 'IGP_LINE_ID',
    'select l.igp_line_id, l.line_no, i.item_code || '' - '' || i.item_name item, pol.uom_code, pol.qty po_qty,' || chr(10) ||
    '       pol.gate_qty, l.qty, l.inspected_qty, l.remarks' || chr(10) ||
    '  from pur_igp_lines l' || chr(10) ||
    '  join pur_po_lines pol on pol.po_line_id = l.po_line_id' || chr(10) ||
    '  join erp_items i on i.item_id = l.item_id' || chr(10) ||
    ' where l.igp_id = :P19_IGP_ID order by l.line_no',
    20, 'IGP_ID', 'P19_IGP_ID', 'u:d', 'nvl(:P19_STATUS, ''DRAFT'') <> ''DRAFT''',
    p_cond => ':P19_IGP_ID is not null', p_icon => 'fa-list');

  gen.process(19, 'Post', 'pur_receipt.post_igp(:P19_IGP_ID);', 30, p_button => 'POST_DOC', p_success => 'Gate pass posted.');
  gen.process(19, 'Cancel', 'pur_receipt.cancel_igp(:P19_IGP_ID);', 30, p_button => 'CANCEL_DOC', p_success => 'Gate pass cancelled.');
  gen.process(19, 'Create IRN', ':G_NEW_ID := pur_receipt.create_irn(:P19_IGP_ID);', 30, p_button => 'CREATE_IRN', p_success => 'Inspection created.');
  gen.process(19, 'Quick receive', ':G_NEW_ID := pur_receipt.quick_receive(:P19_IGP_ID);', 30, p_button => 'QUICK_RECEIVE', p_success => 'Material received into stock.');
  gen.branch(19, 'f?p=&APP_ID.:21:&APP_SESSION.::&DEBUG.:RP,21:P21_IRN_ID:&G_NEW_ID.', 10, 'CREATE_IRN');
  gen.branch(19, 'f?p=&APP_ID.:23:&APP_SESSION.::&DEBUG.:RP,23:P23_GRN_ID:&G_NEW_ID.', 20, 'QUICK_RECEIVE');
  gen.branch(19, 'f?p=&APP_ID.:19:&APP_SESSION.::&DEBUG.:RP,19:P19_IGP_ID:&P19_IGP_ID.', 100);
  gen.finish_app;
end;
/

-- 20 Inspections (list) -----------------------------------------------------------------
declare
  r number;
begin
  gen.start_app;
  gen.page(20, 'Material Inspections', 'ERP User',
           p_help => 'Inspect material recorded on posted gate passes: split each quantity into accepted and rejected (a rejection reason is required).');
  gen.kpi_strip(20, 'IRN');
  r := gen.region(20, 'Inspect Gate Pass', 5, p_icon => 'fa-plus-circle');
  gen.item(20, r, 'P20_IGP_ID', 'Posted Gate Pass awaiting QC', 'NATIVE_SELECT_LIST', 10,
    p_lov => 'select g.igp_no || '' - '' || s.supplier_name d, g.igp_id r' || chr(10) ||
             '  from pur_igp_headers g join erp_suppliers s on s.supplier_id = g.supplier_id' || chr(10) ||
             ' where g.company_id = :G_COMPANY_ID and g.status = ''POSTED''' || chr(10) ||
             '   and exists (select 1 from pur_igp_lines l where l.igp_id = g.igp_id and l.inspected_qty < l.qty)' || chr(10) ||
             ' order by g.igp_id desc',
    p_required => true, p_span => 6, p_new_line => true);
  gen.button(20, r, 'CREATE_IRN', 'Create Inspection', 10, p_hot => true, p_icon => 'fa-search');
  gen.process(20, 'Create IRN', ':G_NEW_ID := pur_receipt.create_irn(:P20_IGP_ID);', 10, p_button => 'CREATE_IRN', p_success => 'Inspection created.');
  gen.branch(20, 'f?p=&APP_ID.:21:&APP_SESSION.::&DEBUG.:RP,21:P21_IRN_ID:&G_NEW_ID.', 10, 'CREATE_IRN');
  r := gen.ir(20, 'Inspection Reports',
    'select n.irn_id, n.irn_no, n.irn_date, s.supplier_name, g.igp_no, p.po_no, n.inspected_by, n.status' || chr(10) ||
    '  from pur_irn_headers n' || chr(10) ||
    '  join erp_suppliers s on s.supplier_id = n.supplier_id' || chr(10) ||
    '  join pur_igp_headers g on g.igp_id = n.igp_id' || chr(10) ||
    '  join pur_po_headers p on p.po_id = n.po_id' || chr(10) ||
    ' where n.company_id = :G_COMPANY_ID',
    10, 21, 'P21_IRN_ID', 'IRN_ID', p_sort => 'IRN_NO', p_labels => 'IRN_NO=IRN No.;IGP_NO=IGP No.;PO_NO=PO No.', p_icon => 'fa-search');
  gen.finish_app;
end;
/

-- 21 Inspection Report (IRN) ---------------------------------------------------------------
declare
  r number;
  a number;
begin
  gen.start_app;
  gen.page(21, 'Inspection Report', 'ERP User', p_parent => 20,
           p_help => 'For each item enter the accepted and rejected quantities (they must add up to the inspected quantity) and a reason for rejections, then Post. Accepted material goes to a GRN; rejected material can be returned to the supplier.');
  gen.doc_banner(21, 'IRN', 'P21_IRN_ID');
  gen.reset_cols;
  gen.section('Inspection Details', 'fa-search', 8);
  gen.c('IRN_NO', 'IRN No.', 'R');
  gen.c('IRN_DATE', 'Date');
  gen.c('STATUS', 'Status', 'R');
  gen.c('IGP_ID', 'Gate Pass', 'R');
  gen.c('PO_ID', 'Purchase Order', 'R');
  gen.c('SUPPLIER_ID', 'Supplier', 'R');
  gen.section('Quality Control', 'fa-user-o', 4);
  gen.c('INSPECTED_BY', 'Inspected By', p_default => 'v(''APP_USER'')', p_width => 12);
  gen.c('POSTED_BY', 'Posted By', 'R', p_width => 12);
  gen.section('Notes', 'fa-sticky-note-o', 12, 'OPEN');
  gen.c('REMARKS', 'Remarks');
  r := gen.form(21, 'Inspection', 'PUR_IRN_HEADERS', 'IRN_ID', 10, 'DRAFT', 'SAVE,POST_DOC', 'fa-search');

  a := gen.action_bar(21);
  gen.button(21, a, 'BACK', 'Back to List', 10, p_url => 'f?p=&APP_ID.:20:&APP_SESSION.::&DEBUG.:::', p_position => 'PREVIOUS', p_icon => 'fa-chevron-left');
  gen.button(21, a, 'SAVE', 'Save', 20, p_hot => true, p_cond => ':P21_STATUS = ''DRAFT''', p_icon => 'fa-save');
  gen.button(21, a, 'POST_DOC', 'Post Inspection', 30, p_cond => ':P21_STATUS = ''DRAFT''', p_icon => 'fa-check',
             p_confirm => 'Post this inspection report?');
  gen.button(21, a, 'CREATE_GRN', 'Create GRN', 40, p_hot => true, p_cond => ':P21_STATUS = ''POSTED''', p_icon => 'fa-inbox');
  gen.button(21, a, 'CREATE_RETURN', 'Return Rejected Material', 50, p_cond => ':P21_STATUS = ''POSTED''', p_icon => 'fa-undo');
  gen.button(21, a, 'CANCEL_DOC', 'Cancel Inspection', 60, p_danger => true, p_cond => ':P21_STATUS = ''DRAFT''',
             p_confirm => 'Cancel this inspection report?');

  gen.reset_cols;
  gen.c('LINE_NO', '#', 'R');
  gen.c('ITEM', 'Item', 'R');
  gen.c('INSPECTED_QTY', 'Inspected');
  gen.c('ACCEPTED_QTY', 'Accepted');
  gen.c('REJECTED_QTY', 'Rejected');
  gen.c('REJECTION_REASON', 'Rejection Reason');
  gen.c('GRN_QTY', 'In GRN', 'R');
  gen.c('RETURNED_QTY', 'Returned', 'R');
  r := gen.ig(21, 'Inspection Results', 'PUR_IRN_LINES', 'IRN_LINE_ID',
    'select l.irn_line_id, l.line_no, i.item_code || '' - '' || i.item_name item, l.inspected_qty, l.accepted_qty,' || chr(10) ||
    '       l.rejected_qty, l.rejection_reason, l.grn_qty, l.returned_qty' || chr(10) ||
    '  from pur_irn_lines l join erp_items i on i.item_id = l.item_id' || chr(10) ||
    ' where l.irn_id = :P21_IRN_ID order by l.line_no',
    20, 'IRN_ID', 'P21_IRN_ID', 'u:d', 'nvl(:P21_STATUS, ''DRAFT'') <> ''DRAFT''',
    p_cond => ':P21_IRN_ID is not null', p_icon => 'fa-list');

  gen.process(21, 'Post', 'pur_receipt.post_irn(:P21_IRN_ID);', 30, p_button => 'POST_DOC', p_success => 'Inspection posted.');
  gen.process(21, 'Cancel', 'pur_receipt.cancel_irn(:P21_IRN_ID);', 30, p_button => 'CANCEL_DOC', p_success => 'Inspection cancelled.');
  gen.process(21, 'Create GRN', ':G_NEW_ID := pur_receipt.create_grn(:P21_IRN_ID);', 30, p_button => 'CREATE_GRN', p_success => 'GRN created.');
  gen.process(21, 'Create return', ':G_NEW_ID := pur_return.create_rejected(:P21_IRN_ID);', 30, p_button => 'CREATE_RETURN', p_success => 'Return of rejected material created.');
  gen.branch(21, 'f?p=&APP_ID.:23:&APP_SESSION.::&DEBUG.:RP,23:P23_GRN_ID:&G_NEW_ID.', 10, 'CREATE_GRN');
  gen.branch(21, 'f?p=&APP_ID.:29:&APP_SESSION.::&DEBUG.:RP,29:P29_RET_ID:&G_NEW_ID.', 20, 'CREATE_RETURN');
  gen.branch(21, 'f?p=&APP_ID.:21:&APP_SESSION.::&DEBUG.:RP,21:P21_IRN_ID:&P21_IRN_ID.', 100);
  gen.finish_app;
end;
/

-- 22 Goods Received Notes (list) ------------------------------------------------------------
declare
  r number;
begin
  gen.start_app;
  gen.page(22, 'Goods Received Notes', 'ERP User',
           p_help => 'A GRN brings accepted material into stock at the PO rate and posts Inventory against GRNI (goods received, not invoiced).');
  gen.kpi_strip(22, 'GRN');
  r := gen.region(22, 'Receive Accepted Material', 5, p_icon => 'fa-plus-circle');
  gen.item(22, r, 'P22_IRN_ID', 'Posted Inspection with accepted quantity', 'NATIVE_SELECT_LIST', 10,
    p_lov => 'select n.irn_no || '' - '' || s.supplier_name d, n.irn_id r' || chr(10) ||
             '  from pur_irn_headers n join erp_suppliers s on s.supplier_id = n.supplier_id' || chr(10) ||
             ' where n.company_id = :G_COMPANY_ID and n.status = ''POSTED''' || chr(10) ||
             '   and exists (select 1 from pur_irn_lines l where l.irn_id = n.irn_id and l.grn_qty < l.accepted_qty)' || chr(10) ||
             ' order by n.irn_id desc',
    p_required => true, p_span => 6, p_new_line => true);
  gen.button(22, r, 'CREATE_GRN', 'Create GRN', 10, p_hot => true, p_icon => 'fa-inbox');
  gen.process(22, 'Create GRN', ':G_NEW_ID := pur_receipt.create_grn(:P22_IRN_ID);', 10, p_button => 'CREATE_GRN', p_success => 'GRN created.');
  gen.branch(22, 'f?p=&APP_ID.:23:&APP_SESSION.::&DEBUG.:RP,23:P23_GRN_ID:&G_NEW_ID.', 10, 'CREATE_GRN');
  r := gen.ir(22, 'Goods Received Notes',
    'select g.grn_id, g.grn_no, g.grn_date, s.supplier_name, p.po_no, w.wh_name warehouse, g.total_value, g.status, g.posted_by' || chr(10) ||
    '  from pur_grn_headers g' || chr(10) ||
    '  join erp_suppliers s on s.supplier_id = g.supplier_id' || chr(10) ||
    '  join pur_po_headers p on p.po_id = g.po_id' || chr(10) ||
    '  join erp_warehouses w on w.warehouse_id = g.warehouse_id' || chr(10) ||
    ' where g.company_id = :G_COMPANY_ID',
    10, 23, 'P23_GRN_ID', 'GRN_ID', p_sort => 'GRN_NO', p_labels => 'GRN_NO=GRN No.;PO_NO=PO No.', p_icon => 'fa-inbox',
    p_sum => 'TOTAL_VALUE');
  gen.finish_app;
end;
/

-- 23 Goods Received Note -------------------------------------------------------------------
declare
  r number;
  a number;
begin
  gen.start_app;
  gen.page(23, 'Goods Received Note', 'ERP User', p_parent => 22,
           p_help => 'Check the quantities and warehouse and Post. Posting adds the stock at the PO rate (weighted average cost) and creates the Inventory / GRNI voucher shown below.');
  gen.doc_banner(23, 'GRN', 'P23_GRN_ID');
  gen.reset_cols;
  gen.section('Receipt Details', 'fa-inbox', 8);
  gen.c('GRN_NO', 'GRN No.', 'R');
  gen.c('GRN_DATE', 'Date');
  gen.c('STATUS', 'Status', 'R');
  gen.c('SUPPLIER_ID', 'Supplier', 'R');
  gen.c('PO_ID', 'Purchase Order', 'R');
  gen.c('IGP_ID', 'Gate Pass', 'R');
  gen.c('IRN_ID', 'Inspection', 'R');
  gen.c('WAREHOUSE_ID', 'Warehouse');
  gen.c('POSTED_BY', 'Posted By', 'R');
  gen.section('Receipt Value', 'fa-calculator', 4, 'TOTALS');
  gen.c('TOTAL_VALUE', 'Total Value', 'R');
  gen.section('Notes', 'fa-sticky-note-o', 12, 'OPEN');
  gen.c('REMARKS', 'Remarks');
  r := gen.form(23, 'GRN', 'PUR_GRN_HEADERS', 'GRN_ID', 10, 'DRAFT', 'SAVE,POST_DOC', 'fa-inbox');

  a := gen.action_bar(23);
  gen.button(23, a, 'BACK', 'Back to List', 10, p_url => 'f?p=&APP_ID.:22:&APP_SESSION.::&DEBUG.:::', p_position => 'PREVIOUS', p_icon => 'fa-chevron-left');
  gen.button(23, a, 'SAVE', 'Save', 20, p_hot => true, p_cond => ':P23_STATUS = ''DRAFT''', p_icon => 'fa-save');
  gen.button(23, a, 'POST_DOC', 'Post GRN', 30, p_hot => true, p_cond => ':P23_STATUS = ''DRAFT''', p_icon => 'fa-check',
             p_confirm => 'Post this GRN into stock and accounts?');
  gen.button(23, a, 'CREATE_RETURN', 'Return to Supplier', 40, p_cond => ':P23_STATUS = ''POSTED''', p_icon => 'fa-undo');
  gen.button(23, a, 'CANCEL_DOC', 'Cancel GRN', 50, p_danger => true, p_cond => ':P23_STATUS = ''DRAFT''',
             p_confirm => 'Cancel this draft GRN? (A posted GRN is corrected with a purchase return.)');

  gen.reset_cols;
  gen.c('LINE_NO', '#', 'R');
  gen.c('ITEM', 'Item', 'R');
  gen.c('QTY', 'Quantity');
  gen.c('UNIT_COST', 'Unit Cost (base)', 'R');
  gen.c('LINE_VALUE', 'Value', 'R');
  gen.c('INVOICED_QTY', 'Invoiced', 'R');
  gen.c('RETURNED_QTY', 'Returned', 'R');
  r := gen.ig(23, 'Items Received', 'PUR_GRN_LINES', 'GRN_LINE_ID',
    'select l.grn_line_id, l.line_no, i.item_code || '' - '' || i.item_name item, l.qty, l.unit_cost, l.line_value,' || chr(10) ||
    '       l.invoiced_qty, l.returned_qty' || chr(10) ||
    '  from pur_grn_lines l join erp_items i on i.item_id = l.item_id' || chr(10) ||
    ' where l.grn_id = :P23_GRN_ID order by l.line_no',
    20, 'GRN_ID', 'P23_GRN_ID', 'u:d', 'nvl(:P23_STATUS, ''DRAFT'') <> ''DRAFT''',
    p_cond => ':P23_GRN_ID is not null', p_icon => 'fa-list');

  r := gen.ir(23, 'Accounting Entry',
    'select line_no, account_code, account_name, debit, credit, narration from erp_gl_lines_v' || chr(10) ||
    ' where voucher_id = (select voucher_id from pur_grn_headers where grn_id = :P23_GRN_ID)',
    30, p_cond => ':P23_STATUS <> ''DRAFT''', p_search => false, p_sort => 'LINE_NO', p_sort_dir => 'ASC',
    p_items_submit => 'P23_GRN_ID', p_rows => 20, p_icon => 'fa-book', p_collapse => 'C', p_sum => 'DEBIT,CREDIT');
  r := gen.ir(23, 'Stock Movements',
    'select txn_date, wh_name, item_code, item_name, txn_type, qty_in, qty_out, unit_cost, value_in, value_out' || chr(10) ||
    '  from erp_stock_card_v where doc_type = ''GRN'' and doc_id = :P23_GRN_ID',
    40, p_cond => ':P23_STATUS <> ''DRAFT''', p_search => false, p_items_submit => 'P23_GRN_ID', p_rows => 20, p_icon => 'fa-cubes', p_collapse => 'C', p_sum => 'VALUE_IN,VALUE_OUT');

  gen.process(23, 'Post', 'pur_receipt.post_grn(:P23_GRN_ID);', 30, p_button => 'POST_DOC', p_success => 'GRN posted to stock and accounts.');
  gen.process(23, 'Cancel', 'pur_receipt.cancel_grn(:P23_GRN_ID);', 30, p_button => 'CANCEL_DOC', p_success => 'GRN cancelled.');
  gen.process(23, 'Create return', ':G_NEW_ID := pur_return.create_from_grn(:P23_GRN_ID);', 30, p_button => 'CREATE_RETURN', p_success => 'Purchase return created.');
  gen.branch(23, 'f?p=&APP_ID.:29:&APP_SESSION.::&DEBUG.:RP,29:P29_RET_ID:&G_NEW_ID.', 10, 'CREATE_RETURN');
  gen.branch(23, 'f?p=&APP_ID.:23:&APP_SESSION.::&DEBUG.:RP,23:P23_GRN_ID:&P23_GRN_ID.', 100);
  gen.finish_app;
end;
/

-- 24 Purchase Invoices (list) ---------------------------------------------------------------
declare
  r number;
begin
  gen.start_app;
  gen.page(24, 'Purchase Invoices', 'ERP User',
           p_help => 'Book the supplier''s invoice against a purchase order: it takes the received (GRN) quantities not invoiced yet. The supplier''s invoice number must be unique per supplier.');
  gen.kpi_strip(24, 'PINV');
  r := gen.region(24, 'Book Supplier Invoice', 5, p_icon => 'fa-plus-circle');
  gen.item(24, r, 'P24_PO_ID', 'Purchase Order with received, uninvoiced goods', 'NATIVE_SELECT_LIST', 10,
    p_lov => 'select h.po_no || '' - '' || s.supplier_name d, h.po_id r' || chr(10) ||
             '  from pur_po_headers h join erp_suppliers s on s.supplier_id = h.supplier_id' || chr(10) ||
             ' where h.company_id = :G_COMPANY_ID' || chr(10) ||
             '   and exists (select 1 from pur_grn_lines l join pur_grn_headers g on g.grn_id = l.grn_id' || chr(10) ||
             '                where g.po_id = h.po_id and g.status = ''POSTED'' and l.qty > l.invoiced_qty + l.returned_qty)' || chr(10) ||
             ' order by h.po_id desc',
    p_required => true, p_span => 6, p_new_line => true);
  gen.item(24, r, 'P24_SUPPLIER_INV_NO', 'Supplier Invoice No.', 'NATIVE_TEXT_FIELD', 20, p_required => true, p_span => 3, p_max => 50);
  gen.item(24, r, 'P24_SUPPLIER_INV_DATE', 'Supplier Invoice Date', 'NATIVE_DATE_PICKER_APEX', 30, p_required => true, p_span => 3, p_format => 'DD-MON-YYYY');
  gen.button(24, r, 'CREATE_INV', 'Book Invoice', 10, p_hot => true, p_icon => 'fa-plus');
  gen.process(24, 'Create invoice', ':G_NEW_ID := pur_invoice.create_from_po(:P24_PO_ID, :P24_SUPPLIER_INV_NO, to_date(:P24_SUPPLIER_INV_DATE, ''DD-MON-YYYY''));', 10,
              p_button => 'CREATE_INV', p_success => 'Invoice created.');
  gen.branch(24, 'f?p=&APP_ID.:25:&APP_SESSION.::&DEBUG.:RP,25:P25_INV_ID:&G_NEW_ID.', 10, 'CREATE_INV');
  r := gen.ir(24, 'Purchase Invoices',
    'select h.inv_id, h.inv_no, h.inv_date, s.supplier_name, h.supplier_inv_no, h.supplier_inv_date, p.po_no, h.due_date,' || chr(10) ||
    '       h.net_payable, h.paid_amount, h.returned_amount,' || chr(10) ||
    '       case when h.status = ''POSTED'' then h.net_payable - h.paid_amount - h.returned_amount end balance, h.status' || chr(10) ||
    '  from pur_inv_headers h' || chr(10) ||
    '  join erp_suppliers s on s.supplier_id = h.supplier_id' || chr(10) ||
    '  left join pur_po_headers p on p.po_id = h.po_id' || chr(10) ||
    ' where h.company_id = :G_COMPANY_ID',
    10, 25, 'P25_INV_ID', 'INV_ID', p_sort => 'INV_NO',
    p_labels => 'INV_NO=Invoice No.;SUPPLIER_INV_NO=Supplier Inv. No.;SUPPLIER_INV_DATE=Supplier Inv. Date;PO_NO=PO No.;RETURNED_AMOUNT=Debit Notes',
    p_icon => 'fa-file-o', p_sum => 'NET_PAYABLE,PAID_AMOUNT,RETURNED_AMOUNT,BALANCE');
  gen.finish_app;
end;
/

-- 25 Purchase Invoice + Costing --------------------------------------------------------------
declare
  r number;
  a number;
  c_ro   constant varchar2(200) := 'nvl(:P25_STATUS, ''DRAFT'') <> ''DRAFT''';
  c_tax  constant varchar2(400) := 'select tax_code || '' - '' || tax_name d, tax_id r from erp_taxes where company_id = :G_COMPANY_ID and tax_type = ''INPUT'' order by 1';
begin
  gen.start_app;
  gen.page(25, 'Purchase Invoice', 'ERP User', p_parent => 24,
           p_help => 'Check the invoiced quantities and rates. Add freight, finance, overhead or other charges as a percentage of goods value or as an amount; each is spread over the items by value or quantity. Calculate Landed Cost shows the result per item; Post credits the supplier, clears GRNI, books input tax and the charge accruals, and revalues stock with any price difference.');
  gen.doc_banner(25, 'PINV', 'P25_INV_ID');
  gen.reset_cols;
  gen.section('Invoice Details', 'fa-file-o', 8);
  gen.c('INV_NO', 'Invoice No.', 'R');
  gen.c('INV_DATE', 'Posting Date');
  gen.c('STATUS', 'Status', 'R');
  gen.c('SUPPLIER_ID', 'Supplier', 'R');
  gen.c('PO_ID', 'Purchase Order', 'R');
  gen.c('CURRENCY_CODE', 'Currency', 'R');
  gen.c('SUPPLIER_INV_NO', 'Supplier Invoice No.');
  gen.c('SUPPLIER_INV_DATE', 'Supplier Invoice Date');
  gen.c('EXCH_RATE', 'Exchange Rate');
  gen.c('TERM_ID', 'Payment Terms');
  gen.c('DUE_DATE', 'Due Date');
  gen.section('Invoice Amount', 'fa-calculator', 4, 'TOTALS');
  gen.c('GOODS_AMOUNT', 'Goods (base)', 'R', p_width => 3);
  gen.c('TAX_AMOUNT', 'Input Tax', 'R', p_width => 3);
  gen.c('SUPPLIER_CHARGES', 'Supplier Charges', 'R', p_width => 3);
  gen.c('NET_PAYABLE', 'Net Payable', 'R', p_width => 4);
  gen.section('Landed Costing', 'fa-cubes', 4, 'TOTALS');
  gen.c('TOTAL_CHARGES', 'All Charges', 'R', p_width => 3);
  gen.c('LANDED_TOTAL', 'Landed Cost Total', 'R');
  gen.section('Settlement', 'fa-money', 4, 'FIGURES');
  gen.c('PAID_AMOUNT', 'Paid', 'R', p_width => 4);
  gen.c('RETURNED_AMOUNT', 'Debit Notes', 'R', p_width => 4);
  gen.section('Notes', 'fa-sticky-note-o', 4, 'OPEN');
  gen.c('REMARKS', 'Remarks');
  r := gen.form(25, 'Invoice', 'PUR_INV_HEADERS', 'INV_ID', 10, 'DRAFT', 'SAVE,CALC,POST_DOC', 'fa-file-o');

  a := gen.action_bar(25);
  gen.button(25, a, 'BACK', 'Back to List', 10, p_url => 'f?p=&APP_ID.:24:&APP_SESSION.::&DEBUG.:::', p_position => 'PREVIOUS', p_icon => 'fa-chevron-left');
  gen.button(25, a, 'SAVE', 'Save', 20, p_hot => true, p_cond => ':P25_STATUS = ''DRAFT''', p_icon => 'fa-save');
  gen.button(25, a, 'CALC', 'Calculate Landed Cost', 30, p_cond => ':P25_STATUS = ''DRAFT''', p_icon => 'fa-calculator');
  gen.button(25, a, 'POST_DOC', 'Post Invoice', 40, p_hot => true, p_cond => ':P25_STATUS = ''DRAFT''', p_icon => 'fa-check',
             p_confirm => 'Post this invoice to the supplier ledger and accounts?');
  gen.button(25, a, 'CREATE_RETURN', 'Debit Note / Return', 50, p_cond => ':P25_STATUS = ''POSTED''', p_icon => 'fa-undo');
  gen.button(25, a, 'CANCEL_DOC', 'Cancel Invoice', 60, p_danger => true, p_cond => ':P25_STATUS = ''DRAFT''',
             p_confirm => 'Cancel this invoice?');

  gen.reset_cols;
  gen.c('LINE_NO', '#', 'R');
  gen.c('ITEM', 'Item', 'R');
  gen.c('QTY', 'Quantity');
  gen.c('RATE', 'Rate');
  gen.c('DISCOUNT_PCT', 'Disc. %', p_required => false);
  gen.c('TAX_ID', 'Tax', p_lov => c_tax);
  gen.c('TAX_PCT', 'Tax %', 'R');
  gen.c('NET_AMOUNT', 'Net (invoice currency)', 'R');
  gen.c('BASE_GOODS', 'Goods (base)', 'R');
  gen.c('FREIGHT_ALLOC', 'Freight', 'R');
  gen.c('FINANCE_ALLOC', 'Finance', 'R');
  gen.c('OVERHEAD_ALLOC', 'Overhead', 'R');
  gen.c('OTHER_ALLOC', 'Other', 'R');
  gen.c('LANDED_VALUE', 'Landed Value', 'R');
  gen.c('LANDED_UNIT_COST', 'Landed Unit Cost', 'R');
  gen.c('GRN_UNIT_COST', 'GRN Unit Cost', 'R');
  r := gen.ig(25, 'Invoiced Items and Landed Cost', 'PUR_INV_LINES', 'INV_LINE_ID',
    'select l.inv_line_id, l.line_no, i.item_code || '' - '' || i.item_name item, l.qty, l.rate, l.discount_pct, l.tax_id, l.tax_pct,' || chr(10) ||
    '       l.net_amount, l.base_goods, l.freight_alloc, l.finance_alloc, l.overhead_alloc, l.other_alloc,' || chr(10) ||
    '       l.landed_value, l.landed_unit_cost, l.grn_unit_cost' || chr(10) ||
    '  from pur_inv_lines l join erp_items i on i.item_id = l.item_id' || chr(10) ||
    ' where l.inv_id = :P25_INV_ID order by l.line_no',
    20, 'INV_ID', 'P25_INV_ID', 'u:d', c_ro, 'pur_invoice.calc_costing(:P25_INV_ID);',
    p_cond => ':P25_INV_ID is not null', p_icon => 'fa-list');

  gen.reset_cols;
  gen.c('LINE_NO', '#', 'R');
  gen.c('CHARGE_TYPE', 'Charge');
  gen.c('CALC_BASIS', 'Basis');
  gen.c('CHARGE_PCT', '% of Goods', p_required => false);
  gen.c('CHARGE_AMOUNT', 'Amount (base)', p_required => false, p_help => 'Enter the amount for the Amount basis; for the % basis it is calculated.');
  gen.c('ALLOC_METHOD', 'Allocate By');
  gen.c('PAYABLE_TO', 'Payable To');
  gen.c('PARTY_NAME', 'Party (transporter, bank ...)');
  gen.c('ACCOUNT_ID', 'Accrual Account (optional)',
        p_lov => 'select account_code || '' - '' || account_name d, account_id r from erp_gl_accounts where company_id = :G_COMPANY_ID and is_postable = ''Y'' and is_active = ''Y'' order by 1');
  gen.c('REMARKS', 'Remarks');
  r := gen.ig(25, 'Freight, Finance and Overhead Charges', 'PUR_INV_CHARGES', 'CHARGE_ID',
    'select charge_id, line_no, charge_type, calc_basis, charge_pct, charge_amount, alloc_method, payable_to,' || chr(10) ||
    '       party_name, account_id, remarks' || chr(10) ||
    '  from pur_inv_charges where inv_id = :P25_INV_ID order by line_no',
    25, 'INV_ID', 'P25_INV_ID', 'i:u:d', c_ro, 'pur_invoice.calc_costing(:P25_INV_ID);',
    p_cond => ':P25_INV_ID is not null', p_add_label => 'Add Charge', p_icon => 'fa-plus-square');

  r := gen.ir(25, 'Payments Against this Invoice',
    'select p.pay_id, p.pay_no, p.pay_date, a.alloc_amount, p.status' || chr(10) ||
    '  from pur_payment_allocs a join pur_payments p on p.pay_id = a.pay_id' || chr(10) ||
    ' where a.inv_id = :P25_INV_ID',
    30, 27, 'P27_PAY_ID', 'PAY_ID', p_cond => ':P25_STATUS = ''POSTED''', p_search => false, p_items_submit => 'P25_INV_ID',
    p_labels => 'PAY_NO=Payment No.;ALLOC_AMOUNT=Amount', p_rows => 10,
    p_icon => 'fa-money', p_collapse => 'E', p_sum => 'ALLOC_AMOUNT');
  r := gen.ir(25, 'Accounting Entry',
    'select line_no, account_code, account_name, debit, credit, narration from erp_gl_lines_v' || chr(10) ||
    ' where voucher_id = (select voucher_id from pur_inv_headers where inv_id = :P25_INV_ID)',
    40, p_cond => ':P25_STATUS <> ''DRAFT''', p_search => false, p_sort => 'LINE_NO', p_sort_dir => 'ASC',
    p_items_submit => 'P25_INV_ID', p_rows => 30, p_icon => 'fa-book', p_collapse => 'C', p_sum => 'DEBIT,CREDIT');

  gen.process(25, 'Calculate', 'pur_invoice.calc_costing(:P25_INV_ID);', 30, p_button => 'CALC', p_success => 'Landed cost calculated.');
  gen.process(25, 'Post', 'pur_invoice.post(:P25_INV_ID);', 30, p_button => 'POST_DOC', p_success => 'Invoice posted.');
  gen.process(25, 'Cancel', 'pur_invoice.cancel(:P25_INV_ID);', 30, p_button => 'CANCEL_DOC', p_success => 'Invoice cancelled.');
  gen.process(25, 'Create return', ':G_NEW_ID := pur_return.create_from_invoice(:P25_INV_ID);', 30, p_button => 'CREATE_RETURN', p_success => 'Debit note created.');
  gen.branch(25, 'f?p=&APP_ID.:29:&APP_SESSION.::&DEBUG.:RP,29:P29_RET_ID:&G_NEW_ID.', 10, 'CREATE_RETURN');
  gen.branch(25, 'f?p=&APP_ID.:25:&APP_SESSION.::&DEBUG.:RP,25:P25_INV_ID:&P25_INV_ID.', 100);
  gen.finish_app;
end;
/

-- 26 Supplier Payments (list) -------------------------------------------------------------------
declare
  r number;
begin
  gen.start_app;
  gen.page(26, 'Supplier Payments', 'ERP User',
           p_help => 'Payments to suppliers, allocated to their posted invoices. Withholding tax is deducted from the bank amount.');
  gen.kpi_strip(26, 'PAY');
  r := gen.ir(26, 'Supplier Payments',
    'select p.pay_id, p.pay_no, p.pay_date, s.supplier_name, b.account_title paid_from, p.pay_mode, p.cheque_no,' || chr(10) ||
    '       p.currency_code, p.amount, p.wht_amount, p.bank_amount, p.status' || chr(10) ||
    '  from pur_payments p' || chr(10) ||
    '  join erp_suppliers s on s.supplier_id = p.supplier_id' || chr(10) ||
    '  join erp_bank_accounts b on b.bank_account_id = p.bank_account_id' || chr(10) ||
    ' where p.company_id = :G_COMPANY_ID',
    10, 27, 'P27_PAY_ID', 'PAY_ID', p_sort => 'PAY_NO', p_labels => 'PAY_NO=Payment No.;WHT_AMOUNT=WHT', p_icon => 'fa-money');
  gen.button(26, r, 'CREATE', 'New Payment', 10, p_hot => true, p_icon => 'fa-plus',
             p_url => 'f?p=&APP_ID.:27:&APP_SESSION.::&DEBUG.:RP,27::', p_position => 'RIGHT_OF_IR_SEARCH_BAR');
  gen.finish_app;
end;
/

-- 27 Supplier Payment -----------------------------------------------------------------------------
declare
  r number;
  a number;
  c_edit constant varchar2(200) := 'nvl(:P27_STATUS, ''DRAFT'') in (''DRAFT'', ''REJECTED'')';
  c_ro   constant varchar2(200) := 'nvl(:P27_STATUS, ''DRAFT'') not in (''DRAFT'', ''REJECTED'')';
  c_act  constant varchar2(200) := ':P27_STATUS = ''SUBMITTED'' and erp_approval.can_act_yn(''PAY'', :P27_PAY_ID) = ''Y''';
begin
  gen.start_app;
  gen.page(27, 'Supplier Payment', 'ERP User', p_parent => 26,
           p_help => 'Enter the supplier, bank account and the amount that settles the supplier. Save, then Auto-allocate (oldest due invoices first) or allocate by hand in the grid. Withholding tax is calculated on submission when left at zero. After approval, Post pays from the bank and clears the invoices.');
  gen.doc_banner(27, 'PAY', 'P27_PAY_ID');
  gen.reset_cols;
  gen.section('Payment Details', 'fa-money', 8);
  gen.c('PAY_NO', 'Payment No.', 'R');
  gen.c('PAY_DATE', 'Payment Date');
  gen.c('STATUS', 'Status', 'R');
  gen.c('SUPPLIER_ID', 'Supplier',
        p_lov => 'select supplier_code || '' - '' || supplier_name d, supplier_id r from erp_suppliers where company_id = :G_COMPANY_ID order by 1');
  gen.c('BANK_ACCOUNT_ID', 'Paid From');
  gen.c('PAY_MODE', 'Payment Mode');
  gen.c('CHEQUE_NO', 'Cheque No.');
  gen.c('CHEQUE_DATE', 'Cheque Date');
  gen.c('CURRENCY_CODE', 'Currency', p_default => 'erp_util.base_currency(v(''G_COMPANY_ID''))');
  gen.c('EXCH_RATE', 'Exchange Rate');
  gen.section('Amounts', 'fa-calculator', 4, 'TOTALS');
  gen.c('AMOUNT', 'Amount (settles supplier)');
  gen.c('WHT_TAX_ID', 'Withholding Tax',
        p_lov => 'select tax_code || '' - '' || tax_name d, tax_id r from erp_taxes where company_id = :G_COMPANY_ID and tax_type = ''WHT'' order by 1');
  gen.c('WHT_AMOUNT', 'WHT Amount', p_required => false);
  gen.c('BANK_AMOUNT', 'Bank Amount', 'R');
  gen.section('Approval, Posting and Notes', 'fa-sticky-note-o', 12, 'OPEN');
  gen.c('APPROVED_BY', 'Approved By', 'R');
  gen.c('POSTED_BY', 'Posted By', 'R');
  gen.c('REMARKS', 'Remarks');
  r := gen.form(27, 'Payment', 'PUR_PAYMENTS', 'PAY_ID', 10, 'DRAFT,REJECTED', 'SAVE,AUTO_ALLOC,SUBMIT_DOC', 'fa-money');

  a := gen.action_bar(27);
  gen.item(27, a, 'P27_ACTION_REMARKS', 'Remarks (approval / rejection / cancellation reason)', 'NATIVE_TEXTAREA', 10,
           p_span => 12, p_new_line => true, p_height => 2);
  gen.button(27, a, 'BACK', 'Back to List', 10, p_url => 'f?p=&APP_ID.:26:&APP_SESSION.::&DEBUG.:::', p_position => 'PREVIOUS', p_icon => 'fa-chevron-left');
  gen.button(27, a, 'SAVE', 'Save', 20, p_hot => true, p_cond => c_edit, p_icon => 'fa-save');
  gen.button(27, a, 'AUTO_ALLOC', 'Auto-allocate to Invoices', 30, p_cond => ':P27_PAY_ID is not null and ' || c_edit, p_icon => 'fa-magic');
  gen.button(27, a, 'SUBMIT_DOC', 'Submit for Approval', 40, p_cond => ':P27_PAY_ID is not null and ' || c_edit, p_icon => 'fa-send');
  gen.button(27, a, 'APPROVE', 'Approve', 50, p_hot => true, p_cond => c_act, p_icon => 'fa-check');
  gen.button(27, a, 'REJECT', 'Reject', 60, p_danger => true, p_cond => c_act, p_icon => 'fa-times');
  gen.button(27, a, 'POST_DOC', 'Post Payment', 70, p_hot => true, p_cond => ':P27_STATUS = ''APPROVED''', p_icon => 'fa-check',
             p_confirm => 'Post this payment to the bank, the supplier ledger and accounts?');
  gen.button(27, a, 'CANCEL_DOC', 'Cancel Payment', 80, p_danger => true,
             p_cond => ':P27_STATUS in (''DRAFT'', ''SUBMITTED'', ''APPROVED'', ''REJECTED'')', p_confirm => 'Cancel this payment?');

  gen.reset_cols;
  gen.c('LINE_NO', '#', 'R');
  gen.c('INV_ID', 'Invoice',
        p_lov => 'select h.inv_no || '' / '' || h.supplier_inv_no || '' - open '' ||' || chr(10) ||
                 '       to_char(h.net_payable - h.paid_amount - h.returned_amount, ''FM999G999G999G990D00'') d, h.inv_id r' || chr(10) ||
                 '  from pur_inv_headers h' || chr(10) ||
                 ' where h.company_id = :G_COMPANY_ID and h.supplier_id = :P27_SUPPLIER_ID and h.status = ''POSTED''' || chr(10) ||
                 ' order by h.inv_date');
  gen.c('SUPPLIER_INV_NO', 'Supplier Inv. No.', 'R');
  gen.c('DUE_DATE', 'Due Date', 'R');
  gen.c('NET_PAYABLE', 'Invoice Amount', 'R');
  gen.c('BALANCE', 'Open Balance', 'R');
  gen.c('ALLOC_AMOUNT', 'Allocated (base)');
  r := gen.ig(27, 'Invoice Allocations', 'PUR_PAYMENT_ALLOCS', 'ALLOC_ID',
    'select a.alloc_id, a.line_no, a.inv_id, h.supplier_inv_no, h.due_date, h.net_payable,' || chr(10) ||
    '       h.net_payable - h.paid_amount - h.returned_amount balance, a.alloc_amount' || chr(10) ||
    '  from pur_payment_allocs a join pur_inv_headers h on h.inv_id = a.inv_id' || chr(10) ||
    ' where a.pay_id = :P27_PAY_ID order by a.line_no',
    20, 'PAY_ID', 'P27_PAY_ID', 'i:u:d', c_ro,
    p_cond => ':P27_PAY_ID is not null', p_add_label => 'Add Invoice', p_icon => 'fa-link');

  r := gen.ir(27, 'Approval History',
    'select level_no, action, action_by, action_at, remarks from erp_approval_history_v' || chr(10) ||
    ' where doc_type = ''PAY'' and doc_id = :P27_PAY_ID',
    30, p_cond => ':P27_PAY_ID is not null', p_search => false, p_sort => 'ACTION_AT', p_sort_dir => 'ASC',
    p_items_submit => 'P27_PAY_ID', p_rows => 10, p_icon => 'fa-history', p_collapse => 'E');
  r := gen.ir(27, 'Accounting Entry',
    'select line_no, account_code, account_name, debit, credit, narration from erp_gl_lines_v' || chr(10) ||
    ' where voucher_id = (select voucher_id from pur_payments where pay_id = :P27_PAY_ID)',
    40, p_cond => ':P27_STATUS = ''POSTED''', p_search => false, p_sort => 'LINE_NO', p_sort_dir => 'ASC',
    p_items_submit => 'P27_PAY_ID', p_rows => 20, p_icon => 'fa-book', p_collapse => 'C', p_sum => 'DEBIT,CREDIT');

  gen.process(27, 'Auto allocate', 'pur_payment.auto_allocate(:P27_PAY_ID);', 30, p_button => 'AUTO_ALLOC', p_success => 'Payment allocated to open invoices.');
  gen.process(27, 'Submit', 'pur_payment.submit(:P27_PAY_ID);', 30, p_button => 'SUBMIT_DOC', p_success => 'Payment submitted.');
  gen.process(27, 'Approve', 'pur_payment.approve(:P27_PAY_ID, :P27_ACTION_REMARKS);', 30, p_button => 'APPROVE', p_success => 'Payment approved.');
  gen.process(27, 'Reject', 'pur_payment.reject(:P27_PAY_ID, :P27_ACTION_REMARKS);', 30, p_button => 'REJECT', p_success => 'Payment rejected.');
  gen.process(27, 'Post', 'pur_payment.post(:P27_PAY_ID);', 30, p_button => 'POST_DOC', p_success => 'Payment posted.');
  gen.process(27, 'Cancel', 'pur_payment.cancel(:P27_PAY_ID, :P27_ACTION_REMARKS);', 30, p_button => 'CANCEL_DOC', p_success => 'Payment cancelled.');
  gen.branch(27, 'f?p=&APP_ID.:27:&APP_SESSION.::&DEBUG.:RP,27:P27_PAY_ID:&P27_PAY_ID.', 100);
  gen.finish_app;
end;
/

-- 28 Purchase Returns (list) -----------------------------------------------------------------
declare
  r number;
begin
  gen.start_app;
  gen.page(28, 'Purchase Returns', 'ERP User',
           p_help => 'Return rejected material from an inspection (no stock or accounting effect), return received material not yet invoiced (reverses GRNI), or raise a debit note against a posted invoice.');
  gen.kpi_strip(28, 'PRTN');
  r := gen.region(28, 'Create a Return', 5, p_icon => 'fa-plus-circle');
  gen.item(28, r, 'P28_IRN_ID', 'Rejected material on inspection', 'NATIVE_SELECT_LIST', 10,
    p_lov => 'select n.irn_no || '' - '' || s.supplier_name d, n.irn_id r' || chr(10) ||
             '  from pur_irn_headers n join erp_suppliers s on s.supplier_id = n.supplier_id' || chr(10) ||
             ' where n.company_id = :G_COMPANY_ID and n.status = ''POSTED''' || chr(10) ||
             '   and exists (select 1 from pur_irn_lines l where l.irn_id = n.irn_id and l.returned_qty < l.rejected_qty)' || chr(10) ||
             ' order by n.irn_id desc',
    p_span => 4, p_new_line => true);
  gen.item(28, r, 'P28_GRN_ID', 'Received, not invoiced (GRN)', 'NATIVE_SELECT_LIST', 20,
    p_lov => 'select g.grn_no || '' - '' || s.supplier_name d, g.grn_id r' || chr(10) ||
             '  from pur_grn_headers g join erp_suppliers s on s.supplier_id = g.supplier_id' || chr(10) ||
             ' where g.company_id = :G_COMPANY_ID and g.status = ''POSTED''' || chr(10) ||
             '   and exists (select 1 from pur_grn_lines l where l.grn_id = g.grn_id and l.qty > l.invoiced_qty + l.returned_qty)' || chr(10) ||
             ' order by g.grn_id desc',
    p_span => 4);
  gen.item(28, r, 'P28_INV_ID', 'Debit note on posted invoice', 'NATIVE_SELECT_LIST', 30,
    p_lov => 'select h.inv_no || '' / '' || h.supplier_inv_no || '' - '' || s.supplier_name d, h.inv_id r' || chr(10) ||
             '  from pur_inv_headers h join erp_suppliers s on s.supplier_id = h.supplier_id' || chr(10) ||
             ' where h.company_id = :G_COMPANY_ID and h.status = ''POSTED'' order by h.inv_id desc',
    p_span => 4);
  gen.button(28, r, 'CREATE_REJ', 'Return Rejected', 10, p_icon => 'fa-undo');
  gen.button(28, r, 'CREATE_GRN_RET', 'Return from GRN', 20, p_icon => 'fa-undo');
  gen.button(28, r, 'CREATE_DN', 'Raise Debit Note', 30, p_icon => 'fa-undo');
  gen.process(28, 'Rejected return', ':G_NEW_ID := pur_return.create_rejected(:P28_IRN_ID);', 10, p_button => 'CREATE_REJ', p_success => 'Return created.');
  gen.process(28, 'GRN return', ':G_NEW_ID := pur_return.create_from_grn(:P28_GRN_ID);', 10, p_button => 'CREATE_GRN_RET', p_success => 'Return created.');
  gen.process(28, 'Debit note', ':G_NEW_ID := pur_return.create_from_invoice(:P28_INV_ID);', 10, p_button => 'CREATE_DN', p_success => 'Debit note created.');
  gen.branch(28, 'f?p=&APP_ID.:29:&APP_SESSION.::&DEBUG.:RP,29:P29_RET_ID:&G_NEW_ID.', 10);
  r := gen.ir(28, 'Purchase Returns',
    'select r.ret_id, r.ret_no, r.ret_date, r.return_type, s.supplier_name, p.po_no, r.total_value, r.tax_amount, r.status, r.posted_by' || chr(10) ||
    '  from pur_returns r' || chr(10) ||
    '  join erp_suppliers s on s.supplier_id = r.supplier_id' || chr(10) ||
    '  join pur_po_headers p on p.po_id = r.po_id' || chr(10) ||
    ' where r.company_id = :G_COMPANY_ID',
    20, 29, 'P29_RET_ID', 'RET_ID', p_sort => 'RET_NO', p_labels => 'RET_NO=Return No.;PO_NO=PO No.', p_icon => 'fa-undo',
    p_sum => 'TOTAL_VALUE,TAX_AMOUNT');
  gen.finish_app;
end;
/

-- 29 Purchase Return ----------------------------------------------------------------------------
declare
  r number;
  a number;
begin
  gen.start_app;
  gen.page(29, 'Purchase Return', 'ERP User', p_parent => 28,
           p_help => 'Adjust the quantities to send back (delete lines not returned) and Post. Stock returns issue the material at cost; debit notes also reduce the invoice balance and reverse its input tax.');
  gen.doc_banner(29, 'PRTN', 'P29_RET_ID');
  gen.reset_cols;
  gen.section('Return Details', 'fa-undo', 8);
  gen.c('RET_NO', 'Return No.', 'R');
  gen.c('RET_DATE', 'Date');
  gen.c('STATUS', 'Status', 'R');
  gen.c('RETURN_TYPE', 'Return Type', 'R');
  gen.c('SUPPLIER_ID', 'Supplier', 'R');
  gen.c('PO_ID', 'Purchase Order', 'R');
  gen.c('IRN_ID', 'Inspection', 'R');
  gen.c('GRN_ID', 'GRN', 'R');
  gen.c('INV_ID', 'Invoice', 'R');
  gen.c('WAREHOUSE_ID', 'Warehouse', 'R');
  gen.c('VEHICLE_NO', 'Vehicle No.');
  gen.c('POSTED_BY', 'Posted By', 'R');
  gen.section('Return Value', 'fa-calculator', 4, 'TOTALS');
  gen.c('TAX_AMOUNT', 'Tax', 'R');
  gen.c('TOTAL_VALUE', 'Value', 'R');
  gen.section('Reason for Return', 'fa-comment-o', 12, 'OPEN');
  gen.c('REASON', 'Reason');
  r := gen.form(29, 'Return', 'PUR_RETURNS', 'RET_ID', 10, 'DRAFT', 'SAVE,POST_DOC', 'fa-undo');

  a := gen.action_bar(29);
  gen.button(29, a, 'BACK', 'Back to List', 10, p_url => 'f?p=&APP_ID.:28:&APP_SESSION.::&DEBUG.:::', p_position => 'PREVIOUS', p_icon => 'fa-chevron-left');
  gen.button(29, a, 'SAVE', 'Save', 20, p_hot => true, p_cond => ':P29_STATUS = ''DRAFT''', p_icon => 'fa-save');
  gen.button(29, a, 'POST_DOC', 'Post Return', 30, p_hot => true, p_cond => ':P29_STATUS = ''DRAFT''', p_icon => 'fa-check',
             p_confirm => 'Post this return?');
  gen.button(29, a, 'CANCEL_DOC', 'Cancel Return', 40, p_danger => true, p_cond => ':P29_STATUS = ''DRAFT''',
             p_confirm => 'Cancel this return?');

  gen.reset_cols;
  gen.c('LINE_NO', '#', 'R');
  gen.c('ITEM', 'Item', 'R');
  gen.c('QTY', 'Quantity');
  gen.c('UNIT_COST', 'Unit Cost (base)', 'R');
  gen.c('LINE_VALUE', 'Value', 'R');
  gen.c('TAX_AMOUNT', 'Tax', 'R');
  gen.c('REASON', 'Reason');
  r := gen.ig(29, 'Items Returned', 'PUR_RETURN_LINES', 'RET_LINE_ID',
    'select l.ret_line_id, l.line_no, i.item_code || '' - '' || i.item_name item, l.qty, l.unit_cost, l.line_value,' || chr(10) ||
    '       l.tax_amount, l.reason' || chr(10) ||
    '  from pur_return_lines l join erp_items i on i.item_id = l.item_id' || chr(10) ||
    ' where l.ret_id = :P29_RET_ID order by l.line_no',
    20, 'RET_ID', 'P29_RET_ID', 'u:d', 'nvl(:P29_STATUS, ''DRAFT'') <> ''DRAFT''',
    p_cond => ':P29_RET_ID is not null', p_icon => 'fa-list');

  r := gen.ir(29, 'Accounting Entry',
    'select line_no, account_code, account_name, debit, credit, narration from erp_gl_lines_v' || chr(10) ||
    ' where voucher_id = (select voucher_id from pur_returns where ret_id = :P29_RET_ID)',
    30, p_cond => ':P29_STATUS = ''POSTED''', p_search => false, p_sort => 'LINE_NO', p_sort_dir => 'ASC',
    p_items_submit => 'P29_RET_ID', p_rows => 20, p_icon => 'fa-book', p_collapse => 'C', p_sum => 'DEBIT,CREDIT');
  r := gen.ir(29, 'Stock Movements',
    'select txn_date, wh_name, item_code, item_name, txn_type, qty_in, qty_out, unit_cost, value_in, value_out' || chr(10) ||
    '  from erp_stock_card_v where doc_type = ''PRTN'' and doc_id = :P29_RET_ID',
    40, p_cond => ':P29_STATUS = ''POSTED''', p_search => false, p_items_submit => 'P29_RET_ID', p_rows => 20, p_icon => 'fa-cubes', p_collapse => 'C', p_sum => 'VALUE_IN,VALUE_OUT');

  gen.process(29, 'Post', 'pur_return.post(:P29_RET_ID);', 30, p_button => 'POST_DOC', p_success => 'Return posted.');
  gen.process(29, 'Cancel', 'pur_return.cancel(:P29_RET_ID);', 30, p_button => 'CANCEL_DOC', p_success => 'Return cancelled.');
  gen.branch(29, 'f?p=&APP_ID.:29:&APP_SESSION.::&DEBUG.:RP,29:P29_RET_ID:&P29_RET_ID.', 100);
  gen.finish_app;
end;
/
