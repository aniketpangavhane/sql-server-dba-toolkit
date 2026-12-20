/*
    05_agent_jobs.sql
    Creates SQL Server Agent jobs for automated backups and weekly maintenance:
      1. AW_Backup_Full_Daily   (Daily at 01:00)
      2. AW_Backup_Diff_6Hour   (Every 6 hours)
      3. AW_Backup_Log_Hourly   (Every 1 hour)
      4. AW_Maintenance_Weekly  (Sundays at 02:00)

    Requires SQL Server Agent enabled (MSSQL_AGENT_ENABLED=true).
*/

USE msdb;
GO

-- Helper cleanup for idempotency
IF EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = N'AW_Backup_Full_Daily')
    EXEC msdb.dbo.sp_delete_job @job_name = N'AW_Backup_Full_Daily';
IF EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = N'AW_Backup_Diff_6Hour')
    EXEC msdb.dbo.sp_delete_job @job_name = N'AW_Backup_Diff_6Hour';
IF EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = N'AW_Backup_Log_Hourly')
    EXEC msdb.dbo.sp_delete_job @job_name = N'AW_Backup_Log_Hourly';
IF EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = N'AW_Maintenance_Weekly')
    EXEC msdb.dbo.sp_delete_job @job_name = N'AW_Maintenance_Weekly';
GO

-- 1. Daily FULL Backup (01:00)
EXEC msdb.dbo.sp_add_job
    @job_name        = N'AW_Backup_Full_Daily',
    @enabled         = 1,
    @description     = N'Daily compressed FULL backup with CHECKSUM for AdventureWorks2022.',
    @category_name   = N'Database Maintenance',
    @owner_login_name = N'sa';

EXEC msdb.dbo.sp_add_jobstep
    @job_name      = N'AW_Backup_Full_Daily',
    @step_name     = N'Full Backup',
    @subsystem     = N'TSQL',
    @database_name = N'master',
    @command       = N'
DECLARE @File NVARCHAR(260) = N''/var/opt/mssql/backup/AW_Full_''
    + CONVERT(NVARCHAR(8), GETDATE(), 112) + N''_''
    + REPLACE(CONVERT(NVARCHAR(8), GETDATE(), 108), N'':'', N'''') + N''.bak'';
BACKUP DATABASE [AdventureWorks2022]
TO DISK = @File
WITH CHECKSUM, COMPRESSION, INIT, NAME = N''Scheduled Full Backup'';
',
    @on_success_action = 1,
    @on_fail_action    = 2;

EXEC msdb.dbo.sp_add_schedule
    @schedule_name        = N'AW_Daily_0100',
    @freq_type            = 4,   -- Daily
    @freq_interval        = 1,
    @active_start_time    = 010000;

EXEC msdb.dbo.sp_attach_schedule
    @job_name      = N'AW_Backup_Full_Daily',
    @schedule_name = N'AW_Daily_0100';

EXEC msdb.dbo.sp_add_jobserver
    @job_name    = N'AW_Backup_Full_Daily',
    @server_name = N'(local)';
GO

-- 2. Differential Backup (every 6 hours)
EXEC msdb.dbo.sp_add_job
    @job_name         = N'AW_Backup_Diff_6Hour',
    @enabled          = 1,
    @description      = N'Compressed DIFFERENTIAL backup every 6 hours for AdventureWorks2022.',
    @category_name    = N'Database Maintenance',
    @owner_login_name = N'sa';

EXEC msdb.dbo.sp_add_jobstep
    @job_name      = N'AW_Backup_Diff_6Hour',
    @step_name     = N'Differential Backup',
    @subsystem     = N'TSQL',
    @database_name = N'master',
    @command       = N'
DECLARE @File NVARCHAR(260) = N''/var/opt/mssql/backup/AW_Diff_''
    + CONVERT(NVARCHAR(8), GETDATE(), 112) + N''_''
    + REPLACE(CONVERT(NVARCHAR(8), GETDATE(), 108), N'':'', N'''') + N''.bak'';
BACKUP DATABASE [AdventureWorks2022]
TO DISK = @File
WITH DIFFERENTIAL, CHECKSUM, COMPRESSION, INIT, NAME = N''Scheduled Differential Backup'';
',
    @on_success_action = 1,
    @on_fail_action    = 2;

EXEC msdb.dbo.sp_add_schedule
    @schedule_name         = N'AW_Every_6_Hours',
    @freq_type             = 4,  -- Daily
    @freq_interval         = 1,
    @freq_subday_type      = 8,  -- Hours
    @freq_subday_interval  = 6,
    @active_start_time     = 000000;

EXEC msdb.dbo.sp_attach_schedule
    @job_name      = N'AW_Backup_Diff_6Hour',
    @schedule_name = N'AW_Every_6_Hours';

EXEC msdb.dbo.sp_add_jobserver
    @job_name    = N'AW_Backup_Diff_6Hour',
    @server_name = N'(local)';
GO

-- 3. Transaction Log Backup (every 1 hour)
EXEC msdb.dbo.sp_add_job
    @job_name         = N'AW_Backup_Log_Hourly',
    @enabled          = 1,
    @description      = N'Compressed TRANSACTION LOG backup every hour for AdventureWorks2022.',
    @category_name    = N'Database Maintenance',
    @owner_login_name = N'sa';

EXEC msdb.dbo.sp_add_jobstep
    @job_name      = N'AW_Backup_Log_Hourly',
    @step_name     = N'Log Backup',
    @subsystem     = N'TSQL',
    @database_name = N'master',
    @command       = N'
DECLARE @File NVARCHAR(260) = N''/var/opt/mssql/backup/AW_Log_''
    + CONVERT(NVARCHAR(8), GETDATE(), 112) + N''_''
    + REPLACE(CONVERT(NVARCHAR(8), GETDATE(), 108), N'':'', N'''') + N''.trn'';
BACKUP LOG [AdventureWorks2022]
TO DISK = @File
WITH CHECKSUM, COMPRESSION, INIT, NAME = N''Scheduled Log Backup'';
',
    @on_success_action = 1,
    @on_fail_action    = 2;

EXEC msdb.dbo.sp_add_schedule
    @schedule_name         = N'AW_Every_1_Hour',
    @freq_type             = 4,  -- Daily
    @freq_interval         = 1,
    @freq_subday_type      = 8,  -- Hours
    @freq_subday_interval  = 1,
    @active_start_time     = 001500;

EXEC msdb.dbo.sp_attach_schedule
    @job_name      = N'AW_Backup_Log_Hourly',
    @schedule_name = N'AW_Every_1_Hour';

EXEC msdb.dbo.sp_add_jobserver
    @job_name    = N'AW_Backup_Log_Hourly',
    @server_name = N'(local)';
GO

-- 4. Weekly Maintenance Job (Sundays at 02:00)
EXEC msdb.dbo.sp_add_job
    @job_name         = N'AW_Maintenance_Weekly',
    @enabled          = 1,
    @description      = N'Weekly index REORGANIZE/REBUILD, UPDATE STATISTICS, and DBCC CHECKDB.',
    @category_name    = N'Database Maintenance',
    @owner_login_name = N'sa';

EXEC msdb.dbo.sp_add_jobstep
    @job_name      = N'AW_Maintenance_Weekly',
    @step_name     = N'Run Index Maintenance + Stats + CheckDB',
    @subsystem     = N'TSQL',
    @database_name = N'AdventureWorks2022',
    @command       = N'EXEC dbo.usp_RunDatabaseMaintenance @MinPageCount = 10, @ReorgThreshold = 5.0, @RebuildThreshold = 30.0, @RunUpdateStats = 1, @RunCheckDb = 1;',
    @on_success_action = 1,
    @on_fail_action    = 2;

EXEC msdb.dbo.sp_add_schedule
    @schedule_name     = N'AW_Weekly_Sunday_0200',
    @freq_type         = 8,   -- Weekly
    @freq_interval     = 1,   -- Sunday
    @freq_recurrence_factor = 1,
    @active_start_time = 020000;

EXEC msdb.dbo.sp_attach_schedule
    @job_name      = N'AW_Maintenance_Weekly',
    @schedule_name = N'AW_Weekly_Sunday_0200';

EXEC msdb.dbo.sp_add_jobserver
    @job_name    = N'AW_Maintenance_Weekly',
    @server_name = N'(local)';
GO

-- Verify all jobs exist and are enabled
SELECT
    j.name AS job_name,
    j.enabled,
    s.name AS schedule_name,
    j.description
FROM msdb.dbo.sysjobs j
LEFT JOIN msdb.dbo.sysjobschedules js ON j.job_id = js.job_id
LEFT JOIN msdb.dbo.sysschedules s ON js.schedule_id = s.schedule_id
WHERE j.name LIKE N'AW_%'
ORDER BY j.name;
GO
