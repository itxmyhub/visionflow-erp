# VisionFlow ERP - HR and Payroll

## Cycle
Employees -> Attendance / Leave / Advances -> Payroll Run (calculate, approve, post, pay)

## How a payslip is worked out
- Paid days: calendar days employed in the month, less absences, half days (0.5) and approved leave without pay.
- Basic and allowances are prorated by paid days / days in month. Deductions are not prorated.
- Overtime: hours x (basic / (days in month x 8)) x the overtime rate (starts at 2).
- Income tax: (basic + taxable allowances + overtime) x 12, looked up in the yearly slabs, divided by 12. No slabs = no tax.
- EOBI: fixed monthly employee and employer amounts for members. Zero until entered.
- Advances: the instalment, never more than the pay left.

## Ledger
| Action | Entry |
|---|---|
| Pay advance | Dr Staff Loans and Advances, Cr bank / cash |
| Post payroll | Dr Salaries, Dr Employer Contributions / Cr Salaries Payable, Income Tax, EOBI, deductions, advances |
| Pay salaries | Dr Salaries Payable, Cr bank / cash |
| Cancel | contra vouchers, advance balances restored |

## Objects
- Tables (index-organized): HR_SETUP, HR_EMPLOYEE, HR_EMP_COMPONENT, HR_ENTRY, HR_ADVANCE, HR_PAYRUN, HR_PAYSLIP
- PKG_HR, PKG_HR_UI, view HR_PAYROLL_REGISTER_V, pages 160-170, menu "HR & Payroll", print types PSL, PRUN, ADV
- Setup added: roles HR_MANAGER and HR_USER, accounts 1430, 2230-2260, 5600, 5610, starting leave types, allowances and designations
- Departments, bank accounts, ledger and numbering are reused. No existing table or constraint was changed.

## Install
db/01 (once), db/02, purchase-erp/apex/17_print.sql, apex/01, apex/02. Test: db/tests/hr_test.sql (rolls back).

## Not included
Biometric/time clock import, shifts, recruitment, appraisals, final settlement, gratuity/provident fund, and annual tax true-up.
HR tables are not written to the audit trail (storage).
