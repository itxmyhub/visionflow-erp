-- Renders every existing document of every type with the common print template.
-- Read-only. Prints one line per type: how many rendered, and any failures.
declare
  type t_list is table of varchar2(400);
  l_types t_list := t_list(
    'PR:pur_pr_headers:pr_id:pr_no', 'QUO:pur_quotations:quote_id:quote_no', 'QCS:pur_qcs_headers:qcs_id:qcs_no',
    'PO:pur_po_headers:po_id:po_no', 'IGP:pur_igp_headers:igp_id:igp_no', 'IRN:pur_irn_headers:irn_id:irn_no',
    'GRN:pur_grn_headers:grn_id:grn_no', 'PINV:pur_inv_headers:inv_id:inv_no', 'PAY:pur_payments:pay_id:pay_no',
    'PRTN:pur_returns:ret_id:ret_no', 'INQ:sm_sales_inquiry_mast:inquiry_id:inquiry_no',
    'SQ:sm_sales_quotation_mast:quotation_id:quotation_no', 'SO:sm_sales_order_mast:order_id:order_no',
    'SDC:sm_delivery_challan_mast:challan_id:challan_no', 'SOGP:sm_outward_gate_pass_mast:gatepass_id:gatepass_no');
  l_cur sys_refcursor;
  l_id number; l_co number; l_no varchar2(60);
  l_html clob;
  l_ok pls_integer; l_bad pls_integer; l_err varchar2(400); l_max number;
begin
  for i in 1 .. l_types.count loop
    l_ok := 0; l_bad := 0; l_err := null; l_max := 0;
    open l_cur for 'select ' || regexp_substr(l_types(i), '[^:]+', 1, 3) || ', company_id, ' || regexp_substr(l_types(i), '[^:]+', 1, 4)
                   || ' from ' || regexp_substr(l_types(i), '[^:]+', 1, 2);
    loop
      fetch l_cur into l_id, l_co, l_no;
      exit when l_cur%notfound;
      begin
        l_html := erp_print.document(regexp_substr(l_types(i), '[^:]+', 1, 1), l_id, l_co);
        if instr(l_html, 'xp-head') > 0 and instr(l_html, l_no) > 0 and instr(l_html, 'xp-sign') > 0 then
          l_ok := l_ok + 1;
          l_max := greatest(l_max, regexp_count(l_html, '<tr>'));
        else
          l_bad := l_bad + 1; l_err := l_no || ': incomplete';
        end if;
      exception
        when others then
          l_bad := l_bad + 1; l_err := l_no || ': ' || substr(sqlerrm || ' ' || dbms_utility.format_error_backtrace, 1, 300);
      end;
    end loop;
    close l_cur;
    dbms_output.put_line(rpad(regexp_substr(l_types(i), '[^:]+', 1, 1), 5) || ' ok ' || l_ok || ' failed ' || l_bad
                         || ' rows ' || l_max || ' ' || l_err);
  end loop;
end;
/
