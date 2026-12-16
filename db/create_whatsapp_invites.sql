/* =====================================================================================================
   Offline ERP > Qbizo Customers: WhatsApp community invites. Re-runnable.
   The customer list comes from Qbizo (Persons, PersonType = 1) through api/Qbizo (report "customers").
   WhatsApp has no API to add people to a Community, so staff send the invite link from their own WhatsApp
   (wa.me link with a ready message). This table remembers who was invited / joined so nobody is messaged twice.
   Settings (dbo.Constants): WHATSAPP_COMMUNITY_LINK, WHATSAPP_INVITE_MESSAGE ({name} and {link} are replaced).
   ===================================================================================================== */
SET NOCOUNT ON;

IF OBJECT_ID('dbo.WhatsAppInvites', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.WhatsAppInvites (
        wi_id            INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_WhatsAppInvites PRIMARY KEY,
        wi_phone         VARCHAR(20)   NOT NULL,              -- digits with country code, e.g. 919562098483
        wi_name          NVARCHAR(150) NULL,
        wi_source        VARCHAR(20)   NOT NULL CONSTRAINT DF_WhatsAppInvites_wi_source DEFAULT ('Qbizo'),
        wi_status        VARCHAR(10)   NOT NULL CONSTRAINT DF_WhatsAppInvites_wi_status DEFAULT ('Invited'), -- Invited / Joined / Declined
        wi_invite_count  INT           NOT NULL CONSTRAINT DF_WhatsAppInvites_wi_invite_count DEFAULT (0),
        wi_last_invited  DATETIME      NULL,
        wi_cre_by        INT           NULL,
        wi_cre_date      DATETIME      NOT NULL CONSTRAINT DF_WhatsAppInvites_wi_cre_date DEFAULT (dbo.GetGulfTime()),
        wi_upd_by        INT           NULL,
        wi_upd_date      DATETIME      NULL
    );
    CREATE UNIQUE INDEX UX_WhatsAppInvites_wi_phone ON dbo.WhatsAppInvites (wi_phone);
END;
GO

INSERT INTO dbo.Constants (cn_key, cn_name, cn_value_type, cn_value, cn_description, cn_cre_by, cn_cre_date)
SELECT v.k, v.n, 'Text', v.v, v.d, 1, dbo.GetGulfTime()
FROM (VALUES
    ('WHATSAPP_COMMUNITY_LINK', 'WhatsApp: Community invite link', '',
     'Invite link of the Mizara WhatsApp community (WhatsApp > Community > Invite members > Copy link), e.g. https://chat.whatsapp.com/...'),
    ('WHATSAPP_INVITE_MESSAGE', 'WhatsApp: Invite message',
     N'Hi {name}, thank you for shopping at Mizara Fancy! Join our WhatsApp community for new arrivals and offers: {link}',
     'Message sent with the community invite. {name} = customer name, {link} = community link')
) v(k, n, v, d)
WHERE NOT EXISTS (SELECT 1 FROM dbo.Constants c WHERE c.cn_key = v.k);
GO

/* All invites (the page matches them to Qbizo customers by phone). */
CREATE OR ALTER PROCEDURE dbo.getWhatsAppInvites
AS
BEGIN
    SET NOCOUNT ON;
    SELECT wi.wi_id, wi.wi_phone, wi.wi_name, wi.wi_source, wi.wi_status, wi.wi_invite_count, wi.wi_last_invited,
           wi.wi_cre_by, wi.wi_cre_date, wi.wi_upd_by, wi.wi_upd_date,
           TRIM(CONCAT(ISNULL(u.u_username, ''), ' ', ISNULL(u.u_name, ''))) AS wi_upd_by_name
    FROM dbo.WhatsAppInvites wi
    LEFT JOIN dbo.Users u ON u.u_id = ISNULL(wi.wi_upd_by, wi.wi_cre_by)
    ORDER BY wi.wi_last_invited DESC;
END;
GO

/* Records an invite (@wi_status = 'Invited' adds one to the count) or a status change (Joined / Declined). */
CREATE OR ALTER PROCEDURE dbo.createOrUpdateWhatsAppInvite
    @wi_phone  VARCHAR(20),
    @wi_name   NVARCHAR(150) = NULL,
    @wi_status VARCHAR(10)   = 'Invited',
    @wi_user   INT           = 0
AS
BEGIN
    SET NOCOUNT ON;
    SET @wi_phone = LTRIM(RTRIM(ISNULL(@wi_phone, '')));
    IF @wi_phone = '' OR @wi_phone LIKE '%[^0-9]%' OR LEN(@wi_phone) < 10
    BEGIN SELECT 0 AS id, 'Invalid phone number' AS message; RETURN; END;
    IF @wi_status NOT IN ('Invited', 'Joined', 'Declined')
    BEGIN SELECT 0 AS id, 'Invalid status' AS message; RETURN; END;

    DECLARE @id INT = (SELECT wi_id FROM dbo.WhatsAppInvites WHERE wi_phone = @wi_phone);
    IF @id IS NULL
    BEGIN
        INSERT INTO dbo.WhatsAppInvites (wi_phone, wi_name, wi_status, wi_invite_count, wi_last_invited, wi_cre_by, wi_cre_date)
        VALUES (@wi_phone, @wi_name, @wi_status, CASE WHEN @wi_status = 'Invited' THEN 1 ELSE 0 END,
                CASE WHEN @wi_status = 'Invited' THEN dbo.GetGulfTime() END, @wi_user, dbo.GetGulfTime());
        SET @id = CAST(SCOPE_IDENTITY() AS INT);
    END
    ELSE
        UPDATE dbo.WhatsAppInvites
        SET wi_name = ISNULL(@wi_name, wi_name),
            wi_status = @wi_status,
            wi_invite_count = wi_invite_count + CASE WHEN @wi_status = 'Invited' THEN 1 ELSE 0 END,
            wi_last_invited = CASE WHEN @wi_status = 'Invited' THEN dbo.GetGulfTime() ELSE wi_last_invited END,
            wi_upd_by = @wi_user, wi_upd_date = dbo.GetGulfTime()
        WHERE wi_id = @id;

    SELECT @id AS id, CASE @wi_status WHEN 'Invited' THEN 'Invite recorded' ELSE 'Marked as ' + @wi_status END AS message;
END;
GO

/* Undo: forget an invite (e.g. sent to the wrong number). */
CREATE OR ALTER PROCEDURE dbo.deleteWhatsAppInvite
    @wi_phone VARCHAR(20)
AS
BEGIN
    SET NOCOUNT ON;
    DELETE FROM dbo.WhatsAppInvites WHERE wi_phone = @wi_phone;
    IF @@ROWCOUNT = 0 BEGIN SELECT 0 AS id, 'Invite not found' AS message; RETURN; END;
    SELECT 1 AS id, 'Invite removed' AS message;
END;
GO

/* Menu: Offline ERP > Qbizo Customers (admin role). */
DECLARE @menuId INT = (SELECT TOP 1 m_id FROM dbo.Menus WHERE m_name = 'Offline ERP' AND m_parrent = 0 AND m_type = 'Menu');
IF @menuId IS NOT NULL
BEGIN
    IF NOT EXISTS (SELECT 1 FROM dbo.Menus WHERE m_link = 'qbizo-customers')
        INSERT INTO dbo.Menus (m_name, m_link, m_fa_icon, m_parrent, m_type, m_cre_by, m_cre_date)
        VALUES ('Qbizo Customers', 'qbizo-customers', '', @menuId, 'MenuItem', 1, dbo.GetGulfTime());
    INSERT INTO dbo.RoleMenu (rm_role, rm_menu, rm_cre_by, rm_cre_date)
    SELECT 1, m.m_id, 1, dbo.GetGulfTime() FROM dbo.Menus m
    WHERE m.m_link = 'qbizo-customers' AND NOT EXISTS (SELECT 1 FROM dbo.RoleMenu r WHERE r.rm_role = 1 AND r.rm_menu = m.m_id);
END
ELSE
    PRINT 'Run create_qbizo_menu.sql first (Offline ERP menu missing).';
GO

/* Qbizo API access: also allowed for roles that only have the customers page. */
CREATE OR ALTER PROCEDURE dbo.checkQbizoAccess
    @username NVARCHAR(100)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT CASE WHEN EXISTS (
        SELECT 1 FROM dbo.Users u
        WHERE u.u_username = @username AND ISNULL(u.u_active_yn, 'Y') = 'Y'
          AND (u.u_is_admin = 'Y'
               OR EXISTS (SELECT 1 FROM dbo.RoleMenu rm JOIN dbo.Menus m ON m.m_id = rm.rm_menu
                          WHERE rm.rm_role = u.u_role_id AND m.m_link IN ('qbizo-reports', 'qbizo-margins', 'qbizo-forecast', 'qbizo-customers')))
    ) THEN 'Y' ELSE 'N' END AS allowed;
END;
GO

SELECT m_id, m_name, m_link, m_parrent FROM dbo.Menus WHERE m_link = 'qbizo-customers';
SELECT cn_key, cn_value FROM dbo.Constants WHERE cn_key LIKE 'WHATSAPP_%';
GO
