-- =============================================================
-- "Remember me" sessions for the staff apps (rotating refresh tokens).
--
-- Login with remember = true returns a short JWT (8 h, unchanged) plus a refresh token.
-- The app swaps the refresh token for a new JWT + a NEW refresh token (rotation) whenever
-- the JWT is about to expire. Rules:
--   * Only the SHA-256 hash of a refresh token is stored (urt_hash); the token itself never is.
--   * Sliding lifetime: each use gives REFRESH_TOKEN_DAYS more days (default 30), but a
--     login session (urt_family) never lives longer than REFRESH_TOKEN_MAX_DAYS (default 90).
--   * Reuse of an already-used token = theft suspected → the whole session family is revoked.
--   * The session ends when the user is deactivated or the password changes (any screen),
--     because each row keeps a fingerprint of the password at login (urt_pw_stamp).
-- Re-runnable.
-- =============================================================
IF OBJECT_ID('dbo.UserRefreshTokens') IS NULL
BEGIN
    CREATE TABLE dbo.UserRefreshTokens (
        urt_id           INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_UserRefreshTokens PRIMARY KEY,
        urt_user         INT              NOT NULL,
        urt_hash         CHAR(64)         NOT NULL,          -- SHA-256 hex of the token
        urt_family       UNIQUEIDENTIFIER NOT NULL,          -- one login session (all its rotations)
        urt_device       NVARCHAR(100)    NULL,
        urt_pw_stamp     VARBINARY(32)    NULL,              -- SHA-256 of u_password when issued
        urt_expires      DATETIME         NOT NULL,
        urt_family_expires DATETIME       NOT NULL,          -- absolute end of the session
        urt_used_date    DATETIME         NULL,              -- set when rotated
        urt_revoked_yn   CHAR(1)          NOT NULL CONSTRAINT DF_UserRefreshTokens_Revoked DEFAULT ('N'),
        urt_cre_date     DATETIME         NOT NULL CONSTRAINT DF_UserRefreshTokens_CreDate DEFAULT (dbo.GetGulfTime())
    );
    CREATE UNIQUE INDEX UX_UserRefreshTokens_Hash ON dbo.UserRefreshTokens (urt_hash);
    CREATE INDEX IX_UserRefreshTokens_Family ON dbo.UserRefreshTokens (urt_family);
    CREATE INDEX IX_UserRefreshTokens_User ON dbo.UserRefreshTokens (urt_user);
END
GO

DECLARE @c TABLE (k VARCHAR(100), n NVARCHAR(200), v NVARCHAR(500), d NVARCHAR(500));
INSERT @c VALUES
 ('REFRESH_TOKEN_DAYS', N'Remember me: days without use', N'30', N'Staff app sessions end after this many days without opening the app'),
 ('REFRESH_TOKEN_MAX_DAYS', N'Remember me: maximum days', N'90', N'Staff must sign in again after this many days, however often they use the app');
INSERT INTO dbo.Constants (cn_key, cn_name, cn_value_type, cn_value, cn_description, cn_cre_by, cn_cre_date)
SELECT k, n, 'Number', v, d, 1, dbo.GetGulfTime() FROM @c WHERE NOT EXISTS (SELECT 1 FROM dbo.Constants WHERE cn_key = k);
GO

/* Issue the first refresh token of a new login session. Returns id = user id (> 0) on success. */
CREATE OR ALTER PROCEDURE dbo.createRefreshToken
    @username NVARCHAR(255),
    @hash     CHAR(64),
    @device   NVARCHAR(100) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @now DATETIME = dbo.GetGulfTime();
    DECLARE @days INT = ISNULL(TRY_CAST((SELECT TOP 1 cn_value FROM dbo.Constants WHERE cn_key = 'REFRESH_TOKEN_DAYS') AS INT), 30);
    DECLARE @max  INT = ISNULL(TRY_CAST((SELECT TOP 1 cn_value FROM dbo.Constants WHERE cn_key = 'REFRESH_TOKEN_MAX_DAYS') AS INT), 90);
    DECLARE @user INT, @stamp VARBINARY(32);

    SELECT @user = u.u_id, @stamp = HASHBYTES('SHA2_256', ISNULL(u.u_password, N''))
    FROM dbo.Users u WHERE u.u_username = @username AND u.u_active_yn = 'Y';
    IF @user IS NULL BEGIN SELECT 0 AS id, 'User not found' AS message; RETURN; END;

    -- housekeeping: drop this user's dead tokens
    DELETE FROM dbo.UserRefreshTokens
    WHERE urt_user = @user AND (urt_family_expires < @now OR urt_expires < DATEADD(DAY, -7, @now));

    INSERT dbo.UserRefreshTokens (urt_user, urt_hash, urt_family, urt_device, urt_pw_stamp, urt_expires, urt_family_expires, urt_cre_date)
    VALUES (@user, @hash, NEWID(), LEFT(@device, 100), @stamp,
            DATEADD(DAY, @days, @now), DATEADD(DAY, CASE WHEN @max < @days THEN @days ELSE @max END, @now), @now);

    SELECT @user AS id, 'Success' AS message;
END;
GO

/* Rotate: @hash (presented) → @new_hash. Returns id = user id + message 'Success' + username, or id = 0. */
CREATE OR ALTER PROCEDURE dbo.useRefreshToken
    @hash     CHAR(64),
    @new_hash CHAR(64)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @now DATETIME = dbo.GetGulfTime();
    DECLARE @days INT = ISNULL(TRY_CAST((SELECT TOP 1 cn_value FROM dbo.Constants WHERE cn_key = 'REFRESH_TOKEN_DAYS') AS INT), 30);
    DECLARE @id INT, @user INT, @family UNIQUEIDENTIFIER, @device NVARCHAR(100), @stamp VARBINARY(32),
            @expires DATETIME, @family_expires DATETIME, @used DATETIME, @revoked CHAR(1);

    BEGIN TRY
        BEGIN TRAN;

        SELECT @id = urt_id, @user = urt_user, @family = urt_family, @device = urt_device, @stamp = urt_pw_stamp,
               @expires = urt_expires, @family_expires = urt_family_expires, @used = urt_used_date, @revoked = urt_revoked_yn
        FROM dbo.UserRefreshTokens WITH (UPDLOCK, HOLDLOCK)
        WHERE urt_hash = @hash;

        IF @id IS NULL
        BEGIN
            COMMIT; SELECT 0 AS id, 'Session not found' AS message, CAST(NULL AS NVARCHAR(255)) AS username; RETURN;
        END;

        IF @used IS NOT NULL OR @revoked = 'Y'
        BEGIN
            -- an old token came back: someone else may hold a copy → end the whole session
            UPDATE dbo.UserRefreshTokens SET urt_revoked_yn = 'Y' WHERE urt_family = @family;
            COMMIT; SELECT 0 AS id, 'Session ended' AS message, CAST(NULL AS NVARCHAR(255)) AS username; RETURN;
        END;

        DECLARE @username NVARCHAR(255), @current_stamp VARBINARY(32);
        SELECT @username = u.u_username, @current_stamp = HASHBYTES('SHA2_256', ISNULL(u.u_password, N''))
        FROM dbo.Users u WHERE u.u_id = @user AND u.u_active_yn = 'Y';

        IF @expires < @now OR @family_expires < @now OR @username IS NULL OR @current_stamp <> ISNULL(@stamp, 0x)
        BEGIN
            UPDATE dbo.UserRefreshTokens SET urt_revoked_yn = 'Y' WHERE urt_family = @family;
            COMMIT; SELECT 0 AS id, 'Session expired' AS message, CAST(NULL AS NVARCHAR(255)) AS username; RETURN;
        END;

        UPDATE dbo.UserRefreshTokens SET urt_used_date = @now WHERE urt_id = @id;

        DECLARE @next DATETIME = DATEADD(DAY, @days, @now);
        IF @next > @family_expires SET @next = @family_expires;
        INSERT dbo.UserRefreshTokens (urt_user, urt_hash, urt_family, urt_device, urt_pw_stamp, urt_expires, urt_family_expires, urt_cre_date)
        VALUES (@user, @new_hash, @family, @device, @stamp, @next, @family_expires, @now);

        COMMIT;
        SELECT @user AS id, 'Success' AS message, @username AS username;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        SELECT 0 AS id, ERROR_MESSAGE() AS message, CAST(NULL AS NVARCHAR(255)) AS username;
    END CATCH
END;
GO

/* Sign out: end the session this token belongs to. */
CREATE OR ALTER PROCEDURE dbo.revokeRefreshToken
    @hash CHAR(64)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @family UNIQUEIDENTIFIER = (SELECT urt_family FROM dbo.UserRefreshTokens WHERE urt_hash = @hash);
    IF @family IS NULL BEGIN SELECT 0 AS id, 'Session not found' AS message; RETURN; END;
    UPDATE dbo.UserRefreshTokens SET urt_revoked_yn = 'Y' WHERE urt_family = @family;
    SELECT 1 AS id, 'Success' AS message;
END;
GO
