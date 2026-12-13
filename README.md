# Wealth & Wallet Analytics Capstone

PostgreSQL and Power BI analysis of a synthetic Nigerian digital wealth management platform. Five business use cases written as requests from internal teams, from wallet reconciliation to an executive AUM dashboard.

## Business context

The platform lets customers fund a wallet, hold cash, and invest in treasury bills, fixed income, mutual funds, commercial paper and equities. The dataset has six tables (accounts, wallet transactions, product catalog, portfolio holdings, saved cards, auto invest rules) with deliberate data quality problems: text dates in several formats, mixed casing, duplicate gateway references, keys of different types, and balances that drift from the ledger.

## Tools and skills

- **PostgreSQL:** CTEs, window functions (`ROW_NUMBER`), `FILTER` aggregates, date handling, data quality checks
- **Power BI:** direct PostgreSQL connection (Import mode) with custom SQL, star schema, DAX measures, a 3-page dashboard with a synced KYC filter and page navigation
- **Approach:** the original data is never modified; all cleaning is done inside the queries, and every assumption is documented

## Use cases and key results

| # | Use case | Requested by | Key result |
|---|---|---|---|
| 1 | Wallet balance reconciliation | Finance and Ledger Operations | All 506 wallets differ from their transaction history; total exposure ₦1,630,112,612.42 (353 overstated, 153 understated) |
| 2 | KYC exposure on active investments | Risk and Compliance | ₦1,194,943,113.24 (43.99% of invested money) is held by 226 accounts that are not fully verified |
| 5 | New account cohort retention | Customer Success | 39 of 506 accounts (7.71%) made an investment purchase within 90 days; 54% of purchase rows are dated before account opening |
| 6 | Funding channel performance | Growth and Payments | Bank transfer converts slightly better (88.86% vs 86.47% for card); card has the most failed deposits (116 of 212) |
| 8 | Executive AUM and growth dashboard | Executive Leadership | AUM ₦2.72 billion; interactive 3-page Power BI dashboard |

### 1. Wallet balance reconciliation
Rebuilt each wallet balance from successful transactions only, counted duplicated gateway reference codes once, and compared it with the stated balance. Net variance is +₦879,569,346.42, and 232 wallets have a negative computed balance, which a real wallet cannot have.

### 2. KYC exposure
Normalized KYC status (8 spellings of 3 statuses) and built open positions as BUY less SELL. 750 of the 806 oversold positions have no BUY record and were excluded.

### 5. Cohort retention
Grouped accounts by opening month and counted successful investment purchases in the first 90 days. Recent cohorts with an incomplete 90-day window are flagged.

### 6. Funding channels
Deposit attempts by payment source and month, with success and failure rates. Duplicate retries were removed (2,396 attempts remain).

### 8. Executive dashboard
Four SQL queries are loaded directly into Power BI. AUM is the principal still invested in open positions, at cost, and it reconciles to the Use Case 2 total.

## Repository structure

```
sql/        SQL scripts, one per use case (business request, data quality checks, analysis, findings)
dashboard/  Screenshots of the Power BI dashboard
reports/    Full report with results, insights, recommendations and assumptions
```

## Notes

- The dataset was provided by the course instructor and is not included in this repository.
- All scripts are written for PostgreSQL. Tables are in the schema `investment_schema`.
- The Power BI file (.pbix) is not included.

## Author

Danjuma Zainab
