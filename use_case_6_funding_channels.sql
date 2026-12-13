-- =========================================================================================================================================================
-- USE CASE 6: FUNDING CHANNEL PERFORMANCE
-- ============================================================================================================================================================

-- ===========================================================================================================================================================
-- SECTION 1: BUSINESS REQUEST
-- ==========================================================================================================================================================
-- Requested by:
--   Growth and Payments
--
-- Business question:
--   Which funding channel, card or bank transfer, converts best, and where is the failure rate concentrated.
--
-- Tables used:
--   wallet_transactions
--
-- Deliverable:
--   A breakdown of deposit volume, success rate, and failure rate by payment_source, trended by month.
--
-- Approach:
--   1. Check payment_source values and the format of value_date.
--   2. Keep DEPOSIT transactions only and count duplicated reference codes once.
--   3. Convert value_date (text, DD/MM/YYYY) to a date and take the month.
--   4. Calculate volume, success rate and failure rate by channel and by month.
--
-- Assumptions:
--   - Success rate = SUCCESSFUL deposits / all deposit attempts.
--   - Failure rate = FAILED deposits / all deposit attempts. PENDING is shown separately.
--   - Deposit volume is shown as the number of attempts and as the naira value of SUCCESSFUL deposits.

-- ==============================================================================================================================================================
-- SECTION 2: DATA QUALITY CHECKS
-- ================================================================================================================================================================

-- Check 1: Payment_source values and statuses on deposits
SELECT payment_source, status, COUNT(*) AS deposit_counts
FROM wallet_transactions 
WHERE txn_type = 'DEPOSIT'
GROUP BY payment_source, status
ORDER BY payment_source, status;

-- Finding: deposits come through BANK_TRANSFER, CARD and INTRA_CUSTOMER_TRANSFER, with statuses SUCCESSFUL, FAILED and PENDING spelled consistently (2,399 deposit rows).

-- Check 2: Value_date format and date range
SELECT COUNT(*) FILTER (WHERE value_date IS NULL
                           OR value_date !~ '^\d{2}/\d{2}/\d{4}$') AS bad_dates,
       MIN(TO_DATE(value_date, 'DD/MM/YYYY'))
           FILTER (WHERE value_date ~ '^\d{2}/\d{2}/\d{4}$') AS first_date,
       MAX(TO_DATE(value_date, 'DD/MM/YYYY'))
           FILTER (WHERE value_date ~ '^\d{2}/\d{2}/\d{4}$') AS last_date
FROM wallet_transactions;

-- Finding: 0 missing or badly formatted dates; range 2019-01-01 to 2026-09-17. 3 duplicated deposit rows (identical retries) are counted once, leaving 2,396 attempts.

-- ===========================================================================================================================================================
-- SECTION 3: PERFORMANCE BY CHANNEL
-- ===========================================================================================================================================================
WITH Deposits AS (
				   SELECT payment_source, status, amount,
				   ROW_NUMBER() OVER(PARTITION BY reference_code ORDER BY transaction_id DESC) AS rn
				   FROM wallet_transactions
				   WHERE txn_type = 'DEPOSIT'
)
SELECT payment_source, 
	   COUNT(*) AS total_attempts,
	   COUNT(*) FILTER(WHERE status = 'SUCCESSFUL') AS succesful,
	   COUNT(*) FILTER(WHERE status = 'FAILED') AS failed,
	   COUNT(*) FILTER(WHERE status = 'PENDING') AS pending,
	   SUM(amount) FILTER(WHERE status = 'SUCCESSFUL') AS successful_amounts,
	  ROUND(100.0*COUNT(*) FILTER(WHERE status = 'SUCCESSFUL')/COUNT(*), 2) AS succesful_rate,
	  ROUND(100.0*COUNT(*) FILTER(WHERE status = 'FAILED')/COUNT(*), 2) AS failed_rate
FROM Deposits
WHERE rn=1
GROUP BY payment_source
ORDER BY payment_source;

-- Finding: bank transfer converts best (88.86% success, 8.01% failure), ahead of card (86.47%, 9.29%). Card has the most volume (1,249 attempts, 773,132,021.68 successful)
-- and most failures (116 of 212, 54.7%). Intra-customer transfer has the highest failure rate (14.75%) on only 61 attempts. Overall success 87.40%, failure 8.85%, 90 pending.

-- ============================================================================================================================================================
-- SECTION 4: MONTHLY TREND BY CHANNEL
-- =============================================================================================================================================================
WITH Deposits AS (
				  SELECT payment_source, status, amount,
						  DATE_TRUNC('month', TO_DATE(value_date, 'DD/MM/YYYY'))::date AS month,
						  ROW_NUMBER() OVER(PARTITION BY reference_code ORDER BY transaction_id DESC) AS rn
				  FROM wallet_transactions
				  WHERE txn_type = 'DEPOSIT'
)
SELECT month, payment_source,
       COUNT(*) AS attempts,
       COUNT(*) FILTER (WHERE status = 'SUCCESSFUL') AS successful,
       COUNT(*) FILTER (WHERE status = 'FAILED') AS failed,
       SUM(amount) FILTER (WHERE status = 'SUCCESSFUL') AS successful_amount,
       ROUND(100.0 * COUNT(*) FILTER (WHERE status = 'SUCCESSFUL') / COUNT(*), 2) AS success_rate_pct,
       ROUND(100.0 * COUNT(*) FILTER (WHERE status = 'FAILED') / COUNT(*), 2) AS failure_rate_pct
FROM Deposits
WHERE rn = 1
GROUP BY month, payment_source
ORDER BY month, payment_source;

-- Finding: bank transfer had the higher success rate in 49 of 93 months and card in 35(9 ties). Bank led in 2020 to 2024, card led in 2025, and both improved 
in 2026 (about 92% success). Monthly counts are small (about 10 attempts per channel per month), so single months should not be read as trends.
						  
						  
						  


