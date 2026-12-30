-- =============================================================================
-- Purchase ERP - 09 - end-to-end cycle test (self-contained, ROLLS BACK)
-- Creates a throw-away company, runs PR -> quotations -> QCS -> PO -> partial
-- IGP -> IRN with rejection -> GRN -> invoice with freight % and finance amount
-- -> rejected return -> debit note -> payment, then reconciles stock, GL,
-- supplier ledger and open invoices, and checks the controls that must block
-- duplicates, over-receipts, edits to posted documents and missing roles.
-- Run as the schema owner with server output on. Nothing is kept.
-- (This file avoids the colon character so it can be pasted into SQL Commands.)
-- =============================================================================
declare
  l_co    number; l_br  number; l_wh  number; l_bank number; l_gst number; l_wht number;
  l_cat   number; l_net30 number;
  l_it1   number; l_it2 number; l_s1 number; l_s2 number;
  l_pr    number; l_q1 number; l_q2 number; l_qcs number; l_n number;
  l_po    number; l_po2 number; l_igp number; l_igp2 number; l_irn number; l_grn number;
  l_inv   number; l_ret1 number; l_ret2 number; l_pay number;
  l_num   number; l_num2 number; l_num3 number; l_txt varchar2(400);
  l_pass  number := 0;
  l_fail  number := 0;
  l_year  varchar2(4) := to_char(sysdate, 'YYYY');

  procedure chk (p_ok in boolean, p_msg in varchar2) is
  begin
    if nvl(p_ok, false) then
      l_pass := l_pass + 1;
      dbms_output.put_line('PASS  ' || p_msg);
    else
      l_fail := l_fail + 1;
      dbms_output.put_line('FAIL  ' || p_msg);
    end if;
  end chk;

  procedure expect_err (p_block in varchar2, p_like in varchar2, p_msg in varchar2) is
  begin
    execute immediate p_block;
    chk(false, p_msg || ' (no error was raised)');
  exception
    when others then
      erp_util.api_reset;
      erp_gl.reset;
      chk(instr(lower(sqlerrm), lower(p_like)) > 0, p_msg || ' -> ' || substr(sqlerrm, 1, 160));
  end expect_err;

  function gl_bal (p_key in varchar2) return number is   -- debit - credit
    l_b number;
  begin
    select nvl(sum(l.debit - l.credit), 0) into l_b
      from erp_gl_lines l join erp_gl_vouchers v on v.voucher_id = l.voucher_id
     where v.company_id = l_co and v.status = 'POSTED' and l.account_id = erp_util.account_for(l_co, p_key);
    return l_b;
  end gl_bal;
begin
  erp_util.set_user_override('ZZ_TESTER');

  -- ---------------------------------------------------------------- setup
  l_co := erp_setup.create_company('ZZT', 'ZZ Cycle Test Co', 'PKR', 'HO', 'Head Office', 'ZZ_TESTER');
  update erp_companies set receipt_tolerance_pct = 5 where company_id = l_co;
  select branch_id into l_br from erp_branches where company_id = l_co;
  select warehouse_id into l_wh from erp_warehouses where company_id = l_co and wh_code = 'MAIN';
  select bank_account_id into l_bank from erp_bank_accounts where company_id = l_co and account_title = 'Main Bank Account';
  select tax_id into l_gst from erp_taxes where company_id = l_co and tax_code = 'GST18';
  select tax_id into l_wht from erp_taxes where company_id = l_co and tax_code = 'WHT45';
  select category_id into l_cat from erp_item_categories where company_id = l_co and category_code = 'RM';
  select term_id into l_net30 from erp_payment_terms where company_id = l_co and term_code = 'NET30';
  select count(*) into l_num from erp_periods where company_id = l_co;
  chk(l_num = 24, 'company setup created 24 accounting periods');

  insert into erp_items (company_id, item_code, item_name, category_id, uom_code, item_type, inspection_required, default_tax_id)
  values (l_co, 'ZZ-STEEL', 'Steel sheet 2mm', l_cat, 'KG', 'STOCK', 'Y', l_gst) returning item_id into l_it1;
  insert into erp_items (company_id, item_code, item_name, category_id, uom_code, item_type, inspection_required, default_tax_id)
  values (l_co, 'ZZ-PAINT', 'Primer paint', l_cat, 'LTR', 'STOCK', 'Y', l_gst) returning item_id into l_it2;
  insert into erp_suppliers (company_id, supplier_code, supplier_name, currency_code, term_id, wht_tax_id)
  values (l_co, 'ZS1', 'ZZ Steel Traders', 'PKR', l_net30, l_wht) returning supplier_id into l_s1;
  insert into erp_suppliers (company_id, supplier_code, supplier_name, currency_code, term_id, wht_tax_id)
  values (l_co, 'ZS2', 'ZZ Chemicals', 'PKR', l_net30, l_wht) returning supplier_id into l_s2;
  expect_err('begin insert into erp_suppliers (company_id, supplier_code, supplier_name, currency_code) values ('
             || l_co || ', ''ZS3'', ''zz steel traders'', ''PKR''); end;', 'unique constraint',
             'duplicate supplier name (case-insensitive) is blocked');

  -- ---------------------------------------------------------------- PR
  insert into pur_pr_headers (company_id, branch_id, pr_date, requested_by, required_date, purpose)
  values (l_co, l_br, trunc(sysdate), 'ZZ_TESTER', trunc(sysdate) + 7, 'Cycle test') returning pr_id into l_pr;
  insert into pur_pr_lines (pr_id, line_no, item_id, uom_code, qty, est_rate) values (l_pr, 1, l_it1, 'KG', 100, 500);
  insert into pur_pr_lines (pr_id, line_no, item_id, uom_code, qty, est_rate) values (l_pr, 2, l_it2, 'LTR', 50, 1000);
  select pr_no into l_txt from pur_pr_headers where pr_id = l_pr;
  chk(l_txt = 'PR-HO-' || l_year || '-00001', 'PR numbered automatically (' || l_txt || ')');
  pur_pr.submit(l_pr);
  select status, est_total into l_txt, l_num from pur_pr_headers where pr_id = l_pr;
  chk(l_txt = 'SUBMITTED' and l_num = 100000, 'PR submitted for approval, estimate 100000');
  expect_err('begin update pur_pr_lines set qty = 1 where pr_id = ' || l_pr || '; end;', 'no longer be changed',
             'submitted PR lines are locked');
  pur_pr.approve(l_pr, 'ok');
  select status into l_txt from pur_pr_headers where pr_id = l_pr;
  chk(l_txt = 'APPROVED', 'PR approved');

  -- ---------------------------------------------------------------- quotations + QCS
  l_q1 := pur_quote.create_from_pr(l_pr, l_s1);
  l_q2 := pur_quote.create_from_pr(l_pr, l_s2);
  update pur_quotation_lines set rate = case item_id when l_it1 then 480 else 1050 end where quote_id = l_q1;
  update pur_quotation_lines set rate = case item_id when l_it1 then 495 else 990 end where quote_id = l_q2;
  pur_quote.mark_received(l_q1);
  pur_quote.mark_received(l_q2);
  expect_err('declare x number; begin x := pur_quote.create_from_pr(' || l_pr || ', ' || l_s1 || '); end;',
             'already exists', 'second quotation from the same supplier is blocked');
  l_qcs := pur_quote.create_qcs(l_pr);
  select count(*) into l_num from pur_qcs_lines
   where qcs_id = l_qcs and ((pr_line_id in (select pr_line_id from pur_pr_lines where pr_id = l_pr and item_id = l_it1) and supplier_id = l_s1)
                          or (pr_line_id in (select pr_line_id from pur_pr_lines where pr_id = l_pr and item_id = l_it2) and supplier_id = l_s2));
  chk(l_num = 2, 'comparison picks the lowest rate per item (steel from ZS1, paint from ZS2)');
  pur_quote.submit_qcs(l_qcs);
  pur_quote.approve_qcs(l_qcs);
  l_n := pur_quote.create_pos(l_qcs, l_wh);
  chk(l_n = 2, 'one PO per selected supplier created from the comparison');
  select po_id into l_po from pur_po_headers where qcs_id = l_qcs and supplier_id = l_s1;
  select po_id into l_po2 from pur_po_headers where qcs_id = l_qcs and supplier_id = l_s2;
  select status into l_txt from pur_pr_headers where pr_id = l_pr;
  chk(l_txt = 'CLOSED', 'PR closed once every line is ordered');
  select count(*) into l_num from pur_quotations where pr_id = l_pr and status = 'SELECTED';
  chk(l_num = 2, 'selected quotations marked SELECTED');

  pur_po.cancel(l_po2, 'not needed');
  select status into l_txt from pur_pr_headers where pr_id = l_pr;
  select ordered_qty into l_num from pur_pr_lines where pr_id = l_pr and item_id = l_it2;
  chk(l_txt = 'APPROVED' and l_num = 0, 'cancelling a PO re-opens the PR line');

  -- ---------------------------------------------------------------- PO approval with roles
  erp_setup.grant_role('ZZ_BUYER', 'BUYER', l_co);
  erp_util.set_user_override('ZZ_BUYER');
  pur_po.submit(l_po);
  select status, net_amount into l_txt, l_num from pur_po_headers where po_id = l_po;
  chk(l_txt = 'SUBMITTED' and l_num = 56640, 'PO submitted by the buyer, net 56640 (48000 + 18% tax)');
  expect_err('begin pur_po.approve(' || l_po || '); end;', 'PO_APPROVER', 'buyer without PO_APPROVER cannot approve');
  expect_err('declare x number; begin x := pur_invoice.create_from_po(' || l_po || ', ''X'', sysdate); end;',
             'Access denied', 'buyer cannot enter supplier invoices');
  erp_util.set_user_override('ZZ_TESTER');
  pur_po.approve(l_po);
  select status into l_txt from pur_po_headers where po_id = l_po;
  chk(l_txt = 'APPROVED', 'PO approved by an approver');
  select count(*) into l_num from erp_approval_history_v where doc_type = 'PO' and doc_id = l_po;
  chk(l_num = 2, 'approval history records submit + approve');
  expect_err('begin update pur_po_lines set rate = 1 where po_id = ' || l_po || '; end;', 'no longer be changed',
             'approved PO lines are locked');
  expect_err('begin update pur_po_headers set remarks = ''x'' where po_id = ' || l_po || '; end;', 'no longer be changed',
             'approved PO header is locked');

  -- ---------------------------------------------------------------- partial receipt
  l_igp := pur_receipt.create_igp(l_po);
  update pur_igp_headers set supplier_dc_no = 'DC-1', vehicle_no = 'LEA-1234' where igp_id = l_igp;
  update pur_igp_lines set qty = 60 where igp_id = l_igp;
  pur_receipt.post_igp(l_igp);
  select gate_qty into l_num from pur_po_lines where po_id = l_po;
  select status into l_txt from pur_po_headers where po_id = l_po;
  chk(l_num = 60 and l_txt = 'PARTIAL', 'partial gate pass of 60 posted, PO PARTIAL');

  l_igp2 := pur_receipt.create_igp(l_po);
  select qty into l_num from pur_igp_lines where igp_id = l_igp2;
  chk(l_num = 40, 'next gate pass proposes the open balance of 40');
  update pur_igp_lines set qty = 50 where igp_id = l_igp2;
  expect_err('begin pur_receipt.post_igp(' || l_igp2 || '); end;', 'exceeds the open PO balance',
             'over-receipt beyond 5% tolerance (50 > 45) is blocked');
  expect_err('begin update pur_igp_headers set supplier_dc_no = ''dc-1'' where igp_id = ' || l_igp2 || '; end;',
             'unique constraint', 'same supplier delivery challan cannot be entered twice');
  pur_receipt.cancel_igp(l_igp2);

  -- ---------------------------------------------------------------- inspection with rejection
  l_irn := pur_receipt.create_irn(l_igp);
  update pur_irn_lines set accepted_qty = 55, rejected_qty = 5 where irn_id = l_irn;
  expect_err('begin pur_receipt.post_irn(' || l_irn || '); end;', 'rejection reason', 'rejection needs a reason');
  update pur_irn_lines set rejection_reason = 'Rusted edges' where irn_id = l_irn;
  pur_receipt.post_irn(l_irn);
  select accepted_qty, rejected_qty into l_num, l_num2 from pur_po_lines where po_id = l_po;
  chk(l_num = 55 and l_num2 = 5, 'inspection posted - 55 accepted, 5 rejected');

  -- ---------------------------------------------------------------- GRN
  l_grn := pur_receipt.create_grn(l_irn);
  select qty, unit_cost into l_num, l_num2 from pur_grn_lines where grn_id = l_grn;
  chk(l_num = 55 and l_num2 = 480, 'GRN takes only accepted qty 55 at PO cost 480');
  pur_receipt.post_grn(l_grn);
  select qty_on_hand, stock_value into l_num, l_num2 from erp_item_stock where warehouse_id = l_wh and item_id = l_it1;
  chk(l_num = 55 and l_num2 = 26400, 'stock received - 55 KG valued 26400');
  chk(gl_bal('GRNI') = -26400 and gl_bal('INVENTORY') = 26400, 'GL - Dr Inventory / Cr GRNI 26400');
  expect_err('begin pur_receipt.post_grn(' || l_grn || '); end;', 'already posted', 'GRN cannot be posted twice');
  expect_err('begin delete from pur_grn_headers where grn_id = ' || l_grn || '; end;', 'Only draft',
             'posted GRN cannot be deleted');

  -- ---------------------------------------------------------------- invoice + landed cost
  l_inv := pur_invoice.create_from_po(l_po, 'SINV-001', trunc(sysdate));
  pur_invoice.add_charge(l_inv, 'FREIGHT', 'PCT', 2);
  pur_invoice.add_charge(l_inv, 'FINANCE', 'AMOUNT', 1000, 'VALUE', 'SUPPLIER');
  pur_invoice.post(l_inv);
  select net_payable, landed_total, total_charges into l_num, l_num2, l_num3 from pur_inv_headers where inv_id = l_inv;
  chk(l_num = 32152, 'invoice payable 32152 = 26400 goods + 4752 tax + 1000 supplier finance charge');
  chk(l_num2 = 27928 and l_num3 = 1528, 'landed cost 27928 = 26400 + 528 freight (2%) + 1000 finance');
  select landed_unit_cost into l_num from pur_inv_lines where inv_id = l_inv;
  chk(l_num = 507.781818, 'landed unit cost 507.781818 per KG');
  select stock_value into l_num from erp_item_stock where warehouse_id = l_wh and item_id = l_it1;
  chk(l_num = 27928, 'stock revalued to landed cost 27928');
  chk(gl_bal('GRNI') = 0, 'GRNI cleared by the invoice');
  chk(gl_bal('FREIGHT_ACCRUAL') = -528, 'freight payable to transporter accrued 528');
  expect_err('declare x number; begin x := pur_invoice.create_from_po(' || l_po || ', ''sinv-001'', sysdate); end;',
             'already recorded', 'duplicate supplier invoice number is blocked');
  expect_err('begin update pur_inv_headers set remarks = ''x'' where inv_id = ' || l_inv || '; end;',
             'no longer be changed', 'posted invoice is locked');
  expect_err('begin pur_invoice.post(' || l_inv || '); end;', 'already posted', 'invoice cannot be posted twice');

  -- ---------------------------------------------------------------- returns
  l_ret1 := pur_return.create_rejected(l_irn);
  pur_return.post(l_ret1);
  select returned_qty into l_num from pur_irn_lines where irn_id = l_irn;
  select voucher_id into l_num2 from pur_returns where ret_id = l_ret1;
  chk(l_num = 5 and l_num2 is null, 'rejected 5 KG returned (no stock / GL effect)');

  l_ret2 := pur_return.create_from_invoice(l_inv);
  update pur_return_lines set qty = 5, reason = 'Wrong gauge' where ret_id = l_ret2;
  pur_return.post(l_ret2);
  select qty_on_hand, stock_value into l_num, l_num2 from erp_item_stock where warehouse_id = l_wh and item_id = l_it1;
  chk(l_num = 50 and l_num2 = 25389.09, 'debit note took 5 KG out at average cost (stock 50 / 25389.09)');
  select returned_amount into l_num from pur_inv_headers where inv_id = l_inv;
  chk(l_num = 2832, 'debit note reduces the invoice by 2832 (2400 goods + 432 tax)');
  expect_err('declare r number; begin r := pur_return.create_from_invoice(' || l_inv
             || '); update pur_return_lines set qty = 60 where ret_id = r; pur_return.post(r); end;',
             'exceeds the invoiced quantity', 'returning more than invoiced is blocked');

  -- ---------------------------------------------------------------- payment
  insert into pur_payments (company_id, branch_id, pay_date, supplier_id, bank_account_id, pay_mode,
                            currency_code, exch_rate, amount, wht_tax_id)
  values (l_co, l_br, trunc(sysdate), l_s1, l_bank, 'BANK_TRANSFER', 'PKR', 1, 20000, l_wht)
  returning pay_id into l_pay;
  pur_payment.auto_allocate(l_pay);
  select nvl(sum(alloc_amount), 0) into l_num from pur_payment_allocs where pay_id = l_pay and inv_id = l_inv;
  chk(l_num = 20000, 'payment auto-allocated to the open invoice');
  pur_payment.submit(l_pay);
  select status, wht_amount into l_txt, l_num from pur_payments where pay_id = l_pay;
  chk(l_txt = 'SUBMITTED' and l_num = 900, 'payment submitted, 4.5% withholding 900');
  pur_payment.approve(l_pay);
  pur_payment.post(l_pay);
  select paid_amount into l_num from pur_inv_headers where inv_id = l_inv;
  chk(l_num = 20000 and pur_invoice.balance(l_inv) = 9320, 'invoice paid 20000, balance 9320');
  expect_err('declare p number; begin insert into pur_payments (company_id, branch_id, supplier_id, bank_account_id, '
             || 'currency_code, amount) values (' || l_co || ', ' || l_br || ', ' || l_s1 || ', ' || l_bank
             || ', ''PKR'', 10000) returning pay_id into p; insert into pur_payment_allocs (pay_id, line_no, inv_id, '
             || 'alloc_amount) values (p, 1, ' || l_inv || ', 10000); pur_payment.submit(p); end;',
             'exceeds its open balance', 'over-allocation of a payment is blocked');

  -- ---------------------------------------------------------------- reconciliation
  select nvl(sum(stock_value), 0) into l_num from erp_item_stock where company_id = l_co;
  chk(l_num = gl_bal('INVENTORY'), 'stock valuation ' || l_num || ' = GL inventory ' || gl_bal('INVENTORY'));
  select nvl(sum(credit - debit), 0) into l_num from erp_supplier_ledger where company_id = l_co and supplier_id = l_s1;
  select nvl(sum(balance), 0) into l_num2 from pur_inv_outstanding_v where company_id = l_co;
  chk(l_num = 9320 and l_num = -gl_bal('AP') and l_num = l_num2,
      'supplier ledger ' || l_num || ' = GL payables ' || -gl_bal('AP') || ' = open invoices ' || l_num2);
  select nvl(sum(uninvoiced_value), 0) into l_num from pur_grni_v where company_id = l_co;
  chk(l_num = -gl_bal('GRNI'), 'GRNI report ' || l_num || ' = GL GRNI ' || -gl_bal('GRNI'));
  select nvl(sum(debit), 0), nvl(sum(credit), 0) into l_num, l_num2 from erp_trial_balance_v where company_id = l_co;
  chk(l_num = l_num2, 'trial balance balances (' || l_num || ')');
  select count(*) into l_num from erp_gl_vouchers where company_id = l_co;
  chk(l_num = 4, 'four vouchers - GRN, invoice, debit note, payment');
  select count(*) into l_num from erp_stock_txns where company_id = l_co;
  chk(l_num = 3, 'three stock movements - receipt, landed-cost adjustment, return');
  select count(*) into l_num from erp_audit_log where table_name = 'PUR_PO_HEADERS' and pk_value = to_char(l_po);
  chk(l_num > 0, 'audit trail recorded PO changes (' || l_num || ' rows)');
  select created_by into l_txt from pur_po_headers where po_id = l_po;
  chk(l_txt = 'ZZ_TESTER', 'who-columns stamped (created_by ' || l_txt || ')');
  select prs_open + pos_open into l_num from pur_dashboard_v where company_id = l_co;
  chk(l_num >= 1, 'dashboard view returns company KPIs');

  dbms_output.put_line('----------------------------------------');
  dbms_output.put_line('RESULT  ' || l_pass || ' passed, ' || l_fail || ' failed');
  rollback;
  erp_util.set_user_override(null);
  dbms_output.put_line('rolled back - nothing kept');
exception
  when others then
    dbms_output.put_line('ABORTED  ' || sqlerrm);
    dbms_output.put_line(dbms_utility.format_error_backtrace);
    dbms_output.put_line('RESULT  ' || l_pass || ' passed, ' || l_fail || ' failed before the abort');
    rollback;
    erp_util.api_reset;
    erp_util.set_user_override(null);
end;
