-- ==============================================================================================================================================================================
-- USE CASE 2: KYC EXPOSURE ON ACTIVE INVESTMENTS
-- ================================================================================================================================================================================

-- ===============================================================================================================================================================================
-- SECTION 1: BUSINESS REQUEST
-- ===============================================================================================================================================================================
-- Requested by:
--   Risk and Compliance
--
-- Business question:
--   How much money is currently invested by customers whose KYC status is not fully verified, and how many accounts does this affect.
--
-- Tables used:
--   Accounts_Master, Portfolio_Holdings
--
-- Deliverable:
--   A summary table of open positions grouped by normalized KYC status, with count of accounts and total principal at risk.
--
-- Approach:
--   1. Check the data quality of the tables used.
--   2. Normalize KYC_Status (case and spaces).
--   3. Calculate each account's open position (BUY less SELL).
--   4. Group open positions by normalized KYC status, with the count of accounts and total principal at risk.

-- ================================================================================================================================================================================
-- SECTION 2: DATA QUALITY CHECKS
-- =================================================================================================================================================================================

-- Check 1: KYC_Status Spellings and hidden spaces 
SELECT "KYC_Status", LENGTH("KYC_Status") AS char_length, COUNT(*) AS account_counts 
FROM accounts_master 
GROUP BY "KYC_Status" 
ORDER BY "KYC_Status" 

-- Finding: 8 spellings of 3 statuses (VERIFIED 275, PENDING 147, REJECTED 84 accounts), differing only in casing. No hidden spaces. Normalized with UPPER.

-- Check 2: Trade type values 
SELECT trade_type, COUNT(*) AS trade_counts 
FROM portfolio_holdings 
GROUP BY trade_type 
ORDER BY trade_type;

-- Finding: only BUY (2,309) and SELL (891). Spelling is clean.

-- Check 3: Holdings that do not belong to any account
SELECT COUNT(*) AS orphan_account
FROM portfolio_holdings p
LEFT JOIN accounts_master a
ON a.account_id = p.account_fk 
WHERE a.account_id IS NULL;

-- Finding: 0 holdings without a matching account.

-- Check 4: Total Principal that differs from units * price
SELECT COUNT(*) FILTER (WHERE units_quantity IS NULL OR unit_price IS NULL OR total_principal IS NULL) AS null_values,
	   COUNT(*) FILTER (WHERE units_quantity <= 0 OR total_principal <= 0) AS negative_values,
	   COUNT(*) FILTER (WHERE ABS(total_principal-units_quantity*unit_price) > 0.01) AS principal_mismatch
FROM portfolio_holdings;

-- Finding: 0 null or non-positive values. 132 trades (about 4%) have a total_principal that differs from units x price; total_principal was used as the recorded trade value.

-- Check 5: Poistion where more units were sold than bought
SELECT COUNT(*) AS over_sold_quantity
FROM (SELECT account_fk,prod_code,
	   SUM(CASE WHEN trade_type = 'BUY' THEN units_quantity
	   		WHEN trade_type = 'SELL' THEN -units_quantity END) AS net_unit
FROM portfolio_holdings 
GROUP BY account_fk, prod_code) p 
WHERE p.net_unit < 0

-- Finding: 806 account-product positions have more units sold than bought.

-- Check 6: duplicate-looking customers (same name, different account_id)
SELECT COUNT(*) AS names_with_multiple_accounts
FROM (
    SELECT UPPER(TRIM(full_name)) AS clean_name
    FROM accounts_master
    GROUP BY UPPER(TRIM(full_name))
    HAVING COUNT(*) > 1
) d;

-- Finding: 37 names appear on more than one account (re-registration). Accounts are counted by account_id, so these are treated as separate accounts.

-- Check 7: Total Position, Fully closed and ovesold 
 SELECT COUNT(*) AS total_positions,
       COUNT(*) FILTER (WHERE buy_units - sell_units > 0) AS open_positions,
       COUNT(*) FILTER (WHERE buy_units - sell_units = 0) AS fully_closed,
       COUNT(*) FILTER (WHERE buy_units - sell_units < 0) AS oversold,
       COUNT(*) FILTER (WHERE buy_units = 0) AS sell_only
FROM (
    SELECT account_fk, prod_code,
           SUM(CASE WHEN trade_type = 'BUY'  THEN units_quantity ELSE 0 END) AS buy_units,
           SUM(CASE WHEN trade_type = 'SELL' THEN units_quantity ELSE 0 END) AS sell_units
    FROM portfolio_holdings
    GROUP BY account_fk, prod_code
) p;

-- Finding: 2,884 positions: 2,078 open, 0 fully closed, 806 oversold, of which 750 ARE sell-only (no BUY row). Oversold positions are excluded, as nothing is held in them.

-- Check 8: Open positions whose net principal is zero or negative
SELECT COUNT(*) AS open_nonpositive_position 
FROM(SELECT account_fk, prod_code,
       SUM(CASE WHEN trade_type = 'BUY' THEN units_quantity ELSE -units_quantity  END) AS net_units,
      SUM(CASE WHEN trade_type = 'BUY' THEN total_principal ELSE -total_principal END) AS net_principal
FROM portfolio_holdings 
GROUP BY account_fk, prod_code) p 
WHERE p.net_units > 0 AND p.net_principal <= 0 

-- Finding: 1 open position has a net principal of zero or below (0.05% of open positions); left in the result.

-- ===============================================================================================================================================================================
-- SECTION 3: KYC EXPOSURE ON OPEN POSITIONS
-- ================================================================================================================================================================================
-- Steps:
--   positions     : net units (BUY less SELL) and net principal per account and product.
--   open_position : keeps positions where net units > 0 (still held) and adds them per account.
--   final         : joins to accounts_master, normalizes KYC_Status with UPPER, and gives the count of accounts and total principal per status.

WITH positions AS (
					SELECT account_fk, prod_code,
					   SUM(CASE WHEN trade_type = 'BUY' THEN units_quantity ELSE -units_quantity END) AS net_units,
					   SUM(CASE WHEN trade_type = 'BUY' THEN total_principal ELSE -total_principal END) AS net_principal
				FROM portfolio_holdings 
				GROUP BY account_fk, prod_code 
), 
open_position AS (
					SELECT account_fk, 
						   SUM(net_principal) AS open_principal
					FROM positions
					WHERE net_units > 0 
					GROUP BY account_fk 
) 
SELECT UPPER(a."KYC_Status") AS kyc_status,
	   COUNT(*) AS accounts_with_open_position,
	   SUM(o.open_principal) AS total_principal
FROM accounts_master a
JOIN open_position o 
ON a.account_id = o.account_fk
GROUP BY kyc_status 
ORDER BY total_principal DESC;

-- Finding:
--   498 of 506 accounts hold open positions, worth 2,716,403,060.19. Customers who are not fully verified (PENDING + REJECTED) hold 1,194,943,113.24
--   across 226 accounts, which is 43.99% of the money invested and 45.4% of the accounts. VERIFIED: 272 accounts, 1,521,459,946.95. PENDING: 145 accounts, 775,275,447.42.
--   REJECTED: 81 accounts, 419,667,665.82.