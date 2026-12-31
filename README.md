# VisionFlow ERP

A small ERP built with **Oracle APEX, SQL and PL/SQL**: purchasing, sales up to dispatch, production, and HR with payroll, sharing one inventory and general ledger.

## Modules

| Module | Cycle |
|---|---|
| **Purchase** | Requisition → Supplier Quotation → Comparison → Purchase Order → Gate Pass → Inspection → GRN → Invoice (landed cost) → Payment / Return |
| **Sales** | Inquiry → Quotation → Sales Order (approval, stock reservation) → Delivery Challan → Outward Gate Pass |
| **Production** | Bill of Materials → Production Order → Material Issue → Finished Goods Receipt |
| **HR & Payroll** | Employees → Attendance / Leave / Advances → Payroll Run (approve, post, pay) |

Also: weighted-average stock, automatic journal vouchers, supplier ledger, approval levels, roles per company, audit trail, reports, a dashboard across all modules, and one common A4 print template for documents and lists.

Income tax slabs and EOBI amounts are not built in: enter your own on the HR Setup page.

Not built yet: sales invoice, customer ledger, receipts, sales returns and credit notes.

## Folders

```
purchase-erp/    db/    tables, packages, views, seed data, tests
                 apex/  page generator, pages, print template
                 docs/  workflow and architecture
sales-erp/       db/  apex/  docs/
production-erp/  db/  apex/  docs/
hr-erp/          db/  apex/  docs/
```

## Installing

Written for **Oracle APEX 26.2**. Run SQL files in *SQL Workshop > SQL Scripts*, in the order given.

### Option A: import the application export

`apex-export/f110951.sql` holds the application itself (pages, menu, security settings). It has no tables, packages or data, so build those first. It was exported before the HR module and the new dashboard: to get those, follow Option B's HR and dashboard steps after importing.

1. Database: `purchase-erp/db/01` to `08`, `sales-erp/db/01` to `13`, `production-erp/db/01` and `02`, `hr-erp/db/01` and `02`.
2. Code the screens call: `purchase-erp/apex/10_app_support.sql` and `17_print.sql`, `sales-erp/apex/09_sales_ui.sql`, `production-erp/apex/01_production_ui.sql`.
3. *App Builder > Import*, choose `apex-export/f110951.sql`, pick your parsing schema and install.
4. Do step 7 under Option B to create your company.

### Option B: build the pages from the scripts

1. Create an APEX application (Universal Theme) with application security using APEX accounts.
2. Set the constants at the top of `purchase-erp/apex/11_apex_generator.sql` to your own workspace id, parsing schema, application id, theme template ids, breadcrumb and navigation list. **The pages will not build without this step.**
3. Purchase database: `purchase-erp/db/01` to `08`.
4. Sales database: `sales-erp/db/01` to `13`.
5. Production database: `production-erp/db/01` and `02`. HR database: `hr-erp/db/01` and `02`.
6. Pages: `purchase-erp/apex/10` to `17` (run `17_print.sql` before `12_build_shared.sql`), then `sales-erp/apex/09` to `12`, then `production-erp/apex/01` and `02`, `hr-erp/apex/01` and `02`, and last `purchase-erp/apex/18_dashboard.sql`.
7. Create your company with `erp_setup.create_company` (see the comment at the top of `purchase-erp/db/08_setup_seed.sql`), then re-run `sales-erp/db/06_sales_init_companies.sql` and run `pkg_production.install_company(<company_id>)` and `pkg_hr.install_company(<company_id>)`.

The page scripts use APEX's internal import API (`wwv_flow_imp*`). That API is undocumented and may change between APEX releases. The database scripts do not depend on it.

## Tests

Tests create their own throw-away company and roll back:
`purchase-erp/db/09_cycle_test.sql`, `sales-erp/db/tests/`, `production-erp/db/tests/`, `hr-erp/db/tests/`.
`purchase-erp/db/tests/` renders the printouts of an existing database.
