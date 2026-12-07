

IF NOT EXISTS (SELECT 1 FROM sys.tables WHERE name = 'PasswordResetCodes')
BEGIN
    CREATE TABLE PasswordResetCodes (
        prc_id INT IDENTITY(1,1) PRIMARY KEY,
        prc_user_id INT NOT NULL,
        prc_code VARBINARY(64) NOT NULL,
        prc_expiry DATETIME NOT NULL,
        prc_attempts INT NOT NULL DEFAULT 0,
        prc_used_yn CHAR(1) NOT NULL DEFAULT 'N',
        prc_cre_date DATETIME NOT NULL
    )
END
GO

CREATE OR ALTER PROC sendPasswordResetCode @username VARCHAR(100), @code VARCHAR(10) AS
BEGIN
    DECLARE @u_id INT, @email NVARCHAR(255), @name NVARCHAR(255)

    SELECT @u_id = u_id, @email = ISNULL(u_email, ''), @name = u_name
    FROM Users WHERE u_username = @username

    IF @u_id IS NULL
    BEGIN
        SELECT 0 id, 'User not found' message, '' email, '' name
        RETURN
    END

    IF LTRIM(RTRIM(@email)) = ''
    BEGIN
        SELECT @u_id id, 'No Email' message, '' email, '' name
        RETURN
    END

    IF EXISTS (SELECT 1 FROM PasswordResetCodes
               WHERE prc_user_id = @u_id AND prc_cre_date > DATEADD(SECOND, -60, dbo.GetGulfTime()))
    BEGIN
        SELECT @u_id id, 'Please wait a minute before asking for a new code' message, '' email, '' name
        RETURN
    END

    UPDATE PasswordResetCodes SET prc_used_yn = 'Y'
    WHERE prc_user_id = @u_id AND prc_used_yn = 'N'

    INSERT INTO PasswordResetCodes (prc_user_id, prc_code, prc_expiry, prc_attempts, prc_used_yn, prc_cre_date)
    VALUES (@u_id, HASHBYTES('SHA2_512', @code), DATEADD(MINUTE, 10, dbo.GetGulfTime()), 0, 'N', dbo.GetGulfTime())

    SELECT @u_id id, 'Success' message, @email email, @name name
END
GO

CREATE OR ALTER PROC verifyPasswordResetCode @username VARCHAR(100), @code VARCHAR(10) AS
BEGIN
    DECLARE @u_id INT, @prc_id INT, @attempts INT

    SELECT @u_id = u_id FROM Users WHERE u_username = @username

    SELECT TOP 1 @prc_id = prc_id, @attempts = prc_attempts
    FROM PasswordResetCodes
    WHERE prc_user_id = @u_id AND prc_used_yn = 'N' AND prc_expiry > dbo.GetGulfTime()
    ORDER BY prc_id DESC

    IF @prc_id IS NULL
    BEGIN
        SELECT 0 id, 'Code expired. Please ask for a new code' message
        RETURN
    END

    IF @attempts >= 5
    BEGIN
        SELECT 0 id, 'Too many wrong tries. Please ask for a new code' message
        RETURN
    END

    IF NOT EXISTS (SELECT 1 FROM PasswordResetCodes
                   WHERE prc_id = @prc_id AND prc_code = HASHBYTES('SHA2_512', @code))
    BEGIN
        UPDATE PasswordResetCodes SET prc_attempts = prc_attempts + 1 WHERE prc_id = @prc_id
        SELECT 0 id, 'Wrong code' message
        RETURN
    END

    SELECT @prc_id id, 'Success' message
END
GO

CREATE OR ALTER PROC resetPassword @username VARCHAR(100), @code VARCHAR(10), @password VARCHAR(250) AS
BEGIN
    DECLARE @r TABLE (id INT, message VARCHAR(200))

    INSERT INTO @r EXEC verifyPasswordResetCode @username, @code

    IF NOT EXISTS (SELECT 1 FROM @r WHERE message = 'Success')
    BEGIN
        SELECT id, message FROM @r
        RETURN
    END

    UPDATE Users SET u_password = HASHBYTES('SHA2_512', @password)
    WHERE u_username = @username

    UPDATE PasswordResetCodes SET prc_used_yn = 'Y'
    WHERE prc_id = (SELECT id FROM @r)

    SELECT 1 id, 'Success' message
END
GO


CREATE OR ALTER PROC sendUsernameReminder @email VARCHAR(255) AS
BEGIN
    SELECT CAST(ROW_NUMBER() OVER (ORDER BY u_id) AS INT) id, u_username username, u_name name
    FROM Users
    WHERE LTRIM(RTRIM(u_email)) = LTRIM(RTRIM(@email))
    AND ISNULL(u_active_yn, 'Y') = 'Y'
END
GO