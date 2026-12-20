/*
    06_health_queries.sql
    Standalone T-SQL health check queries covering:
      1. Database sizes (sys.master_files)
      2. Last backup dates by type (msdb.dbo.backupset)
      3. Long-running queries (sys.dm_exec_requests)
      4. Failed logins (sp_readerrorlog)
*/

-- 1. Database Size Report
SELECT
    d.name AS database_name,
    d.state_desc AS state,
    d.recovery_model_desc AS recovery_model,
    CAST(SUM(CASE WHEN mf.type = 0 THEN mf.size ELSE 0 END) * 8.0 / 1024 AS DECIMAL(10, 2)) AS data_size_mb,
    CAST(SUM(CASE WHEN mf.type = 1 THEN mf.size ELSE 0 END) * 8.0 / 1024 AS DECIMAL(10, 2)) AS log_size_mb,
    CAST(SUM(mf.size) * 8.0 / 1024 AS DECIMAL(10, 2)) AS total_size_mb
FROM sys.databases d
INNER JOIN sys.master_files mf
    ON d.database_id = mf.database_id
GROUP BY d.name, d.state_desc, d.recovery_model_desc
ORDER BY total_size_mb DESC;
GO

-- 2. Last Backup Date per Database & Backup Type
SELECT
    d.name AS database_name,
    d.recovery_model_desc AS recovery_model,
    MAX(CASE WHEN bs.type = 'D' THEN bs.backup_finish_date END) AS last_full_backup,
    MAX(CASE WHEN bs.type = 'I' THEN bs.backup_finish_date END) AS last_diff_backup,
    MAX(CASE WHEN bs.type = 'L' THEN bs.backup_finish_date END) AS last_log_backup,
    DATEDIFF(HOUR, MAX(CASE WHEN bs.type = 'D' THEN bs.backup_finish_date END), GETDATE()) AS hours_since_full
FROM sys.databases d
LEFT JOIN msdb.dbo.backupset bs
    ON d.name = bs.database_name
WHERE d.name <> N'tempdb'
GROUP BY d.name, d.recovery_model_desc
ORDER BY d.name;
GO

-- 3. Currently Running / Long-Running Queries (> 1 second)
SELECT
    r.session_id,
    s.login_name,
    DB_NAME(r.database_id) AS database_name,
    r.status,
    r.command,
    r.total_elapsed_time / 1000.0 AS elapsed_seconds,
    r.cpu_time / 1000.0 AS cpu_seconds,
    r.wait_type,
    r.blocking_session_id,
    SUBSTRING(
        st.text,
        (r.statement_start_offset / 2) + 1,
        ((CASE r.statement_end_offset
            WHEN -1 THEN DATALENGTH(st.text)
            ELSE r.statement_end_offset
          END - r.statement_start_offset) / 2) + 1
    ) AS query_text
FROM sys.dm_exec_requests r
INNER JOIN sys.dm_exec_sessions s
    ON r.session_id = s.session_id
OUTER APPLY sys.dm_exec_sql_text(r.sql_handle) st
WHERE r.session_id <> @@SPID
  AND r.session_id > 50
  AND r.total_elapsed_time >= 1000
ORDER BY r.total_elapsed_time DESC;
GO

-- 4. Failed Logins from SQL Server Error Log
EXEC master.dbo.sp_readerrorlog 0, 1, N'Login failed';
GO
