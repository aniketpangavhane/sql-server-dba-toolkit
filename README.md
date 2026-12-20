# SQL Server Backup, Monitoring & Maintenance Toolkit

A hands-on SQL Server 2022 administration toolkit running in Docker with automated FULL/DIFF/LOG backups, restore testing, index maintenance, statistics updates, `DBCC CHECKDB` integrity verification, least-privilege security, and a Python (`pyodbc`) health report generator producing HTML and CSV outputs.

## Stack

- **Database Engine:** SQL Server 2022 Developer Edition (Linux container)
- **Scripting:** T-SQL, SQL Server Agent
- **Automation & Reporting:** Python 3, `pyodbc`, `python-dotenv`
- **Containerization:** Docker
- **Version Control:** Git / GitHub

## Repository Structure

```text
.
├── .env.example                                   # Connection config template (copy to .env)
├── .gitignore
├── docker-compose.yml                             # SQL Server 2022 + Agent container setup
├── requirements.txt
├── README.md                                      # Operations runbook
├── docs/
│   ├── architecture.md                            # System diagram & backup schedule
│   └── runbook_results.md                         # Captured benchmark & verification metrics
├── reports/
│   ├── health_report_latest.html                  # Latest generated HTML health report
│   └── csv/                                       # CSV exports per health check
└── scripts/
    ├── 01_restore_adventureworks.sql              # Inspect & restore AdventureWorks2022.bak
    ├── 02_backup_and_recovery_test.sql            # FULL/DIFF/LOG chain + restore test + CHECKDB
    ├── 03_maintenance_indexes_stats_checkdb.sql   # Threshold-based REORG/REBUILD + stats + CHECKDB
    ├── 04_security_least_privilege.sql            # Read-only login/user (db_datareader)
    ├── 05_agent_jobs.sql                          # Automated SQL Server Agent schedules
    ├── 06_health_queries.sql                      # Standalone T-SQL health check queries
    ├── health_report.py                           # Python + pyodbc HTML/CSV report generator
    └── run_all.ps1                                # End-to-end PowerShell runner
```

---

## Quick Start Runbook

### 1. Start SQL Server 2022 in Docker

Using Docker Compose (recommended):

```bash
docker compose up -d
```

Or directly with `docker run`:

```bash
docker run -d \
  --name sql1 \
  -p 1433:1433 \
  -e ACCEPT_EULA=Y \
  -e MSSQL_SA_PASSWORD='YourStrong!Pass1' \
  -e MSSQL_AGENT_ENABLED=true \
  mcr.microsoft.com/mssql/server:2022-latest
```

To run the entire setup, restore, backup test, maintenance, security, Agent jobs, and health report in one step on Windows:

```powershell
.\scripts\run_all.ps1
```

Verify SQL Server is accepting connections:

```bash
docker exec -it sql1 /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P 'YourStrong!Pass1' -C -Q "SELECT @@VERSION"
```

### 2. Restore AdventureWorks2022

Download `AdventureWorks2022.bak` from Microsoft Learn / GitHub Samples, then copy it into the container:

```bash
docker cp backups/AdventureWorks2022.bak sql1:/var/opt/mssql/backup/AdventureWorks2022.bak
docker cp scripts/ sql1:/tmp/scripts/
docker exec -it sql1 /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P 'YourStrong!Pass1' -C -i /tmp/scripts/01_restore_adventureworks.sql
```

### 3. Backup & Restore Validation (`FULL` -> `DIFF` -> `LOG`)

Sets `RECOVERY FULL`, takes a full, differential, and transaction log backup with `CHECKSUM` and `COMPRESSION`, inserts verification markers between stages, restores the entire chain to `AdventureWorks_Test`, records elapsed restore time, and runs `DBCC CHECKDB`.

```bash
docker exec -it sql1 /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P 'YourStrong!Pass1' -C -i /tmp/scripts/02_backup_and_recovery_test.sql
```

### 4. Index Maintenance, Statistics & Integrity Check

Evaluates `sys.dm_db_index_physical_stats` in `LIMITED` mode:
- **5% – 30% fragmentation:** `ALTER INDEX ... REORGANIZE`
- **> 30% fragmentation:** `ALTER INDEX ... REBUILD`
- Updates statistics via `sp_updatestats`
- Runs `DBCC CHECKDB WITH NO_INFOMSGS, ALL_ERRORMSGS`

```bash
docker exec -it sql1 /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P 'YourStrong!Pass1' -C -i /tmp/scripts/03_maintenance_indexes_stats_checkdb.sql
```

### 5. Least-Privilege Security

Creates login `readonly_app`, database user `readonly_app`, and assigns only `db_datareader` (no password hardcoded in the script — passed via `sqlcmd -v`).

```bash
docker exec -it sql1 /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P 'YourStrong!Pass1' -C \
  -v ReadOnlyPassword='ReadOnly!Pass1' \
  -i /tmp/scripts/04_security_least_privilege.sql
```

### 6. Schedule SQL Server Agent Jobs

```bash
docker exec -it sql1 /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P 'YourStrong!Pass1' -C -i /tmp/scripts/05_agent_jobs.sql
```

| Job Name | Schedule | Action |
| :--- | :--- | :--- |
| `AW_Backup_Full_Daily` | Daily at 01:00 | Compressed FULL backup with `CHECKSUM` |
| `AW_Backup_Diff_6Hour` | Every 6 hours | Compressed DIFFERENTIAL backup with `CHECKSUM` |
| `AW_Backup_Log_Hourly` | Every 1 hour | Compressed TRANSACTION LOG backup with `CHECKSUM` |
| `AW_Maintenance_Weekly` | Sundays at 02:00 | `usp_RunDatabaseMaintenance` (REORG/REBUILD + Stats + CHECKDB) |

### 7. Generate Health Report (Python + `pyodbc`)

```bash
python -m venv .venv
.venv\Scripts\activate      # Windows (use source .venv/bin/activate on Linux/macOS)
pip install -r requirements.txt
copy .env.example .env      # Update SQL_PASSWORD if changed
python scripts/health_report.py
```

Outputs:
- `reports/health_report_latest.html` (and a timestamped archive copy)
- `reports/csv/database_sizes.csv`
- `reports/csv/last_backups.csv`
- `reports/csv/long_running_queries.csv`
- `reports/csv/failed_logins.csv`

---

## Captured Results

See [docs/runbook_results.md](docs/runbook_results.md) for measured backup sizes, restore duration, fragmentation before/after maintenance, security test outcomes, Agent job status, and health report findings.

---

## Troubleshooting

| Symptom | Likely Cause | Fix |
| :--- | :--- | :--- |
| `sqlcmd` not found inside container | Newer images install `mssql-tools18` | Use `/opt/mssql-tools18/bin/sqlcmd` with `-C` (trust self-signed cert) |
| `pyodbc` SSL certificate verify failed | ODBC Driver 18 enforces TLS by default | Set `SQL_TRUST_SERVER_CERT=yes` in `.env` |
| `Cannot connect to Docker daemon` | Docker Desktop not started | Start Docker Desktop and wait for the Linux engine to report ready |
| `BACKUP LOG` fails with recovery model error | Database is in `SIMPLE` recovery | Run `ALTER DATABASE [AdventureWorks2022] SET RECOVERY FULL` and take a fresh FULL backup first |
| SQL Server Agent jobs do not run | Agent disabled at container startup | Recreate container with `-e MSSQL_AGENT_ENABLED=true` |
| `RESTORE DATABASE` fails with path error | Windows paths used in Linux container | Always map logical files to `/var/opt/mssql/data/*.mdf` and `*.ldf` |
| Permission denied on `INSERT`/`UPDATE` for `readonly_app` | Expected least-privilege behavior | Confirmed working — `readonly_app` only has `db_datareader` |
