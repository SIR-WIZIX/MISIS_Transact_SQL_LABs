use AdventureWorksLT2019;
-- Task1.1

DECLARE @schema sysname = N'SalesLT';
DECLARE @table sysname = N'Product';

SELECT
    COLUMN_NAME AS ColumnName,
    DATA_TYPE AS [Type]
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_CATALOG = DB_NAME()
    AND TABLE_SCHEMA = @schema
    AND TABLE_NAME = @table
    AND DATA_TYPE IN (N'char', N'nchar', N'varchar', N'nvarchar', N'text', N'ntext')
ORDER BY ORDINAL_POSITION;
GO

-- Task1.2

DECLARE @schema sysname = N'SalesLT';
DECLARE @table sysname = N'Product';
DECLARE @stringToFind nvarchar(2000) = N'Bike';
DECLARE @ColumnName sysname;
DECLARE @Predicate nvarchar(max) = N'1 = 0';
DECLARE @Sql nvarchar(max);
DECLARE @Offset int = 1;

DECLARE TextColumns CURSOR LOCAL FAST_FORWARD FOR
    SELECT COLUMN_NAME
    FROM INFORMATION_SCHEMA.COLUMNS
    WHERE TABLE_CATALOG = DB_NAME()
        AND TABLE_SCHEMA = @schema
        AND TABLE_NAME = @table
        AND DATA_TYPE IN (N'char', N'nchar', N'varchar', N'nvarchar', N'text', N'ntext')
    ORDER BY ORDINAL_POSITION;

OPEN TextColumns;
FETCH NEXT FROM TextColumns INTO @ColumnName;

WHILE @@FETCH_STATUS = 0
BEGIN
    SET @Predicate += NCHAR(10) + N'    OR CHARINDEX(@Needle, CONVERT(nvarchar(max), '
        + QUOTENAME(@ColumnName) + N')) > 0';

    FETCH NEXT FROM TextColumns INTO @ColumnName;
END;

CLOSE TextColumns;
DEALLOCATE TextColumns;

SET @Sql = N'SELECT * FROM ' + QUOTENAME(@schema) + N'.' + QUOTENAME(@table)
    + N' WHERE ' + @Predicate + N';';

WHILE @Offset <= LEN(@Sql)
BEGIN
    PRINT SUBSTRING(@Sql, @Offset, 2000);
    SET @Offset += 2000;
END;

EXEC sys.sp_executesql
    @Sql,
    N'@Needle nvarchar(2000)',
    @Needle = @stringToFind;
GO

-- Task2.1

CREATE OR ALTER PROCEDURE SalesLT.uspFindStringInTableCore
    @schema sysname,
    @table sysname,
    @stringToFind nvarchar(2000),
    @countOnly bit
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (
        SELECT 1
        FROM INFORMATION_SCHEMA.TABLES
        WHERE TABLE_SCHEMA = @schema
            AND TABLE_NAME = @table
            AND TABLE_TYPE = N'BASE TABLE'
    )
    BEGIN
        THROW 50001, N'Таблица не существует или недоступна.', 1;
    END;

    DECLARE @ColumnName sysname;
    DECLARE @Predicate nvarchar(max) = N'1 = 0';
    DECLARE @Sql nvarchar(max);
    DECLARE @Found int;

    DECLARE TextColumns CURSOR LOCAL FAST_FORWARD FOR
        SELECT COLUMN_NAME
        FROM INFORMATION_SCHEMA.COLUMNS
        WHERE TABLE_CATALOG = DB_NAME()
            AND TABLE_SCHEMA = @schema
            AND TABLE_NAME = @table
            AND DATA_TYPE IN (N'char', N'nchar', N'varchar', N'nvarchar', N'text', N'ntext')
        ORDER BY ORDINAL_POSITION;

    OPEN TextColumns;
    FETCH NEXT FROM TextColumns INTO @ColumnName;

    WHILE @@FETCH_STATUS = 0
    BEGIN
        SET @Predicate += NCHAR(10) + N'    OR CHARINDEX(@Needle, CONVERT(nvarchar(max), '
            + QUOTENAME(@ColumnName) + N')) > 0';

        FETCH NEXT FROM TextColumns INTO @ColumnName;
    END;

    CLOSE TextColumns;
    DEALLOCATE TextColumns;

    SET @Sql = N' FROM ' + QUOTENAME(@schema) + N'.' + QUOTENAME(@table)
        + N' WHERE ' + @Predicate + N';';

    IF @countOnly = 1
        SET @Sql = N'SELECT @Found = COUNT(*)' + @Sql;
    ELSE
        SET @Sql = N'SELECT *' + @Sql + N' SET @Found = @@ROWCOUNT;';

    EXEC sys.sp_executesql
        @Sql,
        N'@Needle nvarchar(2000), @Found int OUTPUT',
        @Needle = @stringToFind,
        @Found = @Found OUTPUT;

    RETURN @Found;
END;
GO

CREATE OR ALTER PROCEDURE SalesLT.uspFindStringInTable
    @schema sysname,
    @table sysname,
    @stringToFind nvarchar(2000)
AS
BEGIN
    DECLARE @Found int;

    EXEC @Found = SalesLT.uspFindStringInTableCore
        @schema = @schema,
        @table = @table,
        @stringToFind = @stringToFind,
        @countOnly = 0;

    RETURN @Found;
END;
GO

DECLARE @Found int;

EXEC @Found = SalesLT.uspFindStringInTable
    @schema = N'SalesLT',
    @table = N'Product',
    @stringToFind = N'Bike';

PRINT CONCAT(N'Найдено строк: ', @Found);
GO

-- Task2.2

DECLARE @schema sysname;
DECLARE @table sysname;
DECLARE @stringToFind nvarchar(2000) = N'Bike';
DECLARE @Found int;

DECLARE DatabaseTables CURSOR LOCAL FAST_FORWARD FOR
    SELECT TABLE_SCHEMA, TABLE_NAME
    FROM INFORMATION_SCHEMA.TABLES
    WHERE TABLE_CATALOG = DB_NAME()
        AND TABLE_TYPE = N'BASE TABLE'
    ORDER BY TABLE_SCHEMA, TABLE_NAME;

OPEN DatabaseTables;
FETCH NEXT FROM DatabaseTables INTO @schema, @table;

WHILE @@FETCH_STATUS = 0
BEGIN
    BEGIN TRY
        EXEC @Found = SalesLT.uspFindStringInTableCore
            @schema = @schema,
            @table = @table,
            @stringToFind = @stringToFind,
            @countOnly = 1;

        IF @Found = 0
            PRINT CONCAT(N'В таблице ', @schema, N'.', @table,
                N' не найдено строк совпадений');
        ELSE
            PRINT CONCAT(N'В таблице ', @schema, N'.', @table,
                N' найдено строк: ', @Found);
    END TRY
    BEGIN CATCH
        PRINT CONCAT(N'Ошибка поиска в таблице ', @schema, N'.', @table,
            N': ', ERROR_MESSAGE());
    END CATCH;

    FETCH NEXT FROM DatabaseTables INTO @schema, @table;
END;

CLOSE DatabaseTables;
DEALLOCATE DatabaseTables;
GO
