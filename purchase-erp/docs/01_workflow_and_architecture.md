# Purchase Management Module — Workflow Analysis & Database Architecture

Oracle APEX 26.2 / Oracle Database (schema `WKSP_YOURWORKSPACE`). Object prefixes:
`ERP_` = shared ERP core (organisation, security, numbering, approvals, audit,
inventory, general ledger), `PUR_` = purchase module.

## 1. Business workflow

```
 Purchase Requisition (PR) ──submit──► PR Approval (multi-level, by amount)
        │ approved
        ▼
 Supplier Quotations (one per supplier per PR, rates/discount/tax/delivery)
        │ "received"
        ▼
 Quotation Comparison Statement (QCS) ── auto-selects L1 per PR line,
        │                               buyer may override ── QCS Approval
        ▼ approved
 Purchase Order(s) (one PO per selected supplier; PO can also be raised
        │          directly from an approved PR) ── PO Approval (multi-level)
        ▼ approved
 Inward Gate Pass (IGP) — vehicle, DC, bilty; partial deliveries allowed,
        │                 over-receipt limited by company tolerance %
        ▼ posted
 Inspection Report Note (IRN) — inspected = accepted + rejected
        │                 rejected qty re-opens the PO balance (replacement)
        ├──────────────► Purchase Return (type REJECTED, no stock/GL effect)
        ▼ accepted qty
 Goods Received Note (GRN) — stock IN at PO net rate (base currency)
        │                    GL: Dr Inventory / Expense   Cr GRNI
        ├──────────────► Purchase Return (type STOCK, before invoice)
        ▼                    GL: Dr GRNI  Cr Inventory  ± price variance
 Purchase Invoice — from un-invoiced GRN quantities of a PO
        │   Invoice Costing: freight / finance / overhead / other charges,
        │   each as % of goods value or fixed amount, payable to supplier
        │   or to a third party, allocated to lines by value or quantity
        │   → landed cost per line and per unit
        │   GL: Dr GRNI (GRN value)  Dr Inventory (landed-cost difference,
        │       capitalised on stock still on hand, rest to price variance)
        │       Dr Input tax   Cr Supplier (AP)   Cr charge accruals
        ├──────────────► Purchase Return (type STOCK, against invoice = debit
        │                note)  GL: Dr AP  Cr Inventory  Cr Input tax ± PV
        ▼
 Supplier Ledger (credit = invoice, debit = payment / debit note)
        ▼
 Payment (approval by amount, FIFO auto-allocation to invoices, withholding
          tax)   GL: Dr AP   Cr Bank   Cr WHT payable
```

### Document statuses

| Document | Statuses |
|---|---|
| PR, QCS, PO, Payment | DRAFT → SUBMITTED → APPROVED / REJECTED (→ edit → resubmit), CANCELLED; PR → CLOSED when fully ordered; PO → PARTIAL → RECEIVED, CLOSED (short-close) |
| Quotation | DRAFT → RECEIVED → SELECTED / REJECTED, CANCELLED |
| IGP, IRN, GRN, Invoice, Return | DRAFT → POSTED, CANCELLED |

### Quantity control (per PO line)

| Column | Meaning |
|---|---|
| `qty` | ordered |
| `gate_qty` | arrived at gate (posted IGPs) |
| `accepted_qty` / `rejected_qty` | inspection result (posted IRNs) |
| `received_qty` | taken into stock (posted GRNs) |
| `returned_qty` | returned to supplier from stock |
| `invoiced_qty` | invoiced (posted invoices) |

Gate allowance = `qty × (1 + tolerance%) − (gate_qty − rejected_qty − returned_qty)` — rejected and
returned material re-opens the balance so the supplier can replace it, until the PO is closed.
GRN qty ≤ accepted − already GRN'd; invoice qty ≤ GRN qty − invoiced − returned; every limit is
re-checked inside the posting package with row locks, so two users cannot over-post.

## 2. Architecture principles

* **All business logic in PL/SQL packages** (`PUR_*`, `ERP_*`); APEX pages call package procedures
  through buttons (Submit, Approve, Post, Create PO …). Pages never post stock or GL themselves.
* **Posted documents are immutable**: generated lock triggers refuse any change/delete of a
  non-draft document or its lines unless the call comes from a posting package (`erp_util.api_begin`).
  Corrections are made with new documents (returns, debit notes), never by editing history.
* **Idempotent postings**: unique keys on `ERP_STOCK_TXNS (doc_type, doc_line_id, txn_type)`,
  `ERP_GL_VOUCHERS (source_doc_type, source_doc_id)` and `ERP_SUPPLIER_LEDGER (doc_type, doc_id)` make
  a double posting impossible even if a package were called twice.
* **Duplicate prevention**: supplier invoice no. per supplier, supplier DC no., cheque no. per bank,
  one quotation per supplier per PR, one active QCS per PR, unique codes/NTN/names in masters.
* **Automatic numbering**: `ERP_DOC.NEXT_NO` — per company, branch, document type and year,
  row-locked counter (`PO-LHR-2026-00001`), assigned by a BEFORE INSERT trigger.
* **Multi-company / multi-branch**: every master and document carries `company_id`, documents
  carry `branch_id`; roles are granted per company and optionally per branch.
* **Role-based access & multi-level approval**: `ERP_USER_ROLES`, `ERP_APPROVAL_LEVELS`
  (level, role, minimum amount); approver must hold the level's role and cannot approve their own
  document (except ERP_ADMIN). Full history in `ERP_APPROVAL_ACTIONS`.
* **Inventory**: weighted-average cost per warehouse (`ERP_ITEM_STOCK`), every movement in
  `ERP_STOCK_TXNS` with running balance; quantity can never go negative.
* **Accounting**: balanced vouchers only (`ERP_GL.POST` checks debit = credit, open period,
  postable accounts of the same company); posting accounts configured per company in
  `ERP_ACCOUNT_SETUP`, overridable per item category / supplier / tax / charge.
* **Audit trail**: every ERP/PUR table gets `created_by/at, updated_by/at, row_version` and an
  audit trigger writing old/new row images as JSON to `ERP_AUDIT_LOG`.

## 3. Data model

### Core (`01_core_tables.sql`)
`ERP_CURRENCIES`, `ERP_COMPANIES`, `ERP_BRANCHES`, `ERP_ROLES`, `ERP_USER_ROLES`, `ERP_USER_CONTEXT`,
`ERP_DOC_TYPES`, `ERP_DOC_SEQUENCES`, `ERP_APPROVAL_LEVELS`, `ERP_APPROVAL_REQUESTS`,
`ERP_APPROVAL_ACTIONS`, `ERP_AUDIT_LOG`, `ERP_PERIODS`, `ERP_GL_ACCOUNTS`, `ERP_ACCOUNT_SETUP`

### Masters (`02_master_tables.sql`)
`ERP_UOMS`, `ERP_DEPARTMENTS`, `ERP_WAREHOUSES`, `ERP_TAXES`, `ERP_ITEM_CATEGORIES`, `ERP_ITEMS`,
`ERP_PAYMENT_TERMS`, `ERP_SUPPLIERS`, `ERP_BANK_ACCOUNTS`

### Purchase transactions (`03_purchase_tables.sql`)
| Header | Lines | Links |
|---|---|---|
| `PUR_PR_HEADERS` | `PUR_PR_LINES` | department, items |
| `PUR_QUOTATIONS` | `PUR_QUOTATION_LINES` | PR, PR line, supplier |
| `PUR_QCS_HEADERS` | `PUR_QCS_LINES` | PR line → selected quotation line |
| `PUR_PO_HEADERS` | `PUR_PO_LINES` | supplier, QCS/PR, PR line, quotation line |
| `PUR_IGP_HEADERS` | `PUR_IGP_LINES` | PO, PO line |
| `PUR_IRN_HEADERS` | `PUR_IRN_LINES` | IGP line, PO line |
| `PUR_GRN_HEADERS` | `PUR_GRN_LINES` | IRN line, PO line, warehouse |
| `PUR_INV_HEADERS` | `PUR_INV_LINES`, `PUR_INV_CHARGES` | GRN line, PO line |
| `PUR_PAYMENTS` | `PUR_PAYMENT_ALLOCS` | invoices, bank account |
| `PUR_RETURNS` | `PUR_RETURN_LINES` | IRN line (rejected) / GRN line / invoice line |

### Inventory & accounting (`04_inventory_gl_tables.sql`)
`ERP_ITEM_STOCK`, `ERP_STOCK_TXNS`, `ERP_GL_VOUCHERS`, `ERP_GL_LINES`, `ERP_SUPPLIER_LEDGER`

## 4. PL/SQL packages

| Package | Responsibility |
|---|---|
| `ERP_UTIL` | current user, errors, API mode, account lookup, period check |
| `ERP_DOC` | automatic document numbering |
| `ERP_SEC` | role checks (`has_role`, `require_role`, `has_role_yn` for APEX) |
| `ERP_APPROVAL` | generic multi-level approval engine |
| `ERP_STOCK` | weighted-average receipts, issues, revaluation |
| `ERP_GL` | balanced voucher builder/poster |
| `ERP_FRAMEWORK` | generates who/audit/lock triggers |
| `PUR_PR`, `PUR_QUOTE`, `PUR_PO`, `PUR_RECEIPT`, `PUR_INVOICE`, `PUR_PAYMENT`, `PUR_RETURN` | purchase cycle |
| `ERP_SETUP` | creates a company with branch, chart of accounts, posting setup, periods, approval levels |

## 5. Install order

Run in SQL Workshop › SQL Scripts (or SQLcl): `01` … `08`, then optionally `09_cycle_test.sql`
(full purchase cycle in a rolled-back transaction). Then create your company:

```sql
begin
  erp_setup.create_company(p_company_code => 'VP', p_company_name => 'My Company',
                           p_currency => 'PKR', p_branch_code => 'HO',
                           p_branch_name => 'Head Office', p_admin_user => 'YOUR_LOGIN');
  commit;
end;
/
```

Then the APEX application (`apex/`):
1. `10_app_support.sql` (APEX helper package `ERP_APP` and theme package `ERP_UI`),
2. `11_apex_generator.sql` (page generator `ERP_APEX_GEN`, synonym `GEN`),
3. `12_build_shared.sql` (app shell, navigation, authorization schemes),
4. `13`, `14`, `15` (pages),
5. `16_background_runner.sql` (optional: runs a long uploaded script as a scheduler job and logs it to `ERP_SCRIPT_LOG`).

Then set the application's date formats. Go to Shared Components › Globalization Attributes and set:
- Application Date Format: `DD-MON-YYYY`;
- Date Time Format: `DD-MON-YYYY HH24:MI`;
- Timestamp Format: `DD-MON-YYYY HH24:MI`.

The generator also converts every page date item and grid date column explicitly with `DD-MON-YYYY`. Dates such as 25-DEC-2026 can't be misread as month/day or day/month, whatever the user's locale.

### User interface (ERP theme)

The look of the whole module comes from the package `ERP_UI` in `10_app_support.sql`. It is not part of any page:
- `ERP_UI.THEME_CSS` holds the stylesheet: colours, typography, cards, totals, badges, buttons, report and grid styling, tablet/phone layout and print layout.
- The application process **ERP theme** (Before Header, created by `12_build_shared.sql`) calls `ERP_UI.ADD_THEME` on every page.
- To change the look, edit `THEME_CSS` and recompile the `ERP_UI` package body. No page rebuild is needed.

Page building blocks the generator (`ERP_APEX_GEN`) adds:

| Call | What it draws |
|---|---|
| `gen.section(title, icon, span, style)` before a group of `gen.c` columns | a card in the document header. Styles: null (card), `TOTALS` (amounts with the last one highlighted), `FIGURES` (amounts, none highlighted), `OPEN` / `CLOSED` (collapsible) |
| `gen.doc_banner(page, type, pk_item)` | the header banner from `ERP_UI.DOC_BANNER`: number, status badge, supplier and dates, key amounts, Print, and the workflow steps |
| `gen.kpi_strip(page, type)` | summary cards above a list, from `ERP_UI.LIST_KPIS` |
| `gen.action_bar(page)` | the bar that holds the document's buttons. Buttons get icons and colours by name: Approve/Post green, Reject/Cancel red |
| `gen.ir(..., p_sum => 'COL1,COL2', p_collapse => 'C' or 'E')` | report totals and collapsible reports |

Money columns in detail grids get a grand-total row automatically. The dashboard's headline cards come from `ERP_APP.DASHBOARD_HTML`.

## 6. Rules verified in the UI test (16-Dec-2026)

- Lines saved in a grid refresh the header totals and row version, so Submit doesn't raise a "changed by another user" error.
- "Receive without QC" is refused for items with `inspection_required = Y`. Those go through an IRN.
- An IRN with rejected quantity needs a rejection reason. A GRN can't exceed the accepted quantity not yet received.
- The same supplier invoice number can't be booked twice for one supplier.
- Landed cost:
  - freight is allocated by quantity, finance and overhead by value;
  - inventory is debited with the uplift;
  - charges paid to third parties are credited to accrual accounts (2130/2150), and supplier charges to Trade Payables.
- Payment:
  - WHT is computed on submit;
  - auto-allocation goes to the oldest due invoice first;
  - posting is Dr Payables / Cr Bank (net) / Cr WHT Payable.
- Purchase return:
  - a return from a GRN credits inventory at weighted-average cost, debits GRNI at the GRN cost, and posts the difference to price variance;
  - a return of rejected IRN material moves no stock or GL.
- The posted GRN, invoice and inspection only offer Cancel while in DRAFT. Corrections are made with a purchase return.


## Printing (apex/17_print.sql)

The application is called VisionFlow ERP. ERP_PRINT is the one print template for purchase and sales documents, lists, reports and master data; page 129 shows the result.

- ERP_PRINT.DOCUMENT: each document type is a header, lines and totals query; column aliases are the printed labels.
- ERP_PRINT.RENDER('RPT', page): every report or grid on a page, with the user's filters. Both check the source page's authorization.
- ERP_PRINT.PAGE_SCRIPT (application process 'ERP print'): header logo and Print buttons.
- Install after the sales tables. The header "Logo Text" is set in Shared Components > User Interface Attributes.
- Tests: db/tests/print_test.sql (every existing document) and db/tests/print_reports_test.sql (every list page).
