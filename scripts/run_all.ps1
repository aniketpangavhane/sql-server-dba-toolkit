<#
    scripts/run_all.ps1
    End-to-end automation for SQL Server Backup, Monitoring & Maintenance Toolkit.
    Run after Docker Desktop is running.
#>
param(
    [string]$SaPassword = $(if ($env:SQL_PASSWORD) { $env:SQL_PASSWORD } else { "YourStrong!Pass1" }),
    [string]$ReadOnlyPassword = $(if ($env:RO_PASSWORD) { $env:RO_PASSWORD } else { "ReadOnly!Pass1" }),
    [string]$ContainerName = "sql1",
    [string]$BackupFile = "d:\project\backups\AdventureWorks2022.bak"
)

$ErrorActionPreference = "Stop"
$SqlCmd = "/opt/mssql-tools18/bin/sqlcmd"

if (-not (Test-Path $BackupFile)) {
    throw "Backup file not found at $BackupFile. Download AdventureWorks2022.bak first."
}

Write-Host "1/6 Starting SQL Server container ($ContainerName)..."
docker compose up -d

Write-Host "Waiting for SQL Server to become healthy..."
for ($i = 0; $i -lt 30; $i++) {
    docker exec $ContainerName $SqlCmd -S localhost -U sa -P $SaPassword -C -Q "SELECT 1" 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) { break }
    Start-Sleep -Seconds 3
}
if ($LASTEXITCODE -ne 0) {
    throw "SQL Server did not become ready in time."
}

Write-Host "2/6 Copying AdventureWorks2022.bak into container..."
docker cp $BackupFile "${ContainerName}:/var/opt/mssql/backup/AdventureWorks2022.bak"

Write-Host "3/6 Restoring AdventureWorks2022..."
docker exec $ContainerName $SqlCmd -S localhost -U sa -P $SaPassword -C -i /tmp/scripts/01_restore_adventureworks.sql

Write-Host "4/6 Running FULL/DIFF/LOG backup chain, restore test, and DBCC CHECKDB..."
docker exec $ContainerName $SqlCmd -S localhost -U sa -P $SaPassword -C -i /tmp/scripts/02_backup_and_recovery_test.sql

Write-Host "5/6 Running index maintenance, least-privilege security, and Agent jobs..."
docker exec $ContainerName $SqlCmd -S localhost -U sa -P $SaPassword -C -i /tmp/scripts/03_maintenance_indexes_stats_checkdb.sql
docker exec $ContainerName $SqlCmd -S localhost -U sa -P $SaPassword -C -v ReadOnlyPassword=$ReadOnlyPassword -i /tmp/scripts/04_security_least_privilege.sql
docker exec $ContainerName $SqlCmd -S localhost -U sa -P $SaPassword -C -i /tmp/scripts/05_agent_jobs.sql

Write-Host "6/6 Generating Python HTML/CSV health report..."
$env:SQL_PASSWORD = $SaPassword
if (Test-Path "d:\project\.venv\Scripts\python.exe") {
    & "d:\project\.venv\Scripts\python.exe" "d:\project\scripts\health_report.py"
} else {
    python "d:\project\scripts\health_report.py"
}

Write-Host "Done! Review reports\health_report_latest.html and record exact metrics in docs\runbook_results.md."
