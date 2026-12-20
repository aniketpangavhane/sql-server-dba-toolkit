# Toolkit Architecture

This repository implements a practical SQL Server 2022 DBA toolkit running inside Docker with automated backups, integrity verification, index maintenance, least-privilege security, and Python-based health reporting.

```mermaid
flowchart LR
    subgraph Host["Host Machine (Windows)"]
        PY["Python + pyodbc\n(scripts/health_report.py)"]
        RPT["reports/\nHTML + CSV"]
        CLI["docker exec sqlcmd"]
    end

    subgraph Container["Docker Container: sql1 (SQL Server 2022 Developer)"]
        DB["AdventureWorks2022\n(FULL Recovery)"]
        TEST["AdventureWorks_Test\n(Restore Validation)"]
        AGENT["SQL Server Agent\nBackup & Maintenance Jobs"]
        BAK["/var/opt/mssql/backup/\nFULL · DIFF · LOG"]
        MSDB["msdb\nbackupset & sysjobs"]
    end

    AGENT -->|"Daily FULL / 6h DIFF / Hourly LOG"| BAK
    BAK -->|"RESTORE WITH NORECOVERY -> RECOVERY"| TEST
    TEST -->|"DBCC CHECKDB"| TEST
    AGENT -->|"Weekly REORG/REBUILD + Stats + CHECKDB"| DB
    CLI --> DB
    PY -->|"sys.master_files / dm_exec_requests / sp_readerrorlog"| DB
    PY -->|"Backup history"| MSDB
    PY --> RPT
```

## Backup Chain Strategy

| Backup Type | Job Name | Schedule | Purpose |
| :--- | :--- | :--- | :--- |
| Full | `AW_Backup_Full_Daily` | Daily at 01:00 | Base LSN anchor for restore chain |
| Differential | `AW_Backup_Diff_6Hour` | Every 6 hours | Captures extents modified since last Full |
| Transaction Log | `AW_Backup_Log_Hourly` | Every 1 hour | Point-in-time recovery window (1h RPO) |
| Maintenance | `AW_Maintenance_Weekly` | Sundays at 02:00 | Index REORGANIZE (5–30%), REBUILD (>30%), `sp_updatestats`, `DBCC CHECKDB` |
