# Sales Management Module: Workflow and Architecture

**Status:** design approved; slices 1 to 3 of the build plan (section 10) are built (inquiry to outward gate pass). Slices 4 to 7 are not.

**Platform:** Oracle APEX 26.2, schema `WKSP_YOURWORKSPACE`, application 110951 (existing Purchase ERP).
**Basis:** the Purchase ERP scripts (`purchase-erp/db`, `purchase-erp/apex`).

**Slice 2 objects** (file, then purpose):

- `db/09_sales_reservation.sql`: `PKG_STOCK_RESERVATION` holds stock for approved orders, and `ERP_STOCK.ISSUE` no longer issues what is reserved.
- `db/10_sales_document_packages.sql`: `PKG_SALES_INQUIRY`, `PKG_SALES_QUOTATION`, `PKG_SALES_ORDER` price, total and move each document through its statuses.
- `db/11_sales_approval_views.sql`: `PKG_SALES_APPROVAL` approves and rejects; its views feed stock availability and the approval screens.
- `apex/09_sales_ui.sql`: `PKG_SALES_UI` draws status badges, document headers, list totals and the printable quotation and order.
- `apex/11_build_sales_documents.sql`: builds the screens.

**Slice 3 objects:**

- `SM_DELIVERY_CHALLAN_MAST` / `_DET`: goods picked against one sales order from one warehouse. The quantity on live challans is kept in the order line (`DC_QTY`), so an order cannot be over-delivered.
- `SM_OUTWARD_GATE_PASS_MAST` / `_DET`: the vehicle that takes one or more posted challans out. A challan sits on only one live gate pass.
- `SM_DELIVERY_POSTING` / `_DET`: one row for each time a challan's stock left, with cost and voucher, so it can be reversed and posted again.
- `SM_PENDING_DELIVERY_V`: order lines still waiting for a challan.
- `PKG_DELIVERY_CHALLAN`: creates, posts and cancels challans; issues and returns stock.
- `PKG_OUTWARD_GATE_PASS`: creates, posts and cancels gate passes. Posting is when stock leaves (company setting; it can be set to challan posting).
- Accounting: debit Goods Delivered Not Invoiced, credit Inventory, at weighted-average cost. A cancellation posts a contra voucher (`SREV`) and returns the stock at its original cost. In the stock and ledger entries, document type `SDC` carries the posting id, and `ERP_APP.DOC_URL` opens the challan behind it.
- `PKG_STOCK_RESERVATION`: stock on a posted challan stays reserved until it goes out.
- `apex/12_build_sales_delivery.sql`: screens 130 to 133; `apex/11` adds "Create Delivery Challan" to the sales order.

## Contents

1. [Decisions needed from you](#1-decisions-needed-from-you)
2. [Sales workflow](#2-sales-workflow)
3. [Business rules](#3-business-rules)
4. [Reuse of the existing ERP](#4-reuse-of-the-existing-erp)
5. [Database architecture](#5-database-architecture)
6. [Inventory, accounting and ledger](#6-inventory-accounting-and-ledger)
7. [Approvals and security](#7-approvals-and-security)
8. [PL/SQL packages](#8-plsql-packages)
9. [APEX application and reports](#9-apex-application-and-reports)
10. [Build plan and testing](#10-build-plan-and-testing)

---

## 1. Decisions needed from you

Each has a recommendation. "Approved as recommended" is enough to proceed.

| # | Question | Recommendation |
|---|---|---|
| D1 | When does stock leave inventory: at Delivery Challan posting, or at Outward Gate Pass posting? | **Gate Pass** (goods physically leave). Configurable per company. |
| D2 | Reserved stock can currently be taken by a **Purchase Return**. May `ERP_STOCK.ISSUE` be changed so no other issue can use stock reserved for a sales order? | **Yes.** It changes existing Inventory behaviour, so it needs your authorization. |
| D3 | May two existing check constraints be widened: new posting-account keys in `ERP_ACCOUNT_SETUP`, and a new tax type `SALES` in `ERP_TAXES`? | **Yes.** Existing rows and purchase screens are unaffected. |
| D4 | Add Sales to application 110951, or build a second application? | **Same application**: one login, company/branch context, theme and approval inbox. |
| D5 | Are freight, finance, overhead and other charges billed to the customer, or our own cost? | **Both**, chosen per charge line (`BILLED` or `ABSORBED`). |
| D6 | Negative stock | **Not allowed.** The inventory table forbids it and weighted-average cost breaks with it. An override would mean changing Inventory. |
| D7 | Sell in the item's stock unit only, or also in other units (box, carton)? | **Alternate units with a conversion factor.** Stock is always kept in the stock unit. |
| D8 | Foreign-currency sales? | **Yes**, same currency and exchange-rate method as Purchase, with exchange gain/loss on receipt. |
| D9 | Tax: is "further tax" for unregistered buyers needed? Do customers withhold tax when paying? Is FBR digital invoicing required? | Design supports the first two. FBR integration is **not** in this design; tell me if you need it. |
| D10 | Table naming: your list has `SALES_INQUIRY_MAST` without the `SM_` prefix. | Use `SM_SALES_INQUIRY_MAST` / `_DET` for consistency. |

---

## 2. Sales workflow

```mermaid
flowchart TD
  INQ[Customer Inquiry] --> QT[Quotation]
  QT -->|revise| QT
  QT --> QA{Approval}
  QA -->|rejected| QT
  QA -->|approved, accepted by customer| SO[Sales Order]
  INQ -.direct.-> SO
  SO --> SA{Approvals: order, discount, credit}
  SA -->|rejected| SO
  SA -->|approved| RSV[Stock Reservation]
  RSV --> DC[Delivery Challan, partial or full]
  DC --> OGP[Outward Gate Pass]
  OGP --> INV[Sales Invoice with costing]
  INV --> LED[Customer Ledger]
  LED --> RCT[Receipt and allocation]
  OGP --> SR[Sales Return: goods received]
  SR --> CN[Credit Note]
  CN --> LED
  RCT --> LED
```

Inquiry and quotation are optional: an order can be entered directly.

### 2.1 Step by step

| Step | Entered by | Effect on posting |
|---|---|---|
| **Inquiry** | Sales executive | Records customer (or prospect), items wanted, required date, source. None. |
| **Quotation** | Sales executive | Prices from the price rules. Each change after submission creates a new revision; old revisions stay read-only. None. |
| **Sales Order** | Sales executive | Created from an accepted quotation or directly. Credit and discount checks. None. |
| **Reservation** | System on approval, or store keeper | Holds available stock per order line and warehouse. No accounting. |
| **Delivery Challan** | Store keeper | Picks against reservation. Stock posts here only if D1 = Challan. |
| **Outward Gate Pass** | Gate keeper | Vehicle, driver, transporter; one gate pass may carry several challans. **Default stock posting event.** |
| **Sales Invoice** | Accountant | From one or more challans of the same customer, currency and branch. Posts receivable, revenue, tax, cost. |
| **Receipt** | Accountant | Against invoices or as advance. Posts bank and receivable. |
| **Sales Return** | Store keeper | Goods come back into stock at the original delivery cost. |
| **Credit Note** | Accountant | Reverses revenue and tax; reduces receivable or leaves a customer credit. |

Service and non-stock items skip reservation, challan and gate pass: they are invoiced directly from the approved order.

### 2.2 Document statuses

| Document | Statuses |
|---|---|
| Inquiry | DRAFT, OPEN, QUOTED, LOST, CLOSED |
| Quotation | DRAFT, SUBMITTED, APPROVED, REJECTED, SENT, ACCEPTED, CONVERTED, SUPERSEDED, EXPIRED, CANCELLED |
| Sales Order | DRAFT, SUBMITTED, APPROVED, REJECTED, PARTIAL, DELIVERED, CLOSED, CANCELLED |
| Delivery Challan | DRAFT, POSTED, CANCELLED (gate-out tracked from the gate pass) |
| Outward Gate Pass | DRAFT, POSTED, CANCELLED |
| Sales Invoice | DRAFT, SUBMITTED, POSTED, CANCELLED (paid state is derived: unpaid, part paid, paid) |
| Receipt | DRAFT, SUBMITTED, APPROVED, POSTED, BOUNCED, CANCELLED |
| Sales Return | DRAFT, SUBMITTED, APPROVED, RECEIVED, CREDITED, CANCELLED |
| Credit Note | DRAFT, SUBMITTED, POSTED, CANCELLED |

Screen badges: SUBMITTED shows as "Pending Approval", PARTIAL as "Partially Delivered".

---

## 3. Business rules

### 3.1 Pricing and discount

Price is taken from the first match, checked on the document date and quantity:

1. Customer-item special price
2. Customer's own price list
3. Customer group, then category, price list
4. Default price list of the company for that sales type and currency
5. Manual price (needs the sales manager role)

- A price list states whether its prices **include or exclude tax**; the document inherits this and keeps it.
- Line discount applies first. Order-wise discount is then spread over lines by value, with the rounding remainder on the last line, so tax and profit are correct per line.
- Discount policy sets the maximum percentage by customer category, item category or item. Above it, a discount approval is required.
- Selling below cost or below the item's minimum price raises the same approval.

### 3.2 Tax and totals

Tax code is chosen from the customer's tax category combined with the item's tax category.

| Mode | Net value | Tax |
|---|---|---|
| Exclusive | qty × rate − discounts | round(net × rate%, 2) |
| Inclusive | gross − tax | round(gross × rate% / (100 + rate%), 2) |

Invoice total = net goods + tax + billed charges + tax on taxable charges + additions − deductions.

Charges (freight, finance, overhead, other) are entered **per invoice** as a percentage of net goods or as an amount. Each line says billed or absorbed (D5), whether it is taxable, and how it is spread over items (value or quantity).

### 3.3 Credit control

```
Exposure  = customer ledger balance (advances already reduce it)
          + delivered but not invoiced
          + approved orders not yet delivered
          + this document (only if not already counted above)
Available = credit limit − exposure
```

- Checked at order submit, at approval and again at challan posting.
- Also checked: invoices overdue beyond the allowed days, and blocked customers.
- A breach stops the document until a **credit override** is approved. A blocked customer cannot be overridden.
- The customer row is locked during the check, so two orders cannot use the same headroom.

### 3.4 Quantity control

Each order line carries `QTY`, `DC_QTY` (on draft and posted challans), `DELIVERED_QTY`, `INVOICED_QTY`, `RETURNED_QTY`. Database check constraints enforce the limits, as purchase order lines already do. `DELIVERED_QTY` moves at the stock posting event (D1), and only delivered quantity can be invoiced.

| Rule | Guard |
|---|---|
| No delivery on an unapproved order | status must be APPROVED or PARTIAL |
| Challans never exceed the order | `DC_QTY <= QTY`; line locked while updating |
| No duplicate challan | draft challans already consume `DC_QTY` |
| Gate out once | a challan can sit on only one live gate pass |
| No double invoicing | `INVOICED_QTY <=` delivered on each challan line |
| Returns limited | returned ≤ delivered; credited ≤ invoiced |
| Allocation limited | allocated ≤ invoice balance and ≤ receipt amount |

### 3.5 Posted documents, cancellation and reversal

- Posted documents are locked by triggers. Corrections are by cancellation or return, never by edit.
- Cancellation is allowed only when nothing depends on the document: receipt allocations are removed before an invoice, invoices before a challan.
- Cancellation posts a **contra voucher** dated in an open period and puts stock back at its original cost. The original voucher stays posted, so earlier period reports do not change. The contra has its own type (`SREV`), because the ledger allows one live voucher per source document.
- Invoice cancellation needs approval. Cancelled numbers are never reused.

---

## 4. Reuse of the existing ERP

| Need | Existing object | Action |
|---|---|---|
| Company, branch | `ERP_COMPANIES`, `ERP_BRANCHES` | Reuse |
| Users, roles | APEX accounts, `ERP_USER_ROLES`, `ERP_USER_CONTEXT` | Reuse; add sales roles as data |
| Items, categories, units | `ERP_ITEMS`, `ERP_ITEM_CATEGORIES`, `ERP_UOMS` | Reuse; sales attributes in 1:1 extension tables |
| Warehouses | `ERP_WAREHOUSES` | Reuse |
| Stock and costing | `ERP_ITEM_STOCK`, `ERP_STOCK_TXNS`, `ERP_STOCK` | Reuse (`ISSUE` out, `RECEIPT` back); change per D2 |
| Tax codes | `ERP_TAXES` | Reuse; add `SALES` (D3; the column holds 5 characters, so the planned `OUTPUT` became `SALES`) |
| Payment terms, currencies | `ERP_PAYMENT_TERMS`, `ERP_CURRENCIES` | Reuse |
| Bank and cash | `ERP_BANK_ACCOUNTS` | Reuse |
| Chart of accounts, posting setup | `ERP_GL_ACCOUNTS`, `ERP_ACCOUNT_SETUP` | Reuse; new keys (D3) |
| Vouchers, periods | `ERP_GL_VOUCHERS`, `ERP_GL_LINES`, `ERP_GL`, `ERP_PERIODS` | Reuse unchanged |
| Numbering | `ERP_DOC_TYPES`, `ERP_DOC` | Reuse; new types as data |
| Approvals | `ERP_APPROVAL` and its tables | Reuse unchanged |
| Audit, locking | `ERP_AUDIT_LOG`, `ERP_FRAMEWORK` | Reuse unchanged, called per new table |
| Theme | `ERP_UI` | Extend for sales documents |

**Not present, so newly created:** customers and their details, price lists, discount policies, salespersons, regions, transporters, delivery terms, stock reservation, customer ledger.

**Two tables on your list would duplicate existing ones,** so they are built as views:
- `SM_SALES_ORDER_APPROVAL`: view over `ERP_APPROVAL_REQUESTS` and `ERP_APPROVAL_ACTIONS`.
- `SM_SALES_AUDIT_LOG`: view over `ERP_AUDIT_LOG` for `SM_%` tables.

### 4.1 Changes to existing objects (need your approval)

| Object | Change | Risk |
|---|---|---|
| `ERP_ACCOUNT_SETUP` key constraint | add sales keys | None to current data |
| `ERP_TAXES` type constraint | add `SALES` | None; purchase lists already filter `INPUT` / `WHT` |
| `ERP_STOCK.ISSUE` | respect reservations | A purchase return of reserved stock is refused with a message |
| `ERP_APP.DOC_URL`, `ERP_UI`, navigation | recognise sales documents | Additive. The existing approval inbox then opens sales documents |

`ERP_GL`, `ERP_APPROVAL`, `ERP_FRAMEWORK`, all purchase tables and all accounting views stay as they are.

---

## 5. Database architecture

### 5.1 Conventions

- Identity primary keys; `COMPANY_ID` on every header and master; `BRANCH_ID` on every transaction.
- Money `NUMBER(18,2)`, quantity `NUMBER(18,4)`, rate `NUMBER(18,6)`; base currency plus document currency and `EXCH_RATE`.
- Who-columns, `ROW_VERSION`, audit and lock triggers added by `ERP_FRAMEWORK`.
- Detail tables have `LINE_NO` and use the header's key name.
- Every foreign key is indexed.

### 5.2 Core relationships

```mermaid
erDiagram
  SM_CUSTOMERS ||--o{ SM_SALES_INQUIRY_MAST : raises
  SM_CUSTOMERS ||--o{ SM_SALES_QUOTATION_MAST : receives
  SM_CUSTOMERS ||--o{ SM_SALES_ORDER_MAST : places
  SM_SALES_INQUIRY_MAST ||--o{ SM_SALES_QUOTATION_MAST : quoted_as
  SM_SALES_QUOTATION_MAST ||--o{ SM_SALES_QUOTATION_DET : has
  SM_SALES_QUOTATION_MAST ||--o{ SM_SALES_ORDER_MAST : converted_to
  SM_SALES_ORDER_MAST ||--|{ SM_SALES_ORDER_DET : has
  SM_SALES_ORDER_DET ||--o{ SM_STOCK_RESERVATION : reserved_by
  SM_SALES_ORDER_DET ||--o{ SM_DELIVERY_CHALLAN_DET : delivered_by
  SM_DELIVERY_CHALLAN_MAST ||--|{ SM_DELIVERY_CHALLAN_DET : has
  SM_OUTWARD_GATE_PASS_MAST ||--|{ SM_OUTWARD_GATE_PASS_DET : has
  SM_DELIVERY_CHALLAN_MAST ||--o{ SM_OUTWARD_GATE_PASS_DET : gated_out
  SM_DELIVERY_CHALLAN_DET ||--o{ SM_SALES_INVOICE_DET : billed_by
  SM_SALES_INVOICE_MAST ||--|{ SM_SALES_INVOICE_DET : has
  SM_SALES_INVOICE_MAST ||--o{ SM_SALES_INVOICE_CHARGES : has
  SM_DELIVERY_CHALLAN_DET ||--o{ SM_SALES_RETURN_DET : returned_by
  SM_SALES_RETURN_MAST ||--|{ SM_SALES_RETURN_DET : has
  SM_SALES_RETURN_MAST ||--o{ SM_CREDIT_NOTE_MAST : credited_by
  SM_CREDIT_NOTE_MAST ||--|{ SM_CREDIT_NOTE_DET : has
  SM_CUSTOMER_RECEIPT_MAST ||--o{ SM_CUSTOMER_RECEIPT_DET : allocates
  SM_SALES_INVOICE_MAST ||--o{ SM_CUSTOMER_RECEIPT_DET : settled_by
  SM_CUSTOMERS ||--o{ SM_CUSTOMER_LEDGER : has
```

### 5.3 Master tables (new)

| Table | Purpose | Unique / key points |
|---|---|---|
| `SM_CUSTOMERS` | customer master | code, name, tax number per company; category, group, currency, term, price list, salesperson, territory, tax category, receivable account, blocked flag |
| `SM_CUSTOMER_CATEGORIES`, `SM_CUSTOMER_GROUPS` | classification | code per company |
| `SM_CUSTOMER_ADDRESSES` | billing and shipping addresses | one default per type |
| `SM_CUSTOMER_CONTACTS` | contact persons | one primary |
| `SM_CUSTOMER_CREDIT_LIMITS` | limit and overdue days, effective-dated | no overlapping periods |
| `SM_SALES_TEAMS`, `SM_SALESPERSONS` | sales organisation | salesperson may link to an APEX user |
| `SM_REGIONS`, `SM_TERRITORIES` | geography | territory belongs to a region |
| `SM_ITEM_SALES` | 1:1 with `ERP_ITEMS` | sales tax category, minimum price, HS code, sales unit |
| `SM_ITEM_UOM` | alternate units (D7) | item + unit; factor > 0 |
| `SM_ITEM_CATEGORY_SALES` | 1:1 with item category | revenue, cost-of-sales and return accounts |
| `SM_PRICE_LISTS`, `SM_PRICE_LIST_ITEMS` | price lists with quantity breaks and dates | list + item + unit + min qty + valid from |
| `SM_CUSTOMER_PRICES` | special prices | customer + item + unit + valid from |
| `SM_DISCOUNT_POLICIES` | maximum discount rules | scope + validity |
| `SM_TAX_CATEGORIES`, `SM_TAX_RULES` | customer and item tax class to tax code | one code per combination and date |
| `SM_DELIVERY_TERMS`, `SM_SHIPPING_METHODS`, `SM_TRANSPORTERS` | logistics | code per company |
| `SM_SALES_TYPES` | local, export, cash, credit and so on | code per company |
| `SM_CHARGE_TYPES` | freight, finance, overhead, other | default treatment, taxable flag, account |
| `SM_SALES_SETTINGS` | one row per company | posting event, default tax mode, credit-check options, quotation validity |

### 5.4 Transaction tables

| Table | Main content | Constraints of note |
|---|---|---|
| `SM_SALES_INQUIRY_MAST` / `_DET` | inquiry and items | number unique per company |
| `SM_SALES_QUOTATION_MAST` / `_DET` | priced offer | unique (company, number, **revision**); only one live revision |
| `SM_SALES_ORDER_MAST` / `_DET` | order, progress quantities | checks in 3.4 |
| `SM_STOCK_RESERVATION` | order line, warehouse, reserved, consumed, released | consumed + released ≤ reserved; one live row per line and warehouse |
| `SM_DELIVERY_CHALLAN_MAST` / `_DET` | delivered lines, unit cost captured at posting | invoiced + returned-before-invoice ≤ quantity |
| `SM_OUTWARD_GATE_PASS_MAST` / `_DET` | vehicle and challans | unique live challan |
| `SM_SALES_INVOICE_MAST` / `_DET` | amounts, tax, cost and allocated charges per line | total equals sum of parts; paid + credited ≤ total |
| `SM_SALES_INVOICE_CHARGES` | invoice-wise charges | percentage or amount |
| `SM_SALES_RETURN_MAST` / `_DET` | goods returned, reason, condition | limits in 3.4 |
| `SM_CREDIT_NOTE_MAST` / `_DET` | value credited | with or without a return |
| `SM_CUSTOMER_RECEIPT_MAST` / `_DET` | receipt, advance adjustment or refund; deductions, allocations | allocated ≤ amount available |
| `SM_CUSTOMER_LEDGER` | debit / credit per document, voucher link | unique (document type, id, entry kind) |
| `SM_SALES_DOCUMENT_HISTORY` | status changes and document links for the timeline | insert only |

Main report indexes: (company, date), (customer, status), (status, branch) on headers; (item) on details; (customer, entry date) on the ledger; (item, warehouse, status) on reservations.

---

## 6. Inventory, accounting and ledger

### 6.1 Reservation

```
Available = on hand − live reservations (per warehouse and item)
```

- The stock balance row is locked before reserving, the same row `ERP_STOCK` locks to issue, so two users cannot take the same units.
- Short stock reserves what exists and reports the shortfall; the rest can be reserved later.
- Stock posting consumes the reservation. Order close or cancel releases it.

### 6.2 Accounting entries

`GDNI` is *Goods Delivered Not Invoiced*, the sales counterpart of the purchase GRNI account.

| Event | Debit | Credit |
|---|---|---|
| Stock posting (gate pass) | GDNI | Inventory (item category account) |
| Invoice | Receivable; Sales Discount | Sales Revenue (gross); Output Sales Tax; Freight / Finance / Other Income (billed) |
| Invoice, cost | Cost of Goods Sold | GDNI |
| Absorbed charge | Charge expense | Accrued liability |
| Receipt | Bank or Cash; Tax Withheld Receivable; Bank Charges | Receivable (allocated); Customer Advances (unallocated) |
| Advance applied | Customer Advances | Receivable |
| Return received, invoiced goods | Inventory | Cost of Goods Sold |
| Return received, not invoiced | Inventory | GDNI |
| Credit note | Sales Returns; Output Sales Tax | Receivable (up to the open balance); Customer Advances (any excess) |
| Refund to customer | Customer Advances | Bank |

- Every voucher goes through `ERP_GL`, which rejects unbalanced or closed-period postings, and allows one live voucher per source document.
- The general ledger has no customer column. Customer detail lives in `SM_CUSTOMER_LEDGER`, linked to the voucher; a reconciliation report compares it with the control accounts. This avoids changing Finance.
- Applying an advance later, or refunding, is its own document (`SADJ`, `SRFD`) with its own voucher; the receipt's voucher is never reopened.
- Zero-value events (free or zero-cost items) create no voucher.

### 6.3 Worked example

Order: 100 units at 1,000, 5% discount, 18% tax. First delivery 60 units at average cost 700, freight billed 2,000 (not taxed).

| Entry | Debit | Credit |
|---|---:|---:|
| **Gate pass:** GDNI | 42,000 | |
| Inventory | | 42,000 |
| **Invoice:** Receivable | 69,260 | |
| Sales Discount | 3,000 | |
| Sales Revenue | | 60,000 |
| Output Sales Tax (18% of 57,000) | | 10,260 |
| Freight Income | | 2,000 |
| Cost of Goods Sold | 42,000 | |
| GDNI | | 42,000 |
| **Receipt**, customer withholds 2,000: Bank | 67,260 | |
| Tax Withheld Receivable | 2,000 | |
| Receivable | | 69,260 |
| **Return of 5 units:** Inventory | 3,500 | |
| Cost of Goods Sold | | 3,500 |
| **Credit note:** Sales Returns | 4,750 | |
| Output Sales Tax | 855 | |
| Customer Advances (invoice already paid) | | 5,605 |

Gross profit on this invoice before the return: 57,000 + 2,000 − 42,000 = **17,000**. Each block balances. Remaining on the order: 40 units, status Partially Delivered.

### 6.4 Outstanding and aging

Aging uses the due date (invoice date + term days), with the same buckets as payables: not due, 1–30, 31–60, 61–90, over 90. Unapplied advances and credits are shown separately, not netted into buckets.

---

## 7. Approvals and security

### 7.1 Approvals

The existing engine picks levels by a threshold and allows one pending request per document type and document. Each kind of sales approval is therefore its own type, with no engine change.

| Approval | Type | Threshold means | Default approver |
|---|---|---|---|
| Quotation | `SQ` | amount | Sales Manager |
| Sales order | `SO` | amount (second level above a limit) | Sales Manager, then Finance Manager |
| Discount | `SDISC` | discount percent | Sales Manager |
| Credit override | `SCRED` | amount over limit | Finance Manager |
| Sales return | `SRET` | amount | Sales Manager |
| Invoice cancellation | `SICAN` | amount | Finance Manager |
| Receipt | `SRCT` | amount | Finance Manager |

An order becomes APPROVED only when every approval it needs is approved. Submitters cannot approve their own documents (administrators excepted, as today). Invoices and credit notes can be given levels the same way. For discount approvals the inbox amount column holds a percentage.

### 7.2 Roles

`SALES_EXEC`, `SALES_MANAGER`, `CREDIT_CONTROLLER`, `GATE_KEEPER`, `SALES_VIEWER` (new), plus `STORE_KEEPER`, `ACCOUNTANT`, `FINANCE_MANAGER`, `ERP_ADMIN` (existing).

### 7.3 Data security

- Every query and package call is limited to the user's company.
- Users whose role is granted for one branch see and act only on that branch.
- The existing approval engine checks the role but **not the branch**, so `PKG_SALES_APPROVAL` checks the branch before calling it.
- Existing purchase screens filter by company only; that is left unchanged.
- Buttons and pages use APEX authorization schemes, and every package repeats the role check.

---

## 8. PL/SQL packages

| Package | Main operations |
|---|---|
| `PKG_SALES_VALIDATION` | customer, warehouse, period, quantity, credit and tax checks used by all others |
| `PKG_SALES_SETUP` | prepare a company: accounts, posting keys, tax rules, defaults (added in slice 1) |
| `PKG_SALES_PRICING` | price, discount limit, tax code, line arithmetic, credit limit (added in slice 1) |
| `PKG_SALES_INQUIRY` | save, open, convert to quotation, mark lost |
| `PKG_SALES_QUOTATION` | price lines, totals, revise, submit, accept, expire |
| `PKG_SALES_ORDER` | create from quotation, price, submit, close, cancel |
| `PKG_SALES_APPROVAL` | submit, approve, reject, pending list, branch check |
| `PKG_STOCK_RESERVATION` | available quantity, reserve, release, consume |
| `PKG_DELIVERY_CHALLAN` | create from order, post, cancel |
| `PKG_OUTWARD_GATE_PASS` | create from challans, post, cancel |
| `PKG_SALES_INVOICE` | create from challans, calculate, post, cancel |
| `PKG_SALES_COSTING` | charge spread, cost and margin per line |
| `PKG_SALES_ACCOUNTING` | build vouchers and contra vouchers through `ERP_GL` |
| `PKG_CUSTOMER_LEDGER` | post entries, balance, exposure, aging |
| `PKG_CUSTOMER_RECEIPT` | auto and manual allocation, advances, post, bounce |
| `PKG_SALES_RETURN` | return, receive goods, credit note |

Rules for all of them, matching the purchase packages:

- **No `COMMIT` inside.** The APEX page or calling script commits, so a failure rolls back the whole operation.
- Lock in a fixed order (document, order lines, stock rows, customer) to avoid deadlocks.
- Check status and role again after locking.
- Raise clear business messages; restore session state in the exception handler and re-raise.
- Posting twice is blocked by status and by unique keys on stock, voucher and ledger rows.

---

## 9. APEX application and reports

No pages are built until this document is approved. Planned layout in application 110951, page numbers from 100, using the existing theme:

- **Sales dashboard:** Total Sales, Pending Orders, Delivered Orders, Outstanding Receivables, Monthly Revenue; trend, top customers and items, approvals waiting.
- **Transactions:** a list and a master-detail page for each document (header cards, Interactive Grid lines, status badge, timeline, print layout), with modal forms for quick customer and price entry.
- **Masters:** the screens in 5.3.

| Report | Source |
|---|---|
| Daily / monthly sales, monthly dashboard, branch comparison | posted invoices less credit notes |
| Customer-wise, item-wise, salesperson performance | invoice lines |
| Order register, pending orders, order vs delivery | order and challan lines |
| Challan, invoice and return registers | headers |
| Customer ledger, outstanding, aging | ledger and invoice balances |
| Collection | posted receipts |
| Sales tax | invoice and credit-note tax lines |
| Discount analysis | gross, line and order discount per line |
| Product profitability, gross profit | revenue, captured cost, charges |

---

## 10. Build plan and testing

Phase 1 (this document) includes the analysis planned for Phase 2 and the design planned for Phase 3, so they can be approved together. The later phases are built in slices, each tested before the next:

| Slice | Database and packages (phases 4, 5) | Screens (phases 6–8) |
|---|---|---|
| 1 | setup, masters, pricing, tax | master screens |
| 2 | inquiry, quotation, order, approvals, reservation | those transactions |
| 3 | challan, gate pass, stock posting, GDNI | those transactions |
| 4 | invoice, costing, vouchers, ledger | invoice and printing |
| 5 | receipts, advances, aging | receipts and statements |
| 6 | returns, credit notes, cancellations | those transactions |
| 7 | report views | dashboard, reports, history |

Each slice gets a repeatable SQL test that runs the real packages and rolls back, as the purchase cycle test does. Phase 9 runs the whole cycle in the application, covering:

- full and partial delivery, several challans on one invoice;
- tax-inclusive and tax-exclusive pricing;
- credit breach with override, discount approval;
- advance, part payment, excess payment, bounced cheque;
- return before and after invoicing, invoice cancellation;
- refusals: over-delivery, double posting, unapproved order, short stock, closed period, wrong branch;
- trial balance balanced, customer ledger equal to control accounts, stock value equal to inventory accounts for sales movements;
- purchase cycle re-run to show it is unaffected.

**Note on hosting:** the workspace is on oracleapex.com, which Oracle offers for evaluation and learning, not production use. Plan a production environment (Autonomous Database or your own) before going live.
