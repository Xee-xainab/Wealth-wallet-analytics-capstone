-- ==============================================================================================================================================================================
-- USE CASE 1: WALLET BALANCE RECONCILIATION
-- =============================================================================================================================================================================

-- =====================================================
-- SECTION 1: BUSINESS REQUEST
-- =====================================================
-- Requested by:
--   Finance and Ledger Operations
--
-- Business question:
--   Which customer wallets show a balance that does not match what the transaction history supports, and what is the total naira exposure of the mismatch.
--
-- Tables used:
--   Accounts_Master, wallet_transactions
--
-- Deliverable:
--   A reconciliation report listing account_id, stated wallet_balance, computed balance from successful transactions, and the variance, sorted by absolute variance.
--
-- Approach:
--   1. Check the data quality of the tables used.
--   2. Keep only SUCCESSFUL transactions and count duplicated reference codes once.
--   3. Compute each account's balance from its transactions.
--   4. Compare it with the stated wallet_balance to get the variance.
--   5. Report mismatched accounts sorted by absolute variance, and calculate the total naira exposure.

-- Assumptions:
--   - DEPOSIT and INVESTMENT_REDEMPTION increase the wallet balance.
--   - WITHDRAWAL and INVESTMENT_PURCHASE decrease the wallet balance.
--   - Total exposure is the sum of absolute variances, so overstated and understated wallets do not cancel each other out.

-- ===============================================================================================================================================================================
-- SECTION 2: DATA QUALITY CHECKS
-- ================================================================================================================================================================================

-- Check 1: Are txn_type and status spelled as expected?
SELECT txn_type, status, COUNT(*) AS txn_count
FROM wallet_transactions 
GROUP BY txn_type, status 
ORDER BY txn_type, status;

-- Finding: 12 combinations  (4 transation types x 3 statuses), all correctly spelled. 6004 transactions in total, 5,263 SUCCESFUL. No text cleaning needed.

-- Check 2: Duplicate Reference Code (distinct_versions = 1 means true retries)
SELECT reference_code,
		COUNT (*) AS times_used,
		COUNT (DISTINCT(acct_no, txn_type, status, amount)) AS distinct_versions
FROM wallet_transactions 
GROUP BY reference_code 
HAVING COUNT(*) > 1
ORDER BY times_used DESC;

-- Finding: 4 reference code appear twice, each with identical account, type, status and amount (gateway entries). Each is counted once in the reconciliation.

-- Check 3: Transactions that do not belong to any account 
SELECT COUNT(*) AS orphan_count
FROM wallet_transactions wt 
LEFT JOIN accounts_master am 
ON wt.acct_no = am.account_id 
WHERE am.account_id IS NULL;

-- Finding: 0 orphan transactions. Every transaction links to an existing account.

-- Check 4: Missing Values that would break the sum 
SELECT COUNT(*) FILTER (WHERE amount IS NULL) AS null_amount,
	   COUNT(*) FILTER (WHERE amount <= 0) AS negative_amount,
	   COUNT(*) FILTER (WHERE acct_no IS NULL) AS null_account,
	   (SELECT COUNT(*) 
	   FROM accounts_master
	   WHERE wallet_balance IS NULL)
FROM wallet_transactions;

-- Finding: 0 null amounts, 0 zero or negative amounts, 0 missing account numbers, 0 null wallet balances. The computed balance and variance are reliable.

-- ==============================================================================================================================================================================
-- SECTION 3: RECONCILIATION LOGIC TOTAL EXPOSURE 
-- ===============================================================================================================================================================================
-- Purpose:
-- 	Compute each account's balance from the transactions, compare it with the stated wallet_balance, and calculate the total_naira exposure of the mismatch. 

-- Steps inside the view:
--   clean_txn      : keeps only SUCCESSFUL transactions and numbers rows that share a reference_code, (first row =1, duplicate = 2) so that keeping rn = 1 counts each transaction once.
--   computed 	    : adds DEPOSIT and INVESTMENT_REDEMPTION, subtracts WITHDRAWAL and INVESTMENT_PURCHASE, per account.
-- 	 Reconciliation : joins every account to its computed balance. Accounts with no successful transactions get a computed balance of 0. variance = stated balance - computed balance.
--   mismatched     : keeps only accounts where variance <> 0.	    

WITH clean_txn AS (
			SELECT acct_no, txn_type, amount,
			ROW_NUMBER() OVER(PARTITION BY reference_code ORDER BY transaction_id DESC) AS rn 
			FROM wallet_transactions
			WHERE status = 'SUCCESSFUL'
),			
Computed AS ( 
			SELECT acct_no AS account_id,
			SUM(CASE WHEN txn_type IN ('DEPOSIT', 'INVESTMENT_REDEMPTION') THEN amount
				  WHEN txn_type IN ('WITHDRAWAL', 'INVESTMENT_PURCHASE') THEN -amount
				  ELSE 0 END) AS computed_balance
			FROM clean_txn
			WHERE rn=1
			GROUP BY acct_no
),
Reconciliation AS (
			SELECT a.account_id,
	    	a.wallet_balance AS stated_balance,
	   		COALESCE (c.computed_balance, 0) AS computed_balance,
	   		a.wallet_balance - COALESCE (computed_balance, 0) AS variance
            FROM accounts_master a 
            LEFT JOIN Computed c 
            ON a.account_id = c.account_id
), 
Mismatched AS (
				SELECT account_id, stated_balance, computed_balance, variance
				FROM reconciliation
				WHERE variance <> 0
)
SELECT COUNT(*) AS mismatched_accounts,
	   SUM(ABS(variance)) AS total_naira_exposure
FROM Reconciliation 
WHERE variance <> 0

-- Finding: 506 accounts have a stated wallet_balance that does not match their succesful transactions support. The total naira exposure (sum of absolute variances) is 1,630,112,612.42

-- ======================================================================================================================================================
-- SECTION 4: RECONCILIATION REPORT
-- =====================================================================================================================================================
-- Purpose:
--   Deliver the reconciliation report requested by Finance and Ledger Operations: account_id, stated wallet_balance, computed balance from successful transactions, and the 
--   variance, sorted by absolute variance.
--
-- How to read the variance (stated balance - computed balance):
--   Positive variance = the wallet shows MORE money than the history supports.
--   Negative variance = the wallet shows LESS money than the history supports.
--
-- Note:
--   The logic is the same as Section 3 and is repeated here so that the query runs on its own. No view is created, because the original dataset must not be changed.   

WITH clean_txn AS (
				SELECT acct_no, txn_type, amount,
				ROW_NUMBER () OVER (PARTITION BY reference_code ORDER BY transaction_id) AS rn 
				FROM wallet_transactions
				WHERE status = 'SUCCESSFUL'
), 
Computed AS (
			SELECT acct_no AS account_id,
			SUM(CASE WHEN txn_type IN ('DEPOSIT', 'INVESTMENT_REDEMPTION') THEN Amount
				 WHEN txn_type IN ('WITHDRAWAL', 'INVESTMENT_PURCHASE') THEN -Amount 
				 ELSE 0 END) AS computed_balance 
			FROM clean_txn
			WHERE rn = 1
			GROUP BY acct_no
), 
Reconciliation AS (
					SELECT a.account_id,
						   a.wallet_balance AS stated_balance,
						   COALESCE (c.computed_balance, 0) AS computed_balance,
						   a.wallet_balance -  COALESCE (c.computed_balance, 0) AS variance 
					FROM accounts_master a 
					LEFT JOIN Computed c 
					ON a.account_id = c.account_id
),
Mismatched AS (
			   SELECT account_id, stated_balance, computed_balance, variance
			   FROM Reconciliation 
			   WHERE variance <> 0 
)
SELECT account_id, stated_balance, computed_balance, variance 
FROM mismatched 
ORDER BY ABS(variance) DESC

-- Finding:
--   All 506 wallets show a mismatch between the stated wallet_balance and the balance supported by successful transactions. The largest overstatement is account 
--   100465 (variance 12,824,843.85: stated 3,855,350.03, computed -8,969,493.82). The largest understatement is account 100024 (variance -9,634,661.56: stated 0.00, computed 9,634,661.56). 
--   The smallest variance is 13,135.54, so none of the mismatches is a rounding difference.

-- ===============================================================================================================================================================================
-- SECTION 5: RECONCILIATION SUMMARY
-- ===============================================================================================================================================================================
-- Purpose:
--   Summarize the mismatch: how many wallets are overstated (stated balance higher than the transactions support) and how many are understated, with the naira amounts and the net variance.

WITH clean_txn AS (
				SELECT acct_no, txn_type, amount,
				ROW_NUMBER () OVER (PARTITION BY reference_code ORDER BY transaction_id) AS rn 
				FROM wallet_transactions
				WHERE status = 'SUCCESSFUL'
), 
Computed AS (
			SELECT acct_no AS account_id,
			SUM(CASE WHEN txn_type IN ('DEPOSIT', 'INVESTMENT_REDEMPTION') THEN Amount
				 WHEN txn_type IN ('WITHDRAWAL', 'INVESTMENT_PURCHASE') THEN -Amount 
				 ELSE 0 END) AS computed_balance 
			FROM clean_txn
			WHERE rn = 1
			GROUP BY acct_no
), 
Reconciliation AS (
					SELECT a.account_id,
						   a.wallet_balance AS stated_balance,
						   COALESCE (c.computed_balance, 0) AS computed_balance,
						   a.wallet_balance -  COALESCE (c.computed_balance, 0) AS variance 
					FROM accounts_master a 
					LEFT JOIN Computed c 
					ON a.account_id = c.account_id
),
Mismatched AS (
			   SELECT account_id, stated_balance, computed_balance, variance
			   FROM Reconciliation 
			   WHERE variance <> 0 
)
SELECT COUNT(*) AS total_accounts,
       COUNT(*) FILTER (WHERE variance <> 0) AS mismatched_accounts,
       COUNT(*) FILTER (WHERE variance > 0) AS overstated_accounts,
       SUM(variance) FILTER (WHERE variance > 0) AS overstated_amount,
       COUNT(*) FILTER (WHERE variance < 0) AS understated_accounts,
       SUM(variance) FILTER (WHERE variance < 0) AS understated_amount,
       SUM(variance) AS net_variance,
       MIN(ABS(variance)) FILTER (WHERE variance <> 0) AS smallest_variance,
       COUNT(*) FILTER (WHERE computed_balance < 0) AS negative_computed_balances
FROM reconciliation

-- Finding:
--   Total accounts: 506. Mismatched: 506 (100%). Overstated: 353 wallets (69.8%), 1,254,840,979.42 in total. Understated: 153 wallets (30.2%), -375,271,633.00 in total. 
--   Net variance: +879,569,346.42 (saved balances are higher than the transactions support overall). Smallest variance: 13,135.54, so the mismatches are not rounding differences. 
--   232 wallets (45.8%) have a negative computed balance, which is not possible for a real wallet and suggests missing credits in the transaction history.



