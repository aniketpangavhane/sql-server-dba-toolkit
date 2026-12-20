/*
    01_restore_adventureworks.sql
    Inspects AdventureWorks2022.bak logical file names and restores it to SQL Server on Linux (Docker).

    Prerequisites:
      docker cp AdventureWorks2022.bak sql1:/var/opt/mssql/backup/AdventureWorks2022.bak
*/

USE master;
GO

-- 1. Inspect backup metadata and logical file names
RESTORE HEADERONLY
FROM DISK = N'/var/opt/mssql/backup/AdventureWorks2022.bak';
GO

RESTORE FILELISTONLY
FROM DISK = N'/var/opt/mssql/backup/AdventureWorks2022.bak';
GO

-- 2. Restore AdventureWorks2022 with explicit file paths for Linux container
--    Adjust logical names if RESTORE FILELISTONLY shows different names.
IF DB_ID(N'AdventureWorks2022') IS NOT NULL
BEGIN
    ALTER DATABASE [AdventureWorks2022] SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
END
GO

RESTORE DATABASE [AdventureWorks2022]
FROM DISK = N'/var/opt/mssql/backup/AdventureWorks2022.bak'
WITH
    MOVE N'AdventureWorks2022'     TO N'/var/opt/mssql/data/AdventureWorks2022.mdf',
    MOVE N'AdventureWorks2022_log' TO N'/var/opt/mssql/data/AdventureWorks2022_log.ldf',
    REPLACE,
    STATS = 10;
GO

ALTER DATABASE [AdventureWorks2022] SET MULTI_USER;
GO

-- 3. Verify database state and recovery model
SELECT
    name,
    state_desc,
    recovery_model_desc,
    compatibility_level,
    create_date
FROM sys.databases
WHERE name = N'AdventureWorks2022';
GO
