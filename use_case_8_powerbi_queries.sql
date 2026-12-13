-- =====================================================
-- USE CASE 8: EXECUTIVE AUM AND GROWTH DASHBOARD (POWER BI)
-- =====================================================
-- Section 1 (business request) is in the header of the file.
-- Section 2: data quality checks, run in DBeaver before building the dashboard.
-- Section 3: the four queries pasted into Power BI (Get data > PostgreSQL database > SQL statement).

-- Check 1: Holdings whose product is missing from investment_products
SELECT COUNT(*) AS holdings_without_product
FROM portfolio_holdings h
LEFT JOIN investment_products p ON p."Product_ID" = h.prod_code
WHERE p."Product_ID" IS NULL;

-- Finding: Zero holdings without a matching product.

-- Check 2: asset class values
SELECT asset_class, COUNT(*) AS products
FROM investment_products
GROUP BY asset_class
ORDER BY asset_class;

-- Finding: The COMMERCIAL_PAPER (3 products), EQUITY (7 products), FIXED_INCOME (4 products), MUTUAL_FUNDS (5 products), SAVINGS (4 products) TBILLS (4 products); each becomes one line in the AUM chart.

-- Check 3: Date range of trades
SELECT MIN(trade_timestamp) AS first_trade, MAX(trade_timestamp) AS last_trade
FROM portfolio_holdings;

-- Finding: Trades run from 2019-01-01 to 2026-09-17

-- Check 4: Total AUM
WITH positions AS (
    SELECT account_fk, prod_code,
           SUM(CASE WHEN trade_type = 'BUY' THEN units_quantity ELSE -units_quantity END) AS net_units,
           SUM(CASE WHEN trade_type = 'BUY' THEN total_principal ELSE -total_principal END) AS net_principal
    FROM portfolio_holdings
    GROUP BY account_fk, prod_code
)
SELECT SUM(net_principal) AS total_aum
FROM positions
WHERE net_units > 0;

-- Finding: Total AUM is 2,716,403,060.19, equal to the Use Case 2 total (2,716,403,060.19).

-- Query A: dim_accounts
-- What it does: reads accounts_master and normalizes KYC_Status with UPPER.
SELECT account_id,
       UPPER("KYC_Status") AS kyc_status
FROM investment_schema.accounts_master

-- Finding: three statuses (VERIFIED, PENDING, REJECTED), used as the KYC filter on every page.

-- Query B: fact_aum
-- What it does: keeps only open positions (BUY units greater than SELL units, as in Use Case 2) and
--   adds the net principal (BUY less SELL) per month, account and asset class.
WITH positions AS (
    SELECT account_fk, prod_code,
           SUM(CASE WHEN trade_type = 'BUY' THEN units_quantity ELSE -units_quantity END) AS net_units
    FROM investment_schema.portfolio_holdings
    GROUP BY account_fk, prod_code
)
SELECT DATE_TRUNC('month', h.trade_timestamp)::date AS month,
       h.account_fk AS account_id,
       COALESCE(p.asset_class, 'UNKNOWN') AS asset_class,
       SUM(CASE WHEN h.trade_type = 'BUY' THEN h.total_principal ELSE -h.total_principal END) AS net_principal
FROM investment_schema.portfolio_holdings h
JOIN positions o
  ON o.account_fk = h.account_fk AND o.prod_code = h.prod_code AND o.net_units > 0
LEFT JOIN investment_schema.investment_products p
  ON p."Product_ID" = h.prod_code
GROUP BY DATE_TRUNC('month', h.trade_timestamp)::date, h.account_fk, COALESCE(p.asset_class, 'UNKNOWN')

-- Finding: the AUM chart total is 2,716,403,060.19 (2.72 billion), equal to the Use Case 2 total.
--   By KYC status: VERIFIED 1,521,459,946.95, PENDING 775,275,447.42, REJECTED 419,667,665.82.

-- Query C: fact_cash
-- What it does: keeps SUCCESSFUL deposits and withdrawals, counts duplicated reference codes once,
--   converts value_date from text (DD/MM/YYYY) to a date, and adds deposits and withdrawals per month and account.
WITH cash AS (
    SELECT acct_no, txn_type, amount,
           TO_DATE(value_date, 'DD/MM/YYYY') AS txn_date,
           ROW_NUMBER() OVER (PARTITION BY reference_code ORDER BY transaction_id) AS rn
    FROM investment_schema.wallet_transactions
    WHERE status = 'SUCCESSFUL'
      AND txn_type IN ('DEPOSIT', 'WITHDRAWAL')
)
SELECT DATE_TRUNC('month', txn_date)::date AS month,
       acct_no AS account_id,
       SUM(CASE WHEN txn_type = 'DEPOSIT' THEN amount ELSE 0 END) AS deposits,
       SUM(CASE WHEN txn_type = 'WITHDRAWAL' THEN amount ELSE 0 END) AS withdrawals
FROM cash
WHERE rn = 1
GROUP BY DATE_TRUNC('month', txn_date)::date, acct_no

-- Finding: latest month (partial, data to 17 Sep 2026): deposits 10.91 million, net deposits 5.71 million, 59.0% lower than the prior month.

-- Query D: fact_investors
-- What it does: lists each account that made at least one trade in each month.
SELECT DISTINCT DATE_TRUNC('month', trade_timestamp)::date AS month,
       account_fk AS account_id
FROM investment_schema.portfolio_holdings

-- Finding: 13 active investors in the latest month (partial), 58.1% lower than the prior month.

-- Dashboard summary: AUM 2.72 billion (+0.2% vs prior month), net deposits 5.71 million (-59.0%),
--   active investors 13 (-58.1%). The latest month is partial, so the falls are not like for like.