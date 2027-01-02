/*
    Accounts — Bank Accounts, Expenses, Purchase Money, Daily Cash register and Bank Ledger.
    Pages: bank-accounts, expenses, purchase-money, daily-cash, bank-ledger  (menu Accounts)
    API  : BankAccountController -> IBankAccount (incl. ledger), ExpenseController -> IExpense,
           PurchaseAdvanceController -> IPurchaseAdvance, DailyCashController -> IDailyCash
    Safe to re-run. Afterwards re-run create_money_book.sql: it replaces fn_bankMovements, recalcDailyCash and getDailyCash.

    Denomination JSON : [{"t":"N","d":500,"c":3}, {"t":"C","d":10,"c":4}]   t = N(ote) / C(oin)
    Bank balance JSON : [{"a":1,"o":15000.00,"c":17250.50}]                  a = account, o = opening, c = closing

    Daily cash (recalculated by dbo.recalcDailyCash whenever the day or one of its expenses changes):
      Expected cash = opening cash + ERP cash - cash expenses - cash deposited - savings taken from cash
                      - purchase money (cash taken that day - cash balance returned that day)
      Expected bank = bank opening + ERP bank + cash deposited - bank expenses - savings taken from bank
                      + savings put into a tracked bank account
                      - purchase money (bank taken that day - bank balance returned that day)
      Difference    = actual (counted / entered) - expected   (negative = short, positive = excess)
      Cash expenses = Expenses of the shop + date paid in Cash
      Bank expenses = Expenses of the shop + date paid from one of the day's bank accounts

    Bank ledger (dbo.fn_bankMovements): credits = card/UPI collections (dc_collection_account), cash deposits,
      savings received, purchase balance returned; debits = expenses paid from the account, savings taken from
      the collection account, purchase money taken.

    Purchase money (dbo.PurchaseAdvances): money taken from cash and/or a bank account to go and buy stock.
      Taken on pa_date (cash drawer / bank account go down). When the purchase is done it is settled on
      pa_settle_date: purchase amount + balance returned to cash + balance returned to a bank account
      must equal the money taken. Returned money goes back into the drawer / account on the settle date.
      Spent = supplier bills paid (dbo.PurchaseAdvanceBills, with bill copy file) + trip expenses (travel, food …)
      stored in dbo.Expenses with ex_payment_mode 'Purchase' and ex_purchase_advance — excluded from Daily Cash
      and the ledger (already counted when the money was taken), managed only from the Purchase Money page.
      Ledger balance = ba_opening_balance + credits - debits. Closing balances entered in Daily Cash appear as
      'Balance check' rows (no amount) so the entered and ledger balances can be compared.
*/
SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
GO

-- ─── Tables ─────────────────────────────────────────────────
IF OBJECT_ID('dbo.BankAccounts', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.BankAccounts
    (
        ba_id              INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_BankAccounts PRIMARY KEY,
        ba_name            NVARCHAR(100) NOT NULL,
        ba_bank_name       NVARCHAR(100) NULL,
        ba_account_no      NVARCHAR(50)  NULL,
        ba_ifsc            NVARCHAR(20)  NULL,
        ba_branch          NVARCHAR(100) NULL,
        ba_type            VARCHAR(10)   NOT NULL CONSTRAINT DF_BankAccounts_Type DEFAULT ('Current')
                                         CONSTRAINT CK_BankAccounts_Type CHECK (ba_type IN ('Current', 'Savings')),
        ba_opening_balance DECIMAL(14,2) NOT NULL CONSTRAINT DF_BankAccounts_Opening DEFAULT (0),
        ba_shop            INT           NULL,      -- Shops.s_id, NULL = used by all shops
        ba_remarks         NVARCHAR(500) NULL,
        ba_active_yn       CHAR(1)       NOT NULL CONSTRAINT DF_BankAccounts_ActiveYn DEFAULT ('Y'),
        ba_cre_by          INT           NULL,
        ba_cre_date        DATETIME      NOT NULL CONSTRAINT DF_BankAccounts_CreDate DEFAULT (dbo.GetGulfTime()),
        CONSTRAINT UQ_BankAccounts_Name UNIQUE (ba_name)
    );
END;
GO

IF OBJECT_ID('dbo.Expenses', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.Expenses
    (
        ex_id           INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Expenses PRIMARY KEY,
        ex_date         DATE          NOT NULL,
        ex_shop         INT           NOT NULL CONSTRAINT FK_Expenses_Shop REFERENCES dbo.Shops(s_id),
        ex_category     INT           NULL,      -- MasterData.md_id (md_type = 'Expense Category')
        ex_description  NVARCHAR(300) NOT NULL,
        ex_paid_to      NVARCHAR(200) NULL,
        ex_amount       DECIMAL(14,2) NOT NULL CONSTRAINT CK_Expenses_Amount CHECK (ex_amount > 0),
        ex_payment_mode VARCHAR(10)   NOT NULL CONSTRAINT DF_Expenses_Mode DEFAULT ('Cash')
                                      CONSTRAINT CK_Expenses_Mode CHECK (ex_payment_mode IN ('Cash', 'Bank')),
        ex_account      INT           NULL CONSTRAINT FK_Expenses_Account REFERENCES dbo.BankAccounts(ba_id),
        ex_reference    NVARCHAR(100) NULL,      -- bill / cheque / UTR number
        ex_remarks      NVARCHAR(500) NULL,
        ex_cre_by       INT           NULL,
        ex_cre_date     DATETIME      NOT NULL CONSTRAINT DF_Expenses_CreDate DEFAULT (dbo.GetGulfTime()),
        ex_upd_by       INT           NULL,
        ex_upd_date     DATETIME      NULL
    );
    CREATE INDEX IX_Expenses_ShopDate ON dbo.Expenses (ex_shop, ex_date);
    CREATE INDEX IX_Expenses_Account ON dbo.Expenses (ex_account) WHERE ex_account IS NOT NULL;
END;
GO

IF OBJECT_ID('dbo.DailyCash', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.DailyCash
    (
        dc_id                 INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_DailyCash PRIMARY KEY,
        dc_shop               INT           NOT NULL CONSTRAINT FK_DailyCash_Shop REFERENCES dbo.Shops(s_id),
        dc_date               DATE          NOT NULL,
        dc_status             VARCHAR(10)   NOT NULL CONSTRAINT DF_DailyCash_Status DEFAULT ('Open')
                                            CONSTRAINT CK_DailyCash_Status CHECK (dc_status IN ('Open', 'Closed')),
        dc_opening_denoms     NVARCHAR(MAX) NULL,
        dc_opening_cash       DECIMAL(14,2) NOT NULL CONSTRAINT DF_DailyCash_OpeningCash DEFAULT (0),
        dc_closing_denoms     NVARCHAR(MAX) NULL,
        dc_closing_cash       DECIMAL(14,2) NULL,
        dc_erp_cash           DECIMAL(14,2) NOT NULL CONSTRAINT DF_DailyCash_ErpCash DEFAULT (0),
        dc_erp_bank           DECIMAL(14,2) NOT NULL CONSTRAINT DF_DailyCash_ErpBank DEFAULT (0),
        dc_collection_account INT           NULL CONSTRAINT FK_DailyCash_CollectionAccount REFERENCES dbo.BankAccounts(ba_id),
        dc_expenses           DECIMAL(14,2) NOT NULL CONSTRAINT DF_DailyCash_Expenses DEFAULT (0),   -- cash expenses (from Expenses)
        dc_bank_expenses      DECIMAL(14,2) NOT NULL CONSTRAINT DF_DailyCash_BankExpenses DEFAULT (0),
        dc_bank_deposit       DECIMAL(14,2) NOT NULL CONSTRAINT DF_DailyCash_Deposit DEFAULT (0),
        dc_deposit_account    INT           NULL CONSTRAINT FK_DailyCash_DepositAccount REFERENCES dbo.BankAccounts(ba_id),
        dc_savings            DECIMAL(14,2) NOT NULL CONSTRAINT DF_DailyCash_Savings DEFAULT (0),
        dc_savings_source     VARCHAR(10)   NOT NULL CONSTRAINT DF_DailyCash_SavingsSource DEFAULT ('Cash')
                                            CONSTRAINT CK_DailyCash_SavingsSource CHECK (dc_savings_source IN ('Cash', 'Bank')),
        dc_savings_account    INT           NULL CONSTRAINT FK_DailyCash_SavingsAccount REFERENCES dbo.BankAccounts(ba_id), -- NULL = savings box
        dc_bank_opening       DECIMAL(14,2) NOT NULL CONSTRAINT DF_DailyCash_BankOpening DEFAULT (0),
        dc_bank_closing       DECIMAL(14,2) NULL,
        dc_expected_cash      DECIMAL(14,2) NULL,
        dc_cash_difference    DECIMAL(14,2) NULL,
        dc_expected_bank      DECIMAL(14,2) NULL,
        dc_bank_difference    DECIMAL(14,2) NULL,
        dc_remarks            NVARCHAR(500) NULL,
        dc_cre_by             INT           NULL,
        dc_cre_date           DATETIME      NOT NULL CONSTRAINT DF_DailyCash_CreDate DEFAULT (dbo.GetGulfTime()),
        dc_upd_by             INT           NULL,
        dc_upd_date           DATETIME      NULL,
        dc_closed_by          INT           NULL,
        dc_closed_date        DATETIME      NULL,
        CONSTRAINT UQ_DailyCash_ShopDate UNIQUE (dc_shop, dc_date)
    );
END;
GO

IF OBJECT_ID('dbo.PurchaseAdvances', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.PurchaseAdvances
    (
        pa_id              INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_PurchaseAdvances PRIMARY KEY,
        pa_date            DATE          NOT NULL,                -- day the money was taken
        pa_shop            INT           NOT NULL CONSTRAINT FK_PurchaseAdvances_Shop REFERENCES dbo.Shops(s_id),
        pa_person          NVARCHAR(100) NULL,                    -- who took the money
        pa_purpose         NVARCHAR(300) NULL,
        pa_supplier        INT           NULL,                    -- Suppliers.s_id (optional)
        pa_cash_taken      DECIMAL(14,2) NOT NULL CONSTRAINT DF_PurchaseAdvances_Cash DEFAULT (0),
        pa_bank_taken      DECIMAL(14,2) NOT NULL CONSTRAINT DF_PurchaseAdvances_Bank DEFAULT (0),
        pa_bank_account    INT           NULL CONSTRAINT FK_PurchaseAdvances_Account REFERENCES dbo.BankAccounts(ba_id),
        pa_bank_reference  NVARCHAR(100) NULL,                    -- withdrawal / UTR / cheque no
        pa_status          VARCHAR(10)   NOT NULL CONSTRAINT DF_PurchaseAdvances_Status DEFAULT ('Open')
                                         CONSTRAINT CK_PurchaseAdvances_Status CHECK (pa_status IN ('Open', 'Settled')),
        pa_settle_date     DATE          NULL,
        pa_purchase_amount DECIMAL(14,2) NULL,                    -- actually spent on the purchase
        pa_bill_no         NVARCHAR(100) NULL,
        pa_cash_returned   DECIMAL(14,2) NOT NULL CONSTRAINT DF_PurchaseAdvances_CashRet DEFAULT (0),
        pa_bank_returned   DECIMAL(14,2) NOT NULL CONSTRAINT DF_PurchaseAdvances_BankRet DEFAULT (0),
        pa_return_account  INT           NULL CONSTRAINT FK_PurchaseAdvances_ReturnAccount REFERENCES dbo.BankAccounts(ba_id),
        pa_remarks         NVARCHAR(500) NULL,
        pa_cre_by          INT           NULL,
        pa_cre_date        DATETIME      NOT NULL CONSTRAINT DF_PurchaseAdvances_CreDate DEFAULT (dbo.GetGulfTime()),
        pa_upd_by          INT           NULL,
        pa_upd_date        DATETIME      NULL,
        CONSTRAINT CK_PurchaseAdvances_Amounts CHECK (pa_cash_taken >= 0 AND pa_bank_taken >= 0
                                                      AND pa_cash_returned >= 0 AND pa_bank_returned >= 0)
    );
    CREATE INDEX IX_PurchaseAdvances_ShopDate ON dbo.PurchaseAdvances (pa_shop, pa_date);
    CREATE INDEX IX_PurchaseAdvances_ShopSettle ON dbo.PurchaseAdvances (pa_shop, pa_settle_date) WHERE pa_settle_date IS NOT NULL;
END;
GO

-- Money book: the pot the cash was taken from (NULL = cash box) and the pot the cash balance went back to
-- (NULL = the same pot). Set by setPurchaseAdvancePots (create_money_book.sql).
IF COL_LENGTH('dbo.PurchaseAdvances', 'pa_pot') IS NULL ALTER TABLE dbo.PurchaseAdvances ADD pa_pot INT NULL;
IF COL_LENGTH('dbo.PurchaseAdvances', 'pa_return_pot') IS NULL ALTER TABLE dbo.PurchaseAdvances ADD pa_return_pot INT NULL;
IF COL_LENGTH('dbo.PurchaseAdvances', 'pa_extra_pots') IS NULL ALTER TABLE dbo.PurchaseAdvances ADD pa_extra_pots NVARCHAR(MAX) NULL;
IF COL_LENGTH('dbo.PurchaseAdvances', 'pa_take_denoms') IS NULL ALTER TABLE dbo.PurchaseAdvances ADD pa_take_denoms NVARCHAR(MAX) NULL;
IF COL_LENGTH('dbo.PurchaseAdvances', 'pa_return_denoms') IS NULL ALTER TABLE dbo.PurchaseAdvances ADD pa_return_denoms NVARCHAR(MAX) NULL;
GO

IF OBJECT_ID('dbo.PurchaseAdvanceBills', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.PurchaseAdvanceBills
    (
        pab_id            INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_PurchaseAdvanceBills PRIMARY KEY,
        pab_advance       INT           NOT NULL CONSTRAINT FK_PurchaseAdvanceBills_Advance
                                        REFERENCES dbo.PurchaseAdvances(pa_id) ON DELETE CASCADE,
        pab_date          DATE          NOT NULL,
        pab_supplier      INT           NULL,          -- Suppliers.s_id when the name matches a supplier
        pab_supplier_name NVARCHAR(200) NOT NULL,
        pab_bill_no       NVARCHAR(100) NULL,
        pab_bill_amount   DECIMAL(14,2) NOT NULL,
        pab_paid_amount   DECIMAL(14,2) NOT NULL CONSTRAINT DF_PurchaseAdvanceBills_Paid DEFAULT (0),  -- paid from the purchase money
        pab_details       NVARCHAR(500) NULL,
        pab_file_path     NVARCHAR(260) NULL,          -- stored file name (server attachment folder)
        pab_file_name     NVARCHAR(260) NULL,          -- original file name
        pab_cre_by        INT           NULL,
        pab_cre_date      DATETIME      NOT NULL CONSTRAINT DF_PurchaseAdvanceBills_CreDate DEFAULT (dbo.GetGulfTime()),
        pab_upd_by        INT           NULL,
        pab_upd_date      DATETIME      NULL,
        CONSTRAINT CK_PurchaseAdvanceBills_Amounts CHECK (pab_bill_amount > 0 AND pab_paid_amount >= 0)
    );
    CREATE INDEX IX_PurchaseAdvanceBills_Advance ON dbo.PurchaseAdvanceBills (pab_advance);
END;
GO

-- Ledger posting of a settled purchase (the recommended voucher was entered in the accounts / books)
IF COL_LENGTH('dbo.PurchaseAdvances', 'pa_posted_yn') IS NULL
    ALTER TABLE dbo.PurchaseAdvances ADD
        pa_posted_yn   CHAR(1)      NOT NULL CONSTRAINT DF_PurchaseAdvances_Posted DEFAULT ('N') WITH VALUES,
        pa_voucher_no  NVARCHAR(50) NULL,
        pa_posted_date DATE         NULL,
        pa_posted_by   INT          NULL;
GO

-- Expenses paid out of purchase money (travel, food, …): ex_payment_mode 'Purchase' + ex_purchase_advance
IF COL_LENGTH('dbo.Expenses', 'ex_purchase_advance') IS NULL
    ALTER TABLE dbo.Expenses ADD ex_purchase_advance INT NULL
        CONSTRAINT FK_Expenses_PurchaseAdvance REFERENCES dbo.PurchaseAdvances(pa_id);
IF EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = 'CK_Expenses_Mode' AND definition NOT LIKE '%Purchase%')
    ALTER TABLE dbo.Expenses DROP CONSTRAINT CK_Expenses_Mode;
IF NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = 'CK_Expenses_Mode')
    ALTER TABLE dbo.Expenses ADD CONSTRAINT CK_Expenses_Mode CHECK (ex_payment_mode IN ('Cash', 'Bank', 'Purchase'));
GO

-- Upgrade: DailyCash created before Expenses / ledger existed
IF COL_LENGTH('dbo.DailyCash', 'dc_bank_expenses') IS NULL
    ALTER TABLE dbo.DailyCash ADD dc_bank_expenses DECIMAL(14,2) NOT NULL
        CONSTRAINT DF_DailyCash_BankExpenses DEFAULT (0) WITH VALUES;
IF COL_LENGTH('dbo.DailyCash', 'dc_collection_account') IS NULL
    ALTER TABLE dbo.DailyCash ADD dc_collection_account INT NULL
        CONSTRAINT FK_DailyCash_CollectionAccount REFERENCES dbo.BankAccounts(ba_id);
IF COL_LENGTH('dbo.DailyCash', 'dc_purchase_cash') IS NULL
    ALTER TABLE dbo.DailyCash ADD dc_purchase_cash DECIMAL(14,2) NOT NULL
        CONSTRAINT DF_DailyCash_PurchaseCash DEFAULT (0) WITH VALUES;      -- cash taken - cash returned
IF COL_LENGTH('dbo.DailyCash', 'dc_purchase_bank') IS NULL
    ALTER TABLE dbo.DailyCash ADD dc_purchase_bank DECIMAL(14,2) NOT NULL
        CONSTRAINT DF_DailyCash_PurchaseBank DEFAULT (0) WITH VALUES;      -- bank taken - bank returned
GO

IF OBJECT_ID('dbo.DailyCashBank', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.DailyCashBank
    (
        dcb_id              INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_DailyCashBank PRIMARY KEY,
        dcb_daily_cash      INT           NOT NULL CONSTRAINT FK_DailyCashBank_DailyCash REFERENCES dbo.DailyCash(dc_id) ON DELETE CASCADE,
        dcb_account         INT           NOT NULL CONSTRAINT FK_DailyCashBank_Account REFERENCES dbo.BankAccounts(ba_id),
        dcb_opening_balance DECIMAL(14,2) NOT NULL CONSTRAINT DF_DailyCashBank_Opening DEFAULT (0),
        dcb_closing_balance DECIMAL(14,2) NULL,
        CONSTRAINT UQ_DailyCashBank UNIQUE (dcb_daily_cash, dcb_account)
    );
END;
GO

-- ─── Seed data ──────────────────────────────────────────────
-- Daily savings target (default savings amount when a day is opened)
IF NOT EXISTS (SELECT 1 FROM dbo.Constants WHERE cn_key = 'DAILY_SAVINGS_TARGET')
    INSERT INTO dbo.Constants (cn_key, cn_name, cn_value_type, cn_value, cn_description, cn_cre_by, cn_cre_date)
    VALUES ('DAILY_SAVINGS_TARGET', 'Daily Savings Target', 'Number', '0',
            'Amount to set aside as savings every day (default for the Daily Cash savings field)', 1, dbo.GetGulfTime());
GO

-- Ledger (account) names used in the recommended purchase vouchers — rename to match your books
INSERT INTO dbo.Constants (cn_key, cn_name, cn_value_type, cn_value, cn_description, cn_cre_by, cn_cre_date)
SELECT v.k, v.n, 'Text', v.v, v.d, 1, dbo.GetGulfTime()
FROM (VALUES
    ('LEDGER_PURCHASE_ACCOUNT', 'Ledger: Purchase Account', 'Purchase Account',
     'Ledger debited with supplier bill amounts in the recommended purchase voucher'),
    ('LEDGER_PURCHASE_ADVANCE', 'Ledger: Purchase Advance', 'Purchase Advance (Imprest)',
     'Ledger that holds money taken for a purchase until it is spent or returned (detailed vouchers)'),
    ('LEDGER_CASH_ACCOUNT', 'Ledger: Cash', 'Cash in Hand',
     'Cash ledger used in the recommended purchase vouchers')) v(k, n, v, d)
WHERE NOT EXISTS (SELECT 1 FROM dbo.Constants WHERE cn_key = v.k);
GO

-- Expense categories are single items (no 'A & B'). Older combined ones are renamed to their first / main part
-- (expenses keep their category); the other part is added as its own category.
IF EXISTS (SELECT 1 FROM dbo.MasterData WHERE md_type = 'Expense Category' AND md_name = 'Transport & Courier')
BEGIN
    DELETE m FROM dbo.MasterData m
    WHERE m.md_type = 'Expense Category' AND m.md_name = 'Transport'
      AND NOT EXISTS (SELECT 1 FROM dbo.Expenses e WHERE e.ex_category = m.md_id);
    IF NOT EXISTS (SELECT 1 FROM dbo.MasterData WHERE md_type = 'Expense Category' AND md_name = 'Transport')
        UPDATE dbo.MasterData SET md_name = 'Transport' WHERE md_type = 'Expense Category' AND md_name = 'Transport & Courier';
END;
UPDATE m SET md_name = v.new_name
FROM dbo.MasterData m
JOIN (VALUES ('Tea & Snacks', 'Snacks'), ('Salary & Wages', 'Salary'), ('Repairs & Maintenance', 'Repairs'),
             ('Telephone & Internet', 'Telephone'), ('Food & Stay', 'Food')) v(old_name, new_name) ON v.old_name = m.md_name
WHERE m.md_type = 'Expense Category'
  AND NOT EXISTS (SELECT 1 FROM dbo.MasterData x WHERE x.md_type = 'Expense Category' AND x.md_name = v.new_name);

INSERT INTO dbo.MasterData (md_name, md_active_yn, md_type, md_cre_by, md_cre_date)
SELECT v.n, 'Y', 'Expense Category', 1, dbo.GetGulfTime()
FROM (VALUES ('Rent'), ('Electricity'), ('Salary'), ('Wages'), ('Tea'), ('Snacks'), ('Food'), ('Stay'), ('Travel'),
             ('Transport'), ('Courier'), ('Packing Material'), ('Repairs'), ('Maintenance'), ('Shop Supplies'),
             ('Telephone'), ('Internet'), ('Bank Charges'), ('Marketing'), ('Miscellaneous')) v(n)
WHERE NOT EXISTS (SELECT 1 FROM dbo.MasterData WHERE md_type = 'Expense Category' AND md_name = v.n);
GO

-- ─── Bank movements (single source for ledger + balances) ───
CREATE OR ALTER FUNCTION dbo.fn_bankMovements (@account INT)
RETURNS TABLE
AS
RETURN
(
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
    SELECT d.dc_date, 9, N'Balance check', N'Closing balance entered in Daily Cash',
           s.s_name, CONCAT(N'Daily Cash #', d.dc_id), 0, 0, b.dcb_closing_balance, d.dc_id
    FROM dbo.DailyCashBank b
    JOIN dbo.DailyCash d ON d.dc_id = b.dcb_daily_cash
    JOIN dbo.Shops s ON s.s_id = d.dc_shop
    WHERE b.dcb_account = @account AND b.dcb_closing_balance IS NOT NULL
);
GO

-- ─── Bank accounts ──────────────────────────────────────────
-- ba_ledger_balance  = opening balance + all ledger movements
-- ba_current_balance = latest balance entered in Daily Cash (closing, else opening), else the opening balance
CREATE OR ALTER PROCEDURE dbo.getBankAccounts
    @shop INT = 0
AS
BEGIN
    SET NOCOUNT ON;
    SELECT b.*,
           s.s_name                                            AS ba_shop_name,
           b.ba_opening_balance + ISNULL(mv.net, 0)            AS ba_ledger_balance,
           ISNULL(lb.balance, b.ba_opening_balance)            AS ba_current_balance,
           lb.dc_date                                          AS ba_balance_date,
           ISNULL(sv.total, 0)                                 AS ba_total_savings,
           u.u_name                                            AS ba_cre_by_name
    FROM dbo.BankAccounts b
    LEFT JOIN dbo.Shops s ON s.s_id = b.ba_shop
    LEFT JOIN dbo.Users u ON u.u_id = b.ba_cre_by
    OUTER APPLY (SELECT SUM(m.mv_credit - m.mv_debit) AS net FROM dbo.fn_bankMovements(b.ba_id) m) mv
    OUTER APPLY (SELECT TOP 1 ISNULL(x.dcb_closing_balance, x.dcb_opening_balance) AS balance, d.dc_date
                 FROM dbo.DailyCashBank x
                 JOIN dbo.DailyCash d ON d.dc_id = x.dcb_daily_cash
                 WHERE x.dcb_account = b.ba_id
                 ORDER BY d.dc_date DESC) lb
    OUTER APPLY (SELECT SUM(d.dc_savings) AS total
                 FROM dbo.DailyCash d WHERE d.dc_savings_account = b.ba_id) sv
    WHERE (@shop = 0 OR b.ba_shop IS NULL OR b.ba_shop = @shop)
    ORDER BY b.ba_active_yn DESC, b.ba_name;
END;
GO

CREATE OR ALTER PROCEDURE dbo.getBankAccount
    @id INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT b.*,
           s.s_name                 AS ba_shop_name,
           b.ba_opening_balance     AS ba_ledger_balance,
           b.ba_opening_balance     AS ba_current_balance,
           CAST(NULL AS DATE)       AS ba_balance_date,
           CAST(0 AS DECIMAL(14,2)) AS ba_total_savings,
           u.u_name                 AS ba_cre_by_name
    FROM dbo.BankAccounts b
    LEFT JOIN dbo.Shops s ON s.s_id = b.ba_shop
    LEFT JOIN dbo.Users u ON u.u_id = b.ba_cre_by
    WHERE b.ba_id = @id;
END;
GO

CREATE OR ALTER PROCEDURE dbo.createOrUpdateBankAccount
    @ba_id              INT,
    @ba_name            NVARCHAR(100),
    @ba_bank_name       NVARCHAR(100),
    @ba_account_no      NVARCHAR(50),
    @ba_ifsc            NVARCHAR(20),
    @ba_branch          NVARCHAR(100),
    @ba_type            VARCHAR(10),
    @ba_opening_balance DECIMAL(14,2),
    @ba_shop            INT,
    @ba_remarks         NVARCHAR(500),
    @ba_active_yn       CHAR(1),
    @ba_cre_by          INT
AS
BEGIN
    SET NOCOUNT ON;
    SET @ba_name      = NULLIF(LTRIM(RTRIM(@ba_name)), '');
    SET @ba_shop      = NULLIF(@ba_shop, 0);
    SET @ba_type      = ISNULL(NULLIF(@ba_type, ''), 'Current');
    SET @ba_active_yn = ISNULL(NULLIF(@ba_active_yn, ''), 'Y');
    SET @ba_ifsc      = UPPER(NULLIF(LTRIM(RTRIM(@ba_ifsc)), ''));

    IF @ba_name IS NULL
    BEGIN SELECT 0 AS id, 'Please enter the account name' AS message; RETURN; END;

    IF EXISTS (SELECT 1 FROM dbo.BankAccounts WHERE ba_name = @ba_name AND ba_id <> ISNULL(@ba_id, 0))
    BEGIN SELECT 0 AS id, 'An account with this name already exists' AS message; RETURN; END;

    IF ISNULL(@ba_id, 0) = 0
    BEGIN
        INSERT INTO dbo.BankAccounts (ba_name, ba_bank_name, ba_account_no, ba_ifsc, ba_branch, ba_type,
                                      ba_opening_balance, ba_shop, ba_remarks, ba_active_yn, ba_cre_by, ba_cre_date)
        VALUES (@ba_name, @ba_bank_name, @ba_account_no, @ba_ifsc, @ba_branch, @ba_type,
                ISNULL(@ba_opening_balance, 0), @ba_shop, @ba_remarks, @ba_active_yn, @ba_cre_by, dbo.GetGulfTime());
        SELECT CAST(SCOPE_IDENTITY() AS INT) AS id, 'Success' AS message;
    END
    ELSE
    BEGIN
        UPDATE dbo.BankAccounts
        SET ba_name = @ba_name, ba_bank_name = @ba_bank_name, ba_account_no = @ba_account_no, ba_ifsc = @ba_ifsc,
            ba_branch = @ba_branch, ba_type = @ba_type, ba_opening_balance = ISNULL(@ba_opening_balance, 0),
            ba_shop = @ba_shop, ba_remarks = @ba_remarks, ba_active_yn = @ba_active_yn
        WHERE ba_id = @ba_id;
        SELECT @ba_id AS id, 'Success' AS message;
    END;
END;
GO

CREATE OR ALTER PROCEDURE dbo.deleteBankAccount
    @id INT
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM dbo.DailyCashBank WHERE dcb_account = @id)
       OR EXISTS (SELECT 1 FROM dbo.DailyCash WHERE dc_deposit_account = @id OR dc_savings_account = @id OR dc_collection_account = @id)
       OR EXISTS (SELECT 1 FROM dbo.Expenses WHERE ex_account = @id)
       OR EXISTS (SELECT 1 FROM dbo.PurchaseAdvances WHERE pa_bank_account = @id OR pa_return_account = @id)
    BEGIN SELECT 0 AS id, 'This account has transactions. Mark it Inactive instead.' AS message; RETURN; END;

    DELETE FROM dbo.BankAccounts WHERE ba_id = @id;
    SELECT @id AS id, 'Success' AS message;
END;
GO

-- Ledger of one account: opening row, movements in the period with running balance, balance checks.
CREATE OR ALTER PROCEDURE dbo.getBankLedger
    @account   INT,
    @from_date DATE = NULL,
    @to_date   DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @from DATE = ISNULL(@from_date, '19000101'), @to DATE = ISNULL(@to_date, '99991231');

    DECLARE @opening DECIMAL(14,2) =
        ISNULL((SELECT ba_opening_balance FROM dbo.BankAccounts WHERE ba_id = @account), 0)
      + ISNULL((SELECT SUM(mv_credit - mv_debit) FROM dbo.fn_bankMovements(@account) WHERE mv_date < @from), 0);

    ;WITH r AS
    (
        SELECT m.*, ROW_NUMBER() OVER (ORDER BY m.mv_date, m.mv_sort, m.mv_source) AS rn
        FROM dbo.fn_bankMovements(@account) m
        WHERE m.mv_date BETWEEN @from AND @to
    ),
    b AS
    (
        SELECT r.*, @opening + SUM(r.mv_credit - r.mv_debit) OVER (ORDER BY r.rn ROWS UNBOUNDED PRECEDING) AS balance
        FROM r
    )
    SELECT 0 AS bl_row, @from_date AS bl_date, N'Opening' AS bl_type, N'Opening balance' AS bl_description,
           CAST(NULL AS NVARCHAR(200)) AS bl_shop, CAST(NULL AS NVARCHAR(100)) AS bl_reference,
           CAST(NULL AS DECIMAL(14,2)) AS bl_debit, CAST(NULL AS DECIMAL(14,2)) AS bl_credit,
           @opening AS bl_balance, CAST(NULL AS DECIMAL(14,2)) AS bl_entered_balance, CAST(NULL AS DECIMAL(14,2)) AS bl_difference
    UNION ALL
    SELECT rn, mv_date, mv_type, mv_description, mv_shop, mv_reference,
           NULLIF(mv_debit, 0), NULLIF(mv_credit, 0), balance,
           mv_entered, mv_entered - balance
    FROM b
    ORDER BY bl_row;
END;
GO

-- ─── Daily cash ─────────────────────────────────────────────
-- Recomputes expenses, bank totals, expected amounts and differences from stored inputs.
CREATE OR ALTER PROCEDURE dbo.recalcDailyCash
    @dc_id INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @shop INT, @date DATE;
    SELECT @shop = dc_shop, @date = dc_date FROM dbo.DailyCash WHERE dc_id = @dc_id;
    IF @shop IS NULL RETURN;

    DECLARE @cash_exp DECIMAL(14,2) = ISNULL((SELECT SUM(ex_amount) FROM dbo.Expenses
        WHERE ex_shop = @shop AND ex_date = @date AND ex_payment_mode = 'Cash'), 0);
    DECLARE @bank_exp DECIMAL(14,2) = ISNULL((SELECT SUM(e.ex_amount) FROM dbo.Expenses e
        JOIN dbo.DailyCashBank b ON b.dcb_daily_cash = @dc_id AND b.dcb_account = e.ex_account
        WHERE e.ex_shop = @shop AND e.ex_date = @date AND e.ex_payment_mode = 'Bank'), 0);

    -- Purchase money: taken on the day minus balance returned on the day
    DECLARE @pur_cash DECIMAL(14,2) =
        ISNULL((SELECT SUM(pa_cash_taken) FROM dbo.PurchaseAdvances WHERE pa_shop = @shop AND pa_date = @date), 0)
      - ISNULL((SELECT SUM(pa_cash_returned) FROM dbo.PurchaseAdvances
                WHERE pa_shop = @shop AND pa_settle_date = @date AND pa_status = 'Settled'), 0);
    DECLARE @pur_bank DECIMAL(14,2) =
        ISNULL((SELECT SUM(p.pa_bank_taken) FROM dbo.PurchaseAdvances p
                JOIN dbo.DailyCashBank b ON b.dcb_daily_cash = @dc_id AND b.dcb_account = p.pa_bank_account
                WHERE p.pa_shop = @shop AND p.pa_date = @date), 0)
      - ISNULL((SELECT SUM(p.pa_bank_returned) FROM dbo.PurchaseAdvances p
                JOIN dbo.DailyCashBank b ON b.dcb_daily_cash = @dc_id AND b.dcb_account = p.pa_return_account
                WHERE p.pa_shop = @shop AND p.pa_settle_date = @date AND p.pa_status = 'Settled'), 0);

    UPDATE d
    SET dc_expenses      = @cash_exp,
        dc_bank_expenses = @bank_exp,
        dc_purchase_cash = @pur_cash,
        dc_purchase_bank = @pur_bank,
        dc_bank_opening  = ISNULL(bk.opening, 0),
        dc_bank_closing  = bk.closing,
        dc_expected_cash = d.dc_opening_cash + d.dc_erp_cash - @cash_exp - d.dc_bank_deposit - @pur_cash
                         - CASE WHEN d.dc_savings_source = 'Cash' THEN d.dc_savings ELSE 0 END,
        dc_expected_bank = ISNULL(bk.opening, 0) + d.dc_erp_bank + d.dc_bank_deposit - @bank_exp - @pur_bank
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
END;
GO

-- Recalculates the Daily Cash record of a shop + date, if one exists.
CREATE OR ALTER PROCEDURE dbo.recalcDailyCashFor
    @shop INT,
    @date DATE
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @dc INT = (SELECT dc_id FROM dbo.DailyCash WHERE dc_shop = @shop AND dc_date = @date);
    IF @dc IS NOT NULL EXEC dbo.recalcDailyCash @dc;
END;
GO

CREATE OR ALTER PROCEDURE dbo.getDailyCashList
    @shop      INT  = 0,
    @from_date DATE = NULL,
    @to_date   DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SELECT d.*,
           s.s_name   AS dc_shop_name,
           ca.ba_name AS dc_collection_account_name,
           da.ba_name AS dc_deposit_account_name,
           sa.ba_name AS dc_savings_account_name,
           CAST(0 AS DECIMAL(14,2)) AS dc_savings_target,
           u.u_name   AS dc_cre_by_name,
           cu.u_name  AS dc_closed_by_name
    FROM dbo.DailyCash d
    JOIN dbo.Shops s              ON s.s_id   = d.dc_shop
    LEFT JOIN dbo.BankAccounts ca ON ca.ba_id = d.dc_collection_account
    LEFT JOIN dbo.BankAccounts da ON da.ba_id = d.dc_deposit_account
    LEFT JOIN dbo.BankAccounts sa ON sa.ba_id = d.dc_savings_account
    LEFT JOIN dbo.Users u         ON u.u_id   = d.dc_cre_by
    LEFT JOIN dbo.Users cu        ON cu.u_id  = d.dc_closed_by
    WHERE (@shop = 0 OR d.dc_shop = @shop)
      AND (@from_date IS NULL OR d.dc_date >= @from_date)
      AND (@to_date   IS NULL OR d.dc_date <= @to_date)
    ORDER BY d.dc_date DESC, s.s_name;
END;
GO

-- @id > 0 : that record. @id = 0 : the record for @shop + @date if one exists, otherwise a new-day
-- template: opening count = previous closing count, expenses from Expenses, default collection account.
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

    DECLARE @collection INT =
        (SELECT TOP 1 ba_id FROM dbo.BankAccounts
         WHERE ba_active_yn = 'Y' AND (ba_shop IS NULL OR ba_shop = @shop)
         ORDER BY CASE WHEN ba_type = 'Current' THEN 0 ELSE 1 END, CASE WHEN ba_shop = @shop THEN 0 ELSE 1 END, ba_id);

    DECLARE @cash_exp DECIMAL(14,2) = ISNULL((SELECT SUM(ex_amount) FROM dbo.Expenses
        WHERE ex_shop = @shop AND ex_date = @date AND ex_payment_mode = 'Cash'), 0);
    DECLARE @bank_exp DECIMAL(14,2) = ISNULL((SELECT SUM(e.ex_amount) FROM dbo.Expenses e
        JOIN dbo.BankAccounts b ON b.ba_id = e.ex_account AND b.ba_active_yn = 'Y' AND (b.ba_shop IS NULL OR b.ba_shop = @shop)
        WHERE e.ex_shop = @shop AND e.ex_date = @date AND e.ex_payment_mode = 'Bank'), 0);

    DECLARE @pur_cash DECIMAL(14,2) =
        ISNULL((SELECT SUM(pa_cash_taken) FROM dbo.PurchaseAdvances WHERE pa_shop = @shop AND pa_date = @date), 0)
      - ISNULL((SELECT SUM(pa_cash_returned) FROM dbo.PurchaseAdvances
                WHERE pa_shop = @shop AND pa_settle_date = @date AND pa_status = 'Settled'), 0);
    DECLARE @pur_bank DECIMAL(14,2) =
        ISNULL((SELECT SUM(p.pa_bank_taken) FROM dbo.PurchaseAdvances p
                JOIN dbo.BankAccounts b ON b.ba_id = p.pa_bank_account AND b.ba_active_yn = 'Y' AND (b.ba_shop IS NULL OR b.ba_shop = @shop)
                WHERE p.pa_shop = @shop AND p.pa_date = @date), 0)
      - ISNULL((SELECT SUM(p.pa_bank_returned) FROM dbo.PurchaseAdvances p
                JOIN dbo.BankAccounts b ON b.ba_id = p.pa_return_account AND b.ba_active_yn = 'Y' AND (b.ba_shop IS NULL OR b.ba_shop = @shop)
                WHERE p.pa_shop = @shop AND p.pa_settle_date = @date AND p.pa_status = 'Settled'), 0);

    SELECT 0 AS dc_id, ISNULL(@shop, 0) AS dc_shop, @date AS dc_date, 'Open' AS dc_status,
           @prev_denoms AS dc_opening_denoms, ISNULL(@prev_cash, 0) AS dc_opening_cash,
           CAST(NULL AS NVARCHAR(MAX)) AS dc_closing_denoms, CAST(NULL AS DECIMAL(14,2)) AS dc_closing_cash,
           CAST(0 AS DECIMAL(14,2)) AS dc_erp_cash, CAST(0 AS DECIMAL(14,2)) AS dc_erp_bank,
           @collection AS dc_collection_account,
           @cash_exp AS dc_expenses, @bank_exp AS dc_bank_expenses,
           @pur_cash AS dc_purchase_cash, @pur_bank AS dc_purchase_bank,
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
           CAST(NULL AS NVARCHAR(200)) AS dc_cre_by_name,
           CAST(NULL AS NVARCHAR(200)) AS dc_closed_by_name;
END;
GO

-- Bank balance rows for a day: saved rows, plus every other active account of the shop.
-- Opening defaults to the account's last known balance before the day.
CREATE OR ALTER PROCEDURE dbo.getDailyCashBanks
    @id   INT,
    @shop INT  = 0,
    @date DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF ISNULL(@id, 0) > 0
        SELECT @shop = dc_shop, @date = dc_date FROM dbo.DailyCash WHERE dc_id = @id;
    SET @date = ISNULL(@date, CAST(dbo.GetGulfTime() AS DATE));

    SELECT b.ba_id   AS dcb_account,
           b.ba_name AS dcb_account_name,
           b.ba_bank_name AS dcb_bank_name,
           b.ba_type AS dcb_account_type,
           ISNULL(x.dcb_opening_balance, ISNULL(lb.balance, b.ba_opening_balance)) AS dcb_opening_balance,
           x.dcb_closing_balance
    FROM dbo.BankAccounts b
    LEFT JOIN dbo.DailyCashBank x ON x.dcb_account = b.ba_id AND x.dcb_daily_cash = ISNULL(@id, 0)
    OUTER APPLY (SELECT TOP 1 ISNULL(p.dcb_closing_balance, p.dcb_opening_balance) AS balance
                 FROM dbo.DailyCashBank p
                 JOIN dbo.DailyCash d ON d.dc_id = p.dcb_daily_cash
                 WHERE p.dcb_account = b.ba_id AND d.dc_date < @date
                 ORDER BY d.dc_date DESC) lb
    WHERE x.dcb_id IS NOT NULL
       OR (b.ba_active_yn = 'Y' AND (b.ba_shop IS NULL OR b.ba_shop = @shop))
    ORDER BY b.ba_type, b.ba_name;
END;
GO

-- Expenses are not passed in: they come from dbo.Expenses (see recalcDailyCash).
IF EXISTS (SELECT 1 FROM sys.parameters WHERE object_id = OBJECT_ID('dbo.createOrUpdateDailyCash') AND name = '@dc_expenses')
    DROP PROCEDURE dbo.createOrUpdateDailyCash;
GO
CREATE OR ALTER PROCEDURE dbo.createOrUpdateDailyCash
    @dc_id                 INT,
    @dc_shop               INT,
    @dc_date               DATE,
    @dc_opening_denoms     NVARCHAR(MAX),
    @dc_closing_denoms     NVARCHAR(MAX),
    @dc_erp_cash           DECIMAL(14,2),
    @dc_erp_bank           DECIMAL(14,2),
    @dc_collection_account INT,
    @dc_bank_deposit       DECIMAL(14,2),
    @dc_deposit_account    INT,
    @dc_savings            DECIMAL(14,2),
    @dc_savings_source     VARCHAR(10),
    @dc_savings_account    INT,
    @dc_remarks            NVARCHAR(500),
    @banks                 NVARCHAR(MAX),
    @close_day             CHAR(1),
    @user                  INT
AS
BEGIN
    SET NOCOUNT ON;
    SET @dc_id                 = ISNULL(@dc_id, 0);
    SET @dc_collection_account = NULLIF(@dc_collection_account, 0);
    SET @dc_deposit_account    = NULLIF(@dc_deposit_account, 0);
    SET @dc_savings_account    = NULLIF(@dc_savings_account, 0);
    SET @dc_savings_source     = ISNULL(NULLIF(@dc_savings_source, ''), 'Cash');
    SET @dc_erp_cash           = ISNULL(@dc_erp_cash, 0);
    SET @dc_erp_bank           = ISNULL(@dc_erp_bank, 0);
    SET @dc_bank_deposit       = ISNULL(@dc_bank_deposit, 0);
    SET @dc_savings            = ISNULL(@dc_savings, 0);
    SET @close_day             = ISNULL(NULLIF(@close_day, ''), 'N');
    IF ISJSON(@dc_opening_denoms) <> 1 SET @dc_opening_denoms = NULL;
    IF ISJSON(@dc_closing_denoms) <> 1 SET @dc_closing_denoms = NULL;
    IF ISJSON(@banks) <> 1 SET @banks = '[]';

    IF NOT EXISTS (SELECT 1 FROM dbo.Shops WHERE s_id = @dc_shop)
    BEGIN SELECT 0 AS id, 'Please select a shop' AS message; RETURN; END;
    IF @dc_date IS NULL
    BEGIN SELECT 0 AS id, 'Please enter the date' AS message; RETURN; END;
    IF EXISTS (SELECT 1 FROM dbo.DailyCash WHERE dc_shop = @dc_shop AND dc_date = @dc_date AND dc_id <> @dc_id)
    BEGIN SELECT 0 AS id, 'Cash for this shop and date is already recorded. Open the existing record instead.' AS message; RETURN; END;
    IF @dc_erp_cash < 0 OR @dc_erp_bank < 0 OR @dc_bank_deposit < 0 OR @dc_savings < 0
    BEGIN SELECT 0 AS id, 'Amounts cannot be negative' AS message; RETURN; END;

    DECLARE @bank TABLE (account INT PRIMARY KEY, opening DECIMAL(14,2), closing DECIMAL(14,2));
    INSERT INTO @bank (account, opening, closing)
    SELECT j.a, ISNULL(j.o, 0), j.c
    FROM OPENJSON(@banks) WITH (a INT '$.a', o DECIMAL(14,2) '$.o', c DECIMAL(14,2) '$.c') j
    JOIN dbo.BankAccounts b ON b.ba_id = j.a;

    IF @dc_bank_deposit > 0 AND @dc_deposit_account IS NULL
    BEGIN SELECT 0 AS id, 'Please select the account the cash was deposited to' AS message; RETURN; END;
    IF @dc_deposit_account IS NOT NULL AND NOT EXISTS (SELECT 1 FROM @bank WHERE account = @dc_deposit_account)
    BEGIN SELECT 0 AS id, 'The deposit account must be one of the day''s bank accounts' AS message; RETURN; END;
    IF @dc_erp_bank > 0 AND @dc_collection_account IS NULL AND EXISTS (SELECT 1 FROM @bank)
    BEGIN SELECT 0 AS id, 'Please select the account the card / UPI collections were received in' AS message; RETURN; END;
    IF @dc_collection_account IS NOT NULL AND NOT EXISTS (SELECT 1 FROM @bank WHERE account = @dc_collection_account)
    BEGIN SELECT 0 AS id, 'The collection account must be one of the day''s bank accounts' AS message; RETURN; END;
    IF @dc_savings > 0 AND @dc_savings_source = 'Bank' AND @dc_collection_account IS NULL
    BEGIN SELECT 0 AS id, 'Savings from bank are taken from the collection account. Please select it.' AS message; RETURN; END;

    IF EXISTS (SELECT 1 FROM OPENJSON(ISNULL(@dc_opening_denoms, '[]')) WITH (c INT '$.c') j WHERE j.c < 0)
       OR EXISTS (SELECT 1 FROM OPENJSON(ISNULL(@dc_closing_denoms, '[]')) WITH (c INT '$.c') j WHERE j.c < 0)
    BEGIN SELECT 0 AS id, 'Denomination counts cannot be negative' AS message; RETURN; END;

    IF @close_day = 'Y' AND @dc_closing_denoms IS NULL
    BEGIN SELECT 0 AS id, 'Enter the closing cash count before closing the day' AS message; RETURN; END;
    IF @close_day = 'Y' AND EXISTS (SELECT 1 FROM @bank WHERE closing IS NULL)
    BEGIN SELECT 0 AS id, 'Enter the closing balance of every bank account before closing the day' AS message; RETURN; END;

    DECLARE @opening_cash DECIMAL(14,2) =
        ISNULL((SELECT SUM(j.d * j.c) FROM OPENJSON(ISNULL(@dc_opening_denoms, '[]'))
                WITH (d DECIMAL(10,2) '$.d', c INT '$.c') j WHERE j.c > 0), 0);
    DECLARE @closing_cash DECIMAL(14,2) =
        CASE WHEN @dc_closing_denoms IS NULL THEN NULL
             ELSE ISNULL((SELECT SUM(j.d * j.c) FROM OPENJSON(@dc_closing_denoms)
                          WITH (d DECIMAL(10,2) '$.d', c INT '$.c') j WHERE j.c > 0), 0) END;

    BEGIN TRY
        BEGIN TRAN;

        IF @dc_id = 0
        BEGIN
            INSERT INTO dbo.DailyCash (dc_shop, dc_date, dc_cre_by, dc_cre_date) VALUES (@dc_shop, @dc_date, @user, dbo.GetGulfTime());
            SET @dc_id = CAST(SCOPE_IDENTITY() AS INT);
        END;

        UPDATE dbo.DailyCash
        SET dc_shop = @dc_shop, dc_date = @dc_date,
            dc_opening_denoms = @dc_opening_denoms, dc_opening_cash = @opening_cash,
            dc_closing_denoms = @dc_closing_denoms, dc_closing_cash = @closing_cash,
            dc_erp_cash = @dc_erp_cash, dc_erp_bank = @dc_erp_bank, dc_collection_account = @dc_collection_account,
            dc_bank_deposit = @dc_bank_deposit, dc_deposit_account = @dc_deposit_account,
            dc_savings = @dc_savings, dc_savings_source = @dc_savings_source, dc_savings_account = @dc_savings_account,
            dc_remarks = @dc_remarks,
            dc_status = CASE WHEN @close_day = 'Y' THEN 'Closed' ELSE 'Open' END,
            dc_closed_by = CASE WHEN @close_day = 'Y' THEN @user END,
            dc_closed_date = CASE WHEN @close_day = 'Y' THEN dbo.GetGulfTime() END,
            dc_upd_by = @user, dc_upd_date = dbo.GetGulfTime()
        WHERE dc_id = @dc_id;

        DELETE FROM dbo.DailyCashBank WHERE dcb_daily_cash = @dc_id;
        INSERT INTO dbo.DailyCashBank (dcb_daily_cash, dcb_account, dcb_opening_balance, dcb_closing_balance)
        SELECT @dc_id, account, opening, closing FROM @bank;

        EXEC dbo.recalcDailyCash @dc_id;

        COMMIT;
        SELECT @dc_id AS id, 'Success' AS message;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        SELECT 0 AS id, ERROR_MESSAGE() AS message;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE dbo.deleteDailyCash
    @id INT
AS
BEGIN
    SET NOCOUNT ON;
    DELETE FROM dbo.DailyCash WHERE dc_id = @id;   -- DailyCashBank rows cascade
    SELECT @id AS id, 'Success' AS message;
END;
GO

-- ─── Expenses ───────────────────────────────────────────────
CREATE OR ALTER PROCEDURE dbo.getExpenses
    @shop         INT  = 0,
    @category     INT  = 0,
    @payment_mode VARCHAR(10) = '',
    @account      INT  = 0,
    @from_date    DATE = NULL,
    @to_date      DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SELECT e.*,
           s.s_name  AS ex_shop_name,
           c.md_name AS ex_category_name,
           b.ba_name AS ex_account_name,
           u.u_name  AS ex_cre_by_name
    FROM dbo.Expenses e
    JOIN dbo.Shops s             ON s.s_id  = e.ex_shop
    LEFT JOIN dbo.MasterData c   ON c.md_id = e.ex_category
    LEFT JOIN dbo.BankAccounts b ON b.ba_id = e.ex_account
    LEFT JOIN dbo.Users u        ON u.u_id  = e.ex_cre_by
    WHERE (@shop = 0 OR e.ex_shop = @shop)
      AND (@category = 0 OR e.ex_category = @category)
      AND (ISNULL(@payment_mode, '') = '' OR e.ex_payment_mode = @payment_mode)
      AND (@account = 0 OR e.ex_account = @account)
      AND (@from_date IS NULL OR e.ex_date >= @from_date)
      AND (@to_date   IS NULL OR e.ex_date <= @to_date)
    ORDER BY e.ex_date DESC, e.ex_id DESC;
END;
GO

CREATE OR ALTER PROCEDURE dbo.getExpense
    @id INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT e.*,
           s.s_name  AS ex_shop_name,
           c.md_name AS ex_category_name,
           b.ba_name AS ex_account_name,
           u.u_name  AS ex_cre_by_name
    FROM dbo.Expenses e
    JOIN dbo.Shops s             ON s.s_id  = e.ex_shop
    LEFT JOIN dbo.MasterData c   ON c.md_id = e.ex_category
    LEFT JOIN dbo.BankAccounts b ON b.ba_id = e.ex_account
    LEFT JOIN dbo.Users u        ON u.u_id  = e.ex_cre_by
    WHERE e.ex_id = @id;
END;
GO

CREATE OR ALTER PROCEDURE dbo.createOrUpdateExpense
    @ex_id           INT,
    @ex_date         DATE,
    @ex_shop         INT,
    @ex_category     INT,
    @ex_description  NVARCHAR(300),
    @ex_paid_to      NVARCHAR(200),
    @ex_amount       DECIMAL(14,2),
    @ex_payment_mode VARCHAR(10),
    @ex_account      INT,
    @ex_reference    NVARCHAR(100),
    @ex_remarks      NVARCHAR(500),
    @user            INT
AS
BEGIN
    SET NOCOUNT ON;
    SET @ex_id           = ISNULL(@ex_id, 0);
    SET @ex_category     = NULLIF(@ex_category, 0);
    SET @ex_description  = NULLIF(LTRIM(RTRIM(@ex_description)), '');
    SET @ex_payment_mode = ISNULL(NULLIF(@ex_payment_mode, ''), 'Cash');
    SET @ex_account      = CASE WHEN @ex_payment_mode = 'Bank' THEN NULLIF(@ex_account, 0) END;

    DECLARE @linked INT = (SELECT ex_purchase_advance FROM dbo.Expenses WHERE ex_id = @ex_id);
    IF @linked IS NOT NULL
    BEGIN SELECT 0 AS id, CONCAT('This expense belongs to Purchase Money #', @linked, '. Edit it there.') AS message; RETURN; END;
    IF @ex_payment_mode NOT IN ('Cash', 'Bank')
    BEGIN SELECT 0 AS id, 'Expenses paid from purchase money are added on the Purchase Money page' AS message; RETURN; END;
    IF @ex_date IS NULL
    BEGIN SELECT 0 AS id, 'Please enter the date' AS message; RETURN; END;
    IF NOT EXISTS (SELECT 1 FROM dbo.Shops WHERE s_id = @ex_shop)
    BEGIN SELECT 0 AS id, 'Please select a shop' AS message; RETURN; END;
    IF @ex_category IS NULL
    BEGIN SELECT 0 AS id, 'Please select a category' AS message; RETURN; END;
    IF @ex_description IS NULL
    BEGIN SELECT 0 AS id, 'Please enter a description' AS message; RETURN; END;
    IF ISNULL(@ex_amount, 0) <= 0
    BEGIN SELECT 0 AS id, 'Amount must be greater than zero' AS message; RETURN; END;
    IF @ex_payment_mode = 'Bank' AND @ex_account IS NULL
    BEGIN SELECT 0 AS id, 'Please select the bank account the expense was paid from' AS message; RETURN; END;
    IF @ex_account IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.BankAccounts WHERE ba_id = @ex_account
                                               AND (ba_shop IS NULL OR ba_shop = @ex_shop))
    BEGIN SELECT 0 AS id, 'This bank account does not belong to the selected shop' AS message; RETURN; END;

    -- Daily Cash days affected before and after the change
    DECLARE @old_shop INT, @old_date DATE;
    SELECT @old_shop = ex_shop, @old_date = ex_date FROM dbo.Expenses WHERE ex_id = @ex_id;

    BEGIN TRY
        BEGIN TRAN;
        IF @ex_id = 0
        BEGIN
            INSERT INTO dbo.Expenses (ex_date, ex_shop, ex_category, ex_description, ex_paid_to, ex_amount,
                                      ex_payment_mode, ex_account, ex_reference, ex_remarks, ex_cre_by, ex_cre_date)
            VALUES (@ex_date, @ex_shop, @ex_category, @ex_description, @ex_paid_to, @ex_amount,
                    @ex_payment_mode, @ex_account, @ex_reference, @ex_remarks, @user, dbo.GetGulfTime());
            SET @ex_id = CAST(SCOPE_IDENTITY() AS INT);
        END
        ELSE
        BEGIN
            UPDATE dbo.Expenses
            SET ex_date = @ex_date, ex_shop = @ex_shop, ex_category = @ex_category, ex_description = @ex_description,
                ex_paid_to = @ex_paid_to, ex_amount = @ex_amount, ex_payment_mode = @ex_payment_mode,
                ex_account = @ex_account, ex_reference = @ex_reference, ex_remarks = @ex_remarks,
                ex_upd_by = @user, ex_upd_date = dbo.GetGulfTime()
            WHERE ex_id = @ex_id;
        END;

        EXEC dbo.recalcDailyCashFor @ex_shop, @ex_date;
        IF @old_shop IS NOT NULL EXEC dbo.recalcDailyCashFor @old_shop, @old_date;

        COMMIT;
        SELECT @ex_id AS id, 'Success' AS message;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        SELECT 0 AS id, ERROR_MESSAGE() AS message;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE dbo.deleteExpense
    @id INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @shop INT, @date DATE, @linked INT;
    SELECT @shop = ex_shop, @date = ex_date, @linked = ex_purchase_advance FROM dbo.Expenses WHERE ex_id = @id;
    IF @linked IS NOT NULL
    BEGIN SELECT 0 AS id, CONCAT('This expense belongs to Purchase Money #', @linked, '. Remove it there.') AS message; RETURN; END;
    DELETE FROM dbo.Expenses WHERE ex_id = @id;
    IF @shop IS NOT NULL EXEC dbo.recalcDailyCashFor @shop, @date;
    SELECT @id AS id, 'Success' AS message;
END;
GO

-- ─── Purchase money (taken from cash / bank for a purchase, bills, trip expenses, balance returned) ─
-- Bills  : dbo.PurchaseAdvanceBills — supplier, bill no, bill amount, amount paid from the purchase money, bill copy.
-- Trip expenses (travel, food, …): rows in dbo.Expenses with ex_payment_mode = 'Purchase' and ex_purchase_advance set.
--          They are paid out of the purchase money, so Daily Cash / the bank ledger ignore them (the money already
--          left the drawer / account when it was taken); they still show on the Expenses page and in reports.
-- Spent  = bills paid + trip expenses.  Balance in hand = money taken - spent.
CREATE OR ALTER PROCEDURE dbo.getPurchaseAdvances
    @shop      INT  = 0,
    @status    VARCHAR(10) = '',
    @from_date DATE = NULL,
    @to_date   DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SELECT p.*,
           s.s_name   AS pa_shop_name,
           sp.s_name  AS pa_supplier_name,
           ba.ba_name AS pa_bank_account_name,
           ra.ba_name AS pa_return_account_name,
           p.pa_cash_taken + p.pa_bank_taken                                   AS pa_total_taken,
           p.pa_cash_returned + p.pa_bank_returned                             AS pa_total_returned,
           ISNULL(b.cnt, 0)                                                    AS pa_bill_count,
           ISNULL(b.bill_total, 0)                                             AS pa_bills_amount,
           ISNULL(b.paid_total, 0)                                             AS pa_bills_paid,
           ISNULL(x.total, 0)                                                  AS pa_expense_total,
           ISNULL(b.paid_total, 0) + ISNULL(x.total, 0)                        AS pa_spent,
           p.pa_cash_taken + p.pa_bank_taken - ISNULL(b.paid_total, 0) - ISNULL(x.total, 0) AS pa_balance,
           CASE WHEN p.pa_status = 'Open'
                THEN p.pa_cash_taken + p.pa_bank_taken - ISNULL(b.paid_total, 0) - ISNULL(x.total, 0) ELSE 0 END AS pa_outstanding,
           b.suppliers                                                         AS pa_bill_suppliers,
           u.u_name   AS pa_cre_by_name
    FROM dbo.PurchaseAdvances p
    JOIN dbo.Shops s              ON s.s_id   = p.pa_shop
    LEFT JOIN dbo.Suppliers sp    ON sp.s_id  = p.pa_supplier
    LEFT JOIN dbo.BankAccounts ba ON ba.ba_id = p.pa_bank_account
    LEFT JOIN dbo.BankAccounts ra ON ra.ba_id = p.pa_return_account
    LEFT JOIN dbo.Users u         ON u.u_id   = p.pa_cre_by
    OUTER APPLY (SELECT COUNT(*) AS cnt, SUM(pab_bill_amount) AS bill_total, SUM(pab_paid_amount) AS paid_total,
                        STRING_AGG(CAST(pab_supplier_name AS NVARCHAR(MAX)), N', ') AS suppliers
                 FROM dbo.PurchaseAdvanceBills WHERE pab_advance = p.pa_id) b
    OUTER APPLY (SELECT SUM(ex_amount) AS total FROM dbo.Expenses WHERE ex_purchase_advance = p.pa_id) x
    WHERE (@shop = 0 OR p.pa_shop = @shop)
      -- @status: '' all, 'Open', 'Settled', 'Unposted' (settled, ledger entry not yet posted), 'Posted'
      AND (ISNULL(@status, '') = ''
           OR (@status IN ('Open', 'Settled') AND p.pa_status = @status)
           OR (@status = 'Unposted' AND p.pa_status = 'Settled' AND p.pa_posted_yn = 'N')
           OR (@status = 'Posted' AND p.pa_posted_yn = 'Y'))
      -- open advances always show, whatever the period, so money still out is never hidden
      AND ((@from_date IS NULL OR p.pa_date >= @from_date OR p.pa_status = 'Open')
           AND (@to_date IS NULL OR p.pa_date <= @to_date))
    ORDER BY CASE WHEN p.pa_status = 'Open' THEN 0 ELSE 1 END, p.pa_date DESC, p.pa_id DESC;
END;
GO

CREATE OR ALTER PROCEDURE dbo.getPurchaseAdvance
    @id INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT p.*,
           s.s_name   AS pa_shop_name,
           sp.s_name  AS pa_supplier_name,
           ba.ba_name AS pa_bank_account_name,
           ra.ba_name AS pa_return_account_name,
           p.pa_cash_taken + p.pa_bank_taken                                   AS pa_total_taken,
           p.pa_cash_returned + p.pa_bank_returned                             AS pa_total_returned,
           ISNULL(b.cnt, 0)                                                    AS pa_bill_count,
           ISNULL(b.bill_total, 0)                                             AS pa_bills_amount,
           ISNULL(b.paid_total, 0)                                             AS pa_bills_paid,
           ISNULL(x.total, 0)                                                  AS pa_expense_total,
           ISNULL(b.paid_total, 0) + ISNULL(x.total, 0)                        AS pa_spent,
           p.pa_cash_taken + p.pa_bank_taken - ISNULL(b.paid_total, 0) - ISNULL(x.total, 0) AS pa_balance,
           CASE WHEN p.pa_status = 'Open'
                THEN p.pa_cash_taken + p.pa_bank_taken - ISNULL(b.paid_total, 0) - ISNULL(x.total, 0) ELSE 0 END AS pa_outstanding,
           b.suppliers                                                         AS pa_bill_suppliers,
           u.u_name   AS pa_cre_by_name
    FROM dbo.PurchaseAdvances p
    JOIN dbo.Shops s              ON s.s_id   = p.pa_shop
    LEFT JOIN dbo.Suppliers sp    ON sp.s_id  = p.pa_supplier
    LEFT JOIN dbo.BankAccounts ba ON ba.ba_id = p.pa_bank_account
    LEFT JOIN dbo.BankAccounts ra ON ra.ba_id = p.pa_return_account
    LEFT JOIN dbo.Users u         ON u.u_id   = p.pa_cre_by
    OUTER APPLY (SELECT COUNT(*) AS cnt, SUM(pab_bill_amount) AS bill_total, SUM(pab_paid_amount) AS paid_total,
                        STRING_AGG(CAST(pab_supplier_name AS NVARCHAR(MAX)), N', ') AS suppliers
                 FROM dbo.PurchaseAdvanceBills WHERE pab_advance = p.pa_id) b
    OUTER APPLY (SELECT SUM(ex_amount) AS total FROM dbo.Expenses WHERE ex_purchase_advance = p.pa_id) x
    WHERE p.pa_id = @id;
END;
GO

CREATE OR ALTER PROCEDURE dbo.getPurchaseAdvanceBills
    @id INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT b.* FROM dbo.PurchaseAdvanceBills b WHERE b.pab_advance = @id ORDER BY b.pab_date, b.pab_id;
END;
GO

-- Trip expenses of a purchase (same columns as getExpense)
CREATE OR ALTER PROCEDURE dbo.getPurchaseAdvanceExpenses
    @id INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT e.*,
           s.s_name  AS ex_shop_name,
           c.md_name AS ex_category_name,
           b.ba_name AS ex_account_name,
           u.u_name  AS ex_cre_by_name
    FROM dbo.Expenses e
    JOIN dbo.Shops s             ON s.s_id  = e.ex_shop
    LEFT JOIN dbo.MasterData c   ON c.md_id = e.ex_category
    LEFT JOIN dbo.BankAccounts b ON b.ba_id = e.ex_account
    LEFT JOIN dbo.Users u        ON u.u_id  = e.ex_cre_by
    WHERE e.ex_purchase_advance = @id
    ORDER BY e.ex_date, e.ex_id;
END;
GO

-- @settle = 'Y' : the purchase is done — bills paid + trip expenses + cash returned + bank returned = money taken.
-- @settle = 'N' : money is still out; returned amounts / settle date are cleared (re-opens a settled record).
-- @bills    JSON: [{"pab_id":0,"pab_date":"2026-12-08","pab_supplier_name":"..","pab_bill_no":"..","pab_bill_amount":1300,
--                   "pab_paid_amount":1100,"pab_details":"..","pab_file_path":"<stored name>","pab_file_name":"bill.pdf"}]
-- @expenses JSON: [{"ex_id":0,"ex_date":"2026-12-08","ex_category":5,"ex_description":"Bus","ex_paid_to":"..",
--                   "ex_amount":100,"ex_reference":".."}]
-- Rows with an id are updated, rows with id 0 are added, saved rows missing from the JSON are removed.
IF EXISTS (SELECT 1 FROM sys.parameters WHERE object_id = OBJECT_ID('dbo.createOrUpdatePurchaseAdvance') AND name = '@pa_purchase_amount')
    DROP PROCEDURE dbo.createOrUpdatePurchaseAdvance;
GO
CREATE OR ALTER PROCEDURE dbo.createOrUpdatePurchaseAdvance
    @pa_id              INT,
    @pa_date            DATE,
    @pa_shop            INT,
    @pa_person          NVARCHAR(100),
    @pa_purpose         NVARCHAR(300),
    @pa_supplier        INT,
    @pa_cash_taken      DECIMAL(14,2),
    @pa_bank_taken      DECIMAL(14,2),
    @pa_bank_account    INT,
    @pa_bank_reference  NVARCHAR(100),
    @settle             CHAR(1),
    @pa_settle_date     DATE,
    @pa_cash_returned   DECIMAL(14,2),
    @pa_bank_returned   DECIMAL(14,2),
    @pa_return_account  INT,
    @pa_remarks         NVARCHAR(500),
    @bills              NVARCHAR(MAX),
    @expenses           NVARCHAR(MAX),
    @user               INT
AS
BEGIN
    SET NOCOUNT ON;
    SET @pa_id           = ISNULL(@pa_id, 0);
    SET @pa_supplier     = NULLIF(@pa_supplier, 0);
    SET @pa_cash_taken   = ISNULL(@pa_cash_taken, 0);
    SET @pa_bank_taken   = ISNULL(@pa_bank_taken, 0);
    SET @pa_bank_account = CASE WHEN @pa_bank_taken > 0 THEN NULLIF(@pa_bank_account, 0) END;
    SET @settle          = ISNULL(NULLIF(@settle, ''), 'N');
    IF ISJSON(@bills) <> 1 SET @bills = '[]';
    IF ISJSON(@expenses) <> 1 SET @expenses = '[]';

    IF @settle = 'Y'
    BEGIN
        SET @pa_cash_returned  = ISNULL(@pa_cash_returned, 0);
        SET @pa_bank_returned  = ISNULL(@pa_bank_returned, 0);
        SET @pa_return_account = CASE WHEN @pa_bank_returned > 0 THEN NULLIF(@pa_return_account, 0) END;
    END
    ELSE
        SELECT @pa_settle_date = NULL, @pa_cash_returned = 0, @pa_bank_returned = 0, @pa_return_account = NULL;

    DECLARE @b TABLE (pab_id INT, pab_date DATE, pab_supplier_name NVARCHAR(200), pab_bill_no NVARCHAR(100),
                      pab_bill_amount DECIMAL(14,2), pab_paid_amount DECIMAL(14,2), pab_details NVARCHAR(500),
                      pab_file_path NVARCHAR(260), pab_file_name NVARCHAR(260));
    INSERT INTO @b
    SELECT ISNULL(j.pab_id, 0), ISNULL(j.pab_date, @pa_date), NULLIF(LTRIM(RTRIM(j.pab_supplier_name)), N''),
           NULLIF(LTRIM(RTRIM(j.pab_bill_no)), N''), ISNULL(j.pab_bill_amount, 0), ISNULL(j.pab_paid_amount, 0),
           NULLIF(j.pab_details, N''), NULLIF(j.pab_file_path, N''), NULLIF(j.pab_file_name, N'')
    FROM OPENJSON(@bills) WITH (pab_id INT, pab_date DATE, pab_supplier_name NVARCHAR(200), pab_bill_no NVARCHAR(100),
                                pab_bill_amount DECIMAL(14,2), pab_paid_amount DECIMAL(14,2), pab_details NVARCHAR(500),
                                pab_file_path NVARCHAR(260), pab_file_name NVARCHAR(260)) j;

    DECLARE @x TABLE (ex_id INT, ex_date DATE, ex_category INT, ex_description NVARCHAR(300), ex_paid_to NVARCHAR(200),
                      ex_amount DECIMAL(14,2), ex_reference NVARCHAR(100));
    INSERT INTO @x
    SELECT ISNULL(j.ex_id, 0), ISNULL(j.ex_date, @pa_date), NULLIF(j.ex_category, 0),
           ISNULL(NULLIF(LTRIM(RTRIM(j.ex_description)), N''), c.md_name), NULLIF(j.ex_paid_to, N''),
           ISNULL(j.ex_amount, 0), NULLIF(j.ex_reference, N'')
    FROM OPENJSON(@expenses) WITH (ex_id INT, ex_date DATE, ex_category INT, ex_description NVARCHAR(300),
                                   ex_paid_to NVARCHAR(200), ex_amount DECIMAL(14,2), ex_reference NVARCHAR(100)) j
    LEFT JOIN dbo.MasterData c ON c.md_id = j.ex_category;

    DECLARE @taken DECIMAL(14,2) = @pa_cash_taken + @pa_bank_taken;
    DECLARE @paid  DECIMAL(14,2) = ISNULL((SELECT SUM(pab_paid_amount) FROM @b), 0);
    DECLARE @exp   DECIMAL(14,2) = ISNULL((SELECT SUM(ex_amount) FROM @x), 0);
    DECLARE @spent DECIMAL(14,2) = @paid + @exp;

    DECLARE @posted_voucher NVARCHAR(50);
    IF EXISTS (SELECT 1 FROM dbo.PurchaseAdvances WHERE pa_id = @pa_id AND pa_posted_yn = 'Y')
    BEGIN
        SELECT @posted_voucher = pa_voucher_no FROM dbo.PurchaseAdvances WHERE pa_id = @pa_id;
        SELECT 0 AS id, CONCAT('Already posted to the ledger', ISNULL(' (voucher ' + @posted_voucher + ')', ''),
                               '. Unmark it as posted before changing it.') AS message; RETURN;
    END;
    IF @pa_date IS NULL
    BEGIN SELECT 0 AS id, 'Please enter the date the money was taken' AS message; RETURN; END;
    IF NOT EXISTS (SELECT 1 FROM dbo.Shops WHERE s_id = @pa_shop)
    BEGIN SELECT 0 AS id, 'Please select a shop' AS message; RETURN; END;
    IF @pa_cash_taken < 0 OR @pa_bank_taken < 0 OR ISNULL(@pa_cash_returned, 0) < 0 OR ISNULL(@pa_bank_returned, 0) < 0
    BEGIN SELECT 0 AS id, 'Amounts cannot be negative' AS message; RETURN; END;
    IF @taken <= 0
    BEGIN SELECT 0 AS id, 'Enter the money taken from cash and / or bank' AS message; RETURN; END;
    IF @pa_bank_taken > 0 AND @pa_bank_account IS NULL
    BEGIN SELECT 0 AS id, 'Please select the bank account the money was taken from' AS message; RETURN; END;
    IF @pa_bank_account IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.BankAccounts WHERE ba_id = @pa_bank_account
                                                    AND (ba_shop IS NULL OR ba_shop = @pa_shop))
    BEGIN SELECT 0 AS id, 'The bank account does not belong to the selected shop' AS message; RETURN; END;

    IF EXISTS (SELECT 1 FROM @b WHERE pab_supplier_name IS NULL)
    BEGIN SELECT 0 AS id, 'Enter the supplier name of every bill' AS message; RETURN; END;
    IF EXISTS (SELECT 1 FROM @b WHERE pab_bill_amount <= 0)
    BEGIN SELECT 0 AS id, 'Bill amount must be greater than zero' AS message; RETURN; END;
    IF EXISTS (SELECT 1 FROM @b WHERE pab_paid_amount < 0)
    BEGIN SELECT 0 AS id, 'Paid amount cannot be negative' AS message; RETURN; END;
    IF EXISTS (SELECT 1 FROM @b WHERE pab_date < @pa_date) OR EXISTS (SELECT 1 FROM @x WHERE ex_date < @pa_date)
    BEGIN SELECT 0 AS id, 'Bill and expense dates cannot be before the date the money was taken' AS message; RETURN; END;
    IF EXISTS (SELECT 1 FROM @x WHERE ex_category IS NULL)
    BEGIN SELECT 0 AS id, 'Select the category of every expense' AS message; RETURN; END;
    IF EXISTS (SELECT 1 FROM @x WHERE ex_amount <= 0)
    BEGIN SELECT 0 AS id, 'Expense amount must be greater than zero' AS message; RETURN; END;
    IF @spent > @taken
    BEGIN SELECT 0 AS id, CONCAT('Bills paid + expenses (', FORMAT(@spent, 'N2'), ') are more than the money taken (',
                                 FORMAT(@taken, 'N2'), '). Increase the money taken.') AS message; RETURN; END;

    IF @settle = 'Y'
    BEGIN
        IF @pa_settle_date IS NULL
        BEGIN SELECT 0 AS id, 'Please enter the settlement date' AS message; RETURN; END;
        IF @pa_settle_date < @pa_date
        BEGIN SELECT 0 AS id, 'Settlement date cannot be before the date the money was taken' AS message; RETURN; END;
        IF @pa_bank_returned > 0 AND @pa_return_account IS NULL
        BEGIN SELECT 0 AS id, 'Please select the bank account the balance was returned to' AS message; RETURN; END;
        IF @pa_return_account IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.BankAccounts WHERE ba_id = @pa_return_account
                                                          AND (ba_shop IS NULL OR ba_shop = @pa_shop))
        BEGIN SELECT 0 AS id, 'The return account does not belong to the selected shop' AS message; RETURN; END;
        IF @spent + @pa_cash_returned + @pa_bank_returned <> @taken
        BEGIN SELECT 0 AS id, CONCAT('Bills paid + expenses + returned (', FORMAT(@spent + @pa_cash_returned + @pa_bank_returned, 'N2'),
                                     ') must equal the money taken (', FORMAT(@taken, 'N2'), ')') AS message; RETURN; END;
    END;

    -- Daily Cash days affected before the change
    DECLARE @old_shop INT, @old_date DATE, @old_settle DATE;
    SELECT @old_shop = pa_shop, @old_date = pa_date, @old_settle = pa_settle_date FROM dbo.PurchaseAdvances WHERE pa_id = @pa_id;

    BEGIN TRY
        BEGIN TRAN;
        IF @pa_id = 0
        BEGIN
            INSERT INTO dbo.PurchaseAdvances (pa_date, pa_shop, pa_cre_by, pa_cre_date) VALUES (@pa_date, @pa_shop, @user, dbo.GetGulfTime());
            SET @pa_id = CAST(SCOPE_IDENTITY() AS INT);
        END;

        UPDATE dbo.PurchaseAdvances
        SET pa_date = @pa_date, pa_shop = @pa_shop, pa_person = @pa_person, pa_purpose = @pa_purpose,
            pa_supplier = @pa_supplier, pa_cash_taken = @pa_cash_taken, pa_bank_taken = @pa_bank_taken,
            pa_bank_account = @pa_bank_account, pa_bank_reference = @pa_bank_reference,
            pa_status = CASE WHEN @settle = 'Y' THEN 'Settled' ELSE 'Open' END,
            pa_settle_date = @pa_settle_date, pa_purchase_amount = @paid,
            pa_bill_no = (SELECT STRING_AGG(pab_bill_no, N', ') FROM @b),
            pa_cash_returned = @pa_cash_returned, pa_bank_returned = @pa_bank_returned, pa_return_account = @pa_return_account,
            pa_remarks = @pa_remarks, pa_upd_by = @user, pa_upd_date = dbo.GetGulfTime()
        WHERE pa_id = @pa_id;

        -- Bills
        DELETE FROM dbo.PurchaseAdvanceBills
        WHERE pab_advance = @pa_id AND pab_id NOT IN (SELECT pab_id FROM @b WHERE pab_id > 0);
        UPDATE t
        SET pab_date = b.pab_date, pab_supplier = sp.s_id, pab_supplier_name = b.pab_supplier_name, pab_bill_no = b.pab_bill_no,
            pab_bill_amount = b.pab_bill_amount, pab_paid_amount = b.pab_paid_amount, pab_details = b.pab_details,
            pab_file_path = b.pab_file_path, pab_file_name = b.pab_file_name, pab_upd_by = @user, pab_upd_date = dbo.GetGulfTime()
        FROM dbo.PurchaseAdvanceBills t
        JOIN @b b ON b.pab_id = t.pab_id
        OUTER APPLY (SELECT TOP 1 s_id FROM dbo.Suppliers WHERE s_name = b.pab_supplier_name) sp
        WHERE t.pab_advance = @pa_id;
        INSERT INTO dbo.PurchaseAdvanceBills (pab_advance, pab_date, pab_supplier, pab_supplier_name, pab_bill_no, pab_bill_amount,
                                              pab_paid_amount, pab_details, pab_file_path, pab_file_name, pab_cre_by, pab_cre_date)
        SELECT @pa_id, b.pab_date, sp.s_id, b.pab_supplier_name, b.pab_bill_no, b.pab_bill_amount,
               b.pab_paid_amount, b.pab_details, b.pab_file_path, b.pab_file_name, @user, dbo.GetGulfTime()
        FROM @b b
        OUTER APPLY (SELECT TOP 1 s_id FROM dbo.Suppliers WHERE s_name = b.pab_supplier_name) sp
        WHERE NOT EXISTS (SELECT 1 FROM dbo.PurchaseAdvanceBills t WHERE t.pab_id = b.pab_id AND t.pab_advance = @pa_id);

        -- Trip expenses (paid from the purchase money)
        DELETE FROM dbo.Expenses
        WHERE ex_purchase_advance = @pa_id AND ex_id NOT IN (SELECT ex_id FROM @x WHERE ex_id > 0);
        UPDATE e
        SET ex_date = x.ex_date, ex_shop = @pa_shop, ex_category = x.ex_category, ex_description = x.ex_description,
            ex_paid_to = x.ex_paid_to, ex_amount = x.ex_amount, ex_reference = x.ex_reference,
            ex_upd_by = @user, ex_upd_date = dbo.GetGulfTime()
        FROM dbo.Expenses e
        JOIN @x x ON x.ex_id = e.ex_id
        WHERE e.ex_purchase_advance = @pa_id;
        INSERT INTO dbo.Expenses (ex_date, ex_shop, ex_category, ex_description, ex_paid_to, ex_amount, ex_payment_mode,
                                  ex_account, ex_reference, ex_remarks, ex_purchase_advance, ex_cre_by, ex_cre_date)
        SELECT x.ex_date, @pa_shop, x.ex_category, x.ex_description, x.ex_paid_to, x.ex_amount, 'Purchase',
               NULL, x.ex_reference, CONCAT(N'Purchase Money #', @pa_id), @pa_id, @user, dbo.GetGulfTime()
        FROM @x x
        WHERE NOT EXISTS (SELECT 1 FROM dbo.Expenses e WHERE e.ex_id = x.ex_id AND e.ex_purchase_advance = @pa_id);

        EXEC dbo.recalcDailyCashFor @pa_shop, @pa_date;
        IF @pa_settle_date IS NOT NULL EXEC dbo.recalcDailyCashFor @pa_shop, @pa_settle_date;
        IF @old_shop IS NOT NULL EXEC dbo.recalcDailyCashFor @old_shop, @old_date;
        IF @old_settle IS NOT NULL EXEC dbo.recalcDailyCashFor @old_shop, @old_settle;

        COMMIT;
        SELECT @pa_id AS id, 'Success' AS message;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        SELECT 0 AS id, ERROR_MESSAGE() AS message;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE dbo.deletePurchaseAdvance
    @id INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @shop INT, @date DATE, @settle DATE;
    SELECT @shop = pa_shop, @date = pa_date, @settle = pa_settle_date FROM dbo.PurchaseAdvances WHERE pa_id = @id;
    IF EXISTS (SELECT 1 FROM dbo.PurchaseAdvances WHERE pa_id = @id AND pa_posted_yn = 'Y')
    BEGIN SELECT 0 AS id, 'Already posted to the ledger. Unmark it as posted before deleting it.' AS message; RETURN; END;
    BEGIN TRY
        BEGIN TRAN;
        DELETE FROM dbo.Expenses WHERE ex_purchase_advance = @id;
        DELETE FROM dbo.PurchaseAdvances WHERE pa_id = @id;        -- bills cascade
        IF @shop IS NOT NULL EXEC dbo.recalcDailyCashFor @shop, @date;
        IF @settle IS NOT NULL EXEC dbo.recalcDailyCashFor @shop, @settle;
        COMMIT;
        SELECT @id AS id, 'Success' AS message;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        SELECT 0 AS id, ERROR_MESSAGE() AS message;
    END CATCH;
END;
GO

-- Recommended ledger entries for a purchase (there is no general ledger in the ERP yet: these are keyed into
-- the books / accounting package, then the purchase is marked as posted).
--   Consolidated : one journal on the settle date —
--                  Dr Purchase Account (bill amounts), Dr expense ledgers (travel, food …),
--                  Cr Cash (cash taken − returned), Cr Bank (per account, taken − returned),
--                  Cr supplier (bill − paid = still due; Dr when paid more than the bill).
--   Detailed     : one voucher per event through the Purchase Advance ledger —
--                  money taken (Payment), each bill (Purchase), trip expenses per day (Journal), balance returned (Receipt).
-- Ledger names come from Constants LEDGER_PURCHASE_ACCOUNT / LEDGER_PURCHASE_ADVANCE / LEDGER_CASH_ACCOUNT,
-- bank accounts use their ba_name, suppliers their bill supplier name, expenses their category.
CREATE OR ALTER PROCEDURE dbo.getPurchaseAdvanceJournal
    @id INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @purchase NVARCHAR(200) = ISNULL((SELECT TOP 1 NULLIF(cn_value, '') FROM dbo.Constants WHERE cn_key = 'LEDGER_PURCHASE_ACCOUNT'), N'Purchase Account');
    DECLARE @advance  NVARCHAR(200) = ISNULL((SELECT TOP 1 NULLIF(cn_value, '') FROM dbo.Constants WHERE cn_key = 'LEDGER_PURCHASE_ADVANCE'), N'Purchase Advance (Imprest)');
    DECLARE @cash     NVARCHAR(200) = ISNULL((SELECT TOP 1 NULLIF(cn_value, '') FROM dbo.Constants WHERE cn_key = 'LEDGER_CASH_ACCOUNT'), N'Cash in Hand');
    -- Money book pots: cash taken from pa_pot, the balance returned to pa_return_pot (NULL = cash box / same pot).
    DECLARE @cash_grp NVARCHAR(100) = N'Cash-in-Hand', @ret_l NVARCHAR(200), @ret_grp NVARCHAR(100) = N'Cash-in-Hand', @take_pot INT, @ret_pot INT;
    SELECT @take_pot = pa_pot, @ret_pot = ISNULL(pa_return_pot, pa_pot) FROM dbo.PurchaseAdvances WHERE pa_id = @id;
    SET @ret_l = @cash;
    IF @ret_pot IS NOT NULL
        SELECT @ret_l = ISNULL(dbo.fn_potLedger(@ret_pot), @cash),
               @ret_grp = CASE WHEN mp_type = 'Owner' THEN N'Capital Account' ELSE N'Cash-in-Hand' END
        FROM dbo.MoneyPots WHERE mp_id = @ret_pot;
    IF @take_pot IS NOT NULL
        SELECT @cash = ISNULL(dbo.fn_potLedger(@take_pot), @cash),
               @cash_grp = CASE WHEN mp_type = 'Owner' THEN N'Capital Account' ELSE N'Cash-in-Hand' END
        FROM dbo.MoneyPots WHERE mp_id = @take_pot;

    DECLARE @date DATE, @settle DATE, @cash_taken DECIMAL(14,2), @bank_taken DECIMAL(14,2), @cash_ret DECIMAL(14,2),
            @bank_ret DECIMAL(14,2), @bank_acc NVARCHAR(100), @ret_acc NVARCHAR(100), @title NVARCHAR(600);
    SELECT @date = p.pa_date, @settle = ISNULL(p.pa_settle_date, p.pa_date),
           @cash_taken = p.pa_cash_taken, @bank_taken = p.pa_bank_taken,
           @cash_ret = p.pa_cash_returned, @bank_ret = p.pa_bank_returned,
           @bank_acc = ba.ba_name, @ret_acc = ra.ba_name,
           @title = CONCAT(N'Purchase Money #', p.pa_id, ISNULL(N' - ' + NULLIF(p.pa_purpose, N''), N''),
                           ISNULL(N' (' + NULLIF(p.pa_person, N'') + N')', N''))
    FROM dbo.PurchaseAdvances p
    LEFT JOIN dbo.BankAccounts ba ON ba.ba_id = p.pa_bank_account
    LEFT JOIN dbo.BankAccounts ra ON ra.ba_id = p.pa_return_account
    WHERE p.pa_id = @id;
    -- Extra cash taken from other pots (pa_extra_pots JSON [{p,a}], part of pa_cash_taken): a credit line each.
    DECLARE @extra TABLE (ledger NVARCHAR(200), grp NVARCHAR(100), amount DECIMAL(14,2), pot_name NVARCHAR(100));
    INSERT INTO @extra
    SELECT ISNULL(dbo.fn_potLedger(m.mp_id), m.mp_name), CASE WHEN m.mp_type = 'Owner' THEN N'Capital Account' ELSE N'Cash-in-Hand' END, j.a, m.mp_name
    FROM dbo.PurchaseAdvances p
    CROSS APPLY OPENJSON(CASE WHEN ISJSON(p.pa_extra_pots) = 1 THEN p.pa_extra_pots END) WITH (pt INT '$.p', a DECIMAL(14,2) '$.a') j
    JOIN dbo.MoneyPots m ON m.mp_id = j.pt
    WHERE p.pa_id = @id AND j.a > 0;
    DECLARE @cash_all DECIMAL(14,2) = @cash_taken;
    SET @cash_taken = @cash_taken - ISNULL((SELECT SUM(amount) FROM @extra), 0);
    IF @date IS NULL
    BEGIN
        SELECT CAST(0 AS BIGINT) AS je_row, N'' AS je_view, 0 AS je_voucher, CAST(NULL AS DATE) AS je_date, N'' AS je_voucher_type,
               CAST(0 AS BIGINT) AS je_line, N'' AS je_account, N'' AS je_group, CAST(NULL AS DECIMAL(14,2)) AS je_debit,
               CAST(NULL AS DECIMAL(14,2)) AS je_credit, N'' AS je_narration WHERE 1 = 0;
        RETURN;
    END;

    DECLARE @bills TABLE (rn INT, bdate DATE, supplier NVARCHAR(200), bill_no NVARCHAR(100), amount DECIMAL(14,2),
                          paid DECIMAL(14,2), details NVARCHAR(500));
    INSERT INTO @bills
    SELECT ROW_NUMBER() OVER (ORDER BY pab_date, pab_id), pab_date, pab_supplier_name, pab_bill_no, pab_bill_amount, pab_paid_amount, pab_details
    FROM dbo.PurchaseAdvanceBills WHERE pab_advance = @id;
    DECLARE @bill_count INT = (SELECT COUNT(*) FROM @bills);

    DECLARE @exp TABLE (edate DATE, ledger NVARCHAR(200), amount DECIMAL(14,2), descr NVARCHAR(600));
    INSERT INTO @exp
    SELECT e.ex_date, ISNULL(c.md_name, N'Purchase Expenses'), e.ex_amount,
           CONCAT(e.ex_description, ISNULL(N' (' + NULLIF(e.ex_paid_to, N'') + N')', N''))
    FROM dbo.Expenses e LEFT JOIN dbo.MasterData c ON c.md_id = e.ex_category
    WHERE e.ex_purchase_advance = @id;

    DECLARE @l TABLE (seq INT IDENTITY(1,1), vw NVARCHAR(20), voucher INT, vdate DATE, vtype NVARCHAR(20),
                      account NVARCHAR(200), grp NVARCHAR(100), dr DECIMAL(14,2), cr DECIMAL(14,2), narration NVARCHAR(1000));

    -- ── Consolidated (one journal on the settle date) ──
    INSERT INTO @l (vw, voucher, vdate, vtype, account, grp, dr, cr, narration)
    SELECT N'Consolidated', 1, @settle, N'Journal', @purchase, N'Purchase Accounts', SUM(amount), 0,
           STRING_AGG(CAST(CONCAT(supplier, ISNULL(N' #' + bill_no, N''), N' ', FORMAT(amount, 'N2')) AS NVARCHAR(MAX)), N'; ')
    FROM @bills HAVING COUNT(*) > 0;

    INSERT INTO @l (vw, voucher, vdate, vtype, account, grp, dr, cr, narration)
    SELECT N'Consolidated', 1, @settle, N'Journal', ledger, N'Direct Expenses', SUM(amount), 0,
           STRING_AGG(CAST(descr AS NVARCHAR(MAX)), N'; ')
    FROM @exp GROUP BY ledger;

    INSERT INTO @l (vw, voucher, vdate, vtype, account, grp, dr, cr, narration)
    SELECT N'Consolidated', 1, @settle, N'Journal', supplier, N'Sundry Creditors',
           CASE WHEN SUM(amount - paid) < 0 THEN -SUM(amount - paid) ELSE 0 END,
           CASE WHEN SUM(amount - paid) > 0 THEN SUM(amount - paid) ELSE 0 END,
           CASE WHEN SUM(amount - paid) > 0 THEN N'Balance due on bills' ELSE N'Paid more than the bill (advance to supplier)' END
    FROM @bills GROUP BY supplier HAVING SUM(amount - paid) <> 0;

    INSERT INTO @l (vw, voucher, vdate, vtype, account, grp, dr, cr, narration)
    SELECT N'Consolidated', 1, @settle, N'Journal', @cash, @cash_grp,
           CASE WHEN @cash_taken - @cash_ret < 0 THEN @cash_ret - @cash_taken ELSE 0 END,
           CASE WHEN @cash_taken - @cash_ret > 0 THEN @cash_taken - @cash_ret ELSE 0 END,
           CONCAT(N'Cash taken ', FORMAT(@cash_taken, 'N2'), N' on ', FORMAT(@date, 'dd-MM-yyyy'),
                  CASE WHEN @cash_ret > 0 THEN CONCAT(N', returned ', FORMAT(@cash_ret, 'N2')) ELSE N'' END)
    WHERE @cash_taken <> @cash_ret AND @ret_l = @cash;
    -- Balance returned to another pot than the one it was taken from: one line each.
    INSERT INTO @l (vw, voucher, vdate, vtype, account, grp, dr, cr, narration)
    SELECT N'Consolidated', 1, @settle, N'Journal', @cash, @cash_grp, 0, @cash_taken,
           CONCAT(N'Cash taken ', FORMAT(@cash_taken, 'N2'), N' on ', FORMAT(@date, 'dd-MM-yyyy'))
    WHERE @ret_l <> @cash AND @cash_taken > 0
    UNION ALL
    SELECT N'Consolidated', 1, @settle, N'Journal', @ret_l, @ret_grp, @cash_ret, 0, CONCAT(N'Balance returned ', FORMAT(@cash_ret, 'N2'))
    WHERE @ret_l <> @cash AND @cash_ret > 0;
    INSERT INTO @l (vw, voucher, vdate, vtype, account, grp, dr, cr, narration)
    SELECT N'Consolidated', 1, @settle, N'Journal', ledger, grp, 0, SUM(amount), CONCAT(N'Extra cash taken from ', MAX(pot_name))
    FROM @extra GROUP BY ledger, grp;

    INSERT INTO @l (vw, voucher, vdate, vtype, account, grp, dr, cr, narration)
    SELECT N'Consolidated', 1, @settle, N'Journal', acc, N'Bank Accounts',
           CASE WHEN SUM(net) > 0 THEN SUM(net) ELSE 0 END, CASE WHEN SUM(net) < 0 THEN -SUM(net) ELSE 0 END,
           STRING_AGG(CAST(note AS NVARCHAR(MAX)), N', ')
    FROM (SELECT @bank_acc AS acc, -@bank_taken AS net, CONCAT(N'Taken ', FORMAT(@bank_taken, 'N2'), N' on ', FORMAT(@date, 'dd-MM-yyyy')) AS note
          WHERE @bank_taken > 0
          UNION ALL
          SELECT @ret_acc, @bank_ret, CONCAT(N'Returned ', FORMAT(@bank_ret, 'N2')) WHERE @bank_ret > 0) b
    GROUP BY acc HAVING SUM(net) <> 0;

    -- ── Detailed (through the Purchase Advance ledger) ──
    -- 1. Money taken
    INSERT INTO @l (vw, voucher, vdate, vtype, account, grp, dr, cr, narration)
    VALUES (N'Detailed', 1, @date, N'Payment', @advance, N'Loans & Advances (Asset)', @cash_all + @bank_taken, 0, N'Money taken for purchase');
    INSERT INTO @l (vw, voucher, vdate, vtype, account, grp, dr, cr, narration)
    SELECT N'Detailed', 1, @date, N'Payment', @cash, @cash_grp, 0, @cash_taken, N'From cash drawer' WHERE @cash_taken > 0
    UNION ALL
    SELECT N'Detailed', 1, @date, N'Payment', @bank_acc, N'Bank Accounts', 0, @bank_taken, N'From bank' WHERE @bank_taken > 0;
    INSERT INTO @l (vw, voucher, vdate, vtype, account, grp, dr, cr, narration)
    SELECT N'Detailed', 1, @date, N'Payment', ledger, grp, 0, SUM(amount), CONCAT(N'Extra from ', MAX(pot_name))
    FROM @extra GROUP BY ledger, grp;

    -- 2. Each bill: Dr Purchase (bill amount); Cr Purchase Advance (paid); Cr / Dr supplier (difference)
    INSERT INTO @l (vw, voucher, vdate, vtype, account, grp, dr, cr, narration)
    SELECT N'Detailed', 1 + rn, bdate, N'Purchase', @purchase, N'Purchase Accounts', amount, 0,
           CONCAT(N'Bill ', ISNULL(bill_no + N' ', N''), N'from ', supplier, ISNULL(N' - ' + NULLIF(details, N''), N''))
    FROM @bills;
    INSERT INTO @l (vw, voucher, vdate, vtype, account, grp, dr, cr, narration)
    SELECT N'Detailed', 1 + rn, bdate, N'Purchase', @advance, N'Loans & Advances (Asset)', 0, paid, N'Paid from purchase money'
    FROM @bills WHERE paid > 0;
    INSERT INTO @l (vw, voucher, vdate, vtype, account, grp, dr, cr, narration)
    SELECT N'Detailed', 1 + rn, bdate, N'Purchase', supplier, N'Sundry Creditors',
           CASE WHEN amount < paid THEN paid - amount ELSE 0 END, CASE WHEN amount > paid THEN amount - paid ELSE 0 END,
           CASE WHEN amount > paid THEN N'Balance due' ELSE N'Paid more than the bill' END
    FROM @bills WHERE amount <> paid;

    -- 3. Trip expenses, one journal per day
    ;WITH d AS (SELECT DISTINCT edate, DENSE_RANK() OVER (ORDER BY edate) AS dr FROM @exp)
    INSERT INTO @l (vw, voucher, vdate, vtype, account, grp, dr, cr, narration)
    SELECT N'Detailed', 1 + @bill_count + d.dr, e.edate, N'Journal', e.ledger, N'Direct Expenses', SUM(e.amount), 0,
           STRING_AGG(CAST(e.descr AS NVARCHAR(MAX)), N'; ')
    FROM @exp e JOIN d ON d.edate = e.edate
    GROUP BY d.dr, e.edate, e.ledger;
    ;WITH d AS (SELECT edate, DENSE_RANK() OVER (ORDER BY edate) AS dr, amount FROM @exp)
    INSERT INTO @l (vw, voucher, vdate, vtype, account, grp, dr, cr, narration)
    SELECT N'Detailed', 1 + @bill_count + d.dr, d.edate, N'Journal', @advance, N'Loans & Advances (Asset)', 0, SUM(d.amount),
           N'Paid from purchase money'
    FROM d GROUP BY d.dr, d.edate;

    -- 4. Balance returned
    DECLARE @last INT = 2 + @bill_count + (SELECT COUNT(DISTINCT edate) FROM @exp);
    INSERT INTO @l (vw, voucher, vdate, vtype, account, grp, dr, cr, narration)
    SELECT N'Detailed', @last, @settle, N'Receipt', @ret_l, @ret_grp, @cash_ret, 0, N'Balance returned to cash drawer' WHERE @cash_ret > 0
    UNION ALL
    SELECT N'Detailed', @last, @settle, N'Receipt', @ret_acc, N'Bank Accounts', @bank_ret, 0, N'Balance returned to bank' WHERE @bank_ret > 0
    UNION ALL
    SELECT N'Detailed', @last, @settle, N'Receipt', @advance, N'Loans & Advances (Asset)', 0, @cash_ret + @bank_ret, N'Purchase money settled'
    WHERE @cash_ret + @bank_ret > 0;

    SELECT ROW_NUMBER() OVER (ORDER BY CASE WHEN vw = N'Consolidated' THEN 0 ELSE 1 END, voucher, seq) AS je_row,
           vw AS je_view, voucher AS je_voucher, vdate AS je_date, vtype AS je_voucher_type,
           ROW_NUMBER() OVER (PARTITION BY vw, voucher ORDER BY seq) AS je_line,
           account AS je_account, grp AS je_group, NULLIF(dr, 0) AS je_debit, NULLIF(cr, 0) AS je_credit,
           CASE WHEN vw = N'Consolidated' AND seq = (SELECT MIN(seq) FROM @l WHERE vw = N'Consolidated')
                THEN CONCAT(@title, N' | ', narration) ELSE narration END AS je_narration
    FROM @l
    WHERE dr <> 0 OR cr <> 0
    ORDER BY je_row;
END;
GO

-- Marks a settled purchase as entered in the ledger (@posted 'Y' with the voucher no) or removes the mark ('N').
CREATE OR ALTER PROCEDURE dbo.markPurchaseAdvancePosted
    @id          INT,
    @posted      CHAR(1),
    @voucher_no  NVARCHAR(50),
    @posted_date DATE,
    @user        INT
AS
BEGIN
    SET NOCOUNT ON;
    SET @posted = ISNULL(NULLIF(@posted, ''), 'Y');
    SET @voucher_no = NULLIF(LTRIM(RTRIM(@voucher_no)), N'');
    IF NOT EXISTS (SELECT 1 FROM dbo.PurchaseAdvances WHERE pa_id = @id)
    BEGIN SELECT 0 AS id, 'Purchase money not found' AS message; RETURN; END;
    IF @posted = 'Y' AND NOT EXISTS (SELECT 1 FROM dbo.PurchaseAdvances WHERE pa_id = @id AND pa_status = 'Settled')
    BEGIN SELECT 0 AS id, 'Settle the purchase before posting it to the ledger' AS message; RETURN; END;
    IF @posted = 'Y' AND @voucher_no IS NULL
    BEGIN SELECT 0 AS id, 'Please enter the voucher number' AS message; RETURN; END;

    UPDATE dbo.PurchaseAdvances
    SET pa_posted_yn   = @posted,
        pa_voucher_no  = CASE WHEN @posted = 'Y' THEN @voucher_no END,
        pa_posted_date = CASE WHEN @posted = 'Y' THEN ISNULL(@posted_date, CAST(dbo.GetGulfTime() AS DATE)) END,
        pa_posted_by   = CASE WHEN @posted = 'Y' THEN @user END
    WHERE pa_id = @id;
    SELECT @id AS id, 'Success' AS message;
END;
GO

-- Bring stored Daily Cash figures in line with Expenses / Purchase Money (no-op when already in line)
DECLARE @id INT;
DECLARE c CURSOR LOCAL FAST_FORWARD FOR SELECT dc_id FROM dbo.DailyCash;
OPEN c; FETCH NEXT FROM c INTO @id;
WHILE @@FETCH_STATUS = 0 BEGIN EXEC dbo.recalcDailyCash @id; FETCH NEXT FROM c INTO @id; END;
CLOSE c; DEALLOCATE c;
GO

-- ─── Menu registration: Accounts > Bank Accounts, Expenses, Daily Cash, Bank Ledger ─
DECLARE @parent INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_name = 'Accounts' AND m_type = 'Menu');
IF @parent IS NULL
BEGIN
    INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
    VALUES ('Accounts', '', 'fa-university', 0, 'Menu', 1, dbo.GetGulfTime());
    SET @parent = CAST(SCOPE_IDENTITY() AS INT);
END;

INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
SELECT v.n, v.l, v.i, @parent, 'MenuItem', 1, dbo.GetGulfTime()
FROM (VALUES ('Bank Accounts', 'bank-accounts', 'fa-bank'),
             ('Expenses',      'expenses',      'fa-credit-card'),
             ('Purchase Money','purchase-money','fa-shopping-cart'),
             ('Daily Cash',    'daily-cash',    'fa-money'),
             ('Bank Ledger',   'bank-ledger',   'fa-book')) v(n, l, i)
WHERE NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_link = v.l);

INSERT INTO dbo.RoleMenu (rm_role, rm_menu)
SELECT 1, m.m_id FROM dbo.Menus m
WHERE (m.m_id = @parent OR m.m_link IN ('bank-accounts', 'expenses', 'purchase-money', 'daily-cash', 'bank-ledger'))
  AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = 1 AND r.rm_menu = m.m_id);
GO

-- ─── Tests (rolled back) ────────────────────────────────────
BEGIN TRAN;
    DECLARE @shop INT = (SELECT TOP 1 s_id FROM dbo.Shops ORDER BY s_id);
    DECLARE @cat  INT = (SELECT TOP 1 md_id FROM dbo.MasterData WHERE md_type = 'Expense Category');
    DECLARE @r TABLE (id INT, message NVARCHAR(500));
    DECLARE @acc INT, @sav INT, @dc INT, @ex INT;

    INSERT INTO @r EXEC dbo.createOrUpdateBankAccount 0, N'__Test Current', N'SBI', N'123', N'sbin0001', N'Main', 'Current', 1000, 0, N'', 'Y', 1;
    SELECT @acc = id FROM @r;
    IF @acc > 0 PRINT 'PASS: bank account created' ELSE PRINT 'FAIL: bank account create';
    DELETE FROM @r;
    INSERT INTO @r EXEC dbo.createOrUpdateBankAccount 0, N'__Test Savings', N'SBI', N'456', N'', N'', 'Savings', 0, 0, N'', 'Y', 1;
    SELECT @sav = id FROM @r;

    DELETE FROM @r;
    INSERT INTO @r EXEC dbo.createOrUpdateBankAccount 0, N'__Test Current', N'', N'', N'', N'', 'Current', 0, 0, N'', 'Y', 1;
    IF (SELECT id FROM @r) = 0 PRINT 'PASS: duplicate account name rejected' ELSE PRINT 'FAIL: duplicate name';

    -- Expenses: cash 100 (tea), bank 50 (bank charges) on 2099-01-01
    DELETE FROM @r;
    INSERT INTO @r EXEC dbo.createOrUpdateExpense 0, '2099-01-01', @shop, @cat, N'Tea', N'Tea shop', 100, 'Cash', 0, N'', N'', 1;
    IF (SELECT id FROM @r) > 0 PRINT 'PASS: cash expense created' ELSE PRINT 'FAIL: cash expense';
    DELETE FROM @r;
    INSERT INTO @r EXEC dbo.createOrUpdateExpense 0, '2099-01-01', @shop, @cat, N'Charges', N'', 50, 'Bank', 0, N'', N'', 1;
    IF (SELECT id FROM @r) = 0 PRINT 'PASS: bank expense without account rejected' ELSE PRINT 'FAIL: bank account required';
    DELETE FROM @r;
    INSERT INTO @r EXEC dbo.createOrUpdateExpense 0, '2099-01-01', @shop, @cat, N'Charges', N'', 50, 'Bank', @acc, N'UTR1', N'', 1;
    SELECT @ex = id FROM @r;

    -- Day: opening 1300 cash, bank 1000 (current) + 0 (savings). ERP cash 700, ERP bank 400 into current.
    -- Savings 200 from cash into the savings account.
    -- Expected cash = 1300 + 700 - 100 - 200 = 1700; counted 1650 => -50.
    -- Expected bank = 1000 + 400 - 50 + 200 = 1550; closing 1350 + 200 = 1550 => 0.
    DECLARE @banks NVARCHAR(MAX) = CONCAT('[{"a":', @acc, ',"o":1000,"c":1350},{"a":', @sav, ',"o":0,"c":200}]');
    DELETE FROM @r;
    INSERT INTO @r EXEC dbo.createOrUpdateDailyCash 0, @shop, '2099-01-01',
        N'[{"t":"N","d":500,"c":2},{"t":"N","d":100,"c":3}]',
        N'[{"t":"N","d":500,"c":3},{"t":"N","d":100,"c":1},{"t":"N","d":50,"c":1}]',
        700, 400, @acc, 0, 0, 200, 'Cash', @sav, N'', @banks, 'Y', 1;
    SELECT @dc = id FROM @r;
    IF EXISTS (SELECT 1 FROM dbo.DailyCash WHERE dc_id = @dc AND dc_opening_cash = 1300 AND dc_closing_cash = 1650
               AND dc_expenses = 100 AND dc_bank_expenses = 50 AND dc_expected_cash = 1700 AND dc_cash_difference = -50
               AND dc_expected_bank = 1550 AND dc_bank_difference = 0 AND dc_status = 'Closed')
        PRINT 'PASS: daily cash uses expenses and computes differences'
    ELSE PRINT 'FAIL: daily cash totals';

    -- Editing the cash expense to 150 recalculates the closed day: expected 1650 => difference 0
    DECLARE @cashEx INT = (SELECT ex_id FROM dbo.Expenses WHERE ex_date = '2099-01-01' AND ex_payment_mode = 'Cash');
    DELETE FROM @r;
    INSERT INTO @r EXEC dbo.createOrUpdateExpense @cashEx, '2099-01-01', @shop, @cat, N'Tea', N'Tea shop', 150, 'Cash', 0, N'', N'', 1;
    IF EXISTS (SELECT 1 FROM dbo.DailyCash WHERE dc_id = @dc AND dc_expenses = 150 AND dc_cash_difference = 0)
        PRINT 'PASS: expense change recalculates daily cash' ELSE PRINT 'FAIL: recalc on expense change';

    -- Ledger of current account: opening 1000, +400 collection, -50 expense = 1350; check row matches (difference 0)
    DECLARE @led TABLE (bl_row INT, bl_date DATE, bl_type NVARCHAR(30), bl_description NVARCHAR(600), bl_shop NVARCHAR(200),
                        bl_reference NVARCHAR(100), bl_debit DECIMAL(14,2), bl_credit DECIMAL(14,2), bl_balance DECIMAL(14,2),
                        bl_entered_balance DECIMAL(14,2), bl_difference DECIMAL(14,2));
    INSERT INTO @led EXEC dbo.getBankLedger @acc, '2099-01-01', '2099-01-31';
    IF (SELECT TOP 1 bl_balance FROM @led ORDER BY bl_row DESC) = 1350
       AND EXISTS (SELECT 1 FROM @led WHERE bl_type = 'Balance check' AND bl_difference = 0)
       AND (SELECT bl_balance FROM @led WHERE bl_row = 0) = 1000
        PRINT 'PASS: bank ledger running balance' ELSE PRINT 'FAIL: bank ledger';

    DELETE FROM @led;
    INSERT INTO @led EXEC dbo.getBankLedger @acc, '2099-02-01', NULL;
    IF (SELECT bl_balance FROM @led WHERE bl_row = 0) = 1350 PRINT 'PASS: ledger opening carries earlier movements'
    ELSE PRINT 'FAIL: ledger opening';

    -- Purchase money: 1000 cash + 500 from current account on 2099-01-01.
    -- Bill: ABC, bill 1300, paid 1100 (+ bill copy). Travel expense 100 (paid from the purchase money).
    -- Spent 1200; settled the same day: 200 back to cash, 100 back to the current account.
    -- Day 1 cash: expected 1650 - (1000 - 200) = 850 (travel NOT deducted again).  Bank: 1550 - (500 - 100) = 1150.
    DECLARE @pa INT;
    DECLARE @travel INT = (SELECT TOP 1 md_id FROM dbo.MasterData WHERE md_type = 'Expense Category' AND md_name = 'Travel');
    DECLARE @bills NVARCHAR(MAX) = N'[{"pab_id":0,"pab_date":"2099-01-01","pab_supplier_name":"ABC Traders","pab_bill_no":"B1",'
        + N'"pab_bill_amount":1300,"pab_paid_amount":1100,"pab_details":"Perfume","pab_file_path":"x.pdf","pab_file_name":"bill.pdf"}]';
    DECLARE @trip NVARCHAR(MAX) = CONCAT(N'[{"ex_id":0,"ex_date":"2099-01-01","ex_category":', @travel, N',"ex_description":"Bus","ex_amount":100}]');

    DELETE FROM @r;
    INSERT INTO @r EXEC dbo.createOrUpdatePurchaseAdvance 0, '2099-01-01', @shop, N'Owner', N'Stock', 0,
        1000, 500, 0, N'', 'N', NULL, 0, 0, 0, N'', N'[]', N'[]', 1;
    IF (SELECT id FROM @r) = 0 PRINT 'PASS: purchase money from bank without account rejected' ELSE PRINT 'FAIL: purchase bank account';
    DELETE FROM @r;
    INSERT INTO @r EXEC dbo.createOrUpdatePurchaseAdvance 0, '2099-01-01', @shop, N'Owner', N'Stock', 0,
        1000, 500, @acc, N'W1', 'N', NULL, 0, 0, 0, N'', N'[]', N'[]', 1;
    SELECT @pa = id FROM @r;
    IF EXISTS (SELECT 1 FROM dbo.DailyCash WHERE dc_id = @dc AND dc_purchase_cash = 1000 AND dc_purchase_bank = 500
               AND dc_expected_cash = 650 AND dc_expected_bank = 1050)
        PRINT 'PASS: purchase money taken reduces cash and bank' ELSE PRINT 'FAIL: purchase money taken';

    -- bills + expense while the money is still out
    DELETE FROM @r;
    INSERT INTO @r EXEC dbo.createOrUpdatePurchaseAdvance @pa, '2099-01-01', @shop, N'Owner', N'Stock', 0,
        1000, 500, @acc, N'W1', 'N', NULL, 0, 0, 0, N'', @bills, @trip, 1;
    IF (SELECT id FROM @r) = @pa
       AND EXISTS (SELECT 1 FROM dbo.PurchaseAdvanceBills WHERE pab_advance = @pa AND pab_paid_amount = 1100 AND pab_file_name = 'bill.pdf')
       AND EXISTS (SELECT 1 FROM dbo.Expenses WHERE ex_purchase_advance = @pa AND ex_payment_mode = 'Purchase' AND ex_amount = 100)
       AND EXISTS (SELECT 1 FROM dbo.DailyCash WHERE dc_id = @dc AND dc_expenses = 150 AND dc_expected_cash = 650)
        PRINT 'PASS: bills and trip expenses saved, not double counted in daily cash' ELSE PRINT 'FAIL: bills / trip expenses';

    DECLARE @exId INT = (SELECT ex_id FROM dbo.Expenses WHERE ex_purchase_advance = @pa);
    DELETE FROM @r;
    INSERT INTO @r EXEC dbo.deleteExpense @exId;
    IF (SELECT id FROM @r) = 0 PRINT 'PASS: trip expense cannot be deleted from the Expenses page' ELSE PRINT 'FAIL: trip expense guard';

    DELETE FROM @r;
    INSERT INTO @r EXEC dbo.createOrUpdatePurchaseAdvance @pa, '2099-01-01', @shop, N'Owner', N'Stock', 0,
        1000, 500, @acc, N'W1', 'N', NULL, 0, 0, 0, N'',
        N'[{"pab_id":0,"pab_supplier_name":"Big","pab_bill_amount":2000,"pab_paid_amount":2000}]', N'[]', 1;
    IF (SELECT id FROM @r) = 0 PRINT 'PASS: spending more than taken rejected' ELSE PRINT 'FAIL: overspend check';

    -- keep the saved ids so rows are updated, not re-added
    SET @bills = (SELECT pab_id, pab_date, pab_supplier_name, pab_bill_no, pab_bill_amount, pab_paid_amount, pab_details,
                         pab_file_path, pab_file_name FROM dbo.PurchaseAdvanceBills WHERE pab_advance = @pa FOR JSON PATH);
    SET @trip = (SELECT ex_id, ex_date, ex_category, ex_description, ex_amount FROM dbo.Expenses WHERE ex_purchase_advance = @pa FOR JSON PATH);

    DELETE FROM @r;
    INSERT INTO @r EXEC dbo.createOrUpdatePurchaseAdvance @pa, '2099-01-01', @shop, N'Owner', N'Stock', 0,
        1000, 500, @acc, N'W1', 'Y', '2099-01-01', 300, 100, @acc, N'', @bills, @trip, 1;
    IF (SELECT id FROM @r) = 0 PRINT 'PASS: settlement that does not add up rejected' ELSE PRINT 'FAIL: settlement balance check';
    DELETE FROM @r;
    INSERT INTO @r EXEC dbo.createOrUpdatePurchaseAdvance @pa, '2099-01-01', @shop, N'Owner', N'Stock', 0,
        1000, 500, @acc, N'W1', 'Y', '2099-01-01', 200, 100, @acc, N'', @bills, @trip, 1;
    IF EXISTS (SELECT 1 FROM dbo.DailyCash WHERE dc_id = @dc AND dc_purchase_cash = 800 AND dc_purchase_bank = 400
               AND dc_expected_cash = 850 AND dc_expected_bank = 1150)
       AND EXISTS (SELECT 1 FROM dbo.PurchaseAdvances WHERE pa_id = @pa AND pa_status = 'Settled' AND pa_purchase_amount = 1100)
       AND (SELECT COUNT(*) FROM dbo.PurchaseAdvanceBills WHERE pab_advance = @pa) = 1
       AND (SELECT COUNT(*) FROM dbo.Expenses WHERE ex_purchase_advance = @pa AND ex_id = @exId) = 1
        PRINT 'PASS: purchase settled with bills, expenses and balance returned' ELSE PRINT 'FAIL: purchase settlement';

    DELETE FROM @led;
    INSERT INTO @led EXEC dbo.getBankLedger @acc, '2099-01-01', '2099-01-31';
    IF (SELECT TOP 1 bl_balance FROM @led ORDER BY bl_row DESC) = 950
       AND EXISTS (SELECT 1 FROM @led WHERE bl_type = 'Purchase money' AND bl_debit = 500)
       AND EXISTS (SELECT 1 FROM @led WHERE bl_type = 'Purchase return' AND bl_credit = 100)
        PRINT 'PASS: purchase money in bank ledger' ELSE PRINT 'FAIL: purchase ledger';

    -- Recommended ledger entries. Consolidated: Dr Purchase 1300 + Travel 100 = Cr ABC 200 + Cash 800 + Bank 400.
    DECLARE @je TABLE (je_row BIGINT, je_view NVARCHAR(20), je_voucher INT, je_date DATE, je_voucher_type NVARCHAR(20),
                       je_line BIGINT, je_account NVARCHAR(200), je_group NVARCHAR(100), je_debit DECIMAL(14,2),
                       je_credit DECIMAL(14,2), je_narration NVARCHAR(MAX));
    INSERT INTO @je EXEC dbo.getPurchaseAdvanceJournal @pa;
    IF (SELECT SUM(je_debit) FROM @je WHERE je_view = 'Consolidated') = 1400
       AND (SELECT SUM(je_credit) FROM @je WHERE je_view = 'Consolidated') = 1400
       AND EXISTS (SELECT 1 FROM @je WHERE je_view = 'Consolidated' AND je_account = 'ABC Traders' AND je_credit = 200)
       AND EXISTS (SELECT 1 FROM @je WHERE je_view = 'Consolidated' AND je_group = 'Cash-in-Hand' AND je_credit = 800)
       AND EXISTS (SELECT 1 FROM @je WHERE je_view = 'Consolidated' AND je_group = 'Bank Accounts' AND je_credit = 400)
       AND NOT EXISTS (SELECT je_view, je_voucher FROM @je GROUP BY je_view, je_voucher
                       HAVING SUM(ISNULL(je_debit, 0)) <> SUM(ISNULL(je_credit, 0)))
       AND (SELECT COUNT(DISTINCT je_voucher) FROM @je WHERE je_view = 'Detailed') = 4
        PRINT 'PASS: recommended ledger entries balance' ELSE PRINT 'FAIL: ledger entries';

    DELETE FROM @r;
    INSERT INTO @r EXEC dbo.markPurchaseAdvancePosted @pa, 'Y', N'', NULL, 1;
    IF (SELECT id FROM @r) = 0 PRINT 'PASS: posting without voucher no rejected' ELSE PRINT 'FAIL: voucher no required';
    DELETE FROM @r;
    INSERT INTO @r EXEC dbo.markPurchaseAdvancePosted @pa, 'Y', N'JV-101', '2099-01-02', 1;
    DELETE FROM @r;
    INSERT INTO @r EXEC dbo.createOrUpdatePurchaseAdvance @pa, '2099-01-01', @shop, N'Owner', N'Stock', 0,
        1000, 500, @acc, N'W1', 'Y', '2099-01-01', 200, 100, @acc, N'changed', @bills, @trip, 1;
    IF (SELECT id FROM @r) = 0 AND EXISTS (SELECT 1 FROM dbo.PurchaseAdvances WHERE pa_id = @pa AND pa_posted_yn = 'Y' AND pa_voucher_no = 'JV-101')
        PRINT 'PASS: posted purchase is locked' ELSE PRINT 'FAIL: posted lock';
    DELETE FROM @r;
    INSERT INTO @r EXEC dbo.markPurchaseAdvancePosted @pa, 'N', NULL, NULL, 1;

    DELETE FROM @r;
    INSERT INTO @r EXEC dbo.deletePurchaseAdvance @pa;
    IF EXISTS (SELECT 1 FROM dbo.DailyCash WHERE dc_id = @dc AND dc_purchase_cash = 0 AND dc_expected_cash = 1650)
       AND NOT EXISTS (SELECT 1 FROM dbo.Expenses WHERE ex_purchase_advance = @pa)
       AND NOT EXISTS (SELECT 1 FROM dbo.PurchaseAdvanceBills WHERE pab_advance = @pa)
        PRINT 'PASS: deleting purchase money removes bills, expenses and recalculates' ELSE PRINT 'FAIL: purchase delete';

    DELETE FROM @r;
    INSERT INTO @r EXEC dbo.createOrUpdateDailyCash 0, @shop, '2099-01-01', N'[]', NULL, 0, 0, 0, 0, 0, 0, 'Cash', 0, N'', N'[]', 'N', 1;
    IF (SELECT id FROM @r) = 0 PRINT 'PASS: duplicate shop/date rejected' ELSE PRINT 'FAIL: duplicate shop/date';

    DELETE FROM @r;
    INSERT INTO @r EXEC dbo.createOrUpdateDailyCash 0, @shop, '2099-01-02', N'[]', NULL, 0, 100, 0, 0, 0, 0, 'Cash', 0, N'', @banks, 'N', 1;
    IF (SELECT id FROM @r) = 0 PRINT 'PASS: ERP bank without collection account rejected' ELSE PRINT 'FAIL: collection account';

    DELETE FROM @r;
    INSERT INTO @r EXEC dbo.createOrUpdateDailyCash 0, @shop, '2099-01-02', N'[]', NULL, 0, 0, @acc, 0, 0, 0, 'Cash', 0, N'', @banks, 'Y', 1;
    IF (SELECT id FROM @r) = 0 PRINT 'PASS: close without closing count rejected' ELSE PRINT 'FAIL: close validation';

    DELETE FROM @r;
    INSERT INTO @r EXEC dbo.deleteBankAccount @acc;
    IF (SELECT id FROM @r) = 0 PRINT 'PASS: used account delete blocked' ELSE PRINT 'FAIL: delete guard';
ROLLBACK;
GO
