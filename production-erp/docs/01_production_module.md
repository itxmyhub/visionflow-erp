# VisionFlow ERP - Production module

## Cycle
Bill of Materials -> Production Order -> Material Issue -> Finished Goods Receipt

| Step | What happens to stock | Ledger entry |
|---|---|---|
| Activate BOM | nothing | none |
| Release order | nothing | none |
| Post material issue | materials leave at average cost | Dr Work in Progress, Cr material inventory |
| Post receipt | product enters at material + labour + overhead | Dr finished goods, Cr Work in Progress, Cr labour and overhead absorbed |
| Close order short | nothing | Dr Production Variance, Cr Work in Progress |
| Cancel a document | stock returns | contra voucher |

A part receipt takes its share of work in progress; the last receipt takes the rest.

## Objects
- Tables (index-organized): PM_SETTINGS, PM_BOM, PM_BOM_LINE, PM_ORDER, PM_ORDER_MATERIAL, PM_TXN, PM_TXN_LINE
- PKG_PRODUCTION (logic), PKG_PRODUCTION_UI (banners), views PM_ORDER_STATUS_V and PM_MATERIAL_REQUIREMENT_V
- Pages 140-150, menu "Production", print types BOM, PRD, PMI, PFG in ERP_PRINT
- Setup added: roles PRODUCTION_MANAGER and PRODUCTION_USER, accounts 1220, 1230, 5500, 5510, 5520, item category FG

No existing table, constraint or posting routine was changed.

## Install
db/01 (once), db/02, purchase-erp/apex/17_print.sql, apex/01, apex/02. Test: db/tests/production_test.sql (rolls back).

## Not included
Routings and work centres, machine or labour time booking, by-products, returns of material to store (cancel the issue instead).
