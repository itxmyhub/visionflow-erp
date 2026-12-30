-- =============================================================================
-- Sales module - APEX slice 2: inquiry, quotation and sales order screens
-- (pages 120-129) of application 110951. Uses the page generator (GEN) and
-- PKG_SALES_UI. All rules and calculations are in the database packages: the
-- pages only call them. Purchase pages are not touched. Re-runnable.
-- =============================================================================

-- menu (the Sales User scheme also admits store keepers, who reserve stock) ----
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
  scheme(11, 'Sales User',
         'SALES_EXEC,SALES_MANAGER,CREDIT_CONTROLLER,GATE_KEEPER,SALES_VIEWER,STORE_KEEPER,ACCOUNTANT,FINANCE_MANAGER,ERP_ADMIN',
         'You need a sales role to open this page.');
  gen.nav(230, 1, 'Inquiries',          120, null, 250, '120,121', 'Sales User');
  gen.nav(231, 2, 'Quotations',         122, null, 250, '122,123', 'Sales User');
  gen.nav(232, 3, 'Sales Orders',       124, null, 250, '124,125', 'Sales User');
  gen.nav(233, 6, 'Stock Availability', 126, null, 250, p_auth => 'Sales User');
  gen.finish_app;
end;
/

-- 127 New customer, 128 Customer price (dialogs) -------------------------------
declare
  r number;
  c_tax  constant varchar2(300) := 'select category_name d, tax_category_id r from sm_tax_categories where company_id = :G_COMPANY_ID and applies_to = ''CUSTOMER'' order by 1';
  c_curr constant varchar2(300) := 'select currency_code || '' - '' || currency_name d, currency_code r from erp_currencies order by 1';
  c_cust constant varchar2(300) := 'select customer_code || '' - '' || customer_name d, customer_id r from sm_customers where company_id = :G_COMPANY_ID and is_active = ''Y'' order by 1';
  c_item constant varchar2(300) := 'select item_code || '' - '' || item_name d, item_id r from erp_items where company_id = :G_COMPANY_ID and is_active = ''Y'' order by 1';
  c_uom  constant varchar2(300) := 'select uom_code || '' - '' || uom_name d, uom_code r from erp_uoms order by 1';
begin
  gen.start_app;

  gen.page(127, 'New Customer', 'Sales Master', p_mode => 'MODAL',
           p_help => 'Registers a customer with the minimum details. Open Customers to add classification, credit limit and more.');
  r := gen.region(127, 'Customer', 10, p_options => '#DEFAULT#:t-Region--removeHeader js-removeLandmark:t-Region--noUI');
  gen.item(127, r, 'P127_CODE', 'Code', 'NATIVE_TEXT_FIELD', 10, p_required => true, p_span => 4, p_new_line => true, p_max => 20);
  gen.item(127, r, 'P127_NAME', 'Name', 'NATIVE_TEXT_FIELD', 20, p_required => true, p_span => 8, p_max => 200);
  gen.item(127, r, 'P127_CURRENCY', 'Currency', 'NATIVE_SELECT_LIST', 30, p_lov => c_curr, p_required => true,
           p_span => 4, p_new_line => true, p_default => 'erp_util.base_currency(v(''G_COMPANY_ID''))');
  gen.item(127, r, 'P127_TAX_CATEGORY', 'Tax Category', 'NATIVE_SELECT_LIST', 40, p_lov => c_tax, p_required => true, p_span => 4);
  gen.item(127, r, 'P127_NTN', 'NTN', 'NATIVE_TEXT_FIELD', 50, p_span => 4, p_max => 50);
  gen.item(127, r, 'P127_CONTACT', 'Contact Person', 'NATIVE_TEXT_FIELD', 60, p_span => 4, p_new_line => true, p_max => 100);
  gen.item(127, r, 'P127_PHONE', 'Phone', 'NATIVE_TEXT_FIELD', 70, p_span => 4, p_max => 50);
  gen.item(127, r, 'P127_EMAIL', 'Email', 'NATIVE_TEXT_FIELD', 80, p_span => 4, p_max => 255);
  gen.item(127, r, 'P127_ADDRESS', 'Address', 'NATIVE_TEXTAREA', 90, p_span => 8, p_new_line => true, p_height => 2, p_max => 500);
  gen.item(127, r, 'P127_CITY', 'City', 'NATIVE_TEXT_FIELD', 100, p_span => 4, p_max => 100);
  gen.item(127, r, 'P127_CUSTOMER_ID', null, 'NATIVE_HIDDEN', 110);
  gen.item(127, r, 'P127_LABEL', null, 'NATIVE_HIDDEN', 120);
  gen.button(127, r, 'CANCEL_DIALOG', 'Cancel', 10, p_url => 'javascript:apex.navigation.dialog.cancel(true);', p_position => 'PREVIOUS');
  gen.button(127, r, 'SAVE_CUSTOMER', 'Create Customer', 20, p_hot => true, p_icon => 'fa-plus');
  gen.process(127, 'Default tax category',
    'select max(default_customer_tax_cat) into :P127_TAX_CATEGORY from sm_sales_settings where company_id = :G_COMPANY_ID;',
    10, p_point => 'BEFORE_HEADER', p_cond => ':REQUEST is null');
  gen.process(127, 'Create customer',
    'begin' || chr(10) ||
    '  insert into sm_customers (company_id, customer_code, customer_name, currency_code, tax_category_id, tax_reg_no)' || chr(10) ||
    '  values (:G_COMPANY_ID, trim(:P127_CODE), trim(:P127_NAME), :P127_CURRENCY, :P127_TAX_CATEGORY, trim(:P127_NTN))' || chr(10) ||
    '  returning customer_id into :P127_CUSTOMER_ID;' || chr(10) ||
    '  if trim(:P127_CONTACT) is not null then' || chr(10) ||
    '    insert into sm_customer_contacts (customer_id, contact_name, phone, email, is_primary)' || chr(10) ||
    '    values (:P127_CUSTOMER_ID, trim(:P127_CONTACT), :P127_PHONE, :P127_EMAIL, ''Y'');' || chr(10) ||
    '  end if;' || chr(10) ||
    '  if trim(:P127_ADDRESS) is not null then' || chr(10) ||
    '    for t in (select column_value address_type from table(apex_t_varchar2(''BILLING'', ''SHIPPING''))) loop' || chr(10) ||
    '      insert into sm_customer_addresses (customer_id, address_type, address_line, city, is_default)' || chr(10) ||
    '      values (:P127_CUSTOMER_ID, t.address_type, trim(:P127_ADDRESS), :P127_CITY, ''Y'');' || chr(10) ||
    '    end loop;' || chr(10) ||
    '  end if;' || chr(10) ||
    '  :P127_LABEL := trim(:P127_CODE) || '' - '' || trim(:P127_NAME);' || chr(10) ||
    'exception' || chr(10) ||
    '  when dup_val_on_index then' || chr(10) ||
    '    erp_util.err(''A customer with this code, name or NTN already exists.'');' || chr(10) ||
    'end;', 20, p_button => 'SAVE_CUSTOMER');
  gen.close_dialog(127, 30, 'P127_CUSTOMER_ID,P127_LABEL');

  gen.page(128, 'Customer Price', 'Sales Manager', p_mode => 'MODAL',
           p_help => 'A special price for one customer. Lines still on a price list rate are priced again when the document is saved.');
  r := gen.region(128, 'Price', 10, p_options => '#DEFAULT#:t-Region--removeHeader js-removeLandmark:t-Region--noUI');
  gen.item(128, r, 'P128_CUSTOMER_ID', 'Customer', 'NATIVE_SELECT_LIST', 10, p_lov => c_cust, p_required => true, p_span => 12, p_new_line => true);
  gen.item(128, r, 'P128_ITEM_ID', 'Item', 'NATIVE_SELECT_LIST', 20, p_lov => c_item, p_required => true, p_span => 8, p_new_line => true);
  gen.item(128, r, 'P128_UOM', 'Unit', 'NATIVE_SELECT_LIST', 30, p_lov => c_uom, p_required => true, p_span => 4);
  gen.item(128, r, 'P128_RATE', 'Rate', 'NATIVE_NUMBER_FIELD', 40, p_required => true, p_span => 4, p_new_line => true);
  gen.item(128, r, 'P128_MIN_QTY', 'From Quantity', 'NATIVE_NUMBER_FIELD', 50, p_span => 4, p_default => '0');
  gen.item(128, r, 'P128_TAX_INCLUSIVE', 'Tax Inclusive', 'NATIVE_SELECT_LIST', 60, p_lov => 'STATIC2:Yes;Y,No;N',
           p_required => true, p_span => 4, p_default => '''N''');
  gen.item(128, r, 'P128_VALID_FROM', 'Valid From', 'NATIVE_DATE_PICKER_APEX', 70, p_span => 4, p_new_line => true,
           p_default => 'to_char(sysdate, ''DD-MON-YYYY'')');
  gen.item(128, r, 'P128_VALID_TO', 'Valid To', 'NATIVE_DATE_PICKER_APEX', 80, p_span => 4);
  gen.button(128, r, 'CANCEL_DIALOG', 'Cancel', 10, p_url => 'javascript:apex.navigation.dialog.cancel(true);', p_position => 'PREVIOUS');
  gen.button(128, r, 'SAVE_PRICE', 'Save Price', 20, p_hot => true, p_icon => 'fa-save');
  gen.process(128, 'Save price',
    'begin' || chr(10) ||
    '  pkg_sales_validation.same_company(''sm_customers'', ''customer_id'', :P128_CUSTOMER_ID, :G_COMPANY_ID, ''customer'');' || chr(10) ||
    '  pkg_sales_validation.same_company(''erp_items'', ''item_id'', :P128_ITEM_ID, :G_COMPANY_ID, ''item'');' || chr(10) ||
    '  pkg_sales_validation.check_item_uom(:P128_ITEM_ID, :P128_UOM);' || chr(10) ||
    '  insert into sm_customer_prices (customer_id, item_id, uom_code, min_qty, rate, tax_inclusive, valid_from, valid_to)' || chr(10) ||
    '  values (:P128_CUSTOMER_ID, :P128_ITEM_ID, :P128_UOM, nvl(:P128_MIN_QTY, 0), :P128_RATE, :P128_TAX_INCLUSIVE,' || chr(10) ||
    '          nvl(to_date(:P128_VALID_FROM, ''DD-MON-YYYY''), trunc(sysdate)), to_date(:P128_VALID_TO, ''DD-MON-YYYY''));' || chr(10) ||
    'exception' || chr(10) ||
    '  when dup_val_on_index then' || chr(10) ||
    '    erp_util.err(''This customer already has a price for that item, unit, quantity and date.'');' || chr(10) ||
    'end;', 20, p_button => 'SAVE_PRICE');
  gen.close_dialog(128, 30);
  gen.finish_app;
end;
/

-- 129 Print page for every document, list and report (template: ERP_PRINT, purchase-erp/apex/17) ----------------------------------------
declare
  r number;
begin
  gen.start_app;
  gen.page(129, 'Print Document', 'ERP User');
  r := gen.action_bar(129);
  gen.item(129, r, 'P129_DOC_TYPE', null, 'NATIVE_HIDDEN', 10);
  gen.item(129, r, 'P129_DOC_ID', null, 'NATIVE_HIDDEN', 20);
  gen.button(129, r, 'BACK', 'Back', 10, p_url => 'javascript:history.back();', p_position => 'PREVIOUS');
  gen.button(129, r, 'PRINT', 'Print', 20, p_hot => true, p_url => 'javascript:window.print();');
  r := gen.region(129, 'Printable Document', 20, 'NATIVE_DYNAMIC_CONTENT',
                  p_source => 'return erp_print.render(:P129_DOC_TYPE, :P129_DOC_ID);', p_language => 'PLSQL',
                  p_options => '#DEFAULT#:t-Region--removeHeader js-removeLandmark:t-Region--noUI');
  gen.finish_app;
end;
/

-- 120 Inquiries (list) and 121 Inquiry -----------------------------------------
declare
  r number;
  a number;
  c_cust constant varchar2(400) := 'select customer_code || '' - '' || customer_name || case when is_active = ''N'' then '' (inactive)'' end d, customer_id r from sm_customers where company_id = :G_COMPANY_ID order by 1';
  c_sp   constant varchar2(300) := 'select salesperson_code || '' - '' || salesperson_name d, salesperson_id r from sm_salespersons where company_id = :G_COMPANY_ID order by 1';
  c_item constant varchar2(400) := 'select item_code || '' - '' || item_name d, item_id r from erp_items i where company_id = :G_COMPANY_ID and is_active = ''Y'' and not exists (select 1 from sm_item_sales s where s.item_id = i.item_id and s.is_saleable = ''N'') order by 1';
  c_edit constant varchar2(200) := 'nvl(:P121_STATUS, ''DRAFT'') in (''DRAFT'', ''OPEN'')';
  c_ro   constant varchar2(200) := 'nvl(:P121_STATUS, ''DRAFT'') not in (''DRAFT'', ''OPEN'')';
  c_js   constant varchar2(1000) := 'apex.jQuery(document).on("apexafterclosedialog", function (e, d) { if (d && d.P127_CUSTOMER_ID && apex.item("P121_CUSTOMER_ID").node) { apex.jQuery("#P121_CUSTOMER_ID").append(new Option(d.P127_LABEL, d.P127_CUSTOMER_ID)); apex.item("P121_CUSTOMER_ID").setValue(d.P127_CUSTOMER_ID); } });';
begin
  gen.start_app;

  gen.page(120, 'Customer Inquiries', 'Sales User',
           p_help => 'What customers and prospects asked for. An open inquiry is turned into a quotation.');
  r := gen.region(120, 'Summary', 1, 'NATIVE_DYNAMIC_CONTENT',
                  p_source => 'return pkg_sales_ui.list_kpis(''SINQ'', :G_COMPANY_ID);', p_language => 'PLSQL',
                  p_options => '#DEFAULT#:t-Region--removeHeader js-removeLandmark:t-Region--noUI', p_css => 'erp-kpi-region');
  r := gen.ir(120, 'Inquiries',
    'select h.inquiry_id, h.inquiry_no, h.inquiry_date, nvl(c.customer_name, h.prospect_name) customer,' || chr(10) ||
    '       initcap(replace(h.source, ''_'', '' '')) source, h.required_date, s.salesperson_name salesperson,' || chr(10) ||
    '       (select count(*) from sm_sales_inquiry_det d where d.inquiry_id = h.inquiry_id) items,' || chr(10) ||
    '       pkg_sales_ui.badge(h.status) state' || chr(10) ||
    '  from sm_sales_inquiry_mast h' || chr(10) ||
    '  left join sm_customers c on c.customer_id = h.customer_id' || chr(10) ||
    '  left join sm_salespersons s on s.salesperson_id = h.salesperson_id' || chr(10) ||
    ' where h.company_id = :G_COMPANY_ID',
    10, p_link_page => 121, p_link_items => 'P121_INQUIRY_ID', p_link_cols => 'INQUIRY_ID', p_sort => 'INQUIRY_NO',
    p_html_cols => 'STATE', p_labels => 'INQUIRY_NO=Inquiry No.;INQUIRY_DATE=Date;REQUIRED_DATE=Required By;STATE=Status',
    p_icon => 'fa-comments-o');
  gen.button(120, r, 'CREATE', 'New Inquiry', 10, p_hot => true, p_icon => 'fa-plus',
             p_url => 'f?p=&APP_ID.:121:&APP_SESSION.::&DEBUG.:RP,121::', p_position => 'RIGHT_OF_IR_SEARCH_BAR');

  gen.page(121, 'Customer Inquiry', 'Sales User', p_parent => 120, p_js => c_js,
           p_help => 'Enter the header and click Save, then add the items. Confirm the inquiry to make a quotation from it.');
  r := gen.region(121, 'Document', 5, 'NATIVE_DYNAMIC_CONTENT',
                  p_source => 'return pkg_sales_ui.doc_banner(''SINQ'', :P121_INQUIRY_ID);', p_language => 'PLSQL',
                  p_static_id => 'erp_banner', p_items_submit => 'P121_INQUIRY_ID',
                  p_options => '#DEFAULT#:t-Region--removeHeader js-removeLandmark:t-Region--noUI', p_css => 'erp-banner-region');
  gen.reset_cols;
  gen.section('Inquiry', 'fa-comments-o', 12);
  gen.c('INQUIRY_NO', 'Inquiry No.', 'R');
  gen.c('INQUIRY_DATE', 'Date');
  gen.c('SOURCE', 'Received By');
  gen.c('CUSTOMER_ID', 'Customer', p_lov => c_cust, p_width => 8);
  gen.c('REQUIRED_DATE', 'Required By');
  gen.c('PROSPECT_NAME', 'Or Prospect Name', p_width => 8, p_help => 'For someone who is not a customer yet.');
  gen.c('SALESPERSON_ID', 'Salesperson', p_lov => c_sp);
  gen.section('Contact', 'fa-phone', 12, 'OPEN');
  gen.c('CONTACT_NAME', 'Contact Person');
  gen.c('CONTACT_PHONE', 'Phone');
  gen.c('CONTACT_EMAIL', 'Email');
  gen.section('Notes', 'fa-align-left', 12, 'OPEN');
  gen.c('REMARKS', 'Remarks', p_width => 12);
  gen.c('LOST_REASON', 'Reason Lost', 'R', p_width => 12);
  r := gen.form(121, 'Inquiry', 'SM_SALES_INQUIRY_MAST', 'INQUIRY_ID', 10, 'DRAFT,OPEN', 'SAVE,OPEN_DOC', 'fa-comments-o');

  a := gen.action_bar(121);
  gen.item(121, a, 'P121_ACTION_REMARKS', 'Reason (needed to mark the inquiry lost)', 'NATIVE_TEXTAREA', 10,
           p_span => 12, p_new_line => true, p_height => 2);
  gen.item(121, a, 'P121_NEW_ID', null, 'NATIVE_HIDDEN', 20);
  gen.button(121, a, 'BACK', 'Back to List', 10, p_url => 'f?p=&APP_ID.:120:&APP_SESSION.::&DEBUG.:::', p_position => 'PREVIOUS');
  gen.button(121, a, 'ADD_CUSTOMER', 'New Customer', 15, p_cond => c_edit, p_icon => 'fa-user-plus',
             p_url => 'f?p=&APP_ID.:127:&APP_SESSION.::&DEBUG.:RP,127::', p_position => 'PREVIOUS');
  gen.button(121, a, 'SAVE', 'Save', 20, p_hot => true, p_cond => c_edit);
  gen.button(121, a, 'OPEN_DOC', 'Confirm Inquiry', 30, p_cond => ':P121_INQUIRY_ID is not null and :P121_STATUS = ''DRAFT''', p_icon => 'fa-check');
  gen.button(121, a, 'QUOTE', 'Create Quotation', 40, p_hot => true, p_cond => ':P121_STATUS = ''OPEN''', p_icon => 'fa-file-text-o');
  gen.button(121, a, 'CLOSE_DOC', 'Close', 50, p_cond => ':P121_STATUS in (''OPEN'', ''QUOTED'')', p_icon => 'fa-minus-circle');
  gen.button(121, a, 'REOPEN', 'Reopen', 60, p_cond => ':P121_STATUS in (''LOST'', ''CLOSED'')', p_icon => 'fa-undo');
  gen.button(121, a, 'LOST', 'Mark Lost', 70, p_danger => true, p_icon => 'fa-times',
             p_cond => ':P121_INQUIRY_ID is not null and :P121_STATUS in (''DRAFT'', ''OPEN'', ''QUOTED'')');

  gen.reset_cols;
  gen.c('LINE_NO', '#', 'R');
  gen.c('ITEM_ID', 'Item', p_lov => c_item);
  gen.c('DESCRIPTION', 'Description');
  gen.c('UOM_CODE', 'UOM', p_required => false);
  gen.c('QTY', 'Quantity');
  gen.c('TARGET_RATE', 'Target Rate');
  gen.c('REMARKS', 'Remarks');
  r := gen.ig(121, 'Items Requested', 'SM_SALES_INQUIRY_DET', 'INQUIRY_DET_ID',
    'select inquiry_det_id, line_no, item_id, description, uom_code, qty, target_rate, remarks' || chr(10) ||
    '  from sm_sales_inquiry_det where inquiry_id = :P121_INQUIRY_ID order by line_no',
    20, 'INQUIRY_ID', 'P121_INQUIRY_ID', 'i:u:d', c_ro, p_cond => ':P121_INQUIRY_ID is not null',
    p_add_label => 'Add Item', p_static_id => 'sm_lines', p_icon => 'fa-list');

  r := gen.ir(121, 'Quotations',
    'select quotation_id, quotation_no, revision_no, quotation_date, currency_code, total_amount,' || chr(10) ||
    '       pkg_sales_ui.badge(status) state' || chr(10) ||
    '  from sm_sales_quotation_mast where inquiry_id = :P121_INQUIRY_ID and company_id = :G_COMPANY_ID',
    30, p_link_page => 123, p_link_items => 'P123_QUOTATION_ID', p_link_cols => 'QUOTATION_ID',
    p_cond => ':P121_INQUIRY_ID is not null', p_search => false, p_html_cols => 'STATE', p_sort => 'QUOTATION_NO',
    p_labels => 'QUOTATION_NO=Quotation No.;REVISION_NO=Rev.;QUOTATION_DATE=Date;CURRENCY_CODE=Currency;TOTAL_AMOUNT=Total;STATE=Status',
    p_items_submit => 'P121_INQUIRY_ID', p_rows => 10, p_icon => 'fa-file-text-o', p_collapse => 'E');

  r := gen.ir(121, 'Timeline',
    'select h.action_at, initcap(h.event) event,' || chr(10) ||
    '       case when h.from_status is not null then pkg_sales_ui.badge(h.from_status) || '' &rarr; '' end' || chr(10) ||
    '       || pkg_sales_ui.badge(h.to_status) state_change, h.action_by, h.remarks' || chr(10) ||
    '  from sm_sales_document_history h' || chr(10) ||
    ' where h.doc_type = ''SINQ'' and h.doc_id = :P121_INQUIRY_ID and h.company_id = :G_COMPANY_ID',
    40, p_cond => ':P121_INQUIRY_ID is not null', p_search => false, p_html_cols => 'STATE_CHANGE',
    p_sort => 'ACTION_AT', p_sort_dir => 'ASC', p_labels => 'ACTION_AT=When;STATE_CHANGE=Status;ACTION_BY=By',
    p_items_submit => 'P121_INQUIRY_ID', p_rows => 20, p_icon => 'fa-history', p_collapse => 'C');

  gen.process(121, 'Confirm', 'pkg_sales_inquiry.open_inquiry(:P121_INQUIRY_ID);', 30, p_button => 'OPEN_DOC', p_success => 'Inquiry confirmed.');
  gen.process(121, 'Create quotation', ':P121_NEW_ID := pkg_sales_inquiry.create_quotation(:P121_INQUIRY_ID);', 30, p_button => 'QUOTE', p_success => 'Quotation created.');
  gen.process(121, 'Close', 'pkg_sales_inquiry.close_inquiry(:P121_INQUIRY_ID);', 30, p_button => 'CLOSE_DOC', p_success => 'Inquiry closed.');
  gen.process(121, 'Reopen', 'pkg_sales_inquiry.reopen(:P121_INQUIRY_ID);', 30, p_button => 'REOPEN', p_success => 'Inquiry reopened.');
  gen.process(121, 'Lost', 'pkg_sales_inquiry.mark_lost(:P121_INQUIRY_ID, :P121_ACTION_REMARKS);', 30, p_button => 'LOST', p_success => 'Inquiry marked as lost.');
  gen.branch(121, 'f?p=&APP_ID.:123:&APP_SESSION.::&DEBUG.:RP,123:P123_QUOTATION_ID:&P121_NEW_ID.', 10, p_button => 'QUOTE');
  gen.branch(121, 'f?p=&APP_ID.:121:&APP_SESSION.::&DEBUG.:RP,121:P121_INQUIRY_ID:&P121_INQUIRY_ID.', 100);
  gen.finish_app;
end;
/

-- 122 Quotations (list) and 123 Quotation --------------------------------------
declare
  r number;
  a number;
  c_cust constant varchar2(400) := 'select customer_code || '' - '' || customer_name || case when is_active = ''N'' then '' (inactive)'' end d, customer_id r from sm_customers where company_id = :G_COMPANY_ID order by 1';
  c_sp   constant varchar2(300) := 'select salesperson_code || '' - '' || salesperson_name d, salesperson_id r from sm_salespersons where company_id = :G_COMPANY_ID order by 1';
  c_item constant varchar2(400) := 'select item_code || '' - '' || item_name d, item_id r from erp_items i where company_id = :G_COMPANY_ID and is_active = ''Y'' and not exists (select 1 from sm_item_sales s where s.item_id = i.item_id and s.is_saleable = ''N'') order by 1';
  c_st   constant varchar2(300) := 'select type_name d, sales_type_id r from sm_sales_types where company_id = :G_COMPANY_ID order by 1';
  c_dt   constant varchar2(300) := 'select term_name d, delivery_term_id r from sm_delivery_terms where company_id = :G_COMPANY_ID order by 1';
  c_ship constant varchar2(300) := 'select method_name d, shipping_method_id r from sm_shipping_methods where company_id = :G_COMPANY_ID order by 1';
  c_inq  constant varchar2(300) := 'select inquiry_no d, inquiry_id r from sm_sales_inquiry_mast where company_id = :G_COMPANY_ID order by 1';
  c_edit constant varchar2(200) := 'nvl(:P123_STATUS, ''DRAFT'') = ''DRAFT''';
  c_ro   constant varchar2(200) := 'nvl(:P123_STATUS, ''DRAFT'') <> ''DRAFT''';
  c_act  constant varchar2(300) := ':P123_STATUS = ''SUBMITTED'' and pkg_sales_approval.can_act_yn(''SQ'', :P123_QUOTATION_ID) = ''Y''';
  c_mgr  constant varchar2(300) := 'nvl(:P123_STATUS, ''DRAFT'') = ''DRAFT'' and erp_sec.has_role_yn(''SALES_MANAGER'', :G_COMPANY_ID) = ''Y''';
  c_same constant varchar2(400) := 'quotation_no = (select quotation_no from sm_sales_quotation_mast where quotation_id = :P123_QUOTATION_ID)';
  c_js   constant varchar2(1000) := 'apex.jQuery(document).on("apexafterclosedialog", function (e, d) { if (d && d.P127_CUSTOMER_ID && apex.item("P123_CUSTOMER_ID").node) { apex.jQuery("#P123_CUSTOMER_ID").append(new Option(d.P127_LABEL, d.P127_CUSTOMER_ID)); apex.item("P123_CUSTOMER_ID").setValue(d.P127_CUSTOMER_ID); } });';
begin
  gen.start_app;

  gen.page(122, 'Sales Quotations', 'Sales User',
           p_help => 'The current revision of every quotation. Mark Expired closes approved and sent quotations whose validity has passed.');
  r := gen.region(122, 'Summary', 1, 'NATIVE_DYNAMIC_CONTENT',
                  p_source => 'return pkg_sales_ui.list_kpis(''SQ'', :G_COMPANY_ID);', p_language => 'PLSQL',
                  p_options => '#DEFAULT#:t-Region--removeHeader js-removeLandmark:t-Region--noUI', p_css => 'erp-kpi-region');
  r := gen.ir(122, 'Quotations',
    'select q.quotation_id, q.quotation_no, q.revision_no, q.quotation_date, q.valid_until, c.customer_name,' || chr(10) ||
    '       s.salesperson_name salesperson, q.currency_code, q.total_amount, pkg_sales_ui.badge(q.status) state' || chr(10) ||
    '  from sm_sales_quotation_mast q' || chr(10) ||
    '  join sm_customers c on c.customer_id = q.customer_id' || chr(10) ||
    '  left join sm_salespersons s on s.salesperson_id = q.salesperson_id' || chr(10) ||
    ' where q.company_id = :G_COMPANY_ID and q.is_current = ''Y''',
    10, p_link_page => 123, p_link_items => 'P123_QUOTATION_ID', p_link_cols => 'QUOTATION_ID', p_sort => 'QUOTATION_NO',
    p_html_cols => 'STATE',
    p_labels => 'QUOTATION_NO=Quotation No.;REVISION_NO=Rev.;QUOTATION_DATE=Date;CUSTOMER_NAME=Customer;CURRENCY_CODE=Currency;TOTAL_AMOUNT=Total;STATE=Status',
    p_icon => 'fa-file-text-o');
  gen.button(122, r, 'EXPIRE', 'Mark Expired', 10, p_icon => 'fa-clock-o', p_position => 'RIGHT_OF_IR_SEARCH_BAR');
  gen.button(122, r, 'CREATE', 'New Quotation', 20, p_hot => true, p_icon => 'fa-plus',
             p_url => 'f?p=&APP_ID.:123:&APP_SESSION.::&DEBUG.:RP,123::', p_position => 'RIGHT_OF_IR_SEARCH_BAR');
  gen.process(122, 'Expire', 'declare n number; begin n := pkg_sales_quotation.expire_overdue(:G_COMPANY_ID); end;', 10,
              p_button => 'EXPIRE', p_success => 'Overdue quotations are marked as expired.');
  gen.branch(122, 'f?p=&APP_ID.:122:&APP_SESSION.::&DEBUG.:::', 100);

  gen.page(123, 'Sales Quotation', 'Sales User', p_parent => 122, p_js => c_js,
           p_help => 'Save the header, then add the items. Leave a rate empty to take it from the price rules. Submit for approval; a submitted quotation is changed by revising it.');
  r := gen.region(123, 'Document', 5, 'NATIVE_DYNAMIC_CONTENT',
                  p_source => 'return pkg_sales_ui.doc_banner(''SQ'', :P123_QUOTATION_ID);', p_language => 'PLSQL',
                  p_static_id => 'erp_banner', p_items_submit => 'P123_QUOTATION_ID',
                  p_options => '#DEFAULT#:t-Region--removeHeader js-removeLandmark:t-Region--noUI', p_css => 'erp-banner-region');
  gen.reset_cols;
  gen.section('Quotation', 'fa-file-text-o', 8);
  gen.c('QUOTATION_NO', 'Quotation No.', 'R');
  gen.c('REVISION_NO', 'Revision', 'R');
  gen.c('INQUIRY_ID', 'Inquiry', 'R', p_lov => c_inq);
  gen.c('QUOTATION_DATE', 'Date');
  gen.c('VALID_UNTIL', 'Valid Until', p_help => 'Left empty, the company''s validity period applies.');
  gen.c('SALES_TYPE_ID', 'Sales Type', p_lov => c_st);
  gen.c('CUSTOMER_ID', 'Customer', p_lov => c_cust, p_width => 8);
  gen.c('ATTENTION', 'Attention');
  gen.c('SALESPERSON_ID', 'Salesperson', p_lov => c_sp);
  gen.section('Amounts', 'fa-calculator', 4, 'TOTALS');
  gen.c('GROSS_AMOUNT', 'Gross', 'R');
  gen.c('LINE_DISC_AMOUNT', 'Line Discount', 'R');
  gen.c('ORDER_DISC_AMOUNT', 'Document Discount', 'R');
  gen.c('NET_AMOUNT', 'Net', 'R');
  gen.c('TAX_AMOUNT', 'Sales Tax', 'R');
  gen.c('FURTHER_TAX_AMOUNT', 'Further Tax', 'R');
  gen.c('TOTAL_AMOUNT', 'Total', 'R');
  gen.section('Pricing and Terms', 'fa-money', 12, 'OPEN');
  gen.c('CURRENCY_CODE', 'Currency', p_help => 'Left empty, the customer''s currency applies.');
  gen.c('EXCH_RATE', 'Exchange Rate');
  gen.c('TAX_INCLUSIVE', 'Tax Inclusive');
  gen.c('TERM_ID', 'Payment Terms');
  gen.c('ORDER_DISC_TYPE', 'Discount Type', p_lov => 'STATIC2:Percent;PCT,Amount;AMOUNT');
  gen.c('ORDER_DISC_VALUE', 'Discount');
  gen.c('DELIVERY_TERM_ID', 'Delivery Terms', p_lov => c_dt);
  gen.c('SHIPPING_METHOD_ID', 'Shipping Method', p_lov => c_ship);
  gen.c('DELIVERY_DAYS', 'Delivery in (days)');
  gen.section('Notes', 'fa-align-left', 12, 'OPEN');
  gen.c('TERMS_TEXT', 'Terms and Conditions (printed)', p_width => 12);
  gen.c('REMARKS', 'Internal Remarks', p_width => 12);
  gen.c('REVISION_REASON', 'Reason for this Revision', 'R', p_width => 12);
  gen.c('CANCEL_REASON', 'Reason for Cancelling', 'R', p_width => 12);
  r := gen.form(123, 'Quotation', 'SM_SALES_QUOTATION_MAST', 'QUOTATION_ID', 10, 'DRAFT', 'SAVE,SUBMIT_DOC', 'fa-file-text-o');

  a := gen.action_bar(123);
  gen.item(123, a, 'P123_ACTION_REMARKS', 'Remarks (approval, rejection, revision or cancellation reason)', 'NATIVE_TEXTAREA', 10,
           p_span => 12, p_new_line => true, p_height => 2);
  gen.item(123, a, 'P123_NEW_ID', null, 'NATIVE_HIDDEN', 20);
  gen.button(123, a, 'BACK', 'Back to List', 10, p_url => 'f?p=&APP_ID.:122:&APP_SESSION.::&DEBUG.:::', p_position => 'PREVIOUS');
  gen.button(123, a, 'ADD_CUSTOMER', 'New Customer', 12, p_cond => c_edit, p_icon => 'fa-user-plus',
             p_url => 'f?p=&APP_ID.:127:&APP_SESSION.::&DEBUG.:RP,127::', p_position => 'PREVIOUS');
  gen.button(123, a, 'ADD_PRICE', 'Customer Price', 14, p_cond => c_mgr, p_icon => 'fa-tag',
             p_url => 'f?p=&APP_ID.:128:&APP_SESSION.::&DEBUG.:RP,128:P128_CUSTOMER_ID:&P123_CUSTOMER_ID.', p_position => 'PREVIOUS');
  gen.button(123, a, 'PRINT', 'Print View', 16, p_cond => ':P123_QUOTATION_ID is not null',
             p_url => 'f?p=&APP_ID.:129:&APP_SESSION.::&DEBUG.:RP,129:P129_DOC_TYPE,P129_DOC_ID:SQ,&P123_QUOTATION_ID.', p_position => 'PREVIOUS');
  gen.button(123, a, 'SAVE', 'Save', 20, p_hot => true, p_cond => c_edit);
  gen.button(123, a, 'SUBMIT_DOC', 'Submit for Approval', 30, p_cond => ':P123_QUOTATION_ID is not null and ' || c_edit, p_icon => 'fa-send');
  gen.button(123, a, 'APPROVE', 'Approve', 40, p_cond => c_act);
  gen.button(123, a, 'REJECT', 'Reject', 50, p_danger => true, p_cond => c_act);
  gen.button(123, a, 'SEND', 'Mark as Sent', 60, p_cond => ':P123_STATUS = ''APPROVED''', p_icon => 'fa-envelope-o');
  gen.button(123, a, 'ACCEPT', 'Customer Accepted', 70, p_cond => ':P123_STATUS in (''APPROVED'', ''SENT'')', p_icon => 'fa-thumbs-o-up');
  gen.button(123, a, 'CONVERT', 'Create Sales Order', 80, p_hot => true, p_cond => ':P123_STATUS = ''ACCEPTED''', p_icon => 'fa-shopping-bag');
  gen.button(123, a, 'REVISE', 'Revise', 90, p_icon => 'fa-copy',
             p_cond => ':P123_STATUS in (''SUBMITTED'', ''APPROVED'', ''REJECTED'', ''SENT'', ''ACCEPTED'', ''EXPIRED'')',
             p_confirm => 'Make a new revision? This one becomes read-only.');
  gen.button(123, a, 'CANCEL_DOC', 'Cancel Quotation', 100, p_danger => true,
             p_cond => ':P123_QUOTATION_ID is not null and :P123_STATUS not in (''CONVERTED'', ''SUPERSEDED'', ''CANCELLED'')',
             p_confirm => 'Cancel this quotation?');

  gen.reset_cols;
  gen.c('LINE_NO', '#', 'R');
  gen.c('ITEM_ID', 'Item', p_lov => c_item);
  gen.c('DESCRIPTION', 'Description');
  gen.c('UOM_CODE', 'UOM', p_required => false);
  gen.c('QTY', 'Quantity');
  gen.c('RATE', 'Rate', p_required => false);
  gen.c('LIST_RATE', 'List Rate', 'R');
  gen.c('PRICE_SOURCE', 'Price From', 'R');
  gen.c('DISC_PCT', 'Disc %', p_required => false);
  gen.c('TAX_PCT', 'Tax %', 'R');
  gen.c('NET_AMOUNT', 'Net', 'R');
  gen.c('TAX_AMOUNT', 'Tax', 'R');
  gen.c('TOTAL_AMOUNT', 'Total', 'R');
  gen.c('REMARKS', 'Remarks');
  r := gen.ig(123, 'Items', 'SM_SALES_QUOTATION_DET', 'QUOTATION_DET_ID',
    'select quotation_det_id, line_no, item_id, description, uom_code, qty, rate, list_rate, price_source, disc_pct,' || chr(10) ||
    '       tax_pct + further_pct tax_pct, net_amount, tax_amount + further_tax_amount tax_amount, total_amount, remarks' || chr(10) ||
    '  from sm_sales_quotation_det where quotation_id = :P123_QUOTATION_ID order by line_no',
    20, 'QUOTATION_ID', 'P123_QUOTATION_ID', 'i:u:d', c_ro, p_cond => ':P123_QUOTATION_ID is not null',
    p_add_label => 'Add Item', p_static_id => 'sm_lines', p_icon => 'fa-list',
    p_recalc => 'pkg_sales_quotation.recalc(:P123_QUOTATION_ID);');

  r := gen.ir(123, 'Revisions',
    'select quotation_id, revision_no, quotation_date, total_amount, revision_reason, pkg_sales_ui.badge(status) state' || chr(10) ||
    '  from sm_sales_quotation_mast' || chr(10) ||
    ' where company_id = :G_COMPANY_ID and ' || c_same,
    30, p_link_page => 123, p_link_items => 'P123_QUOTATION_ID', p_link_cols => 'QUOTATION_ID',
    p_cond => ':P123_QUOTATION_ID is not null', p_search => false, p_html_cols => 'STATE', p_sort => 'REVISION_NO',
    p_labels => 'REVISION_NO=Rev.;QUOTATION_DATE=Date;TOTAL_AMOUNT=Total;REVISION_REASON=Reason;STATE=Status',
    p_items_submit => 'P123_QUOTATION_ID', p_rows => 10, p_icon => 'fa-copy', p_collapse => 'C');

  r := gen.ir(123, 'Approval History',
    'select level_no, action, action_by, action_at, remarks from erp_approval_history_v' || chr(10) ||
    ' where doc_type = ''SQ'' and doc_id = :P123_QUOTATION_ID',
    40, p_cond => ':P123_QUOTATION_ID is not null', p_search => false, p_sort => 'ACTION_AT', p_sort_dir => 'ASC',
    p_items_submit => 'P123_QUOTATION_ID', p_rows => 10, p_icon => 'fa-check-square-o', p_collapse => 'E');

  r := gen.ir(123, 'Timeline',
    'select h.action_at, m.revision_no, initcap(h.event) event,' || chr(10) ||
    '       case when h.from_status is not null then pkg_sales_ui.badge(h.from_status) || '' &rarr; '' end' || chr(10) ||
    '       || pkg_sales_ui.badge(h.to_status) state_change, h.action_by, h.remarks' || chr(10) ||
    '  from sm_sales_document_history h' || chr(10) ||
    '  join sm_sales_quotation_mast m on m.quotation_id = h.doc_id' || chr(10) ||
    ' where h.doc_type = ''SQ'' and m.company_id = :G_COMPANY_ID and m.' || c_same,
    50, p_cond => ':P123_QUOTATION_ID is not null', p_search => false, p_html_cols => 'STATE_CHANGE',
    p_sort => 'ACTION_AT', p_sort_dir => 'ASC',
    p_labels => 'ACTION_AT=When;REVISION_NO=Rev.;STATE_CHANGE=Status;ACTION_BY=By',
    p_items_submit => 'P123_QUOTATION_ID', p_rows => 20, p_icon => 'fa-history', p_collapse => 'C');

  -- the header changes prices and totals, so a saved draft is calculated again
  gen.process(123, 'Recalculate', 'pkg_sales_quotation.recalc(:P123_QUOTATION_ID);', 25, p_cond => ':REQUEST = ''SAVE''');
  gen.process(123, 'Submit', 'pkg_sales_quotation.submit(:P123_QUOTATION_ID);', 30, p_button => 'SUBMIT_DOC', p_success => 'Quotation submitted.');
  gen.process(123, 'Approve', 'pkg_sales_approval.approve(''SQ'', :P123_QUOTATION_ID, :P123_ACTION_REMARKS);', 30, p_button => 'APPROVE', p_success => 'Quotation approved.');
  gen.process(123, 'Reject', 'pkg_sales_approval.reject(''SQ'', :P123_QUOTATION_ID, :P123_ACTION_REMARKS);', 30, p_button => 'REJECT', p_success => 'Quotation rejected.');
  gen.process(123, 'Sent', 'pkg_sales_quotation.mark_sent(:P123_QUOTATION_ID);', 30, p_button => 'SEND', p_success => 'Quotation marked as sent.');
  gen.process(123, 'Accept', 'pkg_sales_quotation.accept(:P123_QUOTATION_ID);', 30, p_button => 'ACCEPT', p_success => 'Quotation accepted by the customer.');
  gen.process(123, 'Convert', ':P123_NEW_ID := pkg_sales_order.create_from_quotation(:P123_QUOTATION_ID);', 30, p_button => 'CONVERT', p_success => 'Sales order created.');
  gen.process(123, 'Revise', ':P123_QUOTATION_ID := pkg_sales_quotation.revise(:P123_QUOTATION_ID, :P123_ACTION_REMARKS);', 30, p_button => 'REVISE', p_success => 'New revision created.');
  gen.process(123, 'Cancel', 'pkg_sales_quotation.cancel(:P123_QUOTATION_ID, :P123_ACTION_REMARKS);', 30, p_button => 'CANCEL_DOC', p_success => 'Quotation cancelled.');
  gen.branch(123, 'f?p=&APP_ID.:125:&APP_SESSION.::&DEBUG.:RP,125:P125_ORDER_ID:&P123_NEW_ID.', 10, p_button => 'CONVERT');
  gen.branch(123, 'f?p=&APP_ID.:123:&APP_SESSION.::&DEBUG.:RP,123:P123_QUOTATION_ID:&P123_QUOTATION_ID.', 100);
  gen.finish_app;
end;
/

-- 124 Sales Orders (list) and 125 Sales Order ----------------------------------
declare
  r number;
  a number;
  c_cust constant varchar2(400) := 'select customer_code || '' - '' || customer_name || case when is_active = ''N'' then '' (inactive)'' end d, customer_id r from sm_customers where company_id = :G_COMPANY_ID order by 1';
  c_sp   constant varchar2(300) := 'select salesperson_code || '' - '' || salesperson_name d, salesperson_id r from sm_salespersons where company_id = :G_COMPANY_ID order by 1';
  c_item constant varchar2(400) := 'select item_code || '' - '' || item_name d, item_id r from erp_items i where company_id = :G_COMPANY_ID and is_active = ''Y'' and not exists (select 1 from sm_item_sales s where s.item_id = i.item_id and s.is_saleable = ''N'') order by 1';
  c_st   constant varchar2(300) := 'select type_name d, sales_type_id r from sm_sales_types where company_id = :G_COMPANY_ID order by 1';
  c_dt   constant varchar2(300) := 'select term_name d, delivery_term_id r from sm_delivery_terms where company_id = :G_COMPANY_ID order by 1';
  c_ship constant varchar2(300) := 'select method_name d, shipping_method_id r from sm_shipping_methods where company_id = :G_COMPANY_ID order by 1';
  c_sq   constant varchar2(300) := 'select quotation_no || case when revision_no > 0 then '' Rev. '' || revision_no end d, quotation_id r from sm_sales_quotation_mast where company_id = :G_COMPANY_ID order by 1';
  c_wh   constant varchar2(500) := 'select wh_code || '' - '' || wh_name d, warehouse_id r from erp_warehouses where company_id = :G_COMPANY_ID and branch_id = nvl((select branch_id from sm_sales_order_mast where order_id = :P125_ORDER_ID), :G_BRANCH_ID) order by 1';
  c_addr constant varchar2(400) := 'select address_line || case when city is not null then '', '' || city end d, address_id r from sm_customer_addresses where customer_id = :P125_CUSTOMER_ID and address_type = ''SHIPPING'' order by is_default desc, 1';
  c_edit constant varchar2(200) := 'nvl(:P125_STATUS, ''DRAFT'') in (''DRAFT'', ''REJECTED'')';
  c_ro   constant varchar2(200) := 'nvl(:P125_STATUS, ''DRAFT'') not in (''DRAFT'', ''REJECTED'')';
  c_act  constant varchar2(300) := ':P125_STATUS = ''SUBMITTED'' and pkg_sales_approval.can_act_yn(''SO'', :P125_ORDER_ID) = ''Y''';
  c_mgr  constant varchar2(300) := 'nvl(:P125_STATUS, ''DRAFT'') in (''DRAFT'', ''REJECTED'') and erp_sec.has_role_yn(''SALES_MANAGER'', :G_COMPANY_ID) = ''Y''';
  c_live constant varchar2(200) := ':P125_STATUS in (''APPROVED'', ''PARTIAL'')';
  c_js   constant varchar2(1000) := 'apex.jQuery(document).on("apexafterclosedialog", function (e, d) { if (d && d.P127_CUSTOMER_ID && apex.item("P125_CUSTOMER_ID").node) { apex.jQuery("#P125_CUSTOMER_ID").append(new Option(d.P127_LABEL, d.P127_CUSTOMER_ID)); apex.item("P125_CUSTOMER_ID").setValue(d.P127_CUSTOMER_ID); } });';
begin
  gen.start_app;

  gen.page(124, 'Sales Orders', 'Sales User', p_help => 'All sales orders of the current company.');
  r := gen.region(124, 'Summary', 1, 'NATIVE_DYNAMIC_CONTENT',
                  p_source => 'return pkg_sales_ui.list_kpis(''SO'', :G_COMPANY_ID);', p_language => 'PLSQL',
                  p_options => '#DEFAULT#:t-Region--removeHeader js-removeLandmark:t-Region--noUI', p_css => 'erp-kpi-region');
  r := gen.ir(124, 'Sales Orders',
    'select o.order_id, o.order_no, o.order_date, c.customer_name, o.customer_po_no, o.delivery_date,' || chr(10) ||
    '       s.salesperson_name salesperson, o.currency_code, o.total_amount,' || chr(10) ||
    '       pkg_sales_approval.pending_text(''SO'', o.order_id) waiting_for, pkg_sales_ui.badge(o.status) state' || chr(10) ||
    '  from sm_sales_order_mast o' || chr(10) ||
    '  join sm_customers c on c.customer_id = o.customer_id' || chr(10) ||
    '  left join sm_salespersons s on s.salesperson_id = o.salesperson_id' || chr(10) ||
    ' where o.company_id = :G_COMPANY_ID',
    10, p_link_page => 125, p_link_items => 'P125_ORDER_ID', p_link_cols => 'ORDER_ID', p_sort => 'ORDER_NO',
    p_html_cols => 'STATE',
    p_labels => 'ORDER_NO=Order No.;ORDER_DATE=Date;CUSTOMER_NAME=Customer;CUSTOMER_PO_NO=Customer PO;DELIVERY_DATE=Delivery;CURRENCY_CODE=Currency;TOTAL_AMOUNT=Total;STATE=Status',
    p_icon => 'fa-shopping-bag');
  gen.button(124, r, 'CREATE', 'New Sales Order', 10, p_hot => true, p_icon => 'fa-plus',
             p_url => 'f?p=&APP_ID.:125:&APP_SESSION.::&DEBUG.:RP,125::', p_position => 'RIGHT_OF_IR_SEARCH_BAR');

  gen.page(125, 'Sales Order', 'Sales User', p_parent => 124, p_js => c_js,
           p_help => 'Save the header, then add the items. Submit for approval: discounts outside policy and orders over the credit limit need their own approvers. Approval reserves the free stock.');
  r := gen.region(125, 'Document', 5, 'NATIVE_DYNAMIC_CONTENT',
                  p_source => 'return pkg_sales_ui.doc_banner(''SO'', :P125_ORDER_ID);', p_language => 'PLSQL',
                  p_static_id => 'erp_banner', p_items_submit => 'P125_ORDER_ID',
                  p_options => '#DEFAULT#:t-Region--removeHeader js-removeLandmark:t-Region--noUI', p_css => 'erp-banner-region');
  gen.reset_cols;
  gen.section('Order', 'fa-shopping-bag', 8);
  gen.c('ORDER_NO', 'Order No.', 'R');
  gen.c('ORDER_DATE', 'Date');
  gen.c('QUOTATION_ID', 'Quotation', 'R', p_lov => c_sq);
  gen.c('CUSTOMER_ID', 'Customer', p_lov => c_cust, p_width => 8);
  gen.c('SALES_TYPE_ID', 'Sales Type', p_lov => c_st);
  gen.c('CUSTOMER_PO_NO', 'Customer PO No.');
  gen.c('CUSTOMER_PO_DATE', 'Customer PO Date');
  gen.c('SALESPERSON_ID', 'Salesperson', p_lov => c_sp);
  gen.section('Amounts', 'fa-calculator', 4, 'TOTALS');
  gen.c('GROSS_AMOUNT', 'Gross', 'R');
  gen.c('LINE_DISC_AMOUNT', 'Line Discount', 'R');
  gen.c('ORDER_DISC_AMOUNT', 'Document Discount', 'R');
  gen.c('NET_AMOUNT', 'Net', 'R');
  gen.c('TAX_AMOUNT', 'Sales Tax', 'R');
  gen.c('FURTHER_TAX_AMOUNT', 'Further Tax', 'R');
  gen.c('TOTAL_AMOUNT', 'Total', 'R');
  gen.section('Delivery', 'fa-truck', 12, 'OPEN');
  gen.c('WAREHOUSE_ID', 'Warehouse', p_lov => c_wh);
  gen.c('DELIVERY_DATE', 'Delivery Date');
  gen.c('SHIPPING_ADDRESS_ID', 'Shipping Address', p_lov => c_addr,
        p_help => 'Left empty, the customer''s default shipping address applies.');
  gen.c('DELIVERY_TERM_ID', 'Delivery Terms', p_lov => c_dt);
  gen.c('SHIPPING_METHOD_ID', 'Shipping Method', p_lov => c_ship);
  gen.section('Pricing and Terms', 'fa-money', 12, 'OPEN');
  gen.c('CURRENCY_CODE', 'Currency', p_help => 'Left empty, the customer''s currency applies.');
  gen.c('EXCH_RATE', 'Exchange Rate');
  gen.c('TAX_INCLUSIVE', 'Tax Inclusive');
  gen.c('TERM_ID', 'Payment Terms');
  gen.c('ORDER_DISC_TYPE', 'Discount Type', p_lov => 'STATIC2:Percent;PCT,Amount;AMOUNT');
  gen.c('ORDER_DISC_VALUE', 'Discount');
  gen.section('Notes', 'fa-align-left', 12, 'OPEN');
  gen.c('REMARKS', 'Remarks', p_width => 12);
  gen.c('CLOSE_REASON', 'Reason for Closing or Cancelling', 'R', p_width => 12);
  r := gen.form(125, 'Sales Order', 'SM_SALES_ORDER_MAST', 'ORDER_ID', 10, 'DRAFT,REJECTED', 'SAVE,SUBMIT_DOC', 'fa-shopping-bag');
  -- a new order starts with the branch's first warehouse; the lines take it from the header
  gen.process(125, 'Default warehouse',
    'select min(warehouse_id) into :P125_WAREHOUSE_ID from erp_warehouses' || chr(10) ||
    ' where company_id = :G_COMPANY_ID and branch_id = :G_BRANCH_ID and is_active = ''Y'';',
    15, p_point => 'BEFORE_HEADER', p_cond => ':REQUEST is null and :P125_ORDER_ID is null');

  a := gen.action_bar(125);
  gen.item(125, a, 'P125_ACTION_REMARKS', 'Remarks (approval, rejection, closing or cancellation reason)', 'NATIVE_TEXTAREA', 10,
           p_span => 12, p_new_line => true, p_height => 2);
  gen.item(125, a, 'P125_MSG', null, 'NATIVE_HIDDEN', 20);
  gen.item(125, a, 'P125_NEW_ID', null, 'NATIVE_HIDDEN', 30);
  gen.button(125, a, 'BACK', 'Back to List', 10, p_url => 'f?p=&APP_ID.:124:&APP_SESSION.::&DEBUG.:::', p_position => 'PREVIOUS');
  gen.button(125, a, 'ADD_CUSTOMER', 'New Customer', 12, p_cond => c_edit, p_icon => 'fa-user-plus',
             p_url => 'f?p=&APP_ID.:127:&APP_SESSION.::&DEBUG.:RP,127::', p_position => 'PREVIOUS');
  gen.button(125, a, 'ADD_PRICE', 'Customer Price', 14, p_cond => c_mgr, p_icon => 'fa-tag',
             p_url => 'f?p=&APP_ID.:128:&APP_SESSION.::&DEBUG.:RP,128:P128_CUSTOMER_ID:&P125_CUSTOMER_ID.', p_position => 'PREVIOUS');
  gen.button(125, a, 'PRINT', 'Print View', 16, p_cond => ':P125_ORDER_ID is not null',
             p_url => 'f?p=&APP_ID.:129:&APP_SESSION.::&DEBUG.:RP,129:P129_DOC_TYPE,P129_DOC_ID:SO,&P125_ORDER_ID.', p_position => 'PREVIOUS');
  gen.button(125, a, 'SAVE', 'Save', 20, p_hot => true, p_cond => c_edit);
  gen.button(125, a, 'SUBMIT_DOC', 'Submit for Approval', 30, p_cond => ':P125_ORDER_ID is not null and ' || c_edit, p_icon => 'fa-send');
  gen.button(125, a, 'APPROVE', 'Approve', 40, p_cond => c_act);
  gen.button(125, a, 'REJECT', 'Reject', 50, p_danger => true, p_cond => c_act);
  gen.button(125, a, 'RESERVE', 'Reserve Stock', 60, p_cond => c_live, p_icon => 'fa-lock');
  gen.button(125, a, 'RELEASE', 'Release Reservation', 70, p_cond => c_live, p_icon => 'fa-unlock',
             p_confirm => 'Release the reserved stock of this order?');
  gen.button(125, a, 'DELIVER', 'Create Delivery Challan', 75, p_hot => true, p_icon => 'fa-truck',
             p_cond => c_live || ' and erp_sec.has_role_yn(''STORE_KEEPER'', :G_COMPANY_ID) = ''Y''');
  gen.button(125, a, 'SHORT_CLOSE', 'Close Order', 80, p_cond => c_live, p_confirm => 'Close the open quantities of this order?');
  gen.button(125, a, 'CANCEL_DOC', 'Cancel Order', 90, p_danger => true,
             p_cond => ':P125_ORDER_ID is not null and :P125_STATUS in (''DRAFT'', ''SUBMITTED'', ''APPROVED'', ''REJECTED'')',
             p_confirm => 'Cancel this order?');

  gen.reset_cols;
  gen.c('LINE_NO', '#', 'R');
  gen.c('ITEM_ID', 'Item', p_lov => c_item);
  gen.c('DESCRIPTION', 'Description');
  gen.c('UOM_CODE', 'UOM', p_required => false);
  gen.c('WAREHOUSE_ID', 'Warehouse', p_lov => c_wh);
  gen.c('QTY', 'Quantity');
  gen.c('RATE', 'Rate', p_required => false);
  gen.c('LIST_RATE', 'List Rate', 'R');
  gen.c('PRICE_SOURCE', 'Price From', 'R');
  gen.c('DISC_PCT', 'Disc %', p_required => false);
  gen.c('TAX_PCT', 'Tax %', 'R');
  gen.c('NET_AMOUNT', 'Net', 'R');
  gen.c('TAX_AMOUNT', 'Tax', 'R');
  gen.c('TOTAL_AMOUNT', 'Total', 'R');
  gen.c('DELIVERY_DATE', 'Delivery');
  gen.c('DC_QTY', 'On Challan', 'R');
  gen.c('DELIVERED_QTY', 'Delivered', 'R');
  gen.c('REMARKS', 'Remarks');
  r := gen.ig(125, 'Items', 'SM_SALES_ORDER_DET', 'ORDER_DET_ID',
    'select order_det_id, line_no, item_id, description, uom_code, warehouse_id, qty, rate, list_rate, price_source,' || chr(10) ||
    '       disc_pct, tax_pct + further_pct tax_pct, net_amount, tax_amount + further_tax_amount tax_amount, total_amount,' || chr(10) ||
    '       delivery_date, dc_qty, delivered_qty, remarks' || chr(10) ||
    '  from sm_sales_order_det where order_id = :P125_ORDER_ID order by line_no',
    20, 'ORDER_ID', 'P125_ORDER_ID', 'i:u:d', c_ro, p_cond => ':P125_ORDER_ID is not null',
    p_add_label => 'Add Item', p_static_id => 'sm_lines', p_icon => 'fa-list',
    p_recalc => 'pkg_sales_order.recalc(:P125_ORDER_ID);');

  r := gen.ir(125, 'Stock and Reservation',
    'select d.line_no, i.item_code, i.item_name, w.wh_code warehouse, i.uom_code stock_uom,' || chr(10) ||
    '       round(d.qty * d.uom_factor, 4) ordered_qty, round(d.delivered_qty * d.uom_factor, 4) delivered_qty,' || chr(10) ||
    '       pkg_stock_reservation.line_reserved(d.order_det_id) reserved_qty,' || chr(10) ||
    '       case when d.warehouse_id is not null then pkg_stock_reservation.available_qty(d.warehouse_id, d.item_id) end free_qty' || chr(10) ||
    '  from sm_sales_order_det d' || chr(10) ||
    '  join sm_sales_order_mast o on o.order_id = d.order_id' || chr(10) ||
    '  join erp_items i on i.item_id = d.item_id' || chr(10) ||
    '  left join erp_warehouses w on w.warehouse_id = d.warehouse_id' || chr(10) ||
    ' where d.order_id = :P125_ORDER_ID and o.company_id = :G_COMPANY_ID and i.item_type = ''STOCK''',
    30, p_cond => ':P125_ORDER_ID is not null', p_search => false, p_sort => 'LINE_NO', p_sort_dir => 'ASC',
    p_labels => 'LINE_NO=#;ITEM_CODE=Code;ITEM_NAME=Item;STOCK_UOM=Stock Unit;ORDERED_QTY=Ordered;DELIVERED_QTY=Delivered;RESERVED_QTY=Reserved;FREE_QTY=Free in Warehouse',
    p_items_submit => 'P125_ORDER_ID', p_rows => 20, p_icon => 'fa-cubes', p_collapse => 'E');

  r := gen.ir(125, 'Delivery Challans',
    'select c.challan_id, c.challan_no, c.challan_date, g.gatepass_no,' || chr(10) ||
    '       pkg_sales_ui.badge(case when c.status = ''POSTED'' and g.status = ''POSTED'' then ''DISPATCHED'' else c.status end) state' || chr(10) ||
    '  from sm_delivery_challan_mast c' || chr(10) ||
    '  left join sm_outward_gate_pass_mast g on g.gatepass_id = c.gatepass_id' || chr(10) ||
    ' where c.order_id = :P125_ORDER_ID and c.company_id = :G_COMPANY_ID',
    35, p_link_page => 131, p_link_items => 'P131_CHALLAN_ID', p_link_cols => 'CHALLAN_ID',
    p_cond => ':P125_ORDER_ID is not null', p_search => false, p_html_cols => 'STATE', p_sort => 'CHALLAN_NO',
    p_sort_dir => 'ASC', p_labels => 'CHALLAN_NO=Challan No.;CHALLAN_DATE=Date;GATEPASS_NO=Gate Pass;STATE=Status',
    p_items_submit => 'P125_ORDER_ID', p_rows => 10, p_icon => 'fa-truck', p_collapse => 'E');

  r := gen.ir(125, 'Approval History',
    'select decode(doc_type, ''SO'', ''Order'', ''SDISC'', ''Discount'', ''Credit limit'') approval, level_no, action,' || chr(10) ||
    '       action_by, action_at, remarks' || chr(10) ||
    '  from erp_approval_history_v' || chr(10) ||
    ' where doc_type in (''SO'', ''SDISC'', ''SCRED'') and doc_id = :P125_ORDER_ID',
    40, p_cond => ':P125_ORDER_ID is not null', p_search => false, p_sort => 'ACTION_AT', p_sort_dir => 'ASC',
    p_items_submit => 'P125_ORDER_ID', p_rows => 10, p_icon => 'fa-check-square-o', p_collapse => 'E');

  r := gen.ir(125, 'Timeline',
    'select h.action_at, initcap(h.event) event,' || chr(10) ||
    '       case when h.from_status is not null then pkg_sales_ui.badge(h.from_status) || '' &rarr; '' end' || chr(10) ||
    '       || pkg_sales_ui.badge(h.to_status) state_change, h.action_by, h.remarks' || chr(10) ||
    '  from sm_sales_document_history h' || chr(10) ||
    ' where h.doc_type = ''SO'' and h.doc_id = :P125_ORDER_ID and h.company_id = :G_COMPANY_ID',
    50, p_cond => ':P125_ORDER_ID is not null', p_search => false, p_html_cols => 'STATE_CHANGE',
    p_sort => 'ACTION_AT', p_sort_dir => 'ASC', p_labels => 'ACTION_AT=When;STATE_CHANGE=Status;ACTION_BY=By',
    p_items_submit => 'P125_ORDER_ID', p_rows => 20, p_icon => 'fa-history', p_collapse => 'C');

  gen.process(125, 'Recalculate', 'pkg_sales_order.recalc(:P125_ORDER_ID);', 25, p_cond => ':REQUEST = ''SAVE''');
  gen.process(125, 'Submit', 'pkg_sales_order.submit(:P125_ORDER_ID);', 30, p_button => 'SUBMIT_DOC', p_success => 'Sales order submitted.');
  gen.process(125, 'Approve', 'pkg_sales_approval.approve(''SO'', :P125_ORDER_ID, :P125_ACTION_REMARKS);', 30, p_button => 'APPROVE', p_success => 'Approval recorded.');
  gen.process(125, 'Reject', 'pkg_sales_approval.reject(''SO'', :P125_ORDER_ID, :P125_ACTION_REMARKS);', 30, p_button => 'REJECT', p_success => 'Sales order rejected.');
  gen.process(125, 'Reserve',
    'declare l varchar2(4000);' || chr(10) ||
    'begin' || chr(10) ||
    '  l := pkg_stock_reservation.reserve_order(:P125_ORDER_ID);' || chr(10) ||
    '  :P125_MSG := case when l is null then ''All open quantities are reserved.'' else ''Not fully reserved: '' || l end;' || chr(10) ||
    'end;', 30, p_button => 'RESERVE', p_success => '&P125_MSG.');
  gen.process(125, 'Release',
    'begin' || chr(10) ||
    '  for h in (select company_id, branch_id from sm_sales_order_mast' || chr(10) ||
    '             where order_id = :P125_ORDER_ID and company_id = :G_COMPANY_ID) loop' || chr(10) ||
    '    erp_util.assert(erp_sec.has_role_yn(''STORE_KEEPER'', h.company_id, h.branch_id) = ''Y''' || chr(10) ||
    '                    or erp_sec.has_role_yn(''SALES_MANAGER'', h.company_id, h.branch_id) = ''Y'',' || chr(10) ||
    '                    ''Releasing stock needs the STORE_KEEPER or SALES_MANAGER role for this branch.'');' || chr(10) ||
    '    pkg_stock_reservation.release_order(:P125_ORDER_ID, :P125_ACTION_REMARKS);' || chr(10) ||
    '  end loop;' || chr(10) ||
    'end;', 30, p_button => 'RELEASE', p_success => 'Reservation released.');
  gen.process(125, 'Delivery challan', ':P125_NEW_ID := pkg_delivery_challan.create_from_order(:P125_ORDER_ID);', 30, p_button => 'DELIVER');
  gen.process(125, 'Close order', 'pkg_sales_order.short_close(:P125_ORDER_ID, :P125_ACTION_REMARKS);', 30, p_button => 'SHORT_CLOSE', p_success => 'Sales order closed.');
  gen.process(125, 'Cancel', 'pkg_sales_order.cancel(:P125_ORDER_ID, :P125_ACTION_REMARKS);', 30, p_button => 'CANCEL_DOC', p_success => 'Sales order cancelled.');
  gen.branch(125, 'f?p=&APP_ID.:131:&APP_SESSION.::&DEBUG.:RP,131:P131_CHALLAN_ID:&P125_NEW_ID.', 10, p_button => 'DELIVER');
  gen.branch(125, 'f?p=&APP_ID.:125:&APP_SESSION.::&DEBUG.:RP,125:P125_ORDER_ID:&P125_ORDER_ID.', 100);
  gen.finish_app;
end;
/

-- 126 Stock availability --------------------------------------------------------
declare
  r number;
begin
  gen.start_app;
  gen.page(126, 'Stock Availability', 'Sales User',
           p_help => 'Stock on hand, what sales orders have reserved and what is still free, by warehouse, in stock units.');
  r := gen.ir(126, 'Stock Availability',
    'select wh_code warehouse, wh_name warehouse_name, item_code, item_name, uom_code, qty_on_hand, reserved_qty, available_qty' || chr(10) ||
    '  from sm_stock_availability_v where company_id = :G_COMPANY_ID',
    10, p_sort => 'ITEM_CODE', p_sort_dir => 'ASC', p_rows => 50,
    p_labels => 'ITEM_CODE=Code;ITEM_NAME=Item;UOM_CODE=Unit;QTY_ON_HAND=On Hand;RESERVED_QTY=Reserved;AVAILABLE_QTY=Free',
    p_icon => 'fa-cubes', p_collapse => 'E');
  r := gen.ir(126, 'Reservations by Sales Order',
    'select x.order_id, o.order_no, c.customer_name, i.item_code, i.item_name, w.wh_code warehouse,' || chr(10) ||
    '       x.reserved_qty - x.consumed_qty - x.released_qty open_qty' || chr(10) ||
    '  from sm_stock_reservation x' || chr(10) ||
    '  join sm_sales_order_mast o on o.order_id = x.order_id' || chr(10) ||
    '  join sm_customers c on c.customer_id = o.customer_id' || chr(10) ||
    '  join erp_items i on i.item_id = x.item_id' || chr(10) ||
    '  join erp_warehouses w on w.warehouse_id = x.warehouse_id' || chr(10) ||
    ' where x.company_id = :G_COMPANY_ID and x.reserved_qty - x.consumed_qty - x.released_qty > 0',
    20, p_link_page => 125, p_link_items => 'P125_ORDER_ID', p_link_cols => 'ORDER_ID',
    p_sort => 'ORDER_NO', p_sort_dir => 'ASC', p_rows => 25,
    p_labels => 'ORDER_NO=Order No.;CUSTOMER_NAME=Customer;ITEM_CODE=Code;ITEM_NAME=Item;OPEN_QTY=Reserved Quantity',
    p_icon => 'fa-lock', p_collapse => 'E');
  gen.finish_app;
end;
/
