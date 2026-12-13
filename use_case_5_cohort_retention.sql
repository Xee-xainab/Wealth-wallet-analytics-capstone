-- ==================================================================================================================================================
-- USE CASE 5: NEW ACCOUNT COHORT RETENTION
-- ===================================================================================================================================================

-- =====================================================================================================================================================
-- SECTION 1: BUSINESS REQUEST
-- ==================================================================================================================================================
-- Requested by:
--   Customer Success
--
-- Business question:
--   Of customers who opened an account in a given month, what share made at least one investment purchase within 90 days, and how does this compare across cohorts.

-- Tables used:
--   Accounts_Master, wallet_transactions
--
-- Deliverable:
--   A cohort table by account opening month showing activation rate within 90 days.
--
-- Approach:
--   1. Check created_on and the dates of investment purchases.
--   2. Convert value_date (text, DD/MM/YYYY) to a date.
--   3. Mark an account as activated if it has a SUCCESSFUL INVESTMENT_PURCHASE from its opening date up to 90 days after it.
--   4. Group accounts by opening month and calculate the activation rate.
--
-- Assumptions:
--   - Only SUCCESSFUL investment purchases count as activation.
--   - Cohorts whose 90-day window extends beyond the last date in the data are flagged (full_window = false).

-- ======================================================================================================================================================
-- SECTION 2: DATA QUALITY CHECKS
-- =========================================================================================================================================================
 
-- Check 1: Created_on completeness and range
SELECT COUNT(*) AS accounts,
       COUNT(*) FILTER (WHERE created_on IS NULL) AS null_created_on,
       MIN(created_on) AS first_opened,
       MAX(created_on) AS last_opened
FROM accounts_master;

-- Finding: All 506 accounts have an opening date, from 2019-01-04 to 2026-09-17. 

-- Check 2: Successful investment purchases dated before the account was opened
SELECT COUNT(*) AS purchases_before_opening
FROM wallet_transactions t
JOIN accounts_master a ON a.account_id = t.acct_no
WHERE t.txn_type = 'INVESTMENT_PURCHASE'
  AND t.status = 'SUCCESSFUL'
  AND TO_DATE(t.value_date, 'DD/MM/YYYY') < a.created_on;

-- Finding: 709 of 1,313 successful investment purchase rows are dated before the account was opened. They fall outside the 90-day 
-- window and are not counted as activation.

-- ======================================================================================================================================================
-- SECTION 3: COHORT ACTIVATION BY OPENING MONTH
-- ======================================================================================================================================================
WITH purchases AS (
    SELECT DISTINCT acct_no, TO_DATE(value_date, 'DD/MM/YYYY') AS purchase_date
    FROM wallet_transactions
    WHERE txn_type = 'INVESTMENT_PURCHASE'
      AND status = 'SUCCESSFUL'
),
activated AS (
    SELECT DISTINCT a.account_id
    FROM accounts_master a
    JOIN purchases p ON p.acct_no = a.account_id
    WHERE p.purchase_date BETWEEN a.created_on AND a.created_on + 90
),
data_end AS (
    SELECT MAX(TO_DATE(value_date, 'DD/MM/YYYY')) AS last_date
    FROM wallet_transactions
)
SELECT DATE_TRUNC('month', a.created_on)::date AS cohort_month,
       COUNT(*) AS accounts_opened,
       COUNT(act.account_id) AS activated_within_90_days,
       ROUND(100.0 * COUNT(act.account_id) / COUNT(*), 2) AS activation_rate_pct,
       BOOL_AND(a.created_on + 90 <= (SELECT last_date FROM data_end)) AS full_window
FROM accounts_master a
LEFT JOIN activated act ON act.account_id = a.account_id
GROUP BY DATE_TRUNC('month', a.created_on)
ORDER BY cohort_month;

-- Finding: 92 monthly cohorts, 506 accounts, 39 activated within 90 days (7.71%). Cohorts with a full window: 479 accounts, 38 activated (7.93%). The four most recent cohorts
--   (Jun to Sep 2026, 27 accounts) have not completed their window. 59 of 92 cohorts have no activated account. Cohorts are small (2 to 11 accounts), so monthly rates swing widely.

-- =======================================================================================================================================================
-- SECTION 4: SUMMARY BY OPENING YEAR
-- =======================================================================================================================================================
WITH purchases AS (
    SELECT DISTINCT acct_no, TO_DATE(value_date, 'DD/MM/YYYY') AS purchase_date
    FROM wallet_transactions
    WHERE txn_type = 'INVESTMENT_PURCHASE'
      AND status = 'SUCCESSFUL'
),
activated AS (
    SELECT DISTINCT a.account_id
    FROM accounts_master a
    JOIN purchases p ON p.acct_no = a.account_id
    WHERE p.purchase_date BETWEEN a.created_on AND a.created_on + 90
)
SELECT EXTRACT(YEAR FROM a.created_on)::int AS cohort_year,
       COUNT(*) AS accounts_opened,
       COUNT(act.account_id) AS activated_within_90_days,
       ROUND(100.0 * COUNT(act.account_id) / COUNT(*), 2) AS activation_rate_pct
FROM accounts_master a
LEFT JOIN activated act ON act.account_id = a.account_id
GROUP BY EXTRACT(YEAR FROM a.created_on)
ORDER BY cohort_year;

-- Finding: Activation by opening year: 2019 9.52%, 2020 2.08%, 2021 11.27%, 2022 4.92%, 2023 7.50%, 2024 1.33%, 2025 16.98%, 2026 9.09% (to 17 Sep).