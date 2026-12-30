-- =============================================================================
-- VisionFlow ERP - Production: security, menu and pages 140-150 of app 110951.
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
  scheme(15, 'Production User', 'PRODUCTION_USER,PRODUCTION_MANAGER,STORE_KEEPER,ACCOUNTANT,FINANCE_MANAGER,ERP_ADMIN',
         'You need a production role to open this page.');
  scheme(16, 'Production Manager', 'PRODUCTION_MANAGER,ERP_ADMIN', 'Only a production manager can open this page.');
  gen.nav(270, 40, 'Production', null, 'fa-industry', p_auth => 'Production User');
  gen.nav(271, 1, 'Bills of Material',       140, null, 270, '140,141', 'Production User');
  gen.nav(272, 2, 'Production Orders',       142, null, 270, '142,143', 'Production User');
  gen.nav(273, 3, 'Material Issues',         144, null, 270, '144,145', 'Production User');
  gen.nav(274, 4, 'Finished Goods Receipts', 146, null, 270, '146,147', 'Production User');
  gen.nav(275, 5, 'Material Requirements',   148, null, 270, p_auth => 'Production User');
  gen.nav(276, 6, 'Production Report',       149, null, 270, p_auth => 'Production User');
  gen.nav(277, 7, 'Production Settings',     150, null, 270, p_auth => 'Production Manager');
  gen.finish_app;
end;
/

-- 140 / 141 Bills of material ------------------------------------------------------
declare
  r number;
  a number;
  c_item  constant varchar2(300) := 'select item_code || '' - '' || item_name d, item_id r from erp_items where company_id = :G_COMPANY_ID and item_type = ''STOCK'' and is_active = ''Y'' order by 1';
  c_edit  constant varchar2(100) := 'nvl(:P141_STATUS, ''DRAFT'') = ''DRAFT''';
  c_mgr   constant varchar2(100) := 'erp_sec.has_role_yn(''PRODUCTION_MANAGER'', :G_COMPANY_ID) = ''Y''';
  c_ban   constant varchar2(100) := '#DEFAULT#:t-Region--removeHeader js-removeLandmark:t-Region--noUI';
begin
  gen.start_app;
  gen.page(140, 'Bills of Material', 'Production User',
           p_help => 'What goes into each product. Only an active bill of materials can be produced.');
  r := gen.ir(140, 'Bills of Material',
    'select b.bom_id, b.bom_no, b.bom_date, i.item_code || '' - '' || i.item_name product, b.output_qty,' || chr(10) ||
    '       (select count(*) from pm_bom_line l where l.bom_id = b.bom_id) components, b.labour_cost, b.overhead_cost,' || chr(10) ||
    '       erp_app.badge(b.status) state' || chr(10) ||
    '  from pm_bom b join erp_items i on i.item_id = b.item_id where b.company_id = :G_COMPANY_ID',
    10, p_link_page => 141, p_link_items => 'P141_BOM_ID', p_link_cols => 'BOM_ID', p_sort => 'BOM_NO', p_html_cols => 'STATE',
    p_labels => 'BOM_NO=BOM No.;BOM_DATE=Date;OUTPUT_QTY=Batch Qty;LABOUR_COST=Labour;OVERHEAD_COST=Overhead;STATE=Status',
    p_icon => 'fa-sitemap');
  gen.button(140, r, 'CREATE', 'New BOM', 10, p_icon => 'fa-plus',
             p_url => 'f?p=&APP_ID.:141:&APP_SESSION.::&DEBUG.:RP,141::', p_position => 'RIGHT_OF_IR_SEARCH_BAR');

  gen.page(141, 'Bill of Materials', 'Production User', p_parent => 140,
           p_help => 'Enter the product, the quantity one batch makes and the batch labour and overhead. Save, add the components, then Activate.');
  r := gen.region(141, 'Document', 5, 'NATIVE_DYNAMIC_CONTENT', p_source => 'return pkg_production_ui.banner(''BOM'', :P141_BOM_ID);',
                  p_language => 'PLSQL', p_static_id => 'erp_banner', p_items_submit => 'P141_BOM_ID', p_options => c_ban, p_css => 'erp-banner-region');
  gen.reset_cols;
  gen.section('Product', 'fa-cube', 12);
  gen.c('BOM_NO', 'BOM No.', 'R');
  gen.c('BOM_DATE', 'Date');
  gen.c('STATUS', 'Status', 'R');
  gen.c('ITEM_ID', 'Finished Product', p_lov => c_item, p_width => 8);
  gen.c('OUTPUT_QTY', 'Quantity per Batch');
  gen.c('LABOUR_COST', 'Labour Cost per Batch');
  gen.c('OVERHEAD_COST', 'Overhead per Batch');
  gen.c('DESCRIPTION', 'Description');
  gen.c('REMARKS', 'Remarks', p_width => 12);
  r := gen.form(141, 'Bill of Materials', 'PM_BOM', 'BOM_ID', 10, 'DRAFT', 'SAVE,ACTIVATE', 'fa-sitemap');

  a := gen.action_bar(141);
  gen.item(141, a, 'P141_NEW_ID', null, 'NATIVE_HIDDEN', 20);
  gen.button(141, a, 'BACK', 'Back to List', 10, p_url => 'f?p=&APP_ID.:140:&APP_SESSION.::&DEBUG.:::', p_position => 'PREVIOUS');
  gen.button(141, a, 'SAVE', 'Save', 20, p_hot => true, p_cond => c_edit);
  gen.button(141, a, 'ACTIVATE', 'Activate', 30, p_icon => 'fa-check',
             p_cond => ':P141_BOM_ID is not null and :P141_STATUS in (''DRAFT'', ''INACTIVE'') and ' || c_mgr);
  gen.button(141, a, 'COPY_DOC', 'Copy as New', 40, p_icon => 'fa-copy', p_cond => ':P141_BOM_ID is not null and ' || c_mgr);
  gen.button(141, a, 'DEACTIVATE', 'Deactivate', 90, p_danger => true, p_confirm => 'Deactivate this bill of materials?',
             p_cond => ':P141_STATUS = ''ACTIVE'' and ' || c_mgr);

  gen.reset_cols;
  gen.c('LINE_NO', '#', 'R');
  gen.c('ITEM_ID', 'Component', p_lov => c_item);
  gen.c('QTY', 'Quantity per Batch');
  gen.c('SCRAP_PCT', 'Scrap %');
  gen.c('REMARKS', 'Remarks');
  r := gen.ig(141, 'Components', 'PM_BOM_LINE', 'BOM_LINE_ID',
    'select bom_line_id, line_no, item_id, qty, scrap_pct, remarks from pm_bom_line where bom_id = :P141_BOM_ID order by line_no',
    20, 'BOM_ID', 'P141_BOM_ID', p_ro_cond => 'nvl(:P141_STATUS, ''DRAFT'') <> ''DRAFT''', p_cond => ':P141_BOM_ID is not null',
    p_add_label => 'Add Component', p_icon => 'fa-list');

  gen.process(141, 'Activate', 'pkg_production.bom_activate(:P141_BOM_ID);', 30, p_button => 'ACTIVATE', p_success => 'Bill of materials activated.');
  gen.process(141, 'Deactivate', 'pkg_production.bom_deactivate(:P141_BOM_ID);', 30, p_button => 'DEACTIVATE', p_success => 'Bill of materials deactivated.');
  gen.process(141, 'Copy', ':P141_NEW_ID := pkg_production.bom_copy(:P141_BOM_ID);', 30, p_button => 'COPY_DOC');
  gen.branch(141, 'f?p=&APP_ID.:141:&APP_SESSION.::&DEBUG.:RP,141:P141_BOM_ID:&P141_NEW_ID.', 10, p_button => 'COPY_DOC');
  gen.branch(141, 'f?p=&APP_ID.:141:&APP_SESSION.::&DEBUG.:RP,141:P141_BOM_ID:&P141_BOM_ID.', 100);
  gen.finish_app;
end;
/

-- 142 / 143 Production orders ----------------------------------------------------------
declare
  r number;
  a number;
  c_bom  constant varchar2(400) := 'select b.bom_no || '' - '' || i.item_name d, b.bom_id r from pm_bom b join erp_items i on i.item_id = b.item_id where b.company_id = :G_COMPANY_ID and b.status = ''ACTIVE'' order by 1';
  c_boma constant varchar2(200) := 'select bom_no d, bom_id r from pm_bom where company_id = :G_COMPANY_ID order by 1';
  c_item constant varchar2(300) := 'select item_code || '' - '' || item_name d, item_id r from erp_items where company_id = :G_COMPANY_ID and item_type = ''STOCK'' order by 1';
  c_wh   constant varchar2(300) := 'select wh_code || '' - '' || wh_name d, warehouse_id r from erp_warehouses where company_id = :G_COMPANY_ID and is_active = ''Y'' order by 1';
  c_mgr  constant varchar2(100) := 'erp_sec.has_role_yn(''PRODUCTION_MANAGER'', :G_COMPANY_ID) = ''Y''';
  c_sk   constant varchar2(200) := '(erp_sec.has_role_yn(''STORE_KEEPER'', :G_COMPANY_ID) = ''Y'' or erp_sec.has_role_yn(''PRODUCTION_MANAGER'', :G_COMPANY_ID) = ''Y'')';
  c_open constant varchar2(100) := ':P143_STATUS in (''RELEASED'', ''IN_PROGRESS'')';
  c_ban  constant varchar2(100) := '#DEFAULT#:t-Region--removeHeader js-removeLandmark:t-Region--noUI';
begin
  gen.start_app;
  gen.page(142, 'Production Orders', 'Production User',
           p_help => 'Pick an active bill of materials and a quantity to create an order; its materials are calculated for you.');
  r := gen.region(142, 'New Production Order', 5, p_cond => c_sk, p_icon => 'fa-plus');
  gen.item(142, r, 'P142_BOM_ID', 'Bill of Materials', 'NATIVE_SELECT_LIST', 10, p_lov => c_bom, p_span => 4, p_new_line => true);
  gen.item(142, r, 'P142_QTY', 'Quantity to Produce', 'NATIVE_NUMBER_FIELD', 20, p_span => 2);
  gen.item(142, r, 'P142_RM_WH', 'Material Warehouse', 'NATIVE_SELECT_LIST', 30, p_lov => c_wh, p_span => 3,
           p_help => 'Left empty, the branch''s warehouse is used.');
  gen.item(142, r, 'P142_FG_WH', 'Finished Goods Warehouse', 'NATIVE_SELECT_LIST', 40, p_lov => c_wh, p_span => 3);
  gen.item(142, r, 'P142_NEW_ID', null, 'NATIVE_HIDDEN', 50);
  gen.button(142, r, 'CREATE_ORDER', 'Create Order', 10, p_hot => true, p_icon => 'fa-plus');
  r := gen.ir(142, 'Production Orders',
    'select order_id, order_no, order_date, due_date, item_code || '' - '' || item_name product, qty_planned, qty_produced,' || chr(10) ||
    '       wip_balance, erp_app.badge(status) state from pm_order_status_v where company_id = :G_COMPANY_ID',
    10, p_link_page => 143, p_link_items => 'P143_ORDER_ID', p_link_cols => 'ORDER_ID', p_sort => 'ORDER_NO', p_html_cols => 'STATE',
    p_labels => 'ORDER_NO=Order No.;ORDER_DATE=Date;DUE_DATE=Due;QTY_PLANNED=Planned;QTY_PRODUCED=Produced;WIP_BALANCE=Work in Progress;STATE=Status',
    p_icon => 'fa-industry');
  gen.process(142, 'Create order',
    ':P142_NEW_ID := pkg_production.order_create(:P142_BOM_ID, to_number(:P142_QTY), :P142_RM_WH, :P142_FG_WH);', 30, p_button => 'CREATE_ORDER');
  gen.branch(142, 'f?p=&APP_ID.:143:&APP_SESSION.::&DEBUG.:RP,143:P143_ORDER_ID:&P142_NEW_ID.', 10, p_button => 'CREATE_ORDER');

  gen.page(143, 'Production Order', 'Production User', p_parent => 142,
           p_help => 'Release the order, issue its materials, then receive the finished goods. Close an order that will not be completed.');
  r := gen.region(143, 'Document', 5, 'NATIVE_DYNAMIC_CONTENT', p_source => 'return pkg_production_ui.banner(''PRD'', :P143_ORDER_ID);',
                  p_language => 'PLSQL', p_static_id => 'erp_banner', p_items_submit => 'P143_ORDER_ID', p_options => c_ban, p_css => 'erp-banner-region');
  gen.reset_cols;
  gen.section('Order', 'fa-industry', 12);
  gen.c('ORDER_NO', 'Order No.', 'R');
  gen.c('ORDER_DATE', 'Date');
  gen.c('DUE_DATE', 'Due Date');
  gen.c('STATUS', 'Status', 'R');
  gen.c('BOM_ID', 'Bill of Materials', 'R', p_lov => c_boma);
  gen.c('ITEM_ID', 'Product', 'R', p_lov => c_item);
  gen.c('QTY_PLANNED', 'Planned Quantity');
  gen.c('QTY_PRODUCED', 'Produced', 'R');
  gen.c('RM_WAREHOUSE_ID', 'Material Warehouse', p_lov => c_wh);
  gen.c('FG_WAREHOUSE_ID', 'Finished Goods Warehouse', p_lov => c_wh);
  gen.c('REMARKS', 'Remarks', p_width => 12);
  gen.c('CANCEL_REASON', 'Reason for Closing or Cancelling', 'R', p_width => 12);
  r := gen.form(143, 'Production Order', 'PM_ORDER', 'ORDER_ID', 10, 'DRAFT', 'SAVE,RELEASE', 'fa-industry');

  a := gen.action_bar(143);
  gen.item(143, a, 'P143_ACTION_REMARKS', 'Reason (needed to close or cancel)', 'NATIVE_TEXTAREA', 10, p_span => 12, p_new_line => true, p_height => 2);
  gen.item(143, a, 'P143_NEW_ID', null, 'NATIVE_HIDDEN', 20);
  gen.item(143, a, 'P143_OLD_QTY', null, 'NATIVE_HIDDEN', 30);
  gen.button(143, a, 'BACK', 'Back to List', 10, p_url => 'f?p=&APP_ID.:142:&APP_SESSION.::&DEBUG.:::', p_position => 'PREVIOUS');
  gen.button(143, a, 'SAVE', 'Save', 20, p_hot => true, p_cond => ':P143_ORDER_ID is not null and :P143_STATUS = ''DRAFT''');
  gen.button(143, a, 'RELEASE', 'Release', 30, p_icon => 'fa-check', p_cond => ':P143_ORDER_ID is not null and :P143_STATUS = ''DRAFT'' and ' || c_mgr);
  gen.button(143, a, 'ISSUE_MAT', 'Issue Material', 40, p_icon => 'fa-sign-out', p_cond => c_open || ' and ' || c_sk);
  gen.button(143, a, 'RECEIVE_FG', 'Receive Finished Goods', 50, p_hot => true, p_icon => 'fa-inbox', p_cond => c_open || ' and ' || c_sk);
  gen.button(143, a, 'CLOSE_DOC', 'Close Order', 60, p_confirm => 'Close this order? Cost left in work in progress is written off.',
             p_cond => c_open || ' and ' || c_mgr);
  gen.button(143, a, 'CANCEL_DOC', 'Cancel Order', 90, p_danger => true, p_confirm => 'Cancel this order?',
             p_cond => ':P143_STATUS in (''DRAFT'', ''RELEASED'', ''IN_PROGRESS'') and ' || c_mgr);

  gen.reset_cols;
  gen.c('LINE_NO', '#', 'R');
  gen.c('ITEM_ID', 'Material', p_lov => c_item);
  gen.c('REQUIRED_QTY', 'Required');
  gen.c('ISSUED_QTY', 'Issued', 'R');
  gen.c('REMARKS', 'Remarks');
  r := gen.ig(143, 'Materials', 'PM_ORDER_MATERIAL', 'MATERIAL_ID',
    'select material_id, line_no, item_id, required_qty, issued_qty, remarks from pm_order_material where order_id = :P143_ORDER_ID order by line_no',
    20, 'ORDER_ID', 'P143_ORDER_ID', p_ro_cond => 'nvl(:P143_STATUS, ''DRAFT'') <> ''DRAFT''', p_cond => ':P143_ORDER_ID is not null',
    p_add_label => 'Add Material', p_icon => 'fa-list');
  r := gen.ir(143, 'Material Issues',
    'select txn_id, txn_no, txn_date, material_cost, erp_app.badge(status) state from pm_txn where order_id = :P143_ORDER_ID and txn_type = ''ISSUE''',
    30, p_link_page => 145, p_link_items => 'P145_TXN_ID', p_link_cols => 'TXN_ID', p_sort => 'TXN_NO', p_html_cols => 'STATE',
    p_labels => 'TXN_NO=Issue No.;TXN_DATE=Date;MATERIAL_COST=Material Cost;STATE=Status', p_search => false,
    p_items_submit => 'P143_ORDER_ID', p_cond => ':P143_ORDER_ID is not null');
  r := gen.ir(143, 'Finished Goods Receipts',
    'select txn_id, txn_no, txn_date, qty, total_cost, erp_app.badge(status) state from pm_txn where order_id = :P143_ORDER_ID and txn_type = ''OUTPUT''',
    40, p_link_page => 147, p_link_items => 'P147_TXN_ID', p_link_cols => 'TXN_ID', p_sort => 'TXN_NO', p_html_cols => 'STATE',
    p_labels => 'TXN_NO=Receipt No.;TXN_DATE=Date;QTY=Quantity;TOTAL_COST=Cost;STATE=Status', p_search => false,
    p_items_submit => 'P143_ORDER_ID', p_cond => ':P143_ORDER_ID is not null');

  gen.process(143, 'Remember quantity', 'select max(qty_planned) into :P143_OLD_QTY from pm_order where order_id = :P143_ORDER_ID;', 20,
              p_point => 'BEFORE_HEADER');
  -- a changed quantity recalculates the materials before anything else happens
  gen.process(143, 'Recalculate materials',
    'for o in (select qty_planned, status from pm_order where order_id = :P143_ORDER_ID) loop' || chr(10) ||
    '  if o.status = ''DRAFT'' and o.qty_planned <> to_number(:P143_OLD_QTY) then pkg_production.order_explode(:P143_ORDER_ID); end if;' || chr(10) ||
    'end loop;', 20, p_cond => ':REQUEST in (''SAVE'', ''RELEASE'')');
  gen.process(143, 'Release', 'pkg_production.order_release(:P143_ORDER_ID);', 30, p_button => 'RELEASE', p_success => 'Order released.');
  gen.process(143, 'Issue', ':P143_NEW_ID := pkg_production.issue_create(:P143_ORDER_ID);', 30, p_button => 'ISSUE_MAT');
  gen.process(143, 'Receive', ':P143_NEW_ID := pkg_production.output_create(:P143_ORDER_ID);', 30, p_button => 'RECEIVE_FG');
  gen.process(143, 'Close', 'pkg_production.order_close(:P143_ORDER_ID, :P143_ACTION_REMARKS);', 30, p_button => 'CLOSE_DOC', p_success => 'Order closed.');
  gen.process(143, 'Cancel', 'pkg_production.order_cancel(:P143_ORDER_ID, :P143_ACTION_REMARKS);', 30, p_button => 'CANCEL_DOC', p_success => 'Order cancelled.');
  gen.branch(143, 'f?p=&APP_ID.:145:&APP_SESSION.::&DEBUG.:RP,145:P145_TXN_ID:&P143_NEW_ID.', 10, p_button => 'ISSUE_MAT');
  gen.branch(143, 'f?p=&APP_ID.:147:&APP_SESSION.::&DEBUG.:RP,147:P147_TXN_ID:&P143_NEW_ID.', 10, p_button => 'RECEIVE_FG');
  gen.branch(143, 'f?p=&APP_ID.:143:&APP_SESSION.::&DEBUG.:RP,143:P143_ORDER_ID:&P143_ORDER_ID.', 100);
  gen.finish_app;
end;
/

-- 144 / 145 Material issues -----------------------------------------------------------
declare
  r number;
  a number;
  c_ord  constant varchar2(300) := 'select order_no d, order_id r from pm_order where company_id = :G_COMPANY_ID order by 1';
  c_wh   constant varchar2(300) := 'select wh_code || '' - '' || wh_name d, warehouse_id r from erp_warehouses where company_id = :G_COMPANY_ID order by 1';
  c_mat  constant varchar2(500) := 'select m.line_no || ''. '' || i.item_code || '' - '' || i.item_name d, m.material_id r from pm_order_material m join erp_items i on i.item_id = m.item_id where m.order_id = :P145_ORDER_ID order by m.line_no';
  c_mgr  constant varchar2(100) := 'erp_sec.has_role_yn(''PRODUCTION_MANAGER'', :G_COMPANY_ID) = ''Y''';
  c_sk   constant varchar2(200) := '(erp_sec.has_role_yn(''STORE_KEEPER'', :G_COMPANY_ID) = ''Y'' or erp_sec.has_role_yn(''PRODUCTION_MANAGER'', :G_COMPANY_ID) = ''Y'')';
  c_ban  constant varchar2(100) := '#DEFAULT#:t-Region--removeHeader js-removeLandmark:t-Region--noUI';
  c_edit constant varchar2(100) := ':P145_TXN_ID is not null and :P145_STATUS = ''DRAFT''';
begin
  gen.start_app;
  gen.page(144, 'Material Issues', 'Production User', p_help => 'Raw material sent from the store to production. Start one from a released production order.');
  r := gen.ir(144, 'Material Issues',
    'select t.txn_id, t.txn_no, t.txn_date, o.order_no, i.item_code || '' - '' || i.item_name product, t.material_cost, erp_app.badge(t.status) state' || chr(10) ||
    '  from pm_txn t join pm_order o on o.order_id = t.order_id join erp_items i on i.item_id = o.item_id' || chr(10) ||
    ' where t.company_id = :G_COMPANY_ID and t.txn_type = ''ISSUE''',
    10, p_link_page => 145, p_link_items => 'P145_TXN_ID', p_link_cols => 'TXN_ID', p_sort => 'TXN_NO', p_html_cols => 'STATE',
    p_labels => 'TXN_NO=Issue No.;TXN_DATE=Date;ORDER_NO=Production Order;MATERIAL_COST=Material Cost;STATE=Status', p_icon => 'fa-sign-out');

  gen.page(145, 'Material Issue', 'Production User', p_parent => 144,
           p_help => 'Check the quantities, save the grid, then Post. Posting takes the material out of stock at average cost.');
  r := gen.region(145, 'Document', 5, 'NATIVE_DYNAMIC_CONTENT', p_source => 'return pkg_production_ui.banner(''PMI'', :P145_TXN_ID);',
                  p_language => 'PLSQL', p_static_id => 'erp_banner', p_items_submit => 'P145_TXN_ID', p_options => c_ban, p_css => 'erp-banner-region');
  gen.reset_cols;
  gen.section('Issue', 'fa-sign-out', 12);
  gen.c('TXN_NO', 'Issue No.', 'R');
  gen.c('TXN_DATE', 'Date');
  gen.c('STATUS', 'Status', 'R');
  gen.c('ORDER_ID', 'Production Order', 'R', p_lov => c_ord);
  gen.c('WAREHOUSE_ID', 'From Warehouse', p_lov => c_wh);
  gen.c('REMARKS', 'Remarks', p_width => 12);
  gen.c('CANCEL_REASON', 'Reason for Cancelling', 'R', p_width => 12);
  r := gen.form(145, 'Material Issue', 'PM_TXN', 'TXN_ID', 10, 'DRAFT', 'SAVE,POST_DOC', 'fa-sign-out');

  a := gen.action_bar(145);
  gen.item(145, a, 'P145_ACTION_REMARKS', 'Reason (needed to cancel)', 'NATIVE_TEXTAREA', 10, p_span => 12, p_new_line => true, p_height => 2);
  gen.button(145, a, 'BACK', 'Back to List', 10, p_url => 'f?p=&APP_ID.:144:&APP_SESSION.::&DEBUG.:::', p_position => 'PREVIOUS');
  gen.button(145, a, 'SAVE', 'Save', 20, p_hot => true, p_cond => c_edit || ' and ' || c_sk);
  gen.button(145, a, 'POST_DOC', 'Post Issue', 30, p_icon => 'fa-check', p_cond => c_edit || ' and ' || c_sk,
             p_confirm => 'Post this issue? The material leaves stock.');
  gen.button(145, a, 'CANCEL_DOC', 'Cancel Issue', 90, p_danger => true, p_confirm => 'Cancel this material issue?',
             p_cond => '(' || c_edit || ' and ' || c_sk || ') or (:P145_STATUS = ''POSTED'' and ' || c_mgr || ')');

  gen.reset_cols;
  gen.c('LINE_NO', '#', 'R');
  gen.c('MATERIAL_ID', 'Material', p_lov => c_mat);
  gen.c('QTY', 'Issue Quantity');
  gen.c('COST', 'Cost', 'R');
  r := gen.ig(145, 'Materials', 'PM_TXN_LINE', 'TXN_LINE_ID',
    'select txn_line_id, line_no, material_id, qty, cost from pm_txn_line where txn_id = :P145_TXN_ID order by line_no',
    20, 'TXN_ID', 'P145_TXN_ID', p_ro_cond => 'nvl(:P145_STATUS, ''DRAFT'') <> ''DRAFT''', p_cond => ':P145_TXN_ID is not null',
    p_add_label => 'Add Line', p_icon => 'fa-list');

  gen.process(145, 'Post', 'pkg_production.txn_post(:P145_TXN_ID);', 30, p_button => 'POST_DOC', p_success => 'Material issue posted.');
  gen.process(145, 'Cancel', 'pkg_production.txn_cancel(:P145_TXN_ID, :P145_ACTION_REMARKS);', 30, p_button => 'CANCEL_DOC', p_success => 'Material issue cancelled.');
  gen.branch(145, 'f?p=&APP_ID.:145:&APP_SESSION.::&DEBUG.:RP,145:P145_TXN_ID:&P145_TXN_ID.', 100);
  gen.finish_app;
end;
/

-- 146 / 147 Finished goods receipts -----------------------------------------------------
declare
  r number;
  a number;
  c_ord  constant varchar2(300) := 'select order_no d, order_id r from pm_order where company_id = :G_COMPANY_ID order by 1';
  c_wh   constant varchar2(300) := 'select wh_code || '' - '' || wh_name d, warehouse_id r from erp_warehouses where company_id = :G_COMPANY_ID order by 1';
  c_yn   constant varchar2(100) := 'select ''Yes'' d, ''Y'' r from dual union all select ''No'', ''N'' from dual';
  c_mgr  constant varchar2(100) := 'erp_sec.has_role_yn(''PRODUCTION_MANAGER'', :G_COMPANY_ID) = ''Y''';
  c_sk   constant varchar2(200) := '(erp_sec.has_role_yn(''STORE_KEEPER'', :G_COMPANY_ID) = ''Y'' or erp_sec.has_role_yn(''PRODUCTION_MANAGER'', :G_COMPANY_ID) = ''Y'')';
  c_ban  constant varchar2(100) := '#DEFAULT#:t-Region--removeHeader js-removeLandmark:t-Region--noUI';
  c_edit constant varchar2(100) := ':P147_TXN_ID is not null and :P147_STATUS = ''DRAFT''';
begin
  gen.start_app;
  gen.page(146, 'Finished Goods Receipts', 'Production User', p_help => 'Products received into the store from production. Start one from a released production order.');
  r := gen.ir(146, 'Finished Goods Receipts',
    'select t.txn_id, t.txn_no, t.txn_date, o.order_no, i.item_code || '' - '' || i.item_name product, t.qty, t.total_cost, erp_app.badge(t.status) state' || chr(10) ||
    '  from pm_txn t join pm_order o on o.order_id = t.order_id join erp_items i on i.item_id = o.item_id' || chr(10) ||
    ' where t.company_id = :G_COMPANY_ID and t.txn_type = ''OUTPUT''',
    10, p_link_page => 147, p_link_items => 'P147_TXN_ID', p_link_cols => 'TXN_ID', p_sort => 'TXN_NO', p_html_cols => 'STATE',
    p_labels => 'TXN_NO=Receipt No.;TXN_DATE=Date;ORDER_NO=Production Order;QTY=Quantity;TOTAL_COST=Cost;STATE=Status', p_icon => 'fa-inbox');

  gen.page(147, 'Finished Goods Receipt', 'Production User', p_parent => 146,
           p_help => 'Enter the quantity made, Save, then Post. The last receipt of an order takes all the cost left in work in progress.');
  r := gen.region(147, 'Document', 5, 'NATIVE_DYNAMIC_CONTENT', p_source => 'return pkg_production_ui.banner(''PFG'', :P147_TXN_ID);',
                  p_language => 'PLSQL', p_static_id => 'erp_banner', p_items_submit => 'P147_TXN_ID', p_options => c_ban, p_css => 'erp-banner-region');
  gen.reset_cols;
  gen.section('Receipt', 'fa-inbox', 12);
  gen.c('TXN_NO', 'Receipt No.', 'R');
  gen.c('TXN_DATE', 'Date');
  gen.c('STATUS', 'Status', 'R');
  gen.c('ORDER_ID', 'Production Order', 'R', p_lov => c_ord);
  gen.c('WAREHOUSE_ID', 'Into Warehouse', p_lov => c_wh);
  gen.c('QTY', 'Quantity Produced');
  gen.c('IS_FINAL', 'Last Receipt of the Order', p_lov => c_yn);
  gen.c('LABOUR_COST', 'Labour Cost');
  gen.c('OVERHEAD_COST', 'Overhead Cost');
  gen.c('MATERIAL_COST', 'Material Cost', 'R');
  gen.c('TOTAL_COST', 'Total Cost', 'R');
  gen.c('REMARKS', 'Remarks', p_width => 12);
  gen.c('CANCEL_REASON', 'Reason for Cancelling', 'R', p_width => 12);
  r := gen.form(147, 'Finished Goods Receipt', 'PM_TXN', 'TXN_ID', 10, 'DRAFT', 'SAVE,POST_DOC', 'fa-inbox');

  a := gen.action_bar(147);
  gen.item(147, a, 'P147_ACTION_REMARKS', 'Reason (needed to cancel)', 'NATIVE_TEXTAREA', 10, p_span => 12, p_new_line => true, p_height => 2);
  gen.button(147, a, 'BACK', 'Back to List', 10, p_url => 'f?p=&APP_ID.:146:&APP_SESSION.::&DEBUG.:::', p_position => 'PREVIOUS');
  gen.button(147, a, 'SAVE', 'Save', 20, p_hot => true, p_cond => c_edit || ' and ' || c_sk);
  gen.button(147, a, 'POST_DOC', 'Post Receipt', 30, p_icon => 'fa-check', p_cond => c_edit || ' and ' || c_sk,
             p_confirm => 'Post this receipt? The products enter stock.');
  gen.button(147, a, 'CANCEL_DOC', 'Cancel Receipt', 90, p_danger => true, p_confirm => 'Cancel this receipt?',
             p_cond => '(' || c_edit || ' and ' || c_sk || ') or (:P147_STATUS = ''POSTED'' and ' || c_mgr || ')');

  gen.process(147, 'Post', 'pkg_production.txn_post(:P147_TXN_ID);', 30, p_button => 'POST_DOC', p_success => 'Receipt posted.');
  gen.process(147, 'Cancel', 'pkg_production.txn_cancel(:P147_TXN_ID, :P147_ACTION_REMARKS);', 30, p_button => 'CANCEL_DOC', p_success => 'Receipt cancelled.');
  gen.branch(147, 'f?p=&APP_ID.:147:&APP_SESSION.::&DEBUG.:RP,147:P147_TXN_ID:&P147_TXN_ID.', 100);
  gen.finish_app;
end;
/

-- 148 Material requirements, 149 Production report, 150 Settings ---------------------------
declare
  r number;
  c_acc constant varchar2(300) := 'select account_code || '' - '' || account_name d, account_id r from erp_gl_accounts where company_id = :G_COMPANY_ID and is_postable = ''Y'' and is_active = ''Y'' order by 1';
begin
  gen.start_app;
  gen.page(148, 'Material Requirements', 'Production User', p_help => 'What the open production orders still need, against the stock on hand.');
  r := gen.ir(148, 'Material Requirements',
    'select item_code, item_name, warehouse, uom_code, open_orders, required_qty, issued_qty, pending_qty, on_hand, shortage_qty' || chr(10) ||
    '  from pm_material_requirement_v where company_id = :G_COMPANY_ID',
    10, p_sort => 'SHORTAGE_QTY',
    p_labels => 'ITEM_CODE=Code;ITEM_NAME=Material;UOM_CODE=Unit;OPEN_ORDERS=Open Orders;REQUIRED_QTY=Required;ISSUED_QTY=Issued;PENDING_QTY=Still Needed;ON_HAND=On Hand;SHORTAGE_QTY=Short',
    p_icon => 'fa-list-alt');

  gen.page(149, 'Production Report', 'Production User', p_help => 'Quantities, cost and work in progress of every production order.');
  r := gen.ir(149, 'Production Report',
    'select order_no, order_date, item_code, item_name, qty_planned, qty_produced, qty_pending, material_issued, labour, overhead,' || chr(10) ||
    '       output_cost, unit_cost, wip_balance, erp_app.badge(status) state from pm_order_status_v where company_id = :G_COMPANY_ID',
    10, p_sort => 'ORDER_NO', p_html_cols => 'STATE', p_sum => 'MATERIAL_ISSUED,LABOUR,OVERHEAD,OUTPUT_COST,WIP_BALANCE',
    p_labels => 'ORDER_NO=Order No.;ORDER_DATE=Date;ITEM_CODE=Code;ITEM_NAME=Product;QTY_PLANNED=Planned;QTY_PRODUCED=Produced;QTY_PENDING=Pending;MATERIAL_ISSUED=Material;LABOUR=Labour;OVERHEAD=Overhead;OUTPUT_COST=Output Cost;UNIT_COST=Unit Cost;WIP_BALANCE=Work in Progress;STATE=Status',
    p_icon => 'fa-bar-chart');

  gen.page(150, 'Production Settings', 'Production Manager', p_help => 'The ledger accounts that production posts to.');
  gen.reset_cols;
  gen.c('WIP_ACCOUNT_ID', 'Work in Progress', p_lov => c_acc);
  gen.c('LABOUR_ACCOUNT_ID', 'Labour Absorbed', p_lov => c_acc);
  gen.c('OVERHEAD_ACCOUNT_ID', 'Overhead Absorbed', p_lov => c_acc);
  gen.c('VARIANCE_ACCOUNT_ID', 'Production Variance', p_lov => c_acc);
  r := gen.ig(150, 'Posting Accounts', 'PM_SETTINGS', 'COMPANY_ID',
    'select company_id, wip_account_id, labour_account_id, overhead_account_id, variance_account_id from pm_settings where company_id = :G_COMPANY_ID',
    10, p_ops => 'u', p_company => false, p_icon => 'fa-sliders');
  gen.finish_app;
end;
/
