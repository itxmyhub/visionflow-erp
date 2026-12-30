-- Recreates the sales lookup indexes dropped to fit the 25 MB workspace quota.
-- Run after more storage is granted. Needs about 4 MB.
create index sm_territories_reg_ix on sm_territories (region_id)
/
create index sm_sp_team_ix on sm_salespersons (team_id)
/
create index sm_sp_terr_ix on sm_salespersons (territory_id)
/
create index sm_pli_item_ix on sm_price_list_items (item_id)
/
create index sm_cust_cat_ix on sm_customers (category_id)
/
create index sm_cust_grp_ix on sm_customers (group_id)
/
create index sm_cust_sp_ix on sm_customers (salesperson_id)
/
create index sm_cust_terr_ix on sm_customers (territory_id)
/
create index sm_caddr_cust_ix on sm_customer_addresses (customer_id)
/
create index sm_ccon_cust_ix on sm_customer_contacts (customer_id)
/
create index sm_cprice_item_ix on sm_customer_prices (item_id)
/
create index sm_disc_co_ix on sm_discount_policies (company_id)
/
create index sm_inq_date_ix on sm_sales_inquiry_mast (company_id, inquiry_date)
/
create index sm_inq_cust_ix on sm_sales_inquiry_mast (customer_id, status)
/
create index sm_inq_status_ix on sm_sales_inquiry_mast (status, branch_id)
/
create index sm_inq_br_ix on sm_sales_inquiry_mast (branch_id)
/
create index sm_inq_sp_ix on sm_sales_inquiry_mast (salesperson_id)
/
create index sm_inqd_item_ix on sm_sales_inquiry_det (item_id)
/
create index sm_sq_date_ix on sm_sales_quotation_mast (company_id, quotation_date)
/
create index sm_sq_cust_ix on sm_sales_quotation_mast (customer_id, status)
/
create index sm_sq_status_ix on sm_sales_quotation_mast (status, branch_id)
/
create index sm_sq_br_ix on sm_sales_quotation_mast (branch_id)
/
create index sm_sq_inq_ix on sm_sales_quotation_mast (inquiry_id)
/
create index sm_sq_sp_ix on sm_sales_quotation_mast (salesperson_id)
/
create index sm_sqd_item_ix on sm_sales_quotation_det (item_id)
/
create index sm_sqd_tax_ix on sm_sales_quotation_det (tax_id)
/
create index sm_so_date_ix on sm_sales_order_mast (company_id, order_date)
/
create index sm_so_cust_ix on sm_sales_order_mast (customer_id, status)
/
create index sm_so_status_ix on sm_sales_order_mast (status, branch_id)
/
create index sm_so_br_ix on sm_sales_order_mast (branch_id)
/
create index sm_so_sq_ix on sm_sales_order_mast (quotation_id)
/
create index sm_so_wh_ix on sm_sales_order_mast (warehouse_id)
/
create index sm_so_addr_ix on sm_sales_order_mast (shipping_address_id)
/
create index sm_so_sp_ix on sm_sales_order_mast (salesperson_id)
/
create index sm_sod_item_ix on sm_sales_order_det (item_id)
/
create index sm_sod_sqd_ix on sm_sales_order_det (quotation_det_id)
/
create index sm_sod_wh_ix on sm_sales_order_det (warehouse_id)
/
create index sm_sod_tax_ix on sm_sales_order_det (tax_id)
/
create index sm_rsv_stock_ix on sm_stock_reservation (item_id, warehouse_id)
/
create index sm_rsv_sod_ix on sm_stock_reservation (order_det_id)
/
create index sm_rsv_so_ix on sm_stock_reservation (order_id)
/
create index sm_rsv_wh_ix on sm_stock_reservation (warehouse_id)
/
create index sm_hist_doc_ix on sm_sales_document_history (doc_type, doc_id)
/
create index sm_hist_co_ix on sm_sales_document_history (company_id, action_at)
/
create index sm_ogp_date_ix on sm_outward_gate_pass_mast (company_id, gatepass_date)
/
create index sm_ogp_status_ix on sm_outward_gate_pass_mast (status, branch_id)
/
create index sm_ogp_br_ix on sm_outward_gate_pass_mast (branch_id)
/
create index sm_ogp_trans_ix on sm_outward_gate_pass_mast (transporter_id)
/
create index sm_dc_date_ix on sm_delivery_challan_mast (company_id, challan_date)
/
create index sm_dc_cust_ix on sm_delivery_challan_mast (customer_id, status)
/
create index sm_dc_so_ix on sm_delivery_challan_mast (order_id)
/
create index sm_dc_status_ix on sm_delivery_challan_mast (status, branch_id)
/
create index sm_dc_br_ix on sm_delivery_challan_mast (branch_id)
/
create index sm_dc_wh_ix on sm_delivery_challan_mast (warehouse_id)
/
create index sm_dc_addr_ix on sm_delivery_challan_mast (shipping_address_id)
/
create index sm_dc_ogp_ix on sm_delivery_challan_mast (gatepass_id)
/
create index sm_dcd_sod_ix on sm_delivery_challan_det (order_det_id)
/
create index sm_dcd_item_ix on sm_delivery_challan_det (item_id)
/
create index sm_ogpd_dc_ix on sm_outward_gate_pass_det (challan_id)
/
create index sm_dp_dc_ix on sm_delivery_posting (challan_id)
/
create index sm_dp_ogp_ix on sm_delivery_posting (gatepass_id)
/
create index sm_dpd_dcd_ix on sm_delivery_posting_det (challan_det_id)
/
