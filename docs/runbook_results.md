# Runbook Results & Captured Metrics

> **Status:** Pending live execution. Start Docker Desktop and ensure `backups/AdventureWorks2022.bak` is fully downloaded, then run `scripts/run_all.ps1` and fill in the measured values below.

## Backup & Recovery Metrics

| Backup Type | File | Raw Size (MB) | Compressed Size (MB) | Duration (ms) |
| :--- | :--- | ---: | ---: | ---: |
| Full | `AdventureWorks2022_Full.bak` | _TBD_ | _TBD_ | _TBD_ |
| Differential | `AdventureWorks2022_Diff.bak` | _TBD_ | _TBD_ | _TBD_ |
| Transaction Log | `AdventureWorks2022_Log.trn` | _TBD_ | _TBD_ | _TBD_ |

- **Restore chain (`FULL` + `DIFF` + `LOG` → `AdventureWorks_Test`) elapsed time:** _TBD_
- **Verification marker rows (`After_FULL_Before_DIFF`, `After_DIFF_Before_LOG`):** _TBD_
- **`DBCC CHECKDB ('AdventureWorks_Test')`:** _TBD_

## Index Maintenance (Before vs. After)

| Index | Pages | Fragmentation Before (%) | Action | Fragmentation After (%) |
| :--- | ---: | ---: | :--- | ---: |
| _TBD_ | _TBD_ | _TBD_ | _TBD_ | _TBD_ |

## Least-Privilege Security Test

| Test | Login | Expected | Actual |
| :--- | :--- | :--- | :--- |
| `SELECT TOP 5 * FROM Person.Person` | `readonly_app` | Succeeds | _TBD_ |
| `INSERT INTO dbo.BackupVerificationLog` | `readonly_app` | Permission denied | _TBD_ |
| Bad password login attempt | `readonly_app` | Logged in `sp_readerrorlog` | _TBD_ |

## SQL Server Agent Jobs

| Job Name | Schedule | Status |
| :--- | :--- | :--- |
| `AW_Backup_Full_Daily` | Daily at 01:00 | _TBD_ |
| `AW_Backup_Diff_6Hour` | Every 6 hours | _TBD_ |
| `AW_Backup_Log_Hourly` | Every 1 hour | _TBD_ |
| `AW_Maintenance_Weekly` | Sundays at 02:00 | _TBD_ |

## Health Report Summary

- **Report path:** `reports/health_report_latest.html`
- **Databases online:** _TBD_
- **Total allocated space (MB):** _TBD_
- **Long-running queries detected:** _TBD_
- **Failed logins detected:** _TBD_
