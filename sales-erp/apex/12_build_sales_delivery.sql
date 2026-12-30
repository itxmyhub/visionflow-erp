-- =============================================================================
-- Sales module - APEX slice 3: delivery challan and outward gate pass screens
-- (pages 130-133) of application 110951. Uses the page generator (GEN) and
-- PKG_SALES_UI. All rules and postings are in the database packages: the pages
-- only call them. Printing uses page 129. Re-runnable.
-- The actions here set no success message: oracleapex.com answered 403 to the
-- redirects that carried one on the challan page. The banner shows the status.
-- =============================================================================

-- menu -------------------------------------------------------------------------
begin
  gen.start_app;
  gen.nav(240, 4, 'Delivery Challans',   130, null, 250, '130,131', 'Sales User');
  gen.nav(241, 5, 'Outward Gate Passes', 132, null, 250, '132,133', 'Sales User');
  gen.finish_app;
end;
/

-- 130 Delivery Challans (list) and 131 Delivery Challan ------------------------
declare
  r number;
  a number;
  c_cust constant varchar2(300) := 'select customer_code || '' - '' || customer_name d, customer_id r from sm_customers where company_id = :G_COMPANY_ID order by 1';
  c_so   constant varchar2(300) := 'select order_no d, order_id r from sm_sales_order_mast where company_id = :G_COMPANY_ID order by 1';
  c_wh   constant varchar2(300) := 'select wh_code || '' - '' || wh_name d, warehouse_id r from erp_warehouses where company_id = :G_COMPANY_ID order by 1';
  c_addr constant varchar2(400) := 'select address_line || case when city is not null then '', '' || city end d, address_id r from sm_customer_addresses where customer_id = :P131_CUSTOMER_ID and address_type = ''SHIPPING'' order by is_default desc, 1';
  c_open constant varchar2(500) := 'select distinct order_no || '' - '' || customer_name d, order_id r from sm_pending_delivery_v where company_id = :G_COMPANY_ID order by 1';
  c_from constant varchar2(500) := 'select distinct w.wh_code || '' - '' || w.wh_name d, w.warehouse_id r from sm_pending_delivery_v p join erp_warehouses w on w.warehouse_id = p.warehouse_id where p.company_id = :G_COMPANY_ID and p.order_id = :P130_ORDER_ID order by 1';
  c_line constant varchar2(500) := 'select l.line_no || ''. '' || i.item_code || '' - '' || i.item_name d, l.order_det_id r from sm_sales_order_det l join erp_items i on i.item_id = l.item_id where l.order_id = :P131_ORDER_ID and i.item_type = ''STOCK'' order by l.line_no';
  c_store constant varchar2(200) := 'erp_sec.has_role_yn(''STORE_KEEPER'', :G_COMPANY_ID) = ''Y''';
  c_edit constant varchar2(300) := ':P131_CHALLAN_ID is not null and :P131_STATUS = ''DRAFT'' and erp_sec.has_role_yn(''STORE_KEEPER'', :G_COMPANY_ID) = ''Y''';
  c_ro   constant varchar2(200) := 'nvl(:P131_STATUS, ''DRAFT'') <> ''DRAFT''';
begin
  gen.start_app;

  gen.page(130, 'Delivery Challans', 'Sales User',
           p_help => 'Goods picked against approved sales orders. A posted challan keeps its stock reserved until the gate pass takes it out.');
  r := gen.region(130, 'Summary', 1, 'NATIVE_DYNAMIC_CONTENT',
                  p_source => 'return pkg_sales_ui.list_kpis(''SDC'', :G_COMPANY_ID);', p_language => 'PLSQL',
                  p_options => '#DEFAULT#:t-Region--removeHeader js-removeLandmark:t-Region--noUI', p_css => 'erp-kpi-region');
  r := gen.region(130, 'New Delivery Challan', 5, p_cond => c_store, p_icon => 'fa-plus');
  gen.item(130, r, 'P130_ORDER_ID', 'Sales Order to Deliver', 'NATIVE_SELECT_LIST', 10, p_lov => c_open,
           p_span => 6, p_new_line => true);
  gen.item(130, r, 'P130_WAREHOUSE_ID', 'From Warehouse', 'NATIVE_SELECT_LIST', 20, p_lov => c_from,
           p_span => 4, p_cascade => 'P130_ORDER_ID',
           p_help => 'Left empty, the warehouse of the first open line is used.');
  gen.item(130, r, 'P130_NEW_ID', null, 'NATIVE_HIDDEN', 30);
  gen.button(130, r, 'CREATE_DC', 'Create Challan', 10, p_hot => true, p_icon => 'fa-plus');

  r := gen.ir(130, 'Delivery Challans',
    'select c.challan_id, c.challan_no, c.challan_date, k.customer_name, o.order_no, w.wh_code warehouse, g.gatepass_no,' || chr(10) ||
    '       (select count(*) from sm_delivery_challan_det d where d.challan_id = c.challan_id) items,' || chr(10) ||
    '       pkg_sales_ui.badge(case when c.status = ''POSTED'' and g.status = ''POSTED'' then ''DISPATCHED'' else c.status end) state' || chr(10) ||
    '  from sm_delivery_challan_mast c' || chr(10) ||
    '  join sm_customers k on k.customer_id = c.customer_id' || chr(10) ||
    '  join sm_sales_order_mast o on o.order_id = c.order_id' || chr(10) ||
    '  join erp_warehouses w on w.warehouse_id = c.warehouse_id' || chr(10) ||
    '  left join sm_outward_gate_pass_mast g on g.gatepass_id = c.gatepass_id' || chr(10) ||
    ' where c.company_id = :G_COMPANY_ID',
    10, p_link_page => 131, p_link_items => 'P131_CHALLAN_ID', p_link_cols => 'CHALLAN_ID', p_sort => 'CHALLAN_NO',
    p_html_cols => 'STATE',
    p_labels => 'CHALLAN_NO=Challan No.;CHALLAN_DATE=Date;CUSTOMER_NAME=Customer;ORDER_NO=Sales Order;GATEPASS_NO=Gate Pass;STATE=Status',
    p_icon => 'fa-truck');

  r := gen.ir(130, 'Waiting for Delivery',
    'select order_id, order_no, order_date, customer_name, item_code, item_name, wh_code warehouse, uom_code,' || chr(10) ||
    '       ordered_qty, challan_qty, open_qty, reserved_stock_qty, delivery_date' || chr(10) ||
    '  from sm_pending_delivery_v where company_id = :G_COMPANY_ID',
    20, p_link_page => 125, p_link_items => 'P125_ORDER_ID', p_link_cols => 'ORDER_ID', p_sort => 'ORDER_NO',
    p_labels => 'ORDER_NO=Order No.;ORDER_DATE=Date;CUSTOMER_NAME=Customer;ITEM_CODE=Code;ITEM_NAME=Item;UOM_CODE=Unit;ORDERED_QTY=Ordered;CHALLAN_QTY=On Challan;OPEN_QTY=To Deliver;RESERVED_STOCK_QTY=Reserved (stock unit);DELIVERY_DATE=Due',
    p_icon => 'fa-hourglass-half', p_collapse => 'E');

  gen.process(130, 'Create challan',
    ':P130_NEW_ID := pkg_delivery_challan.create_from_order(:P130_ORDER_ID, :P130_WAREHOUSE_ID);', 30,
    p_button => 'CREATE_DC');
  gen.branch(130, 'f?p=&APP_ID.:131:&APP_SESSION.::&DEBUG.:RP,131:P131_CHALLAN_ID:&P130_NEW_ID.', 10, p_button => 'CREATE_DC');

  gen.page(131, 'Delivery Challan', 'Sales User', p_parent => 130,
           p_help => 'Change quantities for a part delivery, save the grid, then post the challan. Goods leave when its gate pass is posted.');
  r := gen.region(131, 'Document', 5, 'NATIVE_DYNAMIC_CONTENT',
                  p_source => 'return pkg_sales_ui.doc_banner(''SDC'', :P131_CHALLAN_ID);', p_language => 'PLSQL',
                  p_static_id => 'erp_banner', p_items_submit => 'P131_CHALLAN_ID',
                  p_options => '#DEFAULT#:t-Region--removeHeader js-removeLandmark:t-Region--noUI', p_css => 'erp-banner-region');
  gen.reset_cols;
  gen.section('Challan', 'fa-truck', 12);
  gen.c('CHALLAN_NO', 'Challan No.', 'R');
  gen.c('CHALLAN_DATE', 'Date');
  gen.c('ORDER_ID', 'Sales Order', 'R', p_lov => c_so);
  gen.c('CUSTOMER_ID', 'Customer', 'R', p_lov => c_cust, p_width => 8);
  gen.c('WAREHOUSE_ID', 'Warehouse', 'R', p_lov => c_wh);
  gen.c('SHIPPING_ADDRESS_ID', 'Delivery Address', p_lov => c_addr, p_width => 12);
  gen.c('REMARKS', 'Remarks', p_width => 12);
  gen.c('CANCEL_REASON', 'Reason for Cancelling', 'R', p_width => 12);
  gen.c('GATEPASS_ID', null, 'H');
  r := gen.form(131, 'Delivery Challan', 'SM_DELIVERY_CHALLAN_MAST', 'CHALLAN_ID', 10, 'DRAFT', 'SAVE,POST_DOC', 'fa-truck');

  a := gen.action_bar(131);
  gen.item(131, a, 'P131_ACTION_REMARKS', 'Reason (needed to cancel)', 'NATIVE_TEXTAREA', 10,
           p_span => 12, p_new_line => true, p_height => 2);
  gen.item(131, a, 'P131_NEW_ID', null, 'NATIVE_HIDDEN', 20);
  gen.button(131, a, 'BACK', 'Back to List', 10, p_url => 'f?p=&APP_ID.:130:&APP_SESSION.::&DEBUG.:::', p_position => 'PREVIOUS');
  gen.button(131, a, 'PRINT', 'Print View', 12, p_cond => ':P131_CHALLAN_ID is not null',
             p_url => 'f?p=&APP_ID.:129:&APP_SESSION.::&DEBUG.:RP,129:P129_DOC_TYPE,P129_DOC_ID:SDC,&P131_CHALLAN_ID.', p_position => 'PREVIOUS');
  gen.button(131, a, 'OPEN_GP', 'Open Gate Pass', 14, p_cond => ':P131_GATEPASS_ID is not null', p_icon => 'fa-sign-out',
             p_url => 'f?p=&APP_ID.:133:&APP_SESSION.::&DEBUG.:RP,133:P133_GATEPASS_ID:&P131_GATEPASS_ID.', p_position => 'PREVIOUS');
  gen.button(131, a, 'SAVE', 'Save', 20, p_hot => true, p_cond => c_edit);
  gen.button(131, a, 'POST_DOC', 'Post Challan', 30, p_cond => c_edit, p_icon => 'fa-check',
             p_confirm => 'Post this challan? Its lines can no longer be changed.');
  gen.button(131, a, 'GATE_PASS', 'Create Gate Pass', 40, p_hot => true, p_icon => 'fa-sign-out',
             p_cond => ':P131_STATUS = ''POSTED'' and :P131_GATEPASS_ID is null and erp_sec.has_role_yn(''GATE_KEEPER'', :G_COMPANY_ID) = ''Y''');
  gen.button(131, a, 'CANCEL_DOC', 'Cancel Challan', 90, p_danger => true, p_confirm => 'Cancel this challan?',
             p_cond => '(:P131_CHALLAN_ID is not null and :P131_STATUS = ''DRAFT'' and erp_sec.has_role_yn(''STORE_KEEPER'', :G_COMPANY_ID) = ''Y'')'
                       || ' or (:P131_STATUS = ''POSTED'' and :P131_GATEPASS_ID is null and erp_sec.has_role_yn(''SALES_MANAGER'', :G_COMPANY_ID) = ''Y'')');

  gen.reset_cols;
  gen.c('LINE_NO', '#', 'R');
  gen.c('ORDER_DET_ID', 'Order Line', p_lov => c_line);
  gen.c('DESCRIPTION', 'Description');
  gen.c('UOM_CODE', 'UOM', 'R');
  gen.c('ORDERED_QTY', 'Ordered', 'R');
  gen.c('QTY', 'Deliver Now', p_required => false, p_help => 'Left empty on a new line, everything still open is taken.');
  gen.c('COST_AMOUNT', 'Cost', 'R');
  gen.c('REMARKS', 'Remarks');
  r := gen.ig(131, 'Items', 'SM_DELIVERY_CHALLAN_DET', 'CHALLAN_DET_ID',
    'select d.challan_det_id, d.line_no, d.order_det_id, d.description, d.uom_code, l.qty ordered_qty, d.qty,' || chr(10) ||
    '       d.cost_amount, d.remarks' || chr(10) ||
    '  from sm_delivery_challan_det d' || chr(10) ||
    '  join sm_sales_order_det l on l.order_det_id = d.order_det_id' || chr(10) ||
    ' where d.challan_id = :P131_CHALLAN_ID order by d.line_no',
    20, 'CHALLAN_ID', 'P131_CHALLAN_ID', 'i:u:d', c_ro, p_cond => ':P131_CHALLAN_ID is not null',
    p_add_label => 'Add Line', p_static_id => 'sm_lines', p_icon => 'fa-list');

  r := gen.ir(131, 'Stock Posting',
    'select p.posting_date, g.gatepass_no, p.cost_amount, v.voucher_no,' || chr(10) ||
    '       case p.is_reversed when ''Y'' then ''Reversed '' || to_char(p.reversal_date, ''DD-MON-YYYY'') else ''Posted'' end state,' || chr(10) ||
    '       x.voucher_no reversal_voucher_no' || chr(10) ||
    '  from sm_delivery_posting p' || chr(10) ||
    '  left join sm_outward_gate_pass_mast g on g.gatepass_id = p.gatepass_id' || chr(10) ||
    '  left join erp_gl_vouchers v on v.voucher_id = p.voucher_id' || chr(10) ||
    '  left join erp_gl_vouchers x on x.voucher_id = p.reversal_voucher_id' || chr(10) ||
    ' where p.challan_id = :P131_CHALLAN_ID and p.company_id = :G_COMPANY_ID',
    30, p_cond => ':P131_CHALLAN_ID is not null', p_search => false, p_sort => 'POSTING_DATE', p_sort_dir => 'ASC',
    p_labels => 'POSTING_DATE=Date;GATEPASS_NO=Gate Pass;COST_AMOUNT=Cost;VOUCHER_NO=Voucher;STATE=Status;REVERSAL_VOUCHER_NO=Reversal Voucher',
    p_items_submit => 'P131_CHALLAN_ID', p_rows => 10, p_icon => 'fa-cubes', p_collapse => 'E');

  r := gen.ir(131, 'Timeline',
    'select h.action_at, initcap(replace(h.event, ''_'', '' '')) event,' || chr(10) ||
    '       case when h.from_status is not null then pkg_sales_ui.badge(h.from_status) || '' &rarr; '' end' || chr(10) ||
    '       || pkg_sales_ui.badge(h.to_status) state_change, h.action_by, h.remarks' || chr(10) ||
    '  from sm_sales_document_history h' || chr(10) ||
    ' where h.doc_type = ''SDC'' and h.doc_id = :P131_CHALLAN_ID and h.company_id = :G_COMPANY_ID',
    40, p_cond => ':P131_CHALLAN_ID is not null', p_search => false, p_html_cols => 'STATE_CHANGE',
    p_sort => 'ACTION_AT', p_sort_dir => 'ASC', p_labels => 'ACTION_AT=When;STATE_CHANGE=Status;ACTION_BY=By',
    p_items_submit => 'P131_CHALLAN_ID', p_rows => 20, p_icon => 'fa-history', p_collapse => 'C');

  gen.process(131, 'Post', 'pkg_delivery_challan.post(:P131_CHALLAN_ID);', 30, p_button => 'POST_DOC');
  gen.process(131, 'Gate pass', ':P131_NEW_ID := pkg_outward_gate_pass.create_for_challan(:P131_CHALLAN_ID);', 30, p_button => 'GATE_PASS');
  gen.process(131, 'Cancel', 'pkg_delivery_challan.cancel(:P131_CHALLAN_ID, :P131_ACTION_REMARKS);', 30, p_button => 'CANCEL_DOC');
  gen.branch(131, 'f?p=&APP_ID.:133:&APP_SESSION.::&DEBUG.:RP,133:P133_GATEPASS_ID:&P131_NEW_ID.', 10, p_button => 'GATE_PASS');
  gen.branch(131, 'f?p=&APP_ID.:131:&APP_SESSION.::&DEBUG.:RP,131:P131_CHALLAN_ID:&P131_CHALLAN_ID.', 100);
  gen.finish_app;
end;
/

-- 132 Gate Passes (list) and 133 Gate Pass --------------------------------------
declare
  r number;
  a number;
  c_tr   constant varchar2(300) := 'select transporter_name d, transporter_id r from sm_transporters where company_id = :G_COMPANY_ID and is_active = ''Y'' order by 1';
  c_dc   constant varchar2(800) := 'select c.challan_no || '' - '' || k.customer_name d, c.challan_id r from sm_delivery_challan_mast c join sm_customers k on k.customer_id = c.customer_id where c.company_id = :G_COMPANY_ID and ((c.status = ''POSTED'' and c.gatepass_id is null) or c.challan_id in (select challan_id from sm_outward_gate_pass_det where gatepass_id = :P133_GATEPASS_ID)) order by 1';
  c_edit constant varchar2(300) := 'nvl(:P133_STATUS, ''DRAFT'') = ''DRAFT'' and erp_sec.has_role_yn(''GATE_KEEPER'', :G_COMPANY_ID) = ''Y''';
  c_ro   constant varchar2(200) := 'nvl(:P133_STATUS, ''DRAFT'') <> ''DRAFT''';
begin
  gen.start_app;

  gen.page(132, 'Outward Gate Passes', 'Sales User',
           p_help => 'Vehicles that take goods out. One gate pass can carry several posted challans.');
  r := gen.region(132, 'Summary', 1, 'NATIVE_DYNAMIC_CONTENT',
                  p_source => 'return pkg_sales_ui.list_kpis(''SOGP'', :G_COMPANY_ID);', p_language => 'PLSQL',
                  p_options => '#DEFAULT#:t-Region--removeHeader js-removeLandmark:t-Region--noUI', p_css => 'erp-kpi-region');
  r := gen.ir(132, 'Gate Passes',
    'select g.gatepass_id, g.gatepass_no, g.gatepass_date, g.vehicle_no, g.driver_name, t.transporter_name,' || chr(10) ||
    '       (select count(*) from sm_outward_gate_pass_det d where d.gatepass_id = g.gatepass_id) challans,' || chr(10) ||
    '       pkg_sales_ui.badge(g.status) state' || chr(10) ||
    '  from sm_outward_gate_pass_mast g' || chr(10) ||
    '  left join sm_transporters t on t.transporter_id = g.transporter_id' || chr(10) ||
    ' where g.company_id = :G_COMPANY_ID',
    10, p_link_page => 133, p_link_items => 'P133_GATEPASS_ID', p_link_cols => 'GATEPASS_ID', p_sort => 'GATEPASS_NO',
    p_html_cols => 'STATE',
    p_labels => 'GATEPASS_NO=Gate Pass No.;GATEPASS_DATE=Date;VEHICLE_NO=Vehicle;DRIVER_NAME=Driver;TRANSPORTER_NAME=Transporter;STATE=Status',
    p_icon => 'fa-sign-out');
  gen.button(132, r, 'CREATE', 'New Gate Pass', 10, p_hot => true, p_icon => 'fa-plus',
             p_cond => 'erp_sec.has_role_yn(''GATE_KEEPER'', :G_COMPANY_ID) = ''Y''',
             p_url => 'f?p=&APP_ID.:133:&APP_SESSION.::&DEBUG.:RP,133::', p_position => 'RIGHT_OF_IR_SEARCH_BAR');

  r := gen.ir(132, 'Challans Waiting at the Gate',
    'select c.challan_id, c.challan_no, c.challan_date, k.customer_name, o.order_no, w.wh_code warehouse' || chr(10) ||
    '  from sm_delivery_challan_mast c' || chr(10) ||
    '  join sm_customers k on k.customer_id = c.customer_id' || chr(10) ||
    '  join sm_sales_order_mast o on o.order_id = c.order_id' || chr(10) ||
    '  join erp_warehouses w on w.warehouse_id = c.warehouse_id' || chr(10) ||
    ' where c.company_id = :G_COMPANY_ID and c.status = ''POSTED'' and c.gatepass_id is null',
    20, p_link_page => 131, p_link_items => 'P131_CHALLAN_ID', p_link_cols => 'CHALLAN_ID', p_sort => 'CHALLAN_NO',
    p_sort_dir => 'ASC',
    p_labels => 'CHALLAN_NO=Challan No.;CHALLAN_DATE=Date;CUSTOMER_NAME=Customer;ORDER_NO=Sales Order',
    p_icon => 'fa-hourglass-half', p_collapse => 'E');

  gen.page(133, 'Outward Gate Pass', 'Sales User', p_parent => 132,
           p_help => 'Enter the vehicle and click Save, then add the challans it carries. Posting the gate pass takes the goods out.');
  r := gen.region(133, 'Document', 5, 'NATIVE_DYNAMIC_CONTENT',
                  p_source => 'return pkg_sales_ui.doc_banner(''SOGP'', :P133_GATEPASS_ID);', p_language => 'PLSQL',
                  p_static_id => 'erp_banner', p_items_submit => 'P133_GATEPASS_ID',
                  p_options => '#DEFAULT#:t-Region--removeHeader js-removeLandmark:t-Region--noUI', p_css => 'erp-banner-region');
  gen.reset_cols;
  gen.section('Gate Pass', 'fa-sign-out', 12);
  gen.c('GATEPASS_NO', 'Gate Pass No.', 'R');
  gen.c('GATEPASS_DATE', 'Date');
  gen.c('TRANSPORTER_ID', 'Transporter', p_lov => c_tr);
  gen.c('VEHICLE_NO', 'Vehicle No.');
  gen.c('DRIVER_NAME', 'Driver');
  gen.c('DRIVER_PHONE', 'Driver Phone');
  gen.c('BILTY_NO', 'Bilty No.');
  gen.c('REMARKS', 'Remarks', p_width => 12);
  gen.c('CANCEL_REASON', 'Reason for Cancelling', 'R', p_width => 12);
  r := gen.form(133, 'Gate Pass', 'SM_OUTWARD_GATE_PASS_MAST', 'GATEPASS_ID', 10, 'DRAFT', 'SAVE,POST_DOC', 'fa-sign-out');

  a := gen.action_bar(133);
  gen.item(133, a, 'P133_ACTION_REMARKS', 'Reason (needed to cancel)', 'NATIVE_TEXTAREA', 10,
           p_span => 12, p_new_line => true, p_height => 2);
  gen.button(133, a, 'BACK', 'Back to List', 10, p_url => 'f?p=&APP_ID.:132:&APP_SESSION.::&DEBUG.:::', p_position => 'PREVIOUS');
  gen.button(133, a, 'PRINT', 'Print View', 12, p_cond => ':P133_GATEPASS_ID is not null',
             p_url => 'f?p=&APP_ID.:129:&APP_SESSION.::&DEBUG.:RP,129:P129_DOC_TYPE,P129_DOC_ID:SOGP,&P133_GATEPASS_ID.', p_position => 'PREVIOUS');
  gen.button(133, a, 'SAVE', 'Save', 20, p_hot => true, p_cond => c_edit);
  gen.button(133, a, 'POST_DOC', 'Post Gate Pass', 30, p_cond => ':P133_GATEPASS_ID is not null and ' || c_edit,
             p_icon => 'fa-check', p_confirm => 'Post this gate pass? The goods leave the warehouse.');
  gen.button(133, a, 'CANCEL_DOC', 'Cancel Gate Pass', 90, p_danger => true, p_confirm => 'Cancel this gate pass?',
             p_cond => '(:P133_STATUS = ''DRAFT'' and :P133_GATEPASS_ID is not null and erp_sec.has_role_yn(''GATE_KEEPER'', :G_COMPANY_ID) = ''Y'')'
                       || ' or (:P133_STATUS = ''POSTED'' and erp_sec.has_role_yn(''SALES_MANAGER'', :G_COMPANY_ID) = ''Y'')');

  gen.reset_cols;
  gen.c('LINE_NO', '#', 'R');
  gen.c('CHALLAN_ID', 'Delivery Challan', p_lov => c_dc);
  gen.c('CUSTOMER_NAME', 'Customer', 'R');
  gen.c('ORDER_NO', 'Sales Order', 'R');
  gen.c('PACKAGES', 'Packages');
  gen.c('REMARKS', 'Remarks');
  r := gen.ig(133, 'Challans Carried', 'SM_OUTWARD_GATE_PASS_DET', 'GATEPASS_DET_ID',
    'select g.gatepass_det_id, g.line_no, g.challan_id, k.customer_name, o.order_no, g.packages, g.remarks' || chr(10) ||
    '  from sm_outward_gate_pass_det g' || chr(10) ||
    '  join sm_delivery_challan_mast c on c.challan_id = g.challan_id' || chr(10) ||
    '  join sm_customers k on k.customer_id = c.customer_id' || chr(10) ||
    '  join sm_sales_order_mast o on o.order_id = c.order_id' || chr(10) ||
    ' where g.gatepass_id = :P133_GATEPASS_ID order by g.line_no',
    20, 'GATEPASS_ID', 'P133_GATEPASS_ID', 'i:u:d', c_ro, p_cond => ':P133_GATEPASS_ID is not null',
    p_add_label => 'Add Challan', p_static_id => 'sm_lines', p_icon => 'fa-list');

  r := gen.ir(133, 'Timeline',
    'select h.action_at, initcap(h.event) event,' || chr(10) ||
    '       case when h.from_status is not null then pkg_sales_ui.badge(h.from_status) || '' &rarr; '' end' || chr(10) ||
    '       || pkg_sales_ui.badge(h.to_status) state_change, h.action_by, h.remarks' || chr(10) ||
    '  from sm_sales_document_history h' || chr(10) ||
    ' where h.doc_type = ''SOGP'' and h.doc_id = :P133_GATEPASS_ID and h.company_id = :G_COMPANY_ID',
    30, p_cond => ':P133_GATEPASS_ID is not null', p_search => false, p_html_cols => 'STATE_CHANGE',
    p_sort => 'ACTION_AT', p_sort_dir => 'ASC', p_labels => 'ACTION_AT=When;STATE_CHANGE=Status;ACTION_BY=By',
    p_items_submit => 'P133_GATEPASS_ID', p_rows => 20, p_icon => 'fa-history', p_collapse => 'C');

  gen.process(133, 'Post', 'pkg_outward_gate_pass.post(:P133_GATEPASS_ID);', 30, p_button => 'POST_DOC');
  gen.process(133, 'Cancel', 'pkg_outward_gate_pass.cancel(:P133_GATEPASS_ID, :P133_ACTION_REMARKS);', 30, p_button => 'CANCEL_DOC');
  gen.branch(133, 'f?p=&APP_ID.:133:&APP_SESSION.::&DEBUG.:RP,133:P133_GATEPASS_ID:&P133_GATEPASS_ID.', 100);
  gen.finish_app;
end;
/
