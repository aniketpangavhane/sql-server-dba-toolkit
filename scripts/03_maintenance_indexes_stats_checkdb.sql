/*
    03_maintenance_indexes_stats_checkdb.sql
    Index fragmentation analysis, threshold-based maintenance:
      - 5% to 30% fragmentation  -> ALTER INDEX ... REORGANIZE
      - > 30% fragmentation      -> ALTER INDEX ... REBUILD
    Followed by UPDATE STATISTICS and DBCC CHECKDB.
*/

USE [AdventureWorks2022];
GO

-- Optional: inspect current fragmentation snapshot BEFORE maintenance
SELECT
    s.name AS schema_name,
    t.name AS table_name,
    i.name AS index_name,
    i.type_desc AS index_type,
    ips.page_count,
    CAST(ips.avg_fragmentation_in_percent AS DECIMAL(5, 2)) AS frag_pct_before
FROM sys.dm_db_index_physical_stats(DB_ID(), NULL, NULL, NULL, 'LIMITED') ips
INNER JOIN sys.indexes i
    ON ips.object_id = i.object_id AND ips.index_id = i.index_id
INNER JOIN sys.tables t
    ON i.object_id = t.object_id
INNER JOIN sys.schemas s
    ON t.schema_id = s.schema_id
WHERE i.index_id > 0
  AND i.is_disabled = 0
  AND ips.avg_fragmentation_in_percent >= 5.0
  AND ips.page_count >= 10
ORDER BY ips.avg_fragmentation_in_percent DESC;
GO

-- Maintenance procedure (reusable by SQL Server Agent job)
CREATE OR ALTER PROCEDURE dbo.usp_RunDatabaseMaintenance
    @MinPageCount      INT   = 10,
    @ReorgThreshold    FLOAT = 5.0,
    @RebuildThreshold  FLOAT = 30.0,
    @RunUpdateStats    BIT   = 1,
    @RunCheckDb        BIT   = 1
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @SchemaName SYSNAME;
    DECLARE @TableName  SYSNAME;
    DECLARE @IndexName  SYSNAME;
    DECLARE @FragPct    FLOAT;
    DECLARE @PageCount  BIGINT;
    DECLARE @Action     NVARCHAR(20);
    DECLARE @Sql        NVARCHAR(MAX);
    DECLARE @ReorgCount   INT = 0;
    DECLARE @RebuildCount INT = 0;

    IF OBJECT_ID(N'tempdb..#FragWork') IS NOT NULL DROP TABLE #FragWork;

    SELECT
        s.name AS schema_name,
        t.name AS table_name,
        i.name AS index_name,
        ips.page_count,
        ips.avg_fragmentation_in_percent AS frag_pct
    INTO #FragWork
    FROM sys.dm_db_index_physical_stats(DB_ID(), NULL, NULL, NULL, 'LIMITED') ips
    INNER JOIN sys.indexes i
        ON ips.object_id = i.object_id AND ips.index_id = i.index_id
    INNER JOIN sys.tables t
        ON i.object_id = t.object_id
    INNER JOIN sys.schemas s
        ON t.schema_id = s.schema_id
    WHERE i.index_id > 0
      AND i.is_disabled = 0
      AND i.name IS NOT NULL
      AND ips.page_count >= @MinPageCount
      AND ips.avg_fragmentation_in_percent >= @ReorgThreshold
    ORDER BY ips.avg_fragmentation_in_percent DESC;

    DECLARE idx_cursor CURSOR LOCAL FAST_FORWARD FOR
        SELECT schema_name, table_name, index_name, page_count, frag_pct
        FROM #FragWork
        ORDER BY frag_pct DESC;

    OPEN idx_cursor;
    FETCH NEXT FROM idx_cursor INTO @SchemaName, @TableName, @IndexName, @PageCount, @FragPct;

    WHILE @@FETCH_STATUS = 0
    BEGIN
        IF @FragPct > @RebuildThreshold
        BEGIN
            SET @Action = N'REBUILD';
            SET @Sql = N'ALTER INDEX ' + QUOTENAME(@IndexName)
                     + N' ON ' + QUOTENAME(@SchemaName) + N'.' + QUOTENAME(@TableName)
                     + N' REBUILD WITH (ONLINE = OFF, SORT_IN_TEMPDB = OFF);';
            SET @RebuildCount += 1;
        END
        ELSE
        BEGIN
            SET @Action = N'REORGANIZE';
            SET @Sql = N'ALTER INDEX ' + QUOTENAME(@IndexName)
                     + N' ON ' + QUOTENAME(@SchemaName) + N'.' + QUOTENAME(@TableName)
                     + N' REORGANIZE;';
            SET @ReorgCount += 1;
        END

        PRINT CONCAT(
            @Action, N' | ',
            @SchemaName, N'.', @TableName, N'.', @IndexName,
            N' | pages=', @PageCount,
            N' | frag_before=', CAST(@FragPct AS DECIMAL(5,2)), N'%'
        );

        EXEC sp_executesql @Sql;

        FETCH NEXT FROM idx_cursor INTO @SchemaName, @TableName, @IndexName, @PageCount, @FragPct;
    END

    CLOSE idx_cursor;
    DEALLOCATE idx_cursor;

    PRINT CONCAT(N'Index Maintenance Summary: Reorganized=', @ReorgCount, N', Rebuilt=', @RebuildCount);

    IF @RunUpdateStats = 1
    BEGIN
        PRINT N'Running UPDATE STATISTICS (sp_updatestats)...';
        EXEC sp_updatestats;
    END

    IF @RunCheckDb = 1
    BEGIN
        PRINT N'Running DBCC CHECKDB...';
        DECLARE @DbName SYSNAME = DB_NAME();
        DBCC CHECKDB (@DbName) WITH NO_INFOMSGS, ALL_ERRORMSGS;
        PRINT N'DBCC CHECKDB completed with no errors.';
    END
END;
GO

-- Execute maintenance procedure
EXEC dbo.usp_RunDatabaseMaintenance
    @MinPageCount     = 10,
    @ReorgThreshold   = 5.0,
    @RebuildThreshold = 30.0,
    @RunUpdateStats   = 1,
    @RunCheckDb       = 1;
GO

-- Inspect fragmentation snapshot AFTER maintenance
SELECT
    s.name AS schema_name,
    t.name AS table_name,
    i.name AS index_name,
    i.type_desc AS index_type,
    ips.page_count,
    CAST(ips.avg_fragmentation_in_percent AS DECIMAL(5, 2)) AS frag_pct_after
FROM sys.dm_db_index_physical_stats(DB_ID(), NULL, NULL, NULL, 'LIMITED') ips
INNER JOIN sys.indexes i
    ON ips.object_id = i.object_id AND ips.index_id = i.index_id
INNER JOIN sys.tables t
    ON i.object_id = t.object_id
INNER JOIN sys.schemas s
    ON t.schema_id = s.schema_id
WHERE i.index_id > 0
  AND i.is_disabled = 0
  AND ips.avg_fragmentation_in_percent >= 5.0
  AND ips.page_count >= 10
ORDER BY ips.avg_fragmentation_in_percent DESC;
GO
