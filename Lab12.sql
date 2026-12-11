use AdventureWorksLT2019;

-- Task1.1

WITH CategoryPrices AS (
    SELECT
        ProductCategoryID,
        MIN(CONVERT(decimal(19, 4), ListPrice)) AS MinPrice,
        MAX(CONVERT(decimal(19, 4), ListPrice)) AS MaxPrice
    FROM SalesLT.Product
    WHERE ProductCategoryID IS NOT NULL
    GROUP BY ProductCategoryID
)
SELECT p.*
FROM SalesLT.Product AS p
INNER JOIN CategoryPrices AS c ON c.ProductCategoryID = p.ProductCategoryID
WHERE c.MaxPrice > CONVERT(decimal(19, 4), p.ListPrice) * 20
    OR p.ListPrice > c.MinPrice * 20
ORDER BY p.ProductCategoryID, p.ProductID;

DECLARE @ViolationCount int = @@ROWCOUNT;

IF @ViolationCount > 0
    PRINT CONCAT(N'Правило 20-кратной разницы в цене нарушено у ', @ViolationCount, N' товаров');
ELSE
    PRINT N'Правило 20-кратной разницы в цене соблюдено';
GO

-- Task1.2

CREATE OR ALTER TRIGGER SalesLT.TriggerProductListPriceRules
ON SalesLT.Product
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT (UPDATE(ListPrice) OR UPDATE(ProductCategoryID))
        RETURN;

    DECLARE @TooCheap int;
    DECLARE @TooExpensive int;

    WITH CategoryPrices AS (
        SELECT
            p.ProductCategoryID,
            MIN(CONVERT(decimal(19, 4), p.ListPrice)) AS MinPrice,
            MAX(CONVERT(decimal(19, 4), p.ListPrice)) AS MaxPrice
        FROM SalesLT.Product AS p WITH (UPDLOCK, HOLDLOCK)
        INNER JOIN (
            SELECT DISTINCT ProductCategoryID
            FROM inserted
            WHERE ProductCategoryID IS NOT NULL
        ) AS c ON c.ProductCategoryID = p.ProductCategoryID
        GROUP BY p.ProductCategoryID
    )
    SELECT
        @TooCheap = MAX(CASE WHEN c.MaxPrice > CONVERT(decimal(19, 4), i.ListPrice) * 20 THEN 1 ELSE 0 END),
        @TooExpensive = MAX(CASE WHEN i.ListPrice > c.MinPrice * 20 THEN 1 ELSE 0 END)
    FROM inserted AS i
    INNER JOIN CategoryPrices AS c ON c.ProductCategoryID = i.ProductCategoryID;

    IF @TooCheap = 1
    BEGIN
        THROW 50001, N'Вносимые изменения нарушают правило 20-кратной разницы в цене товаров из одной рубрики (слишком дешево)', 1;
    END;

    IF @TooExpensive = 1
    BEGIN
        THROW 50001, N'Вносимые изменения нарушают правило 20-кратной разницы в цене товаров из одной рубрики (слишком дорого)', 2;
    END;
END;
GO

-- Task1.3

DECLARE @CategoryID int = 5;
DECLARE @MinPrice money;
DECLARE @MaxPrice money;

SELECT
    @MinPrice = MIN(ListPrice),
    @MaxPrice = MAX(ListPrice)
FROM SalesLT.Product
WHERE ProductCategoryID = @CategoryID;

PRINT CONCAT(N'Минимальная цена: ', @MinPrice, N', максимальная цена: ', @MaxPrice);

IF @MinPrice IS NULL OR @MaxPrice = 0
BEGIN
    THROW 50003, N'Для проверки нужна категория с товарами и ненулевой максимальной ценой.', 1;
END;

DECLARE @TestID nvarchar(16) = LEFT(CONVERT(nvarchar(36), NEWID()), 16);
DECLARE @ExpensiveNumber nvarchar(25) = N'L12-H-' + @TestID;
DECLARE @CheapNumber nvarchar(25) = N'L12-L-' + @TestID;
DECLARE @ExpensivePrice money = CONVERT(decimal(19, 4), @MaxPrice) * 21;
DECLARE @CheapPrice money = 0;

BEGIN TRY
    BEGIN TRANSACTION;

    INSERT INTO SalesLT.Product (
        Name, ProductNumber, StandardCost, ListPrice, ProductCategoryID, SellStartDate
    )
    VALUES (
        N'Lab12 Expensive ' + @ExpensiveNumber, @ExpensiveNumber, 0, @ExpensivePrice, @CategoryID, GETDATE()
    );

    ROLLBACK TRANSACTION;
    THROW 50003, N'Ожидаемая ошибка не возникла.', 1;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;

    IF ERROR_NUMBER() <> 50001 OR ERROR_STATE() <> 2
    BEGIN
        THROW;
    END;

    PRINT ERROR_MESSAGE();
END CATCH;

BEGIN TRY
    BEGIN TRANSACTION;

    INSERT INTO SalesLT.Product (
        Name, ProductNumber, StandardCost, ListPrice, ProductCategoryID, SellStartDate
    )
    VALUES (
        N'Lab12 Cheap ' + @CheapNumber, @CheapNumber, 0, @CheapPrice, @CategoryID, GETDATE()
    );

    ROLLBACK TRANSACTION;
    THROW 50003, N'Ожидаемая ошибка не возникла.', 1;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;

    IF ERROR_NUMBER() <> 50001 OR ERROR_STATE() <> 1
    BEGIN
        THROW;
    END;

    PRINT ERROR_MESSAGE();
END CATCH;

SELECT COUNT(*) AS InvalidProducts
FROM SalesLT.Product
WHERE ProductNumber IN (@ExpensiveNumber, @CheapNumber);
GO

-- Task2.1

CREATE OR ALTER TRIGGER SalesLT.TriggerProduct
ON SalesLT.Product
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT UPDATE(ProductCategoryID)
        RETURN;

    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        WHERE i.ProductCategoryID IS NOT NULL
            AND NOT EXISTS (
                SELECT 1
                FROM SalesLT.ProductCategory AS c WITH (HOLDLOCK)
                WHERE c.ProductCategoryID = i.ProductCategoryID
            )
    )
    BEGIN
        THROW 50002, N'Ошибка: попытка нарушения ссылочной целостности между таблицами Product и ProductCategory, транзакция отменена', 0;
    END;
END;
GO

CREATE OR ALTER TRIGGER SalesLT.TriggerProductCategory
ON SalesLT.ProductCategory
AFTER UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF EXISTS (
        SELECT 1
        FROM deleted AS d
        INNER JOIN SalesLT.Product AS p WITH (HOLDLOCK)
            ON p.ProductCategoryID = d.ProductCategoryID
        WHERE NOT EXISTS (
            SELECT 1
            FROM SalesLT.ProductCategory AS c WITH (HOLDLOCK)
            WHERE c.ProductCategoryID = d.ProductCategoryID
        )
    )
    BEGIN
        THROW 50002, N'Ошибка: попытка нарушения ссылочной целостности между таблицами Product и ProductCategory, транзакция отменена', 1;
    END;
END;
GO

-- Task2.2

DECLARE @ProductNumber nvarchar(25) =
    N'L12-FK-' + LEFT(CONVERT(nvarchar(36), NEWID()), 18);

BEGIN TRY
    BEGIN TRANSACTION;

    ALTER TABLE SalesLT.Product
        NOCHECK CONSTRAINT FK_Product_ProductCategory_ProductCategoryID;

    INSERT INTO SalesLT.Product (
        Name, ProductNumber, StandardCost, ListPrice, ProductCategoryID, SellStartDate
    )
    VALUES (
        N'Lab12 Invalid Category ' + @ProductNumber, @ProductNumber, 0, 100, -1, GETDATE()
    );

    ROLLBACK TRANSACTION;
    THROW 50003, N'Ожидаемая ошибка не возникла.', 1;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;

    IF ERROR_NUMBER() <> 50002 OR ERROR_STATE() <> 0
    BEGIN
        THROW;
    END;

    PRINT ERROR_MESSAGE();
END CATCH;

BEGIN TRY
    BEGIN TRANSACTION;

    ALTER TABLE SalesLT.Product
        NOCHECK CONSTRAINT FK_Product_ProductCategory_ProductCategoryID;

    DELETE FROM SalesLT.ProductCategory
    WHERE ProductCategoryID = 5;

    ROLLBACK TRANSACTION;
    THROW 50003, N'Ожидаемая ошибка не возникла.', 1;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;

    IF ERROR_NUMBER() <> 50002 OR ERROR_STATE() <> 1
    BEGIN
        THROW;
    END;

    PRINT ERROR_MESSAGE();
END CATCH;
GO

-- Task2.3

ALTER TABLE SalesLT.Product
    WITH CHECK CHECK CONSTRAINT FK_Product_ProductCategory_ProductCategoryID;

DISABLE TRIGGER SalesLT.TriggerProduct ON SalesLT.Product;
DISABLE TRIGGER SalesLT.TriggerProductCategory ON SalesLT.ProductCategory;

DECLARE @ProductNumber nvarchar(25) =
    N'L12-FK-' + LEFT(CONVERT(nvarchar(36), NEWID()), 18);

BEGIN TRY
    BEGIN TRANSACTION;

    INSERT INTO SalesLT.Product (
        Name, ProductNumber, StandardCost, ListPrice, ProductCategoryID, SellStartDate
    )
    VALUES (
        N'Lab12 Invalid Category ' + @ProductNumber, @ProductNumber, 0, 100, -1, GETDATE()
    );

    ROLLBACK TRANSACTION;
    THROW 50003, N'Ожидаемая ошибка не возникла.', 1;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;

    IF ERROR_NUMBER() <> 547
    BEGIN
        THROW;
    END;

    PRINT ERROR_MESSAGE();
END CATCH;

BEGIN TRY
    BEGIN TRANSACTION;

    DELETE FROM SalesLT.ProductCategory
    WHERE ProductCategoryID = 5;

    ROLLBACK TRANSACTION;
    THROW 50003, N'Ожидаемая ошибка не возникла.', 1;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;

    IF ERROR_NUMBER() <> 547
    BEGIN
        THROW;
    END;

    PRINT ERROR_MESSAGE();
END CATCH;
GO
