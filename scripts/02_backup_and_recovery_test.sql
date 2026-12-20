/*
    02_backup_and_recovery_test.sql
    Configures FULL recovery model, takes FULL -> DIFFERENTIAL -> LOG backups,
    records backup sizes, restores to AdventureWorks_Test, measures restore time,
    verifies point-in-time marker rows, and runs DBCC CHECKDB.
*/

USE master;
GO

-- 1. Ensure FULL recovery model
ALTER DATABASE [AdventureWorks2022] SET RECOVERY FULL;
GO

-- 2. Take a FULL backup (required to establish the backup chain / LSN base)
BACKUP DATABASE [AdventureWorks2022]
TO DISK = N'/var/opt/mssql/backup/AdventureWorks2022_Full.bak'
WITH
    INIT,
    FORMAT,
    CHECKSUM,
    COMPRESSION,
    NAME = N'AdventureWorks2022 - Full Backup',
    STATS = 25;
GO

-- 3. Simulate a write after the FULL backup (marker for DIFF recovery verification)
USE [AdventureWorks2022];
GO

IF OBJECT_ID(N'dbo.BackupVerificationLog', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.BackupVerificationLog
    (
        LogId        INT IDENTITY(1,1) PRIMARY KEY,
        StageName    NVARCHAR(50) NOT NULL,
        CapturedAt   DATETIME2(3) NOT NULL DEFAULT SYSDATETIME()
    );
END
GO

TRUNCATE TABLE dbo.BackupVerificationLog;
INSERT INTO dbo.BackupVerificationLog (StageName) VALUES (N'After_FULL_Before_DIFF');
GO

-- 4. Take a DIFFERENTIAL backup
BACKUP DATABASE [AdventureWorks2022]
TO DISK = N'/var/opt/mssql/backup/AdventureWorks2022_Diff.bak'
WITH
    DIFFERENTIAL,
    INIT,
    FORMAT,
    CHECKSUM,
    COMPRESSION,
    NAME = N'AdventureWorks2022 - Differential Backup',
    STATS = 25;
GO

-- 5. Simulate a write after the DIFF backup (marker for LOG recovery verification)
INSERT INTO dbo.BackupVerificationLog (StageName) VALUES (N'After_DIFF_Before_LOG');
GO

-- 6. Take a TRANSACTION LOG backup
BACKUP LOG [AdventureWorks2022]
TO DISK = N'/var/opt/mssql/backup/AdventureWorks2022_Log.trn'
WITH
    INIT,
    FORMAT,
    CHECKSUM,
    COMPRESSION,
    NAME = N'AdventureWorks2022 - Transaction Log Backup',
    STATS = 25;
GO

-- 7. Restore full chain (FULL + DIFF + LOG) to AdventureWorks_Test and measure duration
USE master;
GO

IF DB_ID(N'AdventureWorks_Test') IS NOT NULL
BEGIN
    ALTER DATABASE [AdventureWorks_Test] SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE [AdventureWorks_Test];
END
GO

DECLARE @StartTime DATETIME2(3) = SYSDATETIME();
DECLARE @EndTime   DATETIME2(3);

PRINT '=== Starting Restore Chain ===';
PRINT 'Restore Start: ' + CONVERT(NVARCHAR(30), @StartTime, 121);

RESTORE DATABASE [AdventureWorks_Test]
FROM DISK = N'/var/opt/mssql/backup/AdventureWorks2022_Full.bak'
WITH
    MOVE N'AdventureWorks2022'     TO N'/var/opt/mssql/data/AdventureWorks_Test.mdf',
    MOVE N'AdventureWorks2022_log' TO N'/var/opt/mssql/data/AdventureWorks_Test_log.ldf',
    NORECOVERY,
    REPLACE,
    STATS = 25;

RESTORE DATABASE [AdventureWorks_Test]
FROM DISK = N'/var/opt/mssql/backup/AdventureWorks2022_Diff.bak'
WITH
    NORECOVERY,
    STATS = 25;

RESTORE LOG [AdventureWorks_Test]
FROM DISK = N'/var/opt/mssql/backup/AdventureWorks2022_Log.trn'
WITH
    RECOVERY,
    STATS = 25;

SET @EndTime = SYSDATETIME();
PRINT 'Restore End:   ' + CONVERT(NVARCHAR(30), @EndTime, 121);
PRINT 'Restore Time (ms): ' + CAST(DATEDIFF(MILLISECOND, @StartTime, @EndTime) AS NVARCHAR(20));
GO

-- 8. Verify restored marker rows in AdventureWorks_Test
SELECT LogId, StageName, CapturedAt
FROM [AdventureWorks_Test].dbo.BackupVerificationLog
ORDER BY LogId;
GO

-- 9. Run integrity check on the restored database
DBCC CHECKDB (N'AdventureWorks_Test') WITH ALL_ERRORMSGS;
GO

-- 10. Report exact backup sizes and metadata from msdb
SELECT
    bs.database_name,
    CASE bs.type
        WHEN 'D' THEN 'Full'
        WHEN 'I' THEN 'Differential'
        WHEN 'L' THEN 'Transaction Log'
        ELSE bs.type
    END AS backup_type,
    bs.backup_start_date,
    bs.backup_finish_date,
    DATEDIFF(MILLISECOND, bs.backup_start_date, bs.backup_finish_date) AS duration_ms,
    CAST(bs.backup_size / 1024.0 / 1024.0 AS DECIMAL(10, 2))            AS raw_size_mb,
    CAST(bs.compressed_backup_size / 1024.0 / 1024.0 AS DECIMAL(10, 2)) AS compressed_size_mb,
    bmf.physical_device_name
FROM msdb.dbo.backupset bs
INNER JOIN msdb.dbo.backupmediafamily bmf
    ON bs.media_set_id = bmf.media_set_id
WHERE bs.database_name = N'AdventureWorks2022'
  AND bs.backup_finish_date >= DATEADD(MINUTE, -10, GETDATE())
ORDER BY bs.backup_finish_date ASC;
GO
