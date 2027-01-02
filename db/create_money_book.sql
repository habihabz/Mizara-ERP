-- =====================================================================
-- Money Book — where the shop's money actually is, pot by pot.
--   * MoneyPots    (mp_)  per shop: Cash box, Change, Petty cash, Savings box, Owner's money,
--                         plus one pot per bank account (mp_bank_account; shop 0 = shared account).
--   * MoneyEntries (me_)  manual movements: transfers between pots, money in / out,
--                         excess / shortage of a pot, owner's own money spent / put in / repaid.
--   * fn_moneyMovements(@pot)  every movement of a pot, from its opening date:
--         Daily Cash (cash sales, deposits, savings, excess / shortage at close), expenses,
--         purchase money taken / returned, salary advances and payments, money entries.
--     Bank pots reuse fn_bankMovements (extended here with salary and money entries).
--   * Owner's money balance = amount the shop owes the owner (own money in / spent raises it,
--     repaying lowers it). Expenses can be paid from any pot (Expenses.ex_pot).
--   * Daily Cash: dc_other_cash / dc_other_bank = salary paid and money-entry movements of the
--     cash box / tracked bank accounts that day (from MONEY_BOOK_START). Cash expenses paid from
--     another pot (ex_pot) no longer reduce the cash box.
--
-- Re-runnable. Run AFTER create_cash_management.sql, create_staff_salary.sql and create_supplier_payments.sql — and re-run it
-- whenever create_cash_management.sql is run again (it replaces fn_bankMovements,
-- recalcDailyCash and getDailyCash with the money book versions).
-- =====================================================================

-- ─── Start date ───────────────────────────────────────────────────
IF NOT EXISTS (SELECT 1 FROM dbo.Constants WHERE cn_key = 'MONEY_BOOK_START')
    INSERT INTO dbo.Constants (cn_key, cn_name, cn_value_type, cn_value, cn_description, cn_cre_by, cn_cre_date)
    VALUES ('MONEY_BOOK_START', 'Money Book Start Date', 'Text', '2027-01-01',
            'First day of the money book (pots opening balances; salary and transfers count in Daily Cash from this day)', 1, dbo.GetGulfTime());
GO

CREATE OR ALTER FUNCTION dbo.fn_moneyBookStart()
RETURNS DATE
AS
BEGIN
    RETURN ISNULL(TRY_CAST((SELECT TOP 1 cn_value FROM dbo.Constants WHERE cn_key = 'MONEY_BOOK_START') AS DATE), '2027-01-01');
END;
GO

-- ─── Tables ───────────────────────────────────────────────────────
IF OBJECT_ID('dbo.MoneyPots', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.MoneyPots
    (
        mp_id              INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_MoneyPots PRIMARY KEY,
        mp_shop            INT           NOT NULL,      -- Shops.s_id, 0 = shared bank account
        mp_type            VARCHAR(10)   NOT NULL
                           CONSTRAINT CK_MoneyPots_Type CHECK (mp_type IN ('Cash', 'Change', 'Petty', 'Savings', 'Bank', 'Owner')),
        mp_name            NVARCHAR(100) NOT NULL,
        mp_bank_account    INT           NULL,          -- BankAccounts.ba_id when mp_type = 'Bank'
        mp_opening_balance DECIMAL(14,2) NOT NULL CONSTRAINT DF_MoneyPots_Opening DEFAULT (0),
        mp_opening_date    DATE          NOT NULL,
        mp_sort            INT           NOT NULL CONSTRAINT DF_MoneyPots_Sort DEFAULT (0),
        mp_active_yn       CHAR(1)       NOT NULL CONSTRAINT DF_MoneyPots_Active DEFAULT ('Y'),
        mp_cre_by          INT           NULL,
        mp_cre_date        DATETIME      NOT NULL CONSTRAINT DF_MoneyPots_CreDate DEFAULT (dbo.GetGulfTime()),
        mp_upd_by          INT           NULL,
        mp_upd_date        DATETIME      NULL
    );
    CREATE UNIQUE INDEX UQ_MoneyPots_ShopType ON dbo.MoneyPots (mp_shop, mp_type) WHERE mp_type <> 'Bank';
    CREATE UNIQUE INDEX UQ_MoneyPots_Bank ON dbo.MoneyPots (mp_bank_account) WHERE mp_bank_account IS NOT NULL;
END;
GO

IF OBJECT_ID('dbo.MoneyEntries', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.MoneyEntries
    (
        me_id        INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_MoneyEntries PRIMARY KEY,
        me_shop      INT           NOT NULL,
        me_date      DATE          NOT NULL,
        me_kind      VARCHAR(20)   NOT NULL
                     CONSTRAINT CK_MoneyEntries_Kind CHECK (me_kind IN ('Transfer', 'Money in', 'Money out', 'Excess', 'Shortage',
                                                                       'Own money in', 'Own money spent', 'Repay owner')),
        me_from_pot  INT           NULL,      -- MoneyPots.mp_id, money leaves this pot
        me_to_pot    INT           NULL,      -- MoneyPots.mp_id, money arrives in this pot
        me_amount    DECIMAL(14,2) NOT NULL CONSTRAINT CK_MoneyEntries_Amount CHECK (me_amount > 0),
        me_remarks   NVARCHAR(500) NULL,
        me_cre_by    INT           NULL,
        me_cre_date  DATETIME      NOT NULL CONSTRAINT DF_MoneyEntries_CreDate DEFAULT (dbo.GetGulfTime()),
        me_upd_by    INT           NULL,
        me_upd_date  DATETIME      NULL
    );
    CREATE INDEX IX_MoneyEntries_ShopDate ON dbo.MoneyEntries (me_shop, me_date);
END;
GO

IF COL_LENGTH('dbo.MoneyPots', 'mp_ledger')  IS NULL ALTER TABLE dbo.MoneyPots ADD mp_ledger NVARCHAR(200) NULL;   -- ledger name in the offline ERP (blank = default)
IF COL_LENGTH('dbo.MoneyPots', 'mp_opening_denoms') IS NULL ALTER TABLE dbo.MoneyPots ADD mp_opening_denoms NVARCHAR(MAX) NULL;   -- notes counted for the opening balance: JSON [{t:'N'|'C',d,c}] (cash pots only)
IF COL_LENGTH('dbo.DailyCash', 'dc_opening_difference') IS NULL ALTER TABLE dbo.DailyCash ADD dc_opening_difference DECIMAL(14,2) NULL;   -- cash counted at day open − money book cash box balance (recalcCashOpening)
IF COL_LENGTH('dbo.PurchaseAdvances', 'pa_pot') IS NULL ALTER TABLE dbo.PurchaseAdvances ADD pa_pot INT NULL;                     -- pot the cash was taken from (NULL = cash box)
IF COL_LENGTH('dbo.PurchaseAdvances', 'pa_return_pot') IS NULL ALTER TABLE dbo.PurchaseAdvances ADD pa_return_pot INT NULL;       -- pot the cash balance went back to (NULL = same pot)
IF COL_LENGTH('dbo.Shops', 's_collection_account') IS NULL ALTER TABLE dbo.Shops ADD s_collection_account INT NULL;   -- daily collection account: card / UPI sales are received here (Daily Cash default)
IF COL_LENGTH('dbo.PurchaseAdvances', 'pa_extra_pots') IS NULL ALTER TABLE dbo.PurchaseAdvances ADD pa_extra_pots NVARCHAR(MAX) NULL;  -- extra cash taken from other pots: JSON [{p: pot, a: amount}], part of pa_cash_taken
IF COL_LENGTH('dbo.PurchaseAdvances', 'pa_take_denoms') IS NULL ALTER TABLE dbo.PurchaseAdvances ADD pa_take_denoms NVARCHAR(MAX) NULL;      -- notes taken out of the main pot: JSON [{t,d,c}], total = main pot cash
IF COL_LENGTH('dbo.PurchaseAdvances', 'pa_return_denoms') IS NULL ALTER TABLE dbo.PurchaseAdvances ADD pa_return_denoms NVARCHAR(MAX) NULL;  -- notes put back in the return pot at settle: JSON [{t,d,c}], total = pa_cash_returned
IF COL_LENGTH('dbo.MoneyEntries', 'me_denoms') IS NULL ALTER TABLE dbo.MoneyEntries ADD me_denoms NVARCHAR(MAX) NULL;            -- notes counted for the entry amount: JSON [{t,d,c}] (out of the from pot; into the to pot when me_to_denoms is NULL)
IF COL_LENGTH('dbo.DailyCash', 'dc_savings_denoms') IS NULL ALTER TABLE dbo.DailyCash ADD dc_savings_denoms NVARCHAR(MAX) NULL;   -- notes moved to savings at day close (JSON [{t,d,c}])
IF COL_LENGTH('dbo.DailyCash', 'dc_deposit_denoms') IS NULL ALTER TABLE dbo.DailyCash ADD dc_deposit_denoms NVARCHAR(MAX) NULL;   -- notes deposited to the bank at day close
IF COL_LENGTH('dbo.MoneyEntries', 'me_to_denoms') IS NULL ALTER TABLE dbo.MoneyEntries ADD me_to_denoms NVARCHAR(MAX) NULL;      -- transfer that changes notes: notes put into the to pot (same total)
IF COL_LENGTH('dbo.SalaryReleases', 'sr_pot') IS NULL ALTER TABLE dbo.SalaryReleases ADD sr_pot INT NULL;                       -- pot the salary was paid from in cash (NULL = cash box of the employee's shop)
IF COL_LENGTH('dbo.SalaryReleases', 'sr_denoms') IS NULL ALTER TABLE dbo.SalaryReleases ADD sr_denoms NVARCHAR(MAX) NULL;        -- notes handed over: JSON [{t,d,c}], total = sr_net
IF COL_LENGTH('dbo.SalaryAdvances', 'sa_pot') IS NULL ALTER TABLE dbo.SalaryAdvances ADD sa_pot INT NULL;                       -- pot a cash advance was paid from (NULL = cash box of the employee's shop)
IF COL_LENGTH('dbo.SalaryAdvances', 'sa_denoms') IS NULL ALTER TABLE dbo.SalaryAdvances ADD sa_denoms NVARCHAR(MAX) NULL;        -- notes handed over: JSON [{t,d,c}], total = sa_amount
IF COL_LENGTH('dbo.Expenses', 'ex_pot')         IS NULL ALTER TABLE dbo.Expenses  ADD ex_pot INT NULL;   -- MoneyPots.mp_id when paid from another pot than the cash box
IF COL_LENGTH('dbo.DailyCash', 'dc_other_cash') IS NULL ALTER TABLE dbo.DailyCash ADD dc_other_cash DECIMAL(14,2) NOT NULL CONSTRAINT DF_DailyCash_OtherCash DEFAULT (0);
IF COL_LENGTH('dbo.DailyCash', 'dc_other_bank') IS NULL ALTER TABLE dbo.DailyCash ADD dc_other_bank DECIMAL(14,2) NOT NULL CONSTRAINT DF_DailyCash_OtherBank DEFAULT (0);
GO

-- ─── Pots: create the standard pots of every shop and one per bank account ───
CREATE OR ALTER PROCEDURE dbo.ensureMoneyPots
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @start DATE = dbo.fn_moneyBookStart();

    INSERT INTO dbo.MoneyPots (mp_shop, mp_type, mp_name, mp_opening_date, mp_sort, mp_cre_by)
    SELECT s.s_id, t.t, t.n, @start, t.o, 1
    FROM dbo.Shops s
    CROSS JOIN (VALUES ('Cash', N'Cash box', 1), ('Change', N'Change', 2), ('Petty', N'Petty cash', 3),
                       ('Savings', N'Savings box', 4), ('Owner', N'Owner''s money', 90)) t(t, n, o)
    WHERE NOT EXISTS (SELECT 1 FROM dbo.MoneyPots p WHERE p.mp_shop = s.s_id AND p.mp_type = t.t);

    INSERT INTO dbo.MoneyPots (mp_shop, mp_type, mp_name, mp_bank_account, mp_opening_balance, mp_opening_date, mp_sort, mp_cre_by)
    SELECT ISNULL(b.ba_shop, 0), 'Bank', b.ba_name, b.ba_id, b.ba_opening_balance, @start,
           CASE WHEN b.ba_type = 'Savings' THEN 20 ELSE 10 END, 1
    FROM dbo.BankAccounts b
    WHERE b.ba_active_yn = 'Y'
      AND NOT EXISTS (SELECT 1 FROM dbo.MoneyPots p WHERE p.mp_bank_account = b.ba_id);

    -- keep bank pot names / shops in step with the account
    UPDATE p SET mp_name = b.ba_name, mp_shop = ISNULL(b.ba_shop, 0)
    FROM dbo.MoneyPots p JOIN dbo.BankAccounts b ON b.ba_id = p.mp_bank_account
    WHERE p.mp_name <> b.ba_name OR p.mp_shop <> ISNULL(b.ba_shop, 0);
END;
GO
EXEC dbo.ensureMoneyPots;
GO

-- ─── Ledger names for the offline ERP journal ─────────────────────
INSERT INTO dbo.Constants (cn_key, cn_name, cn_value_type, cn_value, cn_description, cn_cre_by, cn_cre_date)
SELECT v.k, v.n, 'Text', v.v, v.d, 1, dbo.GetGulfTime()
FROM (VALUES
    ('LEDGER_OWNER_CAPITAL', 'Ledger: Owner''s Capital', 'Capital Account',
     'Ledger for money the owner puts in, spends for the shop or takes back (money book journal)'),
    ('LEDGER_SALARY', 'Ledger: Salary', 'Salary & Wages',
     'Ledger debited with salary and salary advances paid (money book journal)'),
    ('LEDGER_CASH_DIFFERENCE', 'Ledger: Cash Short & Excess', 'Cash Short & Excess',
     'Ledger for cash excess / shortage found when counting (money book journal)'),
    ('LEDGER_OTHER_RECEIPTS', 'Ledger: Other Receipts', 'Other Income',
     'Ledger credited for other money received into a pot (money book journal)'),
    ('LEDGER_OTHER_PAYMENTS', 'Ledger: Other Payments', 'Other Expenses',
     'Ledger debited for other money paid out of a pot (money book journal)'),
    ('LEDGER_CHANGE', 'Ledger: Change', 'Cash - Change', 'Default ledger of the Change pot (money book journal)'),
    ('LEDGER_PETTY_CASH', 'Ledger: Petty Cash', 'Petty Cash', 'Default ledger of the Petty cash pot (money book journal)'),
    ('LEDGER_SAVINGS_BOX', 'Ledger: Savings Box', 'Cash - Savings', 'Default ledger of the Savings box pot (money book journal)')) v(k, n, v, d)
WHERE NOT EXISTS (SELECT 1 FROM dbo.Constants WHERE cn_key = v.k);
GO

CREATE OR ALTER FUNCTION dbo.fn_ledgerName (@key VARCHAR(50), @default NVARCHAR(200))
RETURNS NVARCHAR(200)
AS
BEGIN
    RETURN ISNULL((SELECT TOP 1 NULLIF(LTRIM(RTRIM(cn_value)), N'') FROM dbo.Constants WHERE cn_key = @key), @default);
END;
GO

-- Ledger of a pot: its own mp_ledger, else the default for its type (bank: the account name).
CREATE OR ALTER FUNCTION dbo.fn_potLedger (@pot INT)
RETURNS NVARCHAR(200)
AS
BEGIN
    RETURN (SELECT ISNULL(NULLIF(p.mp_ledger, N''),
                   CASE p.mp_type
                        WHEN 'Cash'    THEN dbo.fn_ledgerName('LEDGER_CASH_ACCOUNT', N'Cash in Hand')
                        WHEN 'Change'  THEN dbo.fn_ledgerName('LEDGER_CHANGE', N'Cash - Change')
                        WHEN 'Petty'   THEN dbo.fn_ledgerName('LEDGER_PETTY_CASH', N'Petty Cash')
                        WHEN 'Savings' THEN dbo.fn_ledgerName('LEDGER_SAVINGS_BOX', N'Cash - Savings')
                        WHEN 'Owner'   THEN dbo.fn_ledgerName('LEDGER_OWNER_CAPITAL', N'Capital Account')
                        ELSE ISNULL(b.ba_name, p.mp_name) END)
            FROM dbo.MoneyPots p LEFT JOIN dbo.BankAccounts b ON b.ba_id = p.mp_bank_account
            WHERE p.mp_id = @pot);
END;
GO

-- ─── Bank movements (replaces the cash-management version: + salary and money entries) ───
-- Only movements on / after the account's money book opening date count (its opening balance is the balance that day).
CREATE OR ALTER FUNCTION dbo.fn_bankMovements (@account INT)
RETURNS TABLE
AS
RETURN
(
  SELECT bm.* FROM (
    SELECT d.dc_date AS mv_date, 1 AS mv_sort,
           CAST(N'Collection' AS NVARCHAR(30))                 AS mv_type,
           CAST(N'Card / UPI / bank sales' AS NVARCHAR(600))   AS mv_description,
           CAST(s.s_name AS NVARCHAR(200))                     AS mv_shop,
           CAST(CONCAT(N'Daily Cash #', d.dc_id) AS NVARCHAR(100)) AS mv_reference,
           CAST(0 AS DECIMAL(14,2))                            AS mv_debit,
           d.dc_erp_bank                                       AS mv_credit,
           CAST(NULL AS DECIMAL(14,2))                         AS mv_entered,
           d.dc_id                                             AS mv_source
    FROM dbo.DailyCash d JOIN dbo.Shops s ON s.s_id = d.dc_shop
    WHERE d.dc_collection_account = @account AND d.dc_erp_bank > 0

    UNION ALL
    SELECT d.dc_date, 2, N'Cash deposit', N'Cash deposited from shop', s.s_name, CONCAT(N'Daily Cash #', d.dc_id),
           0, d.dc_bank_deposit, NULL, d.dc_id
    FROM dbo.DailyCash d JOIN dbo.Shops s ON s.s_id = d.dc_shop
    WHERE d.dc_deposit_account = @account AND d.dc_bank_deposit > 0

    UNION ALL
    SELECT d.dc_date, 3, N'Savings in', CASE WHEN d.dc_savings_source = 'Bank' THEN N'Savings transferred from collection account'
                                             ELSE N'Savings deposited from cash' END,
           s.s_name, CONCAT(N'Daily Cash #', d.dc_id), 0, d.dc_savings, NULL, d.dc_id
    FROM dbo.DailyCash d JOIN dbo.Shops s ON s.s_id = d.dc_shop
    WHERE d.dc_savings_account = @account AND d.dc_savings > 0

    UNION ALL
    SELECT d.dc_date, 4, N'Savings out', CONCAT(N'Savings moved to ', ISNULL(sa.ba_name, N'savings box')),
           s.s_name, CONCAT(N'Daily Cash #', d.dc_id), d.dc_savings, 0, NULL, d.dc_id
    FROM dbo.DailyCash d JOIN dbo.Shops s ON s.s_id = d.dc_shop
    LEFT JOIN dbo.BankAccounts sa ON sa.ba_id = d.dc_savings_account
    WHERE d.dc_collection_account = @account AND d.dc_savings_source = 'Bank' AND d.dc_savings > 0

    UNION ALL
    SELECT e.ex_date, 5, N'Expense',
           CONCAT(ISNULL(c.md_name + N' - ', N''), e.ex_description, ISNULL(N' (' + NULLIF(e.ex_paid_to, N'') + N')', N'')),
           s.s_name, ISNULL(NULLIF(e.ex_reference, N''), CONCAT(N'Expense #', e.ex_id)), e.ex_amount, 0, NULL, e.ex_id
    FROM dbo.Expenses e JOIN dbo.Shops s ON s.s_id = e.ex_shop
    LEFT JOIN dbo.MasterData c ON c.md_id = e.ex_category
    WHERE e.ex_payment_mode = 'Bank' AND e.ex_account = @account

    UNION ALL
    SELECT p.pa_date, 6, N'Purchase money',
           CONCAT(N'Taken for purchase', ISNULL(N' - ' + NULLIF(p.pa_purpose, N''), N''), ISNULL(N' (' + NULLIF(p.pa_person, N'') + N')', N'')),
           s.s_name, ISNULL(NULLIF(p.pa_bank_reference, N''), CONCAT(N'Purchase Money #', p.pa_id)), p.pa_bank_taken, 0, NULL, p.pa_id
    FROM dbo.PurchaseAdvances p JOIN dbo.Shops s ON s.s_id = p.pa_shop
    WHERE p.pa_bank_account = @account AND p.pa_bank_taken > 0

    UNION ALL
    SELECT p.pa_settle_date, 7, N'Purchase return',
           CONCAT(N'Balance returned from purchase', ISNULL(N' - ' + NULLIF(p.pa_purpose, N''), N'')),
           s.s_name, CONCAT(N'Purchase Money #', p.pa_id), 0, p.pa_bank_returned, NULL, p.pa_id
    FROM dbo.PurchaseAdvances p JOIN dbo.Shops s ON s.s_id = p.pa_shop
    WHERE p.pa_return_account = @account AND p.pa_status = 'Settled' AND p.pa_bank_returned > 0

    UNION ALL
    SELECT y.spm_date, 12, N'Supplier payment',
           CONCAT(N'Paid to ', y.spm_supplier_name, ISNULL(N' - ' + NULLIF(y.spm_remarks, N''), N'')),
           s.s_name, ISNULL(NULLIF(y.spm_reference, N''), CONCAT(N'Supplier payment #', y.spm_id)), y.spm_amount, 0, NULL, y.spm_id
    FROM dbo.SupplierPayments y JOIN dbo.Shops s ON s.s_id = y.spm_shop
    WHERE y.spm_payment_mode = 'Bank' AND y.spm_account = @account

    UNION ALL
    SELECT a.sa_date, 8, N'Salary advance', CONCAT(N'Advance to ', e.e_name, ISNULL(N' - ' + NULLIF(a.sa_remarks, N''), N'')),
           s.s_name, CONCAT(N'Advance #', a.sa_id), a.sa_amount, 0, NULL, a.sa_id
    FROM dbo.SalaryAdvances a JOIN dbo.Employees e ON e.e_id = a.sa_employee
    LEFT JOIN dbo.Shops s ON s.s_id = e.e_shop
    WHERE a.sa_payment_mode = 'Bank' AND a.sa_account = @account

    UNION ALL
    SELECT r.sr_paid_date, 8, N'Salary', CONCAT(N'Salary ', FORMAT(r.sr_month, 'MMM yyyy'), N' - ', e.e_name),
           s.s_name, CONCAT(N'Salary #', r.sr_id), r.sr_net, 0, NULL, r.sr_id
    FROM dbo.SalaryReleases r JOIN dbo.Employees e ON e.e_id = r.sr_employee
    LEFT JOIN dbo.Shops s ON s.s_id = e.e_shop
    WHERE r.sr_paid_mode = 'Bank' AND r.sr_account = @account AND r.sr_net > 0

    UNION ALL
    SELECT m.me_date, 11, CAST(m.me_kind AS NVARCHAR(30)),
           CONCAT(CASE WHEN tp.mp_bank_account = @account THEN N'From ' + ISNULL(fp.mp_name, N'outside') ELSE N'To ' + ISNULL(tp.mp_name, N'outside') END,
                  ISNULL(N' - ' + NULLIF(m.me_remarks, N''), N'')),
           s.s_name, CONCAT(N'Money entry #', m.me_id),
           CASE WHEN fp.mp_bank_account = @account THEN m.me_amount ELSE 0 END,
           CASE WHEN tp.mp_bank_account = @account THEN m.me_amount ELSE 0 END, NULL, m.me_id
    FROM dbo.MoneyEntries m
    LEFT JOIN dbo.MoneyPots fp ON fp.mp_id = m.me_from_pot
    LEFT JOIN dbo.MoneyPots tp ON tp.mp_id = m.me_to_pot
    LEFT JOIN dbo.Shops s ON s.s_id = m.me_shop
    WHERE (fp.mp_bank_account = @account OR tp.mp_bank_account = @account)
      AND ISNULL(fp.mp_id, 0) <> ISNULL(tp.mp_id, -1)

    UNION ALL
    SELECT d.dc_date, 9, N'Balance check', N'Closing balance entered in Daily Cash',
           s.s_name, CONCAT(N'Daily Cash #', d.dc_id), 0, 0, b.dcb_closing_balance, d.dc_id
    FROM dbo.DailyCashBank b
    JOIN dbo.DailyCash d ON d.dc_id = b.dcb_daily_cash
    JOIN dbo.Shops s ON s.s_id = d.dc_shop
    WHERE b.dcb_account = @account AND b.dcb_closing_balance IS NOT NULL
  ) bm
  WHERE bm.mv_date >= ISNULL((SELECT TOP 1 mp_opening_date FROM dbo.MoneyPots WHERE mp_bank_account = @account), dbo.fn_moneyBookStart())
);
GO

-- ─── Purchase money: cash taken per pot ─────────────────────────────
-- The main pot (pa_pot, NULL = cash box) gives pa_cash_taken − the extras; each pa_extra_pots row {p, a} gives its own amount.
CREATE OR ALTER FUNCTION dbo.fn_purchaseTakes ()
RETURNS TABLE
AS
RETURN
(
    SELECT a.pa_id, a.pa_shop, a.pa_date, ISNULL(a.pa_pot, c.mp_id) AS pot,
           a.pa_cash_taken - ISNULL(x.extra, 0) AS amount, CAST(0 AS BIT) AS is_extra
    FROM dbo.PurchaseAdvances a
    LEFT JOIN dbo.MoneyPots c ON c.mp_shop = a.pa_shop AND c.mp_type = 'Cash'
    OUTER APPLY (SELECT SUM(j.a) AS extra
                 FROM OPENJSON(CASE WHEN ISJSON(a.pa_extra_pots) = 1 THEN a.pa_extra_pots END) WITH (p INT '$.p', a DECIMAL(14,2) '$.a') j
                 WHERE j.a > 0) x
    WHERE a.pa_cash_taken > 0
    UNION ALL
    SELECT a.pa_id, a.pa_shop, a.pa_date, j.p, j.a, CAST(1 AS BIT)
    FROM dbo.PurchaseAdvances a
    CROSS APPLY OPENJSON(CASE WHEN ISJSON(a.pa_extra_pots) = 1 THEN a.pa_extra_pots END) WITH (p INT '$.p', a DECIMAL(14,2) '$.a') j
    WHERE j.a > 0
);
GO

-- ─── Movements of one pot (from its opening date) ──────────────────
-- mv_in / mv_out are from the pot's point of view. For the Owner pot "in" = the shop owes the owner more.
-- mv_entry = MoneyEntries.me_id (editable rows); mv_source_type + mv_source identify other rows.
CREATE OR ALTER FUNCTION dbo.fn_moneyMovements (@pot INT)
RETURNS TABLE
AS
RETURN
(
    SELECT x.mv_date, x.mv_sort, x.mv_type, x.mv_description, x.mv_reference,
           x.mv_in, x.mv_out, x.mv_source_type, x.mv_source,
           CASE WHEN x.mv_source_type = 'Entry' THEN x.mv_source END AS mv_entry
    FROM dbo.MoneyPots p
    CROSS APPLY (
        -- Bank pots: the bank ledger (without balance checks)
        SELECT b.mv_date, b.mv_sort, b.mv_type, b.mv_description, b.mv_reference,
               b.mv_credit AS mv_in, b.mv_debit AS mv_out,
               CAST(CASE WHEN b.mv_sort = 11 THEN 'Entry' WHEN b.mv_sort = 5 THEN 'Expense'
                         WHEN b.mv_sort IN (6, 7) THEN 'Purchase' WHEN b.mv_sort = 8 THEN 'Salary' WHEN b.mv_sort = 12 THEN 'SupplierPayment'
                         ELSE 'DailyCash' END AS VARCHAR(20)) AS mv_source_type,
               b.mv_source
        FROM dbo.fn_bankMovements(p.mp_bank_account) b
        WHERE p.mp_type = 'Bank' AND b.mv_sort <> 9

        -- Cash box: Daily Cash
        UNION ALL
        SELECT d.dc_date, 1, N'Cash sales', N'Cash sales of the day', CONCAT(N'Daily Cash #', d.dc_id),
               d.dc_erp_cash, 0, 'DailyCash', d.dc_id
        FROM dbo.DailyCash d WHERE p.mp_type = 'Cash' AND d.dc_shop = p.mp_shop AND d.dc_erp_cash > 0
        UNION ALL
        SELECT d.dc_date, 2, N'Cash deposit', CONCAT(N'Deposited to ', ISNULL(b.ba_name, N'bank')), CONCAT(N'Daily Cash #', d.dc_id),
               0, d.dc_bank_deposit, 'DailyCash', d.dc_id
        FROM dbo.DailyCash d LEFT JOIN dbo.BankAccounts b ON b.ba_id = d.dc_deposit_account
        WHERE p.mp_type = 'Cash' AND d.dc_shop = p.mp_shop AND d.dc_bank_deposit > 0
        UNION ALL
        SELECT d.dc_date, 3, N'Savings', CONCAT(N'Savings to ', ISNULL(b.ba_name, N'savings box')), CONCAT(N'Daily Cash #', d.dc_id),
               0, d.dc_savings, 'DailyCash', d.dc_id
        FROM dbo.DailyCash d LEFT JOIN dbo.BankAccounts b ON b.ba_id = d.dc_savings_account
        WHERE p.mp_type = 'Cash' AND d.dc_shop = p.mp_shop AND d.dc_savings_source = 'Cash' AND d.dc_savings > 0
        UNION ALL
        SELECT d.dc_date, 9, CASE WHEN d.dc_cash_difference > 0 THEN N'Excess' ELSE N'Shortage' END,
               N'Counted cash at day close vs expected', CONCAT(N'Daily Cash #', d.dc_id),
               CASE WHEN d.dc_cash_difference > 0 THEN d.dc_cash_difference ELSE 0 END,
               CASE WHEN d.dc_cash_difference < 0 THEN -d.dc_cash_difference ELSE 0 END, 'DailyCash', d.dc_id
        FROM dbo.DailyCash d
        WHERE p.mp_type = 'Cash' AND d.dc_shop = p.mp_shop AND d.dc_status = 'Closed' AND ISNULL(d.dc_cash_difference, 0) <> 0

        -- Cash box: cash counted at day open vs the money book balance (recalcCashOpening)
        UNION ALL
        SELECT d.dc_date, 0, CASE WHEN d.dc_opening_difference > 0 THEN N'Opening excess' ELSE N'Opening shortage' END,
               N'Cash counted at day open vs money book', CONCAT(N'Daily Cash #', d.dc_id),
               CASE WHEN d.dc_opening_difference > 0 THEN d.dc_opening_difference ELSE 0 END,
               CASE WHEN d.dc_opening_difference < 0 THEN -d.dc_opening_difference ELSE 0 END, 'DailyCash', d.dc_id
        FROM dbo.DailyCash d
        WHERE p.mp_type = 'Cash' AND d.dc_shop = p.mp_shop AND ISNULL(d.dc_opening_difference, 0) <> 0

        -- Savings box: savings put aside without a bank account
        UNION ALL
        SELECT d.dc_date, 3, N'Savings', CASE WHEN d.dc_savings_source = 'Bank' THEN N'Savings from collection account'
                                             ELSE N'Savings from cash box' END,
               CONCAT(N'Daily Cash #', d.dc_id), d.dc_savings, 0, 'DailyCash', d.dc_id
        FROM dbo.DailyCash d
        WHERE p.mp_type = 'Savings' AND d.dc_shop = p.mp_shop AND d.dc_savings_account IS NULL AND d.dc_savings > 0

        -- Expenses: cash box (no pot) or the chosen pot (Owner: the owner paid -> owed more)
        UNION ALL
        SELECT e.ex_date, 5, N'Expense',
               CONCAT(ISNULL(c.md_name + N' - ', N''), e.ex_description, ISNULL(N' (' + NULLIF(e.ex_paid_to, N'') + N')', N'')),
               ISNULL(NULLIF(e.ex_reference, N''), CONCAT(N'Expense #', e.ex_id)),
               CASE WHEN p.mp_type = 'Owner' THEN e.ex_amount ELSE 0 END,
               CASE WHEN p.mp_type = 'Owner' THEN 0 ELSE e.ex_amount END, 'Expense', e.ex_id
        FROM dbo.Expenses e LEFT JOIN dbo.MasterData c ON c.md_id = e.ex_category
        WHERE e.ex_payment_mode = 'Cash'
          AND ((p.mp_type = 'Cash' AND e.ex_shop = p.mp_shop AND e.ex_pot IS NULL) OR e.ex_pot = p.mp_id)

        -- Purchase money: cash taken from pa_pot (NULL = cash box), the balance back to pa_return_pot (NULL = same pot).
        -- Owner's money: the owner paid (shop owes more) / was paid back.
        UNION ALL
        SELECT a.pa_date, 6, N'Purchase money',
               CONCAT(CASE WHEN t.is_extra = 1 THEN N'Extra taken for purchase' ELSE N'Taken for purchase' END,
                      ISNULL(N' - ' + NULLIF(a.pa_purpose, N''), N''), ISNULL(N' (' + NULLIF(a.pa_person, N'') + N')', N'')),
               CONCAT(N'Purchase Money #', a.pa_id),
               CASE WHEN p.mp_type = 'Owner' THEN t.amount ELSE 0 END,
               CASE WHEN p.mp_type = 'Owner' THEN 0 ELSE t.amount END, 'Purchase', a.pa_id
        FROM dbo.fn_purchaseTakes() t JOIN dbo.PurchaseAdvances a ON a.pa_id = t.pa_id
        WHERE t.pot = p.mp_id AND t.amount > 0 AND p.mp_type <> 'Bank'
        UNION ALL
        SELECT a.pa_settle_date, 7, N'Purchase return', CONCAT(N'Balance returned from purchase', ISNULL(N' - ' + NULLIF(a.pa_purpose, N''), N'')),
               CONCAT(N'Purchase Money #', a.pa_id),
               CASE WHEN p.mp_type = 'Owner' THEN 0 ELSE a.pa_cash_returned END,
               CASE WHEN p.mp_type = 'Owner' THEN a.pa_cash_returned ELSE 0 END, 'Purchase', a.pa_id
        FROM dbo.PurchaseAdvances a
        WHERE a.pa_shop = p.mp_shop AND a.pa_status = 'Settled' AND a.pa_cash_returned > 0 AND p.mp_type <> 'Bank'
          AND (ISNULL(a.pa_return_pot, a.pa_pot) = p.mp_id OR (ISNULL(a.pa_return_pot, a.pa_pot) IS NULL AND p.mp_type = 'Cash'))

        -- Cash box: supplier payments in cash
        UNION ALL
        SELECT y.spm_date, 12, N'Supplier payment', CONCAT(N'Paid to ', y.spm_supplier_name, ISNULL(N' - ' + NULLIF(y.spm_remarks, N''), N'')),
               ISNULL(NULLIF(y.spm_reference, N''), CONCAT(N'Supplier payment #', y.spm_id)), 0, y.spm_amount, 'SupplierPayment', y.spm_id
        FROM dbo.SupplierPayments y WHERE p.mp_type = 'Cash' AND y.spm_shop = p.mp_shop AND y.spm_payment_mode = 'Cash'

        -- Salary advances / salary paid in cash from sa_pot / sr_pot (NULL = cash box of the employee's home shop; Owner: owed more)
        UNION ALL
        SELECT a.sa_date, 8, N'Salary advance', CONCAT(N'Advance to ', e.e_name, ISNULL(N' - ' + NULLIF(a.sa_remarks, N''), N'')),
               CONCAT(N'Advance #', a.sa_id),
               CASE WHEN p.mp_type = 'Owner' THEN a.sa_amount ELSE 0 END,
               CASE WHEN p.mp_type = 'Owner' THEN 0 ELSE a.sa_amount END, 'Salary', a.sa_id
        FROM dbo.SalaryAdvances a JOIN dbo.Employees e ON e.e_id = a.sa_employee
        WHERE a.sa_payment_mode = 'Cash'
          AND (a.sa_pot = p.mp_id OR (a.sa_pot IS NULL AND p.mp_type = 'Cash' AND e.e_shop = p.mp_shop))
        UNION ALL
        SELECT r.sr_paid_date, 8, N'Salary', CONCAT(N'Salary ', FORMAT(r.sr_month, 'MMM yyyy'), N' - ', e.e_name),
               CONCAT(N'Salary #', r.sr_id),
               CASE WHEN p.mp_type = 'Owner' THEN r.sr_net ELSE 0 END,
               CASE WHEN p.mp_type = 'Owner' THEN 0 ELSE r.sr_net END, 'Salary', r.sr_id
        FROM dbo.SalaryReleases r JOIN dbo.Employees e ON e.e_id = r.sr_employee
        WHERE r.sr_paid_mode = 'Cash' AND r.sr_net > 0
          AND (r.sr_pot = p.mp_id OR (r.sr_pot IS NULL AND p.mp_type = 'Cash' AND e.e_shop = p.mp_shop))

        -- Money entries (bank pots get theirs through fn_bankMovements)
        UNION ALL
        SELECT m.me_date, 11, CAST(m.me_kind AS NVARCHAR(30)),
               CONCAT(CASE WHEN m.me_to_pot = p.mp_id THEN ISNULL(N'From ' + fp.mp_name, N'Received')
                           ELSE ISNULL(N'To ' + tp.mp_name, CASE WHEN p.mp_type = 'Owner' THEN N'Paid by owner' ELSE N'Paid out' END) END,
                      ISNULL(N' - ' + NULLIF(m.me_remarks, N''), N'')),
               CONCAT(N'Money entry #', m.me_id),
               CASE WHEN (m.me_to_pot = p.mp_id AND p.mp_type <> 'Owner') OR (m.me_from_pot = p.mp_id AND p.mp_type = 'Owner')
                    THEN m.me_amount ELSE 0 END,
               CASE WHEN (m.me_from_pot = p.mp_id AND p.mp_type <> 'Owner') OR (m.me_to_pot = p.mp_id AND p.mp_type = 'Owner')
                    THEN m.me_amount ELSE 0 END,
               'Entry', m.me_id
        FROM dbo.MoneyEntries m
        LEFT JOIN dbo.MoneyPots fp ON fp.mp_id = m.me_from_pot
        LEFT JOIN dbo.MoneyPots tp ON tp.mp_id = m.me_to_pot
        WHERE p.mp_type <> 'Bank' AND (m.me_from_pot = p.mp_id OR m.me_to_pot = p.mp_id)
    ) x
    WHERE p.mp_id = @pot AND x.mv_date >= p.mp_opening_date
);
GO

-- ─── Daily Cash helpers: other cash-box / bank movements of a shop on a day ───
-- Cash box: salary paid in cash (employees of the shop) and money entries in / out of the cash box.
CREATE OR ALTER FUNCTION dbo.fn_moneyOtherCash (@shop INT, @date DATE)
RETURNS DECIMAL(14,2)
AS
BEGIN
    IF @date IS NULL OR @date < dbo.fn_moneyBookStart() RETURN 0;
    DECLARE @pot INT = (SELECT mp_id FROM dbo.MoneyPots WHERE mp_shop = @shop AND mp_type = 'Cash');
    RETURN
        - ISNULL((SELECT SUM(a.sa_amount) FROM dbo.SalaryAdvances a JOIN dbo.Employees e ON e.e_id = a.sa_employee
                  WHERE a.sa_date = @date AND a.sa_payment_mode = 'Cash'
                    AND (a.sa_pot = @pot OR (a.sa_pot IS NULL AND e.e_shop = @shop))), 0)
        - ISNULL((SELECT SUM(r.sr_net) FROM dbo.SalaryReleases r JOIN dbo.Employees e ON e.e_id = r.sr_employee
                  WHERE r.sr_paid_date = @date AND r.sr_paid_mode = 'Cash' AND r.sr_net > 0
                    AND (r.sr_pot = @pot OR (r.sr_pot IS NULL AND e.e_shop = @shop))), 0)
        + ISNULL((SELECT SUM(me_amount) FROM dbo.MoneyEntries WHERE me_date = @date AND me_to_pot = @pot), 0)
        - ISNULL((SELECT SUM(me_amount) FROM dbo.MoneyEntries WHERE me_date = @date AND me_from_pot = @pot), 0);
END;
GO

-- Bank: salary paid from, and money entries in / out of, the accounts tracked that day
-- (@dc_id > 0: the accounts saved on the Daily Cash record; 0: the shop's active accounts).
CREATE OR ALTER FUNCTION dbo.fn_moneyOtherBank (@shop INT, @date DATE, @dc_id INT)
RETURNS DECIMAL(14,2)
AS
BEGIN
    IF @date IS NULL OR @date < dbo.fn_moneyBookStart() RETURN 0;
    DECLARE @acc TABLE (a INT PRIMARY KEY);
    IF ISNULL(@dc_id, 0) > 0
        INSERT INTO @acc SELECT DISTINCT dcb_account FROM dbo.DailyCashBank WHERE dcb_daily_cash = @dc_id;
    ELSE
        INSERT INTO @acc SELECT ba_id FROM dbo.BankAccounts WHERE ba_active_yn = 'Y' AND (ba_shop IS NULL OR ba_shop = @shop);
    RETURN
        - ISNULL((SELECT SUM(a.sa_amount) FROM dbo.SalaryAdvances a JOIN dbo.Employees e ON e.e_id = a.sa_employee
                  WHERE e.e_shop = @shop AND a.sa_date = @date AND a.sa_payment_mode = 'Bank' AND a.sa_account IN (SELECT a FROM @acc)), 0)
        - ISNULL((SELECT SUM(r.sr_net) FROM dbo.SalaryReleases r JOIN dbo.Employees e ON e.e_id = r.sr_employee
                  WHERE e.e_shop = @shop AND r.sr_paid_date = @date AND r.sr_paid_mode = 'Bank' AND r.sr_net > 0
                    AND r.sr_account IN (SELECT a FROM @acc)), 0)
        + ISNULL((SELECT SUM(m.me_amount) FROM dbo.MoneyEntries m JOIN dbo.MoneyPots p ON p.mp_id = m.me_to_pot
                  WHERE m.me_shop = @shop AND m.me_date = @date AND p.mp_bank_account IN (SELECT a FROM @acc)), 0)
        - ISNULL((SELECT SUM(m.me_amount) FROM dbo.MoneyEntries m JOIN dbo.MoneyPots p ON p.mp_id = m.me_from_pot
                  WHERE m.me_shop = @shop AND m.me_date = @date AND p.mp_bank_account IN (SELECT a FROM @acc)), 0);
END;
GO

-- ─── recalcDailyCash (money book version) ──────────────────────────
-- As in create_cash_management.sql, plus: cash expenses paid from another pot are left out,
-- and dc_other_cash / dc_other_bank (salary, transfers, owner's money) are added to the expected figures.
-- dc_purchase_cash / dc_purchase_bank also hold supplier payments (create_supplier_payments.sql) made that day.
-- ─── Opening difference: cash counted at day open − the money book cash box balance before that day ───
-- Posted to the cash box as Opening excess / shortage. Days are done in date order (each uses the ones before).
CREATE OR ALTER FUNCTION dbo.fn_cashBookBefore (@shop INT, @date DATE)
RETURNS DECIMAL(14,2)
AS
BEGIN
    DECLARE @pot INT, @open DECIMAL(14,2), @odate DATE;
    SELECT @pot = mp_id, @open = mp_opening_balance, @odate = mp_opening_date FROM dbo.MoneyPots WHERE mp_shop = @shop AND mp_type = 'Cash';
    IF @pot IS NULL OR @date IS NULL OR @date < @odate OR @date < dbo.fn_moneyBookStart() RETURN NULL;
    RETURN @open + ISNULL((SELECT SUM(mv_in - mv_out) FROM dbo.fn_moneyMovements(@pot) WHERE mv_date < @date), 0);
END;
GO

CREATE OR ALTER PROCEDURE dbo.recalcCashOpening
    @shop INT,
    @from DATE
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @id INT, @d DATE, @oc DECIMAL(14,2), @book DECIMAL(14,2);
    DECLARE c CURSOR LOCAL FAST_FORWARD FOR
        SELECT dc_id, dc_date, dc_opening_cash FROM dbo.DailyCash
        WHERE dc_shop = @shop AND dc_date >= ISNULL(@from, '19000101') ORDER BY dc_date;
    OPEN c; FETCH NEXT FROM c INTO @id, @d, @oc;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        SET @book = dbo.fn_cashBookBefore(@shop, @d);
        UPDATE dbo.DailyCash SET dc_opening_difference = @oc - @book
        WHERE dc_id = @id AND ISNULL(dc_opening_difference, -999999999.99) <> ISNULL(@oc - @book, -999999999.99);
        FETCH NEXT FROM c INTO @id, @d, @oc;
    END;
    CLOSE c; DEALLOCATE c;
END;
GO

-- ─── Purchase money: which pot the cash came from and which pot the balance went back to ───
-- @pot 0 / cash box = the cash box (stored NULL); @return_pot 0 = the same pot. Banks keep pa_bank_account / pa_return_account.
CREATE OR ALTER PROCEDURE dbo.setPurchaseAdvancePots
    @pa_id      INT,
    @pot        INT,
    @return_pot INT,
    @extra      NVARCHAR(MAX) = NULL   -- extra cash from other pots JSON [{p, a}] (part of the cash taken); NULL = keep, '[]' = none
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @shop INT, @date DATE, @settle DATE, @posted CHAR(1), @old_pot INT, @old_ret INT, @old_extra NVARCHAR(MAX), @taken DECIMAL(14,2);
    SELECT @shop = pa_shop, @date = pa_date, @settle = pa_settle_date, @posted = pa_posted_yn,
           @old_pot = pa_pot, @old_ret = pa_return_pot, @old_extra = pa_extra_pots, @taken = pa_cash_taken
    FROM dbo.PurchaseAdvances WHERE pa_id = @pa_id;
    IF @shop IS NULL
    BEGIN SELECT 0 AS id, 'Purchase money not found' AS message; RETURN; END;
    EXEC dbo.ensureMoneyPots;
    DECLARE @cash INT = (SELECT mp_id FROM dbo.MoneyPots WHERE mp_shop = @shop AND mp_type = 'Cash');
    SET @pot = NULLIF(NULLIF(@pot, 0), @cash);
    SET @return_pot = NULLIF(@return_pot, 0);
    IF @return_pot = ISNULL(@pot, @cash) SET @return_pot = NULL;
    IF EXISTS (SELECT 1 FROM (VALUES (@pot), (@return_pot)) v(x)
               WHERE v.x IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.MoneyPots
                     WHERE mp_id = v.x AND mp_shop = @shop AND mp_type <> 'Bank' AND mp_active_yn = 'Y'))
    BEGIN SELECT 0 AS id, 'Please choose a pot of this shop' AS message; RETURN; END;

    IF @extra IS NULL SET @extra = @old_extra;
    ELSE IF ISJSON(@extra) <> 1 OR NOT EXISTS (SELECT 1 FROM OPENJSON(@extra) WITH (a DECIMAL(14,2) '$.a') j WHERE j.a > 0) SET @extra = NULL;
    ELSE SET @extra = (SELECT j.p, SUM(j.a) AS a FROM OPENJSON(@extra) WITH (p INT '$.p', a DECIMAL(14,2) '$.a') j
                       WHERE j.a > 0 GROUP BY j.p FOR JSON PATH);
    IF EXISTS (SELECT 1 FROM OPENJSON(ISNULL(@extra, '[]')) WITH (p INT '$.p') j
               WHERE j.p = ISNULL(@pot, @cash) OR NOT EXISTS (SELECT 1 FROM dbo.MoneyPots
                     WHERE mp_id = j.p AND mp_shop = @shop AND mp_type <> 'Bank' AND mp_active_yn = 'Y'))
    BEGIN SELECT 0 AS id, 'Extra money: choose another pot of this shop than the main one' AS message; RETURN; END;
    IF ISNULL((SELECT SUM(j.a) FROM OPENJSON(ISNULL(@extra, '[]')) WITH (a DECIMAL(14,2) '$.a') j), 0) > ISNULL(@taken, 0)
    BEGIN SELECT 0 AS id, 'The extra money cannot be more than the cash taken' AS message; RETURN; END;

    IF ISNULL(@old_pot, 0) = ISNULL(@pot, 0) AND ISNULL(@old_ret, 0) = ISNULL(@return_pot, 0) AND ISNULL(@old_extra, N'') = ISNULL(@extra, N'')
    BEGIN SELECT @pa_id AS id, 'Saved' AS message; RETURN; END;
    IF @posted = 'Y'
    BEGIN SELECT 0 AS id, 'This purchase is posted: unmark it first' AS message; RETURN; END;

    UPDATE dbo.PurchaseAdvances SET pa_pot = @pot, pa_return_pot = @return_pot, pa_extra_pots = @extra WHERE pa_id = @pa_id;
    EXEC dbo.recalcDailyCashFor @shop, @date;
    IF @settle IS NOT NULL AND @settle <> @date EXEC dbo.recalcDailyCashFor @shop, @settle;
    SELECT @pa_id AS id, 'Saved' AS message;
END;
GO

-- ─── Purchase money: notes counted when the cash is taken and when the balance is put back ───
-- @take = notes out of the main pot (pa_pot, NULL = cash box), total = cash taken − extras; @ret = notes into the return pot
-- (pa_return_pot, else pa_pot, else cash box), total = pa_cash_returned. NULL = keep, '' / '[]' = none.
-- Kept notes whose total no longer matches the amount (amount changed by an older app) are cleared.
-- Notes in hand (getMoneyNotes) takes them off / adds them to the pot. Owner's money has no notes.
CREATE OR ALTER PROCEDURE dbo.setPurchaseAdvanceDenoms
    @pa_id INT,
    @take  NVARCHAR(MAX) = NULL,
    @ret   NVARCHAR(MAX) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @shop INT, @main DECIMAL(14,2), @returned DECIMAL(14,2), @settled BIT, @pot INT, @rpot INT,
            @old_take NVARCHAR(MAX), @old_ret NVARCHAR(MAX), @msg NVARCHAR(200) = NULL;
    SELECT @shop = a.pa_shop, @main = t.amount, @returned = a.pa_cash_returned, @settled = CASE WHEN a.pa_status = 'Settled' THEN 1 ELSE 0 END,
           @pot = ISNULL(a.pa_pot, c.mp_id), @rpot = COALESCE(a.pa_return_pot, a.pa_pot, c.mp_id),
           @old_take = a.pa_take_denoms, @old_ret = a.pa_return_denoms
    FROM dbo.PurchaseAdvances a
    LEFT JOIN dbo.MoneyPots c ON c.mp_shop = a.pa_shop AND c.mp_type = 'Cash'
    OUTER APPLY (SELECT SUM(x.amount) AS amount FROM dbo.fn_purchaseTakes() x WHERE x.pa_id = a.pa_id AND x.is_extra = 0) t
    WHERE a.pa_id = @pa_id;
    IF @shop IS NULL
    BEGIN SELECT 0 AS id, 'Purchase money not found' AS message; RETURN; END;

    DECLARE @cashPot BIT = CASE WHEN EXISTS (SELECT 1 FROM dbo.MoneyPots WHERE mp_id = @pot AND mp_type IN ('Cash', 'Change', 'Petty', 'Savings')) THEN 1 ELSE 0 END;
    DECLARE @cashRet BIT = CASE WHEN EXISTS (SELECT 1 FROM dbo.MoneyPots WHERE mp_id = @rpot AND mp_type IN ('Cash', 'Change', 'Petty', 'Savings')) THEN 1 ELSE 0 END;

    -- normalise: whole positive counts only, one row per note
    DECLARE @keepTake BIT = CASE WHEN @take IS NULL THEN 1 ELSE 0 END, @keepRet BIT = CASE WHEN @ret IS NULL THEN 1 ELSE 0 END;
    SET @take = ISNULL(@take, @old_take); SET @ret = ISNULL(@ret, @old_ret);
    SET @take = CASE WHEN ISJSON(@take) = 1 THEN (SELECT j.t, j.d, SUM(j.c) AS c FROM OPENJSON(@take) WITH (t CHAR(1) '$.t', d DECIMAL(10,2) '$.d', c INT '$.c') j
                                              WHERE j.c > 0 AND j.d > 0 AND j.t IN ('N', 'C') GROUP BY j.t, j.d FOR JSON PATH) END;
    SET @ret  = CASE WHEN ISJSON(@ret) = 1 THEN (SELECT j.t, j.d, SUM(j.c) AS c FROM OPENJSON(@ret) WITH (t CHAR(1) '$.t', d DECIMAL(10,2) '$.d', c INT '$.c') j
                                             WHERE j.c > 0 AND j.d > 0 AND j.t IN ('N', 'C') GROUP BY j.t, j.d FOR JSON PATH) END;
    DECLARE @takeTot DECIMAL(14,2) = (SELECT SUM(j.d * j.c) FROM OPENJSON(ISNULL(@take, '[]')) WITH (d DECIMAL(10,2) '$.d', c INT '$.c') j);
    DECLARE @retTot  DECIMAL(14,2) = (SELECT SUM(j.d * j.c) FROM OPENJSON(ISNULL(@ret, '[]')) WITH (d DECIMAL(10,2) '$.d', c INT '$.c') j);

    IF @take IS NOT NULL AND (@cashPot = 0 OR @takeTot <> ISNULL(@main, 0))
    BEGIN
        IF @keepTake = 0 SET @msg = CASE WHEN @cashPot = 0 THEN 'Notes taken: only for cash pots' ELSE CONCAT('Notes taken (', @takeTot, ') must add up to the cash taken from the pot (', ISNULL(@main, 0), ')') END;
        SET @take = NULL;
    END;
    IF @settled = 0 SET @ret = NULL;   -- not settled yet: nothing put back
    IF @ret IS NOT NULL AND (@cashRet = 0 OR @retTot <> ISNULL(@returned, 0))
    BEGIN
        IF @keepRet = 0 AND @msg IS NULL SET @msg = CASE WHEN @cashRet = 0 THEN 'Notes put back: only for cash pots' ELSE CONCAT('Notes put back (', @retTot, ') must add up to the cash returned (', ISNULL(@returned, 0), ')') END;
        SET @ret = NULL;
    END;
    IF @msg IS NOT NULL
    BEGIN SELECT 0 AS id, @msg AS message; RETURN; END;

    IF ISNULL(@old_take, N'') <> ISNULL(@take, N'') OR ISNULL(@old_ret, N'') <> ISNULL(@ret, N'')
        UPDATE dbo.PurchaseAdvances SET pa_take_denoms = @take, pa_return_denoms = @ret WHERE pa_id = @pa_id;
    SELECT @pa_id AS id, 'Saved' AS message;
END;
GO

CREATE OR ALTER PROCEDURE dbo.recalcDailyCash
    @dc_id INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @shop INT, @date DATE;
    SELECT @shop = dc_shop, @date = dc_date FROM dbo.DailyCash WHERE dc_id = @dc_id;
    IF @shop IS NULL RETURN;

    DECLARE @cash_exp DECIMAL(14,2) = ISNULL((SELECT SUM(ex_amount) FROM dbo.Expenses
        WHERE ex_shop = @shop AND ex_date = @date AND ex_payment_mode = 'Cash' AND ex_pot IS NULL), 0);
    DECLARE @bank_exp DECIMAL(14,2) = ISNULL((SELECT SUM(e.ex_amount) FROM dbo.Expenses e
        JOIN dbo.DailyCashBank b ON b.dcb_daily_cash = @dc_id AND b.dcb_account = e.ex_account
        WHERE e.ex_shop = @shop AND e.ex_date = @date AND e.ex_payment_mode = 'Bank'), 0);

    DECLARE @pur_cash DECIMAL(14,2) =
        ISNULL((SELECT SUM(t.amount) FROM dbo.fn_purchaseTakes() t JOIN dbo.MoneyPots c ON c.mp_id = t.pot AND c.mp_type = 'Cash' WHERE t.pa_shop = @shop AND t.pa_date = @date), 0)
      - ISNULL((SELECT SUM(pa_cash_returned) FROM dbo.PurchaseAdvances
                WHERE pa_shop = @shop AND pa_settle_date = @date AND pa_status = 'Settled'
                  AND (ISNULL(pa_return_pot, pa_pot) IS NULL
                       OR ISNULL(pa_return_pot, pa_pot) = (SELECT mp_id FROM dbo.MoneyPots WHERE mp_shop = @shop AND mp_type = 'Cash'))), 0)
      + ISNULL((SELECT SUM(spm_amount) FROM dbo.SupplierPayments
                WHERE spm_shop = @shop AND spm_date = @date AND spm_payment_mode = 'Cash'), 0);
    DECLARE @pur_bank DECIMAL(14,2) =
        ISNULL((SELECT SUM(p.pa_bank_taken) FROM dbo.PurchaseAdvances p
                JOIN dbo.DailyCashBank b ON b.dcb_daily_cash = @dc_id AND b.dcb_account = p.pa_bank_account
                WHERE p.pa_shop = @shop AND p.pa_date = @date), 0)
      - ISNULL((SELECT SUM(p.pa_bank_returned) FROM dbo.PurchaseAdvances p
                JOIN dbo.DailyCashBank b ON b.dcb_daily_cash = @dc_id AND b.dcb_account = p.pa_return_account
                WHERE p.pa_shop = @shop AND p.pa_settle_date = @date AND p.pa_status = 'Settled'), 0)
      + ISNULL((SELECT SUM(y.spm_amount) FROM dbo.SupplierPayments y
                JOIN dbo.DailyCashBank b ON b.dcb_daily_cash = @dc_id AND b.dcb_account = y.spm_account
                WHERE y.spm_shop = @shop AND y.spm_date = @date AND y.spm_payment_mode = 'Bank'), 0);

    DECLARE @other_cash DECIMAL(14,2) = dbo.fn_moneyOtherCash(@shop, @date);
    DECLARE @other_bank DECIMAL(14,2) = dbo.fn_moneyOtherBank(@shop, @date, @dc_id);

    UPDATE d
    SET dc_expenses      = @cash_exp,
        dc_bank_expenses = @bank_exp,
        dc_purchase_cash = @pur_cash,
        dc_purchase_bank = @pur_bank,
        dc_other_cash    = @other_cash,
        dc_other_bank    = @other_bank,
        dc_bank_opening  = ISNULL(bk.opening, 0),
        dc_bank_closing  = bk.closing,
        dc_expected_cash = d.dc_opening_cash + d.dc_erp_cash - @cash_exp - d.dc_bank_deposit - @pur_cash + @other_cash
                         - CASE WHEN d.dc_savings_source = 'Cash' THEN d.dc_savings ELSE 0 END,
        dc_expected_bank = ISNULL(bk.opening, 0) + d.dc_erp_bank + d.dc_bank_deposit - @bank_exp - @pur_bank + @other_bank
                         - CASE WHEN d.dc_savings_source = 'Bank' THEN d.dc_savings ELSE 0 END
                         + CASE WHEN EXISTS (SELECT 1 FROM dbo.DailyCashBank x
                                             WHERE x.dcb_daily_cash = d.dc_id AND x.dcb_account = d.dc_savings_account)
                                THEN d.dc_savings ELSE 0 END
    FROM dbo.DailyCash d
    OUTER APPLY (SELECT SUM(dcb_opening_balance) AS opening,
                        CASE WHEN COUNT(*) > 0 AND COUNT(dcb_closing_balance) = COUNT(*)
                             THEN SUM(dcb_closing_balance) END AS closing
                 FROM dbo.DailyCashBank WHERE dcb_daily_cash = d.dc_id) bk
    WHERE d.dc_id = @dc_id;

    UPDATE dbo.DailyCash
    SET dc_cash_difference = dc_closing_cash - dc_expected_cash,
        dc_bank_difference = dc_bank_closing - dc_expected_bank
    WHERE dc_id = @dc_id;

    EXEC dbo.recalcCashOpening @shop, @date;
END;
GO

-- Money book version: a day without Daily Cash still moves the cash box, so later days' opening differences follow.
CREATE OR ALTER PROCEDURE dbo.recalcDailyCashFor
    @shop INT,
    @date DATE
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @dc INT = (SELECT dc_id FROM dbo.DailyCash WHERE dc_shop = @shop AND dc_date = @date);
    IF @dc IS NOT NULL EXEC dbo.recalcDailyCash @dc;
    ELSE EXEC dbo.recalcCashOpening @shop, @date;
END;
GO

-- A deleted Daily Cash day changes the cash box balance of the days after it.
CREATE OR ALTER TRIGGER dbo.trg_DailyCash_Opening ON dbo.DailyCash
AFTER DELETE
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @shop INT, @date DATE;
    DECLARE c CURSOR LOCAL FAST_FORWARD FOR SELECT dc_shop, MIN(dc_date) FROM deleted GROUP BY dc_shop;
    OPEN c; FETCH NEXT FROM c INTO @shop, @date;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        EXEC dbo.recalcCashOpening @shop, @date;
        FETCH NEXT FROM c INTO @shop, @date;
    END;
    CLOSE c; DEALLOCATE c;
END;
GO

-- ─── getDailyCash (money book version: new-day figures include other movements) ───
CREATE OR ALTER PROCEDURE dbo.getDailyCash
    @id   INT,
    @shop INT  = 0,
    @date DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @target DECIMAL(14,2) =
        ISNULL(TRY_CAST((SELECT TOP 1 cn_value FROM dbo.Constants WHERE cn_key = 'DAILY_SAVINGS_TARGET') AS DECIMAL(14,2)), 0);

    IF ISNULL(@id, 0) = 0 AND @shop > 0 AND @date IS NOT NULL
        SELECT @id = dc_id FROM dbo.DailyCash WHERE dc_shop = @shop AND dc_date = @date;

    IF ISNULL(@id, 0) > 0
    BEGIN
        SELECT d.*,
               s.s_name   AS dc_shop_name,
               ca.ba_name AS dc_collection_account_name,
               da.ba_name AS dc_deposit_account_name,
               sa.ba_name AS dc_savings_account_name,
               @target    AS dc_savings_target,
               u.u_name   AS dc_cre_by_name,
               cu.u_name  AS dc_closed_by_name
        FROM dbo.DailyCash d
        JOIN dbo.Shops s              ON s.s_id   = d.dc_shop
        LEFT JOIN dbo.BankAccounts ca ON ca.ba_id = d.dc_collection_account
        LEFT JOIN dbo.BankAccounts da ON da.ba_id = d.dc_deposit_account
        LEFT JOIN dbo.BankAccounts sa ON sa.ba_id = d.dc_savings_account
        LEFT JOIN dbo.Users u         ON u.u_id   = d.dc_cre_by
        LEFT JOIN dbo.Users cu        ON cu.u_id  = d.dc_closed_by
        WHERE d.dc_id = @id;
        RETURN;
    END;

    SET @date = ISNULL(@date, CAST(dbo.GetGulfTime() AS DATE));

    DECLARE @prev_denoms NVARCHAR(MAX), @prev_cash DECIMAL(14,2);
    SELECT TOP 1 @prev_denoms = ISNULL(dc_closing_denoms, dc_opening_denoms),
                 @prev_cash   = ISNULL(dc_closing_cash, dc_opening_cash)
    FROM dbo.DailyCash
    WHERE dc_shop = @shop AND dc_date < @date
    ORDER BY dc_date DESC;

    -- The shop's daily collection account (Shops.s_collection_account), else the first current account.
    DECLARE @collection INT =
        (SELECT TOP 1 ba_id FROM dbo.BankAccounts
         WHERE ba_active_yn = 'Y' AND (ba_shop IS NULL OR ba_shop = @shop)
         ORDER BY CASE WHEN ba_id = (SELECT s_collection_account FROM dbo.Shops WHERE s_id = @shop) THEN 0 ELSE 1 END,
                  CASE WHEN ba_type = 'Current' THEN 0 ELSE 1 END, CASE WHEN ba_shop = @shop THEN 0 ELSE 1 END, ba_id);

    DECLARE @cash_exp DECIMAL(14,2) = ISNULL((SELECT SUM(ex_amount) FROM dbo.Expenses
        WHERE ex_shop = @shop AND ex_date = @date AND ex_payment_mode = 'Cash' AND ex_pot IS NULL), 0);
    DECLARE @bank_exp DECIMAL(14,2) = ISNULL((SELECT SUM(e.ex_amount) FROM dbo.Expenses e
        JOIN dbo.BankAccounts b ON b.ba_id = e.ex_account AND b.ba_active_yn = 'Y' AND (b.ba_shop IS NULL OR b.ba_shop = @shop)
        WHERE e.ex_shop = @shop AND e.ex_date = @date AND e.ex_payment_mode = 'Bank'), 0);

    DECLARE @pur_cash DECIMAL(14,2) =
        ISNULL((SELECT SUM(t.amount) FROM dbo.fn_purchaseTakes() t JOIN dbo.MoneyPots c ON c.mp_id = t.pot AND c.mp_type = 'Cash' WHERE t.pa_shop = @shop AND t.pa_date = @date), 0)
      - ISNULL((SELECT SUM(pa_cash_returned) FROM dbo.PurchaseAdvances
                WHERE pa_shop = @shop AND pa_settle_date = @date AND pa_status = 'Settled'
                  AND (ISNULL(pa_return_pot, pa_pot) IS NULL
                       OR ISNULL(pa_return_pot, pa_pot) = (SELECT mp_id FROM dbo.MoneyPots WHERE mp_shop = @shop AND mp_type = 'Cash'))), 0)
      + ISNULL((SELECT SUM(spm_amount) FROM dbo.SupplierPayments
                WHERE spm_shop = @shop AND spm_date = @date AND spm_payment_mode = 'Cash'), 0);
    DECLARE @pur_bank DECIMAL(14,2) =
        ISNULL((SELECT SUM(p.pa_bank_taken) FROM dbo.PurchaseAdvances p
                JOIN dbo.BankAccounts b ON b.ba_id = p.pa_bank_account AND b.ba_active_yn = 'Y' AND (b.ba_shop IS NULL OR b.ba_shop = @shop)
                WHERE p.pa_shop = @shop AND p.pa_date = @date), 0)
      - ISNULL((SELECT SUM(p.pa_bank_returned) FROM dbo.PurchaseAdvances p
                JOIN dbo.BankAccounts b ON b.ba_id = p.pa_return_account AND b.ba_active_yn = 'Y' AND (b.ba_shop IS NULL OR b.ba_shop = @shop)
                WHERE p.pa_shop = @shop AND p.pa_settle_date = @date AND p.pa_status = 'Settled'), 0)
      + ISNULL((SELECT SUM(y.spm_amount) FROM dbo.SupplierPayments y
                JOIN dbo.BankAccounts b ON b.ba_id = y.spm_account AND b.ba_active_yn = 'Y' AND (b.ba_shop IS NULL OR b.ba_shop = @shop)
                WHERE y.spm_shop = @shop AND y.spm_date = @date AND y.spm_payment_mode = 'Bank'), 0);

    SELECT 0 AS dc_id, ISNULL(@shop, 0) AS dc_shop, @date AS dc_date, 'Open' AS dc_status,
           @prev_denoms AS dc_opening_denoms, ISNULL(@prev_cash, 0) AS dc_opening_cash,
           CAST(NULL AS NVARCHAR(MAX)) AS dc_closing_denoms, CAST(NULL AS DECIMAL(14,2)) AS dc_closing_cash,
           CAST(0 AS DECIMAL(14,2)) AS dc_erp_cash, CAST(0 AS DECIMAL(14,2)) AS dc_erp_bank,
           @collection AS dc_collection_account,
           @cash_exp AS dc_expenses, @bank_exp AS dc_bank_expenses,
           @pur_cash AS dc_purchase_cash, @pur_bank AS dc_purchase_bank,
           dbo.fn_moneyOtherCash(@shop, @date) AS dc_other_cash,
           dbo.fn_moneyOtherBank(@shop, @date, 0) AS dc_other_bank,
           CAST(0 AS DECIMAL(14,2)) AS dc_bank_deposit, CAST(NULL AS INT) AS dc_deposit_account,
           @target AS dc_savings, 'Cash' AS dc_savings_source, CAST(NULL AS INT) AS dc_savings_account,
           CAST(0 AS DECIMAL(14,2)) AS dc_bank_opening, CAST(NULL AS DECIMAL(14,2)) AS dc_bank_closing,
           CAST(NULL AS DECIMAL(14,2)) AS dc_expected_cash, CAST(NULL AS DECIMAL(14,2)) AS dc_cash_difference,
           CAST(NULL AS DECIMAL(14,2)) AS dc_expected_bank, CAST(NULL AS DECIMAL(14,2)) AS dc_bank_difference,
           CAST(NULL AS NVARCHAR(500)) AS dc_remarks,
           CAST(NULL AS INT) AS dc_cre_by, dbo.GetGulfTime() AS dc_cre_date,
           CAST(NULL AS INT) AS dc_upd_by, CAST(NULL AS DATETIME) AS dc_upd_date,
           CAST(NULL AS INT) AS dc_closed_by, CAST(NULL AS DATETIME) AS dc_closed_date,
           (SELECT s_name FROM dbo.Shops WHERE s_id = @shop) AS dc_shop_name,
           (SELECT ba_name FROM dbo.BankAccounts WHERE ba_id = @collection) AS dc_collection_account_name,
           CAST(NULL AS NVARCHAR(100)) AS dc_deposit_account_name,
           CAST(NULL AS NVARCHAR(100)) AS dc_savings_account_name,
           @target AS dc_savings_target,
           ISNULL(@prev_cash, 0) - dbo.fn_cashBookBefore(@shop, @date) AS dc_opening_difference,
           CAST(NULL AS NVARCHAR(MAX)) AS dc_savings_denoms, CAST(NULL AS NVARCHAR(MAX)) AS dc_deposit_denoms,
           CAST(NULL AS NVARCHAR(200)) AS dc_cre_by_name,
           CAST(NULL AS NVARCHAR(200)) AS dc_closed_by_name;
END;
GO

-- ─── Salary advances / payments: keep Daily Cash in step ───────────
CREATE OR ALTER TRIGGER dbo.trg_SalaryAdvances_DailyCash ON dbo.SalaryAdvances
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @start DATE = dbo.fn_moneyBookStart();
    DECLARE @k TABLE (shop INT, d DATE);
    INSERT INTO @k
    SELECT DISTINCT ISNULL(p.mp_shop, e.e_shop), x.sa_date
    FROM (SELECT sa_employee, sa_date, sa_pot FROM inserted UNION SELECT sa_employee, sa_date, sa_pot FROM deleted) x
    JOIN dbo.Employees e ON e.e_id = x.sa_employee
    LEFT JOIN dbo.MoneyPots p ON p.mp_id = x.sa_pot
    WHERE ISNULL(p.mp_shop, e.e_shop) IS NOT NULL AND x.sa_date >= @start;
    DECLARE @shop INT, @d DATE;
    DECLARE c CURSOR LOCAL FAST_FORWARD FOR SELECT shop, d FROM @k;
    OPEN c; FETCH NEXT FROM c INTO @shop, @d;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        EXEC dbo.recalcDailyCashFor @shop, @d;
        FETCH NEXT FROM c INTO @shop, @d;
    END;
    CLOSE c; DEALLOCATE c;
END;
GO

CREATE OR ALTER TRIGGER dbo.trg_SalaryReleases_DailyCash ON dbo.SalaryReleases
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @start DATE = dbo.fn_moneyBookStart();
    DECLARE @k TABLE (shop INT, d DATE);
    INSERT INTO @k
    SELECT DISTINCT ISNULL(p.mp_shop, e.e_shop), x.sr_paid_date
    FROM (SELECT sr_employee, sr_paid_date, sr_pot FROM inserted UNION SELECT sr_employee, sr_paid_date, sr_pot FROM deleted) x
    JOIN dbo.Employees e ON e.e_id = x.sr_employee
    LEFT JOIN dbo.MoneyPots p ON p.mp_id = x.sr_pot
    WHERE ISNULL(p.mp_shop, e.e_shop) IS NOT NULL AND x.sr_paid_date >= @start;
    DECLARE @shop INT, @d DATE;
    DECLARE c CURSOR LOCAL FAST_FORWARD FOR SELECT shop, d FROM @k;
    OPEN c; FETCH NEXT FROM c INTO @shop, @d;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        EXEC dbo.recalcDailyCashFor @shop, @d;
        FETCH NEXT FROM c INTO @shop, @d;
    END;
    CLOSE c; DEALLOCATE c;
END;
GO

-- ─── Pots ─────────────────────────────────────────────────────────
-- Pots of a shop (plus shared bank accounts); @shop = 0: all pots. mp_balance = opening + all movements
-- (Owner: amount owed to the owner).
CREATE OR ALTER PROCEDURE dbo.getMoneyPots
    @shop       INT = 0,
    @active_only CHAR(1) = 'Y'
AS
BEGIN
    SET NOCOUNT ON;
    EXEC dbo.ensureMoneyPots;
    SELECT p.*, ISNULL(s.s_name, N'All shops') AS mp_shop_name, dbo.fn_potLedger(p.mp_id) AS mp_ledger_name, b.ba_bank_name AS mp_bank_name, b.ba_account_no AS mp_account_no,
           p.mp_opening_balance + ISNULL(m.net, 0) AS mp_balance,
           m.last_date AS mp_last_date
    FROM dbo.MoneyPots p
    LEFT JOIN dbo.Shops s ON s.s_id = p.mp_shop
    LEFT JOIN dbo.BankAccounts b ON b.ba_id = p.mp_bank_account
    OUTER APPLY (SELECT SUM(x.mv_in - x.mv_out) AS net, MAX(x.mv_date) AS last_date FROM dbo.fn_moneyMovements(p.mp_id) x) m
    WHERE (@shop = 0 OR p.mp_shop IN (@shop, 0))
      AND (ISNULL(@active_only, 'Y') <> 'Y' OR (p.mp_active_yn = 'Y' AND ISNULL(b.ba_active_yn, 'Y') = 'Y'))
    ORDER BY p.mp_shop, p.mp_sort, p.mp_name;
END;
GO

CREATE OR ALTER PROCEDURE dbo.saveMoneyPot
    @mp_id              INT,
    @mp_name            NVARCHAR(100),
    @mp_opening_balance DECIMAL(14,2),
    @mp_opening_date    DATE,
    @mp_active_yn       CHAR(1),
    @mp_ledger          NVARCHAR(200),
    @user               INT,
    @mp_opening_denoms  NVARCHAR(MAX) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @type VARCHAR(10) = (SELECT mp_type FROM dbo.MoneyPots WHERE mp_id = @mp_id);
    IF @type IS NULL
    BEGIN SELECT 0 AS id, 'Pot not found' AS message; RETURN; END;
    IF @mp_opening_date IS NULL
    BEGIN SELECT 0 AS id, 'Please enter the opening date' AS message; RETURN; END;
    IF @type <> 'Bank' AND NULLIF(LTRIM(RTRIM(@mp_name)), N'') IS NULL
    BEGIN SELECT 0 AS id, 'Please enter the pot name' AS message; RETURN; END;
    IF @type = 'Cash' AND ISNULL(@mp_active_yn, 'Y') <> 'Y'
    BEGIN SELECT 0 AS id, 'The cash box cannot be switched off' AS message; RETURN; END;

    -- Notes counted (cash pots only): the opening balance is their total.
    IF @type IN ('Bank', 'Owner') OR ISJSON(@mp_opening_denoms) <> 1 SET @mp_opening_denoms = NULL;
    IF @mp_opening_denoms IS NOT NULL
    BEGIN
        IF EXISTS (SELECT 1 FROM OPENJSON(@mp_opening_denoms) WITH (d DECIMAL(10,2) '$.d', c INT '$.c') j WHERE j.c < 0 OR j.d <= 0)
        BEGIN SELECT 0 AS id, 'Note counts cannot be negative' AS message; RETURN; END;
        IF NOT EXISTS (SELECT 1 FROM OPENJSON(@mp_opening_denoms) WITH (c INT '$.c') j WHERE j.c > 0)
            SET @mp_opening_denoms = NULL;
        ELSE
            SET @mp_opening_balance = (SELECT SUM(j.d * j.c) FROM OPENJSON(@mp_opening_denoms) WITH (d DECIMAL(10,2) '$.d', c INT '$.c') j);
    END;

    DECLARE @old_date DATE, @shop INT;
    SELECT @old_date = mp_opening_date, @shop = mp_shop FROM dbo.MoneyPots WHERE mp_id = @mp_id;

    UPDATE dbo.MoneyPots
    SET mp_name            = CASE WHEN @type = 'Bank' THEN mp_name ELSE LTRIM(RTRIM(@mp_name)) END,
        mp_opening_balance = ISNULL(@mp_opening_balance, 0),
        mp_opening_denoms  = @mp_opening_denoms,
        mp_opening_date    = @mp_opening_date,
        mp_active_yn       = CASE WHEN ISNULL(@mp_active_yn, 'Y') = 'N' THEN 'N' ELSE 'Y' END,
        mp_ledger          = NULLIF(LTRIM(RTRIM(@mp_ledger)), N''),
        mp_upd_by          = @user,
        mp_upd_date        = dbo.GetGulfTime()
    WHERE mp_id = @mp_id;
    -- The cash box opening moves every day's opening difference.
    IF @type = 'Cash' EXEC dbo.recalcCashOpening @shop, NULL;
    -- A bank pot's opening is the bank account's opening balance (Bank Accounts, Bank Ledger, Daily Cash).
    IF @type = 'Bank'
        UPDATE b SET ba_opening_balance = p.mp_opening_balance
        FROM dbo.BankAccounts b JOIN dbo.MoneyPots p ON p.mp_bank_account = b.ba_id
        WHERE p.mp_id = @mp_id AND b.ba_opening_balance <> p.mp_opening_balance;
    SELECT @mp_id AS id, 'Pot saved' AS message;
END;
GO

-- ─── Money book: pots with period totals + movements with running balance ───
-- @pot = 0: movements of every pot shown. Result 1 = pots, result 2 = movements.
CREATE OR ALTER PROCEDURE dbo.getMoneyBook
    @shop      INT,
    @pot       INT  = 0,
    @from_date DATE = NULL,
    @to_date   DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    EXEC dbo.ensureMoneyPots;
    DECLARE @today DATE = CAST(dbo.GetGulfTime() AS DATE);
    SET @to_date   = ISNULL(@to_date, @today);
    SET @from_date = ISNULL(@from_date, DATEFROMPARTS(YEAR(@to_date), MONTH(@to_date), 1));
    SET @pot = ISNULL(@pot, 0);

    DECLARE @pots TABLE (mp_id INT PRIMARY KEY);
    INSERT INTO @pots
    SELECT p.mp_id FROM dbo.MoneyPots p LEFT JOIN dbo.BankAccounts b ON b.ba_id = p.mp_bank_account
    WHERE (ISNULL(@shop, 0) = 0 OR p.mp_shop IN (@shop, 0))
      AND p.mp_active_yn = 'Y' AND ISNULL(b.ba_active_yn, 'Y') = 'Y';

    DECLARE @mv TABLE (mp_id INT, mv_date DATE, mv_sort INT, mv_type NVARCHAR(30), mv_description NVARCHAR(600),
                       mv_reference NVARCHAR(100), mv_in DECIMAL(14,2), mv_out DECIMAL(14,2),
                       mv_source_type VARCHAR(20), mv_source INT, mv_entry INT);
    INSERT INTO @mv
    SELECT k.mp_id, m.mv_date, m.mv_sort, m.mv_type, m.mv_description, m.mv_reference, m.mv_in, m.mv_out,
           m.mv_source_type, m.mv_source, m.mv_entry
    FROM @pots k CROSS APPLY dbo.fn_moneyMovements(k.mp_id) m
    WHERE m.mv_date <= @to_date;

    SELECT p.mp_id, p.mp_shop, ISNULL(s.s_name, N'All shops') AS mp_shop_name, p.mp_type, p.mp_name, p.mp_bank_account,
           p.mp_opening_balance, p.mp_opening_date, p.mp_sort,
           p.mp_opening_balance + ISNULL(t.bf, 0) AS mp_bf,
           ISNULL(t.inn, 0) AS mp_in, ISNULL(t.outt, 0) AS mp_out,
           p.mp_opening_balance + ISNULL(t.bf, 0) + ISNULL(t.inn, 0) - ISNULL(t.outt, 0) AS mp_balance
    FROM @pots k
    JOIN dbo.MoneyPots p ON p.mp_id = k.mp_id
    LEFT JOIN dbo.Shops s ON s.s_id = p.mp_shop
    OUTER APPLY (SELECT SUM(CASE WHEN v.mv_date < @from_date THEN v.mv_in - v.mv_out ELSE 0 END) AS bf,
                        SUM(CASE WHEN v.mv_date >= @from_date THEN v.mv_in ELSE 0 END) AS inn,
                        SUM(CASE WHEN v.mv_date >= @from_date THEN v.mv_out ELSE 0 END) AS outt
                 FROM @mv v WHERE v.mp_id = k.mp_id) t
    ORDER BY p.mp_shop, p.mp_sort, p.mp_name;

    SELECT v.mp_id, p.mp_name, p.mp_type, v.mv_date, v.mv_sort, v.mv_type, v.mv_description, v.mv_reference,
           v.mv_in, v.mv_out, v.mv_source_type, v.mv_source, v.mv_entry,
           p.mp_opening_balance
             + ISNULL((SELECT SUM(b.mv_in - b.mv_out) FROM @mv b WHERE b.mp_id = v.mp_id AND b.mv_date < @from_date), 0)
             + SUM(v.mv_in - v.mv_out) OVER (PARTITION BY v.mp_id ORDER BY v.mv_date, v.mv_sort, v.mv_source
                                             ROWS UNBOUNDED PRECEDING) AS mv_balance
    FROM @mv v JOIN dbo.MoneyPots p ON p.mp_id = v.mp_id
    WHERE v.mv_date >= @from_date AND (@pot = 0 OR v.mp_id = @pot)
    ORDER BY v.mv_date, v.mv_sort, v.mv_source, p.mp_sort;
END;
GO

-- ─── Money entries ────────────────────────────────────────────────
CREATE OR ALTER PROCEDURE dbo.getMoneyEntry
    @id INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT m.*, fp.mp_name AS me_from_pot_name, tp.mp_name AS me_to_pot_name, s.s_name AS me_shop_name
    FROM dbo.MoneyEntries m
    LEFT JOIN dbo.MoneyPots fp ON fp.mp_id = m.me_from_pot
    LEFT JOIN dbo.MoneyPots tp ON tp.mp_id = m.me_to_pot
    LEFT JOIN dbo.Shops s ON s.s_id = m.me_shop
    WHERE m.me_id = @id;
END;
GO

-- Kinds: Transfer (from + to), Money in / Excess (to), Money out / Shortage (from),
--        Own money in (owner -> to pot), Own money spent (owner paid, no pot), Repay owner (from pot -> owner).
CREATE OR ALTER PROCEDURE dbo.createOrUpdateMoneyEntry
    @me_id       INT,
    @me_shop     INT,
    @me_date     DATE,
    @me_kind     VARCHAR(20),
    @me_from_pot INT,
    @me_to_pot   INT,
    @me_amount   DECIMAL(14,2),
    @me_remarks  NVARCHAR(500),
    @user        INT,
    @me_denoms   NVARCHAR(MAX) = NULL,
    @me_to_denoms NVARCHAR(MAX) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET @me_id = ISNULL(@me_id, 0);
    SET @me_from_pot = NULLIF(@me_from_pot, 0);
    SET @me_to_pot = NULLIF(@me_to_pot, 0);
    DECLARE @start DATE = dbo.fn_moneyBookStart();
    EXEC dbo.ensureMoneyPots;
    DECLARE @owner INT = (SELECT mp_id FROM dbo.MoneyPots WHERE mp_shop = @me_shop AND mp_type = 'Owner');

    IF NOT EXISTS (SELECT 1 FROM dbo.Shops WHERE s_id = @me_shop)
    BEGIN SELECT 0 AS id, 'Please select a shop' AS message; RETURN; END;
    IF @me_date IS NULL
    BEGIN SELECT 0 AS id, 'Please enter the date' AS message; RETURN; END;
    IF @me_date < @start
    BEGIN SELECT 0 AS id, 'The money book starts on ' + FORMAT(@start, 'dd MMM yyyy') AS message; RETURN; END;
    IF @me_date > CAST(dbo.GetGulfTime() AS DATE)
    BEGIN SELECT 0 AS id, 'The date cannot be in the future' AS message; RETURN; END;
    -- Notes counted: the amount is their total.
    IF ISJSON(@me_denoms) <> 1 SET @me_denoms = NULL;
    IF @me_denoms IS NOT NULL
    BEGIN
        IF EXISTS (SELECT 1 FROM OPENJSON(@me_denoms) WITH (d DECIMAL(10,2) '$.d', c INT '$.c') j WHERE j.c < 0 OR j.d <= 0)
        BEGIN SELECT 0 AS id, 'Note counts cannot be negative' AS message; RETURN; END;
        IF NOT EXISTS (SELECT 1 FROM OPENJSON(@me_denoms) WITH (c INT '$.c') j WHERE j.c > 0)
            SET @me_denoms = NULL;
        ELSE
            SET @me_amount = (SELECT SUM(j.d * j.c) FROM OPENJSON(@me_denoms) WITH (d DECIMAL(10,2) '$.d', c INT '$.c') j);
    END;
    IF ISNULL(@me_amount, 0) <= 0
    BEGIN SELECT 0 AS id, 'Please enter an amount greater than zero' AS message; RETURN; END;

    -- Transfer that changes notes (e.g. one 500 out, five 100 in): the notes put in must add up to the amount.
    IF @me_kind <> 'Transfer' OR @me_denoms IS NULL OR ISJSON(@me_to_denoms) <> 1 SET @me_to_denoms = NULL;
    IF @me_to_denoms IS NOT NULL
    BEGIN
        IF EXISTS (SELECT 1 FROM OPENJSON(@me_to_denoms) WITH (d DECIMAL(10,2) '$.d', c INT '$.c') j WHERE j.c < 0 OR j.d <= 0)
        BEGIN SELECT 0 AS id, 'Note counts cannot be negative' AS message; RETURN; END;
        IF ISNULL((SELECT SUM(j.d * j.c) FROM OPENJSON(@me_to_denoms) WITH (d DECIMAL(10,2) '$.d', c INT '$.c') j), 0) <> @me_amount
        BEGIN SELECT 0 AS id, 'The notes put in must add up to the notes taken out' AS message; RETURN; END;
    END;

    IF @me_kind IN ('Own money in', 'Own money spent') SET @me_from_pot = @owner;
    IF @me_kind = 'Own money spent' SET @me_to_pot = NULL;
    IF @me_kind = 'Repay owner' SET @me_to_pot = @owner;
    IF @me_kind IN ('Money in', 'Excess') SET @me_from_pot = NULL;
    IF @me_kind IN ('Money out', 'Shortage') SET @me_to_pot = NULL;

    IF @me_kind NOT IN ('Transfer', 'Money in', 'Money out', 'Excess', 'Shortage', 'Own money in', 'Own money spent', 'Repay owner')
    BEGIN SELECT 0 AS id, 'Please choose what kind of entry this is' AS message; RETURN; END;
    IF @me_kind IN ('Transfer', 'Own money in', 'Repay owner') AND (@me_from_pot IS NULL OR @me_to_pot IS NULL)
    BEGIN SELECT 0 AS id, 'Please choose where the money comes from and where it goes' AS message; RETURN; END;
    IF @me_kind IN ('Money in', 'Excess') AND @me_to_pot IS NULL
    BEGIN SELECT 0 AS id, 'Please choose the pot the money goes into' AS message; RETURN; END;
    IF @me_kind IN ('Money out', 'Shortage') AND @me_from_pot IS NULL
    BEGIN SELECT 0 AS id, 'Please choose the pot the money comes from' AS message; RETURN; END;
    IF @me_from_pot = @me_to_pot
    BEGIN SELECT 0 AS id, 'From and to must be different pots' AS message; RETURN; END;
    IF @me_kind IN ('Transfer', 'Money in', 'Money out', 'Excess', 'Shortage')
       AND @owner IN (ISNULL(@me_from_pot, 0), ISNULL(@me_to_pot, 0))
    BEGIN SELECT 0 AS id, 'Use Own money in / Own money spent / Repay owner for the owner''s money' AS message; RETURN; END;
    IF EXISTS (SELECT 1 FROM dbo.MoneyPots p LEFT JOIN dbo.BankAccounts b ON b.ba_id = p.mp_bank_account
               WHERE p.mp_id IN (ISNULL(@me_from_pot, 0), ISNULL(@me_to_pot, 0))
                 AND (p.mp_shop NOT IN (@me_shop, 0) OR p.mp_active_yn <> 'Y' OR ISNULL(b.ba_active_yn, 'Y') <> 'Y'))
       OR (@me_from_pot IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.MoneyPots WHERE mp_id = @me_from_pot))
       OR (@me_to_pot IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.MoneyPots WHERE mp_id = @me_to_pot))
    BEGIN SELECT 0 AS id, 'Please choose active pots of this shop' AS message; RETURN; END;

    DECLARE @old_shop INT, @old_date DATE;
    IF @me_id > 0
    BEGIN
        SELECT @old_shop = me_shop, @old_date = me_date FROM dbo.MoneyEntries WHERE me_id = @me_id;
        IF @old_shop IS NULL
        BEGIN SELECT 0 AS id, 'Entry not found' AS message; RETURN; END;
        UPDATE dbo.MoneyEntries
        SET me_shop = @me_shop, me_date = @me_date, me_kind = @me_kind, me_from_pot = @me_from_pot, me_to_pot = @me_to_pot,
            me_amount = @me_amount, me_denoms = @me_denoms, me_to_denoms = @me_to_denoms, me_remarks = NULLIF(LTRIM(RTRIM(@me_remarks)), N''),
            me_upd_by = @user, me_upd_date = dbo.GetGulfTime()
        WHERE me_id = @me_id;
    END
    ELSE
    BEGIN
        INSERT INTO dbo.MoneyEntries (me_shop, me_date, me_kind, me_from_pot, me_to_pot, me_amount, me_denoms, me_to_denoms, me_remarks, me_cre_by)
        VALUES (@me_shop, @me_date, @me_kind, @me_from_pot, @me_to_pot, @me_amount, @me_denoms, @me_to_denoms, NULLIF(LTRIM(RTRIM(@me_remarks)), N''), @user);
        SET @me_id = CAST(SCOPE_IDENTITY() AS INT);
    END;

    EXEC dbo.recalcDailyCashFor @me_shop, @me_date;
    IF @old_shop IS NOT NULL AND (@old_shop <> @me_shop OR @old_date <> @me_date)
        EXEC dbo.recalcDailyCashFor @old_shop, @old_date;
    SELECT @me_id AS id, 'Entry saved' AS message;
END;
GO

CREATE OR ALTER PROCEDURE dbo.deleteMoneyEntry
    @id INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @shop INT, @date DATE;
    SELECT @shop = me_shop, @date = me_date FROM dbo.MoneyEntries WHERE me_id = @id;
    IF @shop IS NULL
    BEGIN SELECT 0 AS id, 'Entry not found' AS message; RETURN; END;
    DELETE FROM dbo.MoneyEntries WHERE me_id = @id;
    EXEC dbo.recalcDailyCashFor @shop, @date;
    SELECT @id AS id, 'Entry deleted' AS message;
END;
GO

-- ─── Expense paid from a pot (called after createOrUpdateExpense) ──
-- @pot 0 / the cash box = paid from the cash box (Daily Cash). Only for cash expenses.
CREATE OR ALTER PROCEDURE dbo.setExpensePot
    @ex_id INT,
    @pot   INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @shop INT, @date DATE, @mode VARCHAR(10);
    SELECT @shop = ex_shop, @date = ex_date, @mode = ex_payment_mode FROM dbo.Expenses WHERE ex_id = @ex_id;
    IF @shop IS NULL
    BEGIN SELECT 0 AS id, 'Expense not found' AS message; RETURN; END;
    SET @pot = NULLIF(@pot, 0);
    IF @mode <> 'Cash' OR EXISTS (SELECT 1 FROM dbo.MoneyPots WHERE mp_id = @pot AND mp_type IN ('Cash', 'Bank'))
        SET @pot = NULL;
    IF @pot IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.MoneyPots WHERE mp_id = @pot AND mp_shop = @shop)
    BEGIN SELECT 0 AS id, 'Please choose a pot of this shop' AS message; RETURN; END;
    IF NOT EXISTS (SELECT 1 FROM dbo.Expenses WHERE ex_id = @ex_id AND ISNULL(ex_pot, 0) = ISNULL(@pot, 0))
    BEGIN
        UPDATE dbo.Expenses SET ex_pot = @pot WHERE ex_id = @ex_id;
        EXEC dbo.recalcDailyCashFor @shop, @date;
    END;
    SELECT @ex_id AS id, 'Saved' AS message;
END;
GO

-- ─── Daily Cash close: which notes went to savings / the bank (the rest stays in the cash box) ───
CREATE OR ALTER PROCEDURE dbo.setDailyCashMoves
    @dc_id          INT,
    @savings_denoms NVARCHAR(MAX),
    @deposit_denoms NVARCHAR(MAX)
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.DailyCash WHERE dc_id = @dc_id)
    BEGIN SELECT 0 AS id, 'Daily Cash not found' AS message; RETURN; END;
    IF ISJSON(@savings_denoms) <> 1 OR NOT EXISTS (SELECT 1 FROM OPENJSON(@savings_denoms) WITH (c INT '$.c') j WHERE j.c > 0) SET @savings_denoms = NULL;
    IF ISJSON(@deposit_denoms) <> 1 OR NOT EXISTS (SELECT 1 FROM OPENJSON(@deposit_denoms) WITH (c INT '$.c') j WHERE j.c > 0) SET @deposit_denoms = NULL;
    IF EXISTS (SELECT 1 FROM OPENJSON(ISNULL(@savings_denoms, '[]')) WITH (c INT '$.c') j WHERE j.c < 0)
       OR EXISTS (SELECT 1 FROM OPENJSON(ISNULL(@deposit_denoms, '[]')) WITH (c INT '$.c') j WHERE j.c < 0)
    BEGIN SELECT 0 AS id, 'Note counts cannot be negative' AS message; RETURN; END;
    DECLARE @sav DECIMAL(14,2) = (SELECT SUM(d * c) FROM OPENJSON(ISNULL(@savings_denoms, '[]')) WITH (d DECIMAL(10,2) '$.d', c INT '$.c'));
    DECLARE @dep DECIMAL(14,2) = (SELECT SUM(d * c) FROM OPENJSON(ISNULL(@deposit_denoms, '[]')) WITH (d DECIMAL(10,2) '$.d', c INT '$.c'));
    IF @savings_denoms IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.DailyCash WHERE dc_id = @dc_id AND dc_savings_source = 'Cash' AND dc_savings = @sav)
    BEGIN SELECT 0 AS id, 'The savings notes must add up to the savings amount (from cash)' AS message; RETURN; END;
    IF @deposit_denoms IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.DailyCash WHERE dc_id = @dc_id AND dc_bank_deposit = @dep)
    BEGIN SELECT 0 AS id, 'The deposit notes must add up to the cash deposited' AS message; RETURN; END;
    UPDATE dbo.DailyCash SET dc_savings_denoms = @savings_denoms, dc_deposit_denoms = @deposit_denoms WHERE dc_id = @dc_id;
    SELECT @dc_id AS id, 'Saved' AS message;
END;
GO

-- ─── Notes in hand: how many of each note / coin every cash pot holds now ───
-- Start from the last count of the pot, then add / take away money entries counted by notes after it:
--   Cash box: the last Daily Cash count (closing, else opening) on or after the pot's opening date, else the opening count.
--   Change / petty cash / savings box: the opening count.
-- Entries on the day of the count are included unless the count is a day close.
-- Result 1 = pots (book balance, notes total, last count), result 2 = notes (pot, t N/C, d, c).
CREATE OR ALTER PROCEDURE dbo.getMoneyNotes
    @shop INT = 0
AS
BEGIN
    SET NOCOUNT ON;
    EXEC dbo.ensureMoneyPots;
    DECLARE @p TABLE (mp_id INT PRIMARY KEY, base_json NVARCHAR(MAX), base_date DATE, base_kind NVARCHAR(30), same_day BIT);

    INSERT INTO @p
    SELECT p.mp_id,
           CASE WHEN d.dc_id IS NOT NULL THEN ISNULL(d.dc_closing_denoms, d.dc_opening_denoms) ELSE p.mp_opening_denoms END,
           ISNULL(d.dc_date, p.mp_opening_date),
           CASE WHEN d.dc_id IS NULL THEN N'Opening count'
                WHEN d.dc_closing_denoms IS NOT NULL THEN N'Day close count' ELSE N'Day open count' END,
           CASE WHEN d.dc_id IS NOT NULL AND d.dc_closing_denoms IS NOT NULL THEN 0 ELSE 1 END
    FROM dbo.MoneyPots p
    OUTER APPLY (SELECT TOP 1 x.dc_id, x.dc_date, x.dc_opening_denoms, x.dc_closing_denoms
                 FROM dbo.DailyCash x
                 WHERE p.mp_type = 'Cash' AND x.dc_shop = p.mp_shop AND x.dc_date >= p.mp_opening_date
                   AND ISJSON(ISNULL(x.dc_closing_denoms, x.dc_opening_denoms)) = 1
                 ORDER BY x.dc_date DESC) d
    WHERE p.mp_type IN ('Cash', 'Change', 'Petty', 'Savings') AND p.mp_active_yn = 'Y'
      AND (ISNULL(@shop, 0) = 0 OR p.mp_shop = @shop);

    DECLARE @n TABLE (mp_id INT, t CHAR(1), d DECIMAL(10,2), c INT);
    INSERT INTO @n
    SELECT k.mp_id, j.t, j.d, j.c
    FROM @p k CROSS APPLY OPENJSON(CASE WHEN ISJSON(k.base_json) = 1 THEN k.base_json ELSE '[]' END)
                          WITH (t CHAR(1) '$.t', d DECIMAL(10,2) '$.d', c INT '$.c') j
    UNION ALL
    SELECT k.mp_id, j.t, j.d, CASE WHEN m.me_to_pot = k.mp_id THEN j.c ELSE -j.c END
    FROM @p k
    JOIN dbo.MoneyEntries m ON (m.me_to_pot = k.mp_id OR m.me_from_pot = k.mp_id)
                           AND (m.me_date > k.base_date OR (m.me_date = k.base_date AND k.same_day = 1))
                           AND ISJSON(m.me_denoms) = 1
    CROSS APPLY OPENJSON(CASE WHEN m.me_to_pot = k.mp_id AND ISJSON(m.me_to_denoms) = 1 THEN m.me_to_denoms ELSE m.me_denoms END)
                WITH (t CHAR(1) '$.t', d DECIMAL(10,2) '$.d', c INT '$.c') j
    UNION ALL
    -- Savings box: notes moved to savings at Daily Cash close (savings kept in the box, not a bank)
    SELECT k.mp_id, j.t, j.d, j.c
    FROM @p k
    JOIN dbo.MoneyPots p ON p.mp_id = k.mp_id AND p.mp_type = 'Savings'
    JOIN dbo.DailyCash d ON d.dc_shop = p.mp_shop AND d.dc_savings_account IS NULL AND d.dc_savings_source = 'Cash'
                        AND ISJSON(d.dc_savings_denoms) = 1
                        AND (d.dc_date > k.base_date OR (d.dc_date = k.base_date AND k.same_day = 1))
    CROSS APPLY OPENJSON(d.dc_savings_denoms) WITH (t CHAR(1) '$.t', d DECIMAL(10,2) '$.d', c INT '$.c') j
    UNION ALL
    -- Purchase money: notes taken out of the main pot (pa_pot, NULL = cash box)
    SELECT k.mp_id, j.t, j.d, -j.c
    FROM @p k
    JOIN dbo.MoneyPots p ON p.mp_id = k.mp_id
    JOIN dbo.PurchaseAdvances a ON a.pa_shop = p.mp_shop AND ISJSON(a.pa_take_denoms) = 1
                               AND (a.pa_pot = k.mp_id OR (a.pa_pot IS NULL AND p.mp_type = 'Cash'))
                               AND (a.pa_date > k.base_date OR (a.pa_date = k.base_date AND k.same_day = 1))
    CROSS APPLY OPENJSON(a.pa_take_denoms) WITH (t CHAR(1) '$.t', d DECIMAL(10,2) '$.d', c INT '$.c') j
    UNION ALL
    -- Purchase money: balance notes put back at settle (pa_return_pot, else pa_pot, else cash box)
    SELECT k.mp_id, j.t, j.d, j.c
    FROM @p k
    JOIN dbo.MoneyPots p ON p.mp_id = k.mp_id
    JOIN dbo.PurchaseAdvances a ON a.pa_shop = p.mp_shop AND a.pa_status = 'Settled' AND ISJSON(a.pa_return_denoms) = 1
                               AND (ISNULL(a.pa_return_pot, a.pa_pot) = k.mp_id OR (ISNULL(a.pa_return_pot, a.pa_pot) IS NULL AND p.mp_type = 'Cash'))
                               AND (a.pa_settle_date > k.base_date OR (a.pa_settle_date = k.base_date AND k.same_day = 1))
    CROSS APPLY OPENJSON(a.pa_return_denoms) WITH (t CHAR(1) '$.t', d DECIMAL(10,2) '$.d', c INT '$.c') j
    UNION ALL
    -- Salary paid in cash: notes handed over from sr_pot
    SELECT k.mp_id, j.t, j.d, -j.c
    FROM @p k
    JOIN dbo.SalaryReleases r ON r.sr_pot = k.mp_id AND r.sr_paid_mode = 'Cash' AND ISJSON(r.sr_denoms) = 1
                             AND (r.sr_paid_date > k.base_date OR (r.sr_paid_date = k.base_date AND k.same_day = 1))
    CROSS APPLY OPENJSON(r.sr_denoms) WITH (t CHAR(1) '$.t', d DECIMAL(10,2) '$.d', c INT '$.c') j
    UNION ALL
    -- Salary advances in cash: notes handed over from sa_pot
    SELECT k.mp_id, j.t, j.d, -j.c
    FROM @p k
    JOIN dbo.SalaryAdvances a ON a.sa_pot = k.mp_id AND a.sa_payment_mode = 'Cash' AND ISJSON(a.sa_denoms) = 1
                             AND (a.sa_date > k.base_date OR (a.sa_date = k.base_date AND k.same_day = 1))
    CROSS APPLY OPENJSON(a.sa_denoms) WITH (t CHAR(1) '$.t', d DECIMAL(10,2) '$.d', c INT '$.c') j;

    SELECT p.mp_id, p.mp_shop, ISNULL(s.s_name, N'') AS mp_shop_name, p.mp_type, p.mp_name, p.mp_sort,
           p.mp_opening_balance + ISNULL(b.net, 0) AS mp_balance,
           ISNULL(t.total, 0) AS notes_total,
           k.base_kind AS count_kind, k.base_date AS count_date,
           CASE WHEN ISJSON(k.base_json) = 1 THEN 1 ELSE 0 END AS counted,
           ISNULL(e.cnt, 0) AS entries_counted
    FROM @p k
    JOIN dbo.MoneyPots p ON p.mp_id = k.mp_id
    LEFT JOIN dbo.Shops s ON s.s_id = p.mp_shop
    OUTER APPLY (SELECT SUM(x.mv_in - x.mv_out) AS net FROM dbo.fn_moneyMovements(p.mp_id) x) b
    OUTER APPLY (SELECT SUM(n.d * n.c) AS total FROM @n n WHERE n.mp_id = k.mp_id) t
    OUTER APPLY (SELECT COUNT(*) AS cnt FROM dbo.MoneyEntries m
                 WHERE (m.me_to_pot = k.mp_id OR m.me_from_pot = k.mp_id) AND ISJSON(m.me_denoms) = 1
                   AND (m.me_date > k.base_date OR (m.me_date = k.base_date AND k.same_day = 1))) e
    ORDER BY p.mp_shop, p.mp_sort;

    SELECT n.mp_id, n.t, n.d, SUM(n.c) AS c, SUM(n.c) * n.d AS amount
    FROM @n n
    GROUP BY n.mp_id, n.t, n.d
    HAVING SUM(n.c) <> 0
    ORDER BY n.mp_id, CASE WHEN n.t = 'N' THEN 0 ELSE 1 END, n.d DESC;
END;
GO

-- ─── Month-end journal for the offline ERP ────────────────────────
-- One consolidated voucher per kind for the month (dated the last day of the month):
--   Expenses (Payment per pot; Journal when the owner paid), Salary (Payment per pot),
--   Contra (deposits, savings, transfers), Owner's money (Receipt / Journal / Payment),
--   Cash short & excess, Other receipts / payments.
-- Purchase money has its own journal (Purchase Money page). Sales are already in the till.
-- Result 1 = voucher lines, result 2 = pot balances at month end (to tick against the offline ERP).
CREATE OR ALTER PROCEDURE dbo.getMoneyBookJournal
    @shop  INT,
    @month DATE
AS
BEGIN
    SET NOCOUNT ON;
    EXEC dbo.ensureMoneyPots;
    DECLARE @from DATE = DATEFROMPARTS(YEAR(ISNULL(@month, dbo.GetGulfTime())), MONTH(ISNULL(@month, dbo.GetGulfTime())), 1);
    DECLARE @to   DATE = EOMONTH(@from);
    DECLARE @salary   NVARCHAR(200) = dbo.fn_ledgerName('LEDGER_SALARY', N'Salary & Wages');
    DECLARE @diff     NVARCHAR(200) = dbo.fn_ledgerName('LEDGER_CASH_DIFFERENCE', N'Cash Short & Excess');
    DECLARE @oth_in   NVARCHAR(200) = dbo.fn_ledgerName('LEDGER_OTHER_RECEIPTS', N'Other Income');
    DECLARE @oth_out  NVARCHAR(200) = dbo.fn_ledgerName('LEDGER_OTHER_PAYMENTS', N'Other Expenses');
    DECLARE @purchase NVARCHAR(200) = dbo.fn_ledgerName('LEDGER_PURCHASE_ACCOUNT', N'Purchase Account');

    -- pots of the shop + every bank pot, with ledger and group
    DECLARE @pl TABLE (pot INT PRIMARY KEY, ptype VARCHAR(10), account INT, ledger NVARCHAR(200), grp NVARCHAR(100), shop INT, sort INT, name NVARCHAR(100));
    INSERT INTO @pl
    SELECT p.mp_id, p.mp_type, p.mp_bank_account, dbo.fn_potLedger(p.mp_id),
           CASE p.mp_type WHEN 'Bank' THEN N'Bank Accounts' WHEN 'Owner' THEN N'Capital Account' ELSE N'Cash-in-Hand' END,
           p.mp_shop, p.mp_sort, p.mp_name
    FROM dbo.MoneyPots p WHERE p.mp_shop = @shop OR p.mp_type = 'Bank';
    DECLARE @cash INT = (SELECT pot FROM @pl WHERE shop = @shop AND ptype = 'Cash');
    DECLARE @owner INT = (SELECT pot FROM @pl WHERE shop = @shop AND ptype = 'Owner');

    -- one row per movement: debit side, credit side
    DECLARE @m TABLE (sec INT, section NVARCHAR(40), vtype NVARCHAR(20), vkey NVARCHAR(500),
                      dr NVARCHAR(200), dr_grp NVARCHAR(100), cr NVARCHAR(200), cr_grp NVARCHAR(100),
                      amount DECIMAL(14,2), narration NVARCHAR(600));

    -- 1. Expenses (cash box / chosen pot / bank)
    INSERT INTO @m
    SELECT 1, N'Expenses', CASE WHEN k.ptype = 'Owner' THEN N'Journal' ELSE N'Payment' END, k.ledger,
           ISNULL(c.md_name, N'Miscellaneous Expenses'), N'Indirect Expenses', k.ledger, k.grp, e.ex_amount,
           CONCAT(FORMAT(e.ex_date, 'dd-MM'), N' ', e.ex_description, ISNULL(N' (' + NULLIF(e.ex_paid_to, N'') + N')', N''))
    FROM dbo.Expenses e
    LEFT JOIN dbo.MasterData c ON c.md_id = e.ex_category
    JOIN @pl k ON k.pot = CASE WHEN e.ex_payment_mode = 'Bank' THEN (SELECT x.pot FROM @pl x WHERE x.account = e.ex_account)
                               ELSE ISNULL(e.ex_pot, @cash) END
    WHERE e.ex_shop = @shop AND e.ex_date BETWEEN @from AND @to AND e.ex_payment_mode IN ('Cash', 'Bank');

    -- 2. Salary advances and salary paid (employees of the shop)
    INSERT INTO @m
    SELECT 2, N'Salary', CASE WHEN k.ptype = 'Owner' THEN N'Journal' ELSE N'Payment' END, k.ledger, @salary, N'Indirect Expenses', k.ledger, k.grp, a.sa_amount,
           CONCAT(FORMAT(a.sa_date, 'dd-MM'), N' advance ', e.e_name)
    FROM dbo.SalaryAdvances a JOIN dbo.Employees e ON e.e_id = a.sa_employee
    JOIN @pl k ON k.pot = CASE WHEN a.sa_payment_mode = 'Bank' THEN (SELECT x.pot FROM @pl x WHERE x.account = a.sa_account) ELSE ISNULL(a.sa_pot, @cash) END
    WHERE (e.e_shop = @shop OR (a.sa_payment_mode = 'Cash' AND a.sa_pot IS NOT NULL)) AND a.sa_date BETWEEN @from AND @to;
    INSERT INTO @m
    SELECT 2, N'Salary', CASE WHEN k.ptype = 'Owner' THEN N'Journal' ELSE N'Payment' END, k.ledger, @salary, N'Indirect Expenses', k.ledger, k.grp, r.sr_net,
           CONCAT(FORMAT(r.sr_paid_date, 'dd-MM'), N' salary ', FORMAT(r.sr_month, 'MMM yy'), N' ', e.e_name)
    FROM dbo.SalaryReleases r JOIN dbo.Employees e ON e.e_id = r.sr_employee
    JOIN @pl k ON k.pot = CASE WHEN r.sr_paid_mode = 'Bank' THEN (SELECT x.pot FROM @pl x WHERE x.account = r.sr_account) ELSE ISNULL(r.sr_pot, @cash) END
    WHERE (e.e_shop = @shop OR (r.sr_paid_mode = 'Cash' AND r.sr_pot IS NOT NULL)) AND r.sr_paid_date BETWEEN @from AND @to AND r.sr_net > 0;

    -- 3. Contra: cash deposited, savings put aside, transfers between pots
    INSERT INTO @m
    SELECT 3, N'Contra', N'Contra', CONCAT(f.ledger, N'>', t.ledger), t.ledger, t.grp, f.ledger, f.grp, d.dc_bank_deposit,
           CONCAT(FORMAT(d.dc_date, 'dd-MM'), N' cash deposit')
    FROM dbo.DailyCash d
    JOIN @pl f ON f.pot = @cash
    JOIN @pl t ON t.account = d.dc_deposit_account
    WHERE d.dc_shop = @shop AND d.dc_date BETWEEN @from AND @to AND d.dc_bank_deposit > 0;
    INSERT INTO @m
    SELECT 3, N'Contra', N'Contra', CONCAT(f.ledger, N'>', t.ledger), t.ledger, t.grp, f.ledger, f.grp, d.dc_savings,
           CONCAT(FORMAT(d.dc_date, 'dd-MM'), N' savings')
    FROM dbo.DailyCash d
    JOIN @pl f ON f.pot = CASE WHEN d.dc_savings_source = 'Bank' THEN (SELECT x.pot FROM @pl x WHERE x.account = d.dc_collection_account) ELSE @cash END
    JOIN @pl t ON t.pot = ISNULL((SELECT x.pot FROM @pl x WHERE x.account = d.dc_savings_account),
                                 (SELECT x.pot FROM @pl x WHERE x.shop = @shop AND x.ptype = 'Savings'))
    WHERE d.dc_shop = @shop AND d.dc_date BETWEEN @from AND @to AND d.dc_savings > 0 AND f.pot <> t.pot;
    INSERT INTO @m
    SELECT 3, N'Contra', N'Contra', CONCAT(f.ledger, N'>', t.ledger), t.ledger, t.grp, f.ledger, f.grp, m.me_amount,
           CONCAT(FORMAT(m.me_date, 'dd-MM'), N' ', ISNULL(NULLIF(m.me_remarks, N''), N'transfer'))
    FROM dbo.MoneyEntries m JOIN @pl f ON f.pot = m.me_from_pot JOIN @pl t ON t.pot = m.me_to_pot
    WHERE m.me_shop = @shop AND m.me_date BETWEEN @from AND @to AND m.me_kind = 'Transfer' AND f.ledger <> t.ledger;

    -- 4. Owner's money
    INSERT INTO @m
    SELECT 4, N'Owner''s money',
           CASE m.me_kind WHEN 'Own money in' THEN N'Receipt' WHEN 'Repay owner' THEN N'Payment' ELSE N'Journal' END,
           m.me_kind,
           CASE m.me_kind WHEN 'Own money in' THEN t.ledger WHEN 'Repay owner' THEN o.ledger ELSE @purchase END,
           CASE m.me_kind WHEN 'Own money in' THEN t.grp WHEN 'Repay owner' THEN o.grp ELSE N'Purchase Accounts' END,
           CASE m.me_kind WHEN 'Repay owner' THEN f.ledger ELSE o.ledger END,
           CASE m.me_kind WHEN 'Repay owner' THEN f.grp ELSE o.grp END,
           m.me_amount, CONCAT(FORMAT(m.me_date, 'dd-MM'), N' ', ISNULL(NULLIF(m.me_remarks, N''), m.me_kind))
    FROM dbo.MoneyEntries m
    JOIN @pl o ON o.pot = @owner
    LEFT JOIN @pl f ON f.pot = m.me_from_pot
    LEFT JOIN @pl t ON t.pot = m.me_to_pot
    WHERE m.me_shop = @shop AND m.me_date BETWEEN @from AND @to AND m.me_kind IN ('Own money in', 'Own money spent', 'Repay owner');

    -- 5. Cash short & excess (day close + counted pots)
    INSERT INTO @m
    SELECT 5, N'Cash short & excess', N'Journal', N'diff',
           CASE WHEN d.dc_cash_difference > 0 THEN k.ledger ELSE @diff END,
           CASE WHEN d.dc_cash_difference > 0 THEN k.grp ELSE N'Indirect Expenses' END,
           CASE WHEN d.dc_cash_difference > 0 THEN @diff ELSE k.ledger END,
           CASE WHEN d.dc_cash_difference > 0 THEN N'Indirect Expenses' ELSE k.grp END,
           ABS(d.dc_cash_difference),
           CONCAT(FORMAT(d.dc_date, 'dd-MM'), CASE WHEN d.dc_cash_difference > 0 THEN N' excess' ELSE N' short' END)
    FROM dbo.DailyCash d JOIN @pl k ON k.pot = @cash
    WHERE d.dc_shop = @shop AND d.dc_date BETWEEN @from AND @to AND d.dc_status = 'Closed' AND ISNULL(d.dc_cash_difference, 0) <> 0;
    INSERT INTO @m
    SELECT 5, N'Cash short & excess', N'Journal', N'diff',
           CASE WHEN d.dc_opening_difference > 0 THEN k.ledger ELSE @diff END,
           CASE WHEN d.dc_opening_difference > 0 THEN k.grp ELSE N'Indirect Expenses' END,
           CASE WHEN d.dc_opening_difference > 0 THEN @diff ELSE k.ledger END,
           CASE WHEN d.dc_opening_difference > 0 THEN N'Indirect Expenses' ELSE k.grp END,
           ABS(d.dc_opening_difference),
           CONCAT(FORMAT(d.dc_date, 'dd-MM'), CASE WHEN d.dc_opening_difference > 0 THEN N' opening excess' ELSE N' opening short' END)
    FROM dbo.DailyCash d JOIN @pl k ON k.pot = @cash
    WHERE d.dc_shop = @shop AND d.dc_date BETWEEN @from AND @to AND ISNULL(d.dc_opening_difference, 0) <> 0;
    INSERT INTO @m
    SELECT 5, N'Cash short & excess', N'Journal', N'diff',
           CASE WHEN m.me_kind = 'Excess' THEN t.ledger ELSE @diff END,
           CASE WHEN m.me_kind = 'Excess' THEN t.grp ELSE N'Indirect Expenses' END,
           CASE WHEN m.me_kind = 'Excess' THEN @diff ELSE f.ledger END,
           CASE WHEN m.me_kind = 'Excess' THEN N'Indirect Expenses' ELSE f.grp END,
           m.me_amount, CONCAT(FORMAT(m.me_date, 'dd-MM'), N' ', LOWER(m.me_kind), ISNULL(N' ' + NULLIF(m.me_remarks, N''), N''))
    FROM dbo.MoneyEntries m LEFT JOIN @pl f ON f.pot = m.me_from_pot LEFT JOIN @pl t ON t.pot = m.me_to_pot
    WHERE m.me_shop = @shop AND m.me_date BETWEEN @from AND @to AND m.me_kind IN ('Excess', 'Shortage');

    -- 6. Other money in / out
    INSERT INTO @m
    SELECT 6, N'Other receipts & payments', CASE WHEN m.me_kind = 'Money in' THEN N'Receipt' ELSE N'Payment' END,
           CONCAT(m.me_kind, N'|', ISNULL(t.ledger, f.ledger)),
           CASE WHEN m.me_kind = 'Money in' THEN t.ledger ELSE @oth_out END,
           CASE WHEN m.me_kind = 'Money in' THEN t.grp ELSE N'Indirect Expenses' END,
           CASE WHEN m.me_kind = 'Money in' THEN @oth_in ELSE f.ledger END,
           CASE WHEN m.me_kind = 'Money in' THEN N'Indirect Incomes' ELSE f.grp END,
           m.me_amount, CONCAT(FORMAT(m.me_date, 'dd-MM'), N' ', ISNULL(NULLIF(m.me_remarks, N''), m.me_kind))
    FROM dbo.MoneyEntries m LEFT JOIN @pl f ON f.pot = m.me_from_pot LEFT JOIN @pl t ON t.pot = m.me_to_pot
    WHERE m.me_shop = @shop AND m.me_date BETWEEN @from AND @to AND m.me_kind IN ('Money in', 'Money out');

    -- lines: per voucher, debit accounts then credit accounts (net per account)
    ;WITH v AS (
        SELECT sec, section, vtype, vkey, DENSE_RANK() OVER (ORDER BY sec, vtype, vkey) AS voucher FROM @m GROUP BY sec, section, vtype, vkey
    ), l AS (
        SELECT sec, vtype, vkey, dr AS account, dr_grp AS grp, amount AS dr, CAST(0 AS DECIMAL(14,2)) AS cr, narration FROM @m
        UNION ALL
        SELECT sec, vtype, vkey, cr, cr_grp, 0, amount, narration FROM @m
    ), g AS (
        SELECT sec, vtype, vkey, account, MAX(grp) AS grp, SUM(dr) - SUM(cr) AS net,
               LEFT(STRING_AGG(CAST(narration AS NVARCHAR(MAX)), N'; ') WITHIN GROUP (ORDER BY narration), 1000) AS narration
        FROM l GROUP BY sec, vtype, vkey, account
    )
    SELECT v.voucher AS je_voucher, @to AS je_date, v.vtype AS je_voucher_type, v.section AS je_section,
           CAST(ROW_NUMBER() OVER (PARTITION BY v.voucher ORDER BY CASE WHEN g.net > 0 THEN 0 ELSE 1 END, g.account) AS INT) AS je_line,
           g.account AS je_account, g.grp AS je_group,
           CASE WHEN g.net > 0 THEN g.net ELSE 0 END AS je_debit,
           CASE WHEN g.net < 0 THEN -g.net ELSE 0 END AS je_credit,
           g.narration AS je_narration
    FROM g JOIN v ON v.sec = g.sec AND v.vtype = g.vtype AND v.vkey = g.vkey
    WHERE g.net <> 0
    ORDER BY v.voucher, je_line;

    -- pot balances at month end
    SELECT k.pot AS mp_id, k.name AS mp_name, k.ptype AS mp_type, k.ledger AS mp_ledger_name, k.grp AS mp_group,
           p.mp_opening_balance + ISNULL(x.net, 0) AS mp_balance,
           ISNULL(x.inn, 0) AS mp_month_in, ISNULL(x.outt, 0) AS mp_month_out
    FROM @pl k
    JOIN dbo.MoneyPots p ON p.mp_id = k.pot
    LEFT JOIN dbo.BankAccounts b ON b.ba_id = p.mp_bank_account
    OUTER APPLY (SELECT SUM(m.mv_in - m.mv_out) AS net,
                        SUM(CASE WHEN m.mv_date >= @from THEN m.mv_in ELSE 0 END) AS inn,
                        SUM(CASE WHEN m.mv_date >= @from THEN m.mv_out ELSE 0 END) AS outt
                 FROM dbo.fn_moneyMovements(k.pot) m WHERE m.mv_date <= @to) x
    WHERE (k.shop IN (@shop, 0)) AND p.mp_active_yn = 'Y' AND ISNULL(b.ba_active_yn, 'Y') = 'Y'
    ORDER BY k.sort, k.name;
END;
GO

-- ─── Menus ────────────────────────────────────────────────────────
DECLARE @parent INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_name = 'Accounts' AND m_type = 'Menu');
IF @parent IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_link = 'money-book')
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Money Book', 'money-book', 'fa-briefcase', @parent, 'MenuItem', 1, dbo.GetGulfTime());
INSERT INTO dbo.RoleMenu (rm_role, rm_menu)
SELECT 1, m.m_id FROM dbo.Menus m
WHERE m.m_link = 'money-book' AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = 1 AND r.rm_menu = m.m_id);
GO

IF OBJECT_ID('dbo.MobileMenus', 'U') IS NOT NULL
BEGIN
    IF NOT EXISTS (SELECT 1 FROM dbo.MobileMenus WHERE mm_key = 'money_book')
        INSERT INTO dbo.MobileMenus (mm_key, mm_name, mm_description, mm_icon, mm_sort)
        VALUES ('money_book', 'Money Book', 'Cash box, change, petty cash, savings, banks and owner''s money', 'fa-briefcase', 45);
    IF NOT EXISTS (SELECT 1 FROM dbo.MobileRoleMenu rm JOIN dbo.MobileMenus m ON m.mm_id = rm.mrm_menu WHERE m.mm_key = 'money_book')
        INSERT INTO dbo.MobileRoleMenu (mrm_role, mrm_menu, mrm_sort, mrm_home_yn)
        SELECT 1, m.mm_id, m.mm_sort, 'Y' FROM dbo.MobileMenus m WHERE m.mm_key = 'money_book';
    -- Daily Cash in the staff app: open the day (opening count), close it (closing count, notes to savings / bank), edit.
    IF NOT EXISTS (SELECT 1 FROM dbo.MobileMenus WHERE mm_key = 'daily_cash')
        INSERT INTO dbo.MobileMenus (mm_key, mm_name, mm_description, mm_icon, mm_sort)
        VALUES ('daily_cash', 'Daily Cash', 'Open and close the day: cash count, banks, savings', 'fa-money', 12);
    IF NOT EXISTS (SELECT 1 FROM dbo.MobileRoleMenu rm JOIN dbo.MobileMenus m ON m.mm_id = rm.mrm_menu WHERE m.mm_key = 'daily_cash')
        INSERT INTO dbo.MobileRoleMenu (mrm_role, mrm_menu, mrm_sort, mrm_home_yn)
        SELECT 1, m.mm_id, m.mm_sort, 'Y' FROM dbo.MobileMenus m WHERE m.mm_key = 'daily_cash';
END
GO

-- Bank account opening balance edited on Bank Accounts: the bank pot follows.
CREATE OR ALTER TRIGGER dbo.trg_BankAccounts_Pot ON dbo.BankAccounts
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE p SET mp_opening_balance = i.ba_opening_balance
    FROM dbo.MoneyPots p JOIN inserted i ON i.ba_id = p.mp_bank_account
    WHERE p.mp_opening_balance <> i.ba_opening_balance;
END;
GO

-- One place for a bank's opening: the money book pot wins when only it was filled, else the bank account.
UPDATE b SET ba_opening_balance = p.mp_opening_balance
FROM dbo.BankAccounts b JOIN dbo.MoneyPots p ON p.mp_bank_account = b.ba_id
WHERE p.mp_opening_balance <> 0 AND b.ba_opening_balance = 0;
UPDATE p SET mp_opening_balance = b.ba_opening_balance
FROM dbo.MoneyPots p JOIN dbo.BankAccounts b ON b.ba_id = p.mp_bank_account
WHERE p.mp_opening_balance <> b.ba_opening_balance;
GO

-- Bring every Daily Cash day in line with the money book version (date order, so opening differences follow).
DECLARE @id INT;
DECLARE c CURSOR LOCAL FAST_FORWARD FOR SELECT dc_id FROM dbo.DailyCash ORDER BY dc_date, dc_shop;
OPEN c; FETCH NEXT FROM c INTO @id;
WHILE @@FETCH_STATUS = 0 BEGIN EXEC dbo.recalcDailyCash @id; FETCH NEXT FROM c INTO @id; END;
CLOSE c; DEALLOCATE c;
GO

-- ─── Daily collection account of a shop (card / UPI sales are received here) ───
-- get: id = account (0 = none), message = its name. set: @account 0 = none.
CREATE OR ALTER PROCEDURE dbo.getShopCollectionAccount
    @shop INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT ISNULL(b.ba_id, 0) AS id, ISNULL(b.ba_name, N'') AS message
    FROM (SELECT 1 AS x) o
    LEFT JOIN dbo.Shops s ON s.s_id = @shop
    LEFT JOIN dbo.BankAccounts b ON b.ba_id = s.s_collection_account AND b.ba_active_yn = 'Y';
END;
GO

CREATE OR ALTER PROCEDURE dbo.setShopCollectionAccount
    @shop    INT,
    @account INT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.Shops WHERE s_id = @shop)
    BEGIN SELECT 0 AS id, 'Shop not found' AS message; RETURN; END;
    SET @account = NULLIF(@account, 0);
    IF @account IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.BankAccounts
        WHERE ba_id = @account AND ba_active_yn = 'Y' AND (ba_shop IS NULL OR ba_shop = @shop))
    BEGIN SELECT 0 AS id, 'Choose an active bank account of this shop' AS message; RETURN; END;
    UPDATE dbo.Shops SET s_collection_account = @account WHERE s_id = @shop;
    -- Today's open day follows the new account when it has none yet.
    UPDATE dbo.DailyCash SET dc_collection_account = @account
    WHERE dc_shop = @shop AND dc_status = 'Open' AND dc_collection_account IS NULL AND @account IS NOT NULL;
    SELECT @shop AS id, 'Saved' AS message;
END;
GO
