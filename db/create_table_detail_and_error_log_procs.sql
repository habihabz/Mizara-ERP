/*
    Procedures called by TableDetailRepository and ErrorLogRepository that were missing
    from the original ERP database (Table Details edit/save and single error-log fetch).
*/
CREATE OR ALTER PROCEDURE dbo.getTableDetail @id INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT td_id, td_table_name, td_column_name, td_remarks
    FROM TableDetails
    WHERE td_id = @id;
END;
GO

CREATE OR ALTER PROCEDURE dbo.createOrUpdateTableDetail
    @td_id INT, @td_table_name NVARCHAR(255), @td_column_name NVARCHAR(255), @td_remarks NVARCHAR(MAX)
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM TableDetails WHERE td_id = @td_id)
    BEGIN
        UPDATE TableDetails
        SET td_table_name = @td_table_name, td_column_name = @td_column_name, td_remarks = @td_remarks
        WHERE td_id = @td_id;
        SELECT @td_id AS id, 'Success' AS message;
    END
    ELSE IF EXISTS (SELECT 1 FROM TableDetails WHERE td_table_name = @td_table_name AND td_column_name = @td_column_name)
        SELECT 0 AS id, 'Already Exists' AS message;
    ELSE
    BEGIN
        INSERT INTO TableDetails (td_table_name, td_column_name, td_remarks)
        VALUES (@td_table_name, @td_column_name, @td_remarks);
        SELECT CAST(SCOPE_IDENTITY() AS INT) AS id, 'Success' AS message;
    END
END;
GO

CREATE OR ALTER PROCEDURE dbo.deleteTableDetail @id INT
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM TableDetails WHERE td_id = @id)
    BEGIN
        DELETE FROM TableDetails WHERE td_id = @id;
        SELECT @id AS id, 'Success' AS message;
    END
    ELSE
        SELECT 0 AS id, 'No Data Found' AS message;
END;
GO

CREATE OR ALTER PROCEDURE dbo.getErrorLog @id INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT el.*, CONCAT(u_username, ' ', u_name) AS el_cre_by_name
    FROM ErrorLogs el
    LEFT JOIN Users ON u_id = el.el_cre_by
    WHERE el.el_id = @id;
END;
GO
