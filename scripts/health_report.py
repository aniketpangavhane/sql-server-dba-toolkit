"""
SQL Server Health Report Generator
Connects via pyodbc, runs core DBA health checks:
  1. Database sizes (sys.master_files)
  2. Last backup dates by type (msdb.dbo.backupset)
  3. Long-running queries (sys.dm_exec_requests)
  4. Failed logins (sp_readerrorlog)
Outputs a self-contained HTML report and CSV exports under ../reports/.
"""

from __future__ import annotations

import csv
import datetime as dt
import html
import os
from pathlib import Path
from typing import Any

import pyodbc
from dotenv import load_dotenv

PROJECT_ROOT = Path(__file__).resolve().parent.parent
REPORTS_DIR = PROJECT_ROOT / "reports"
CSV_DIR = REPORTS_DIR / "csv"

QUERY_DB_SIZE = """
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
"""

QUERY_LAST_BACKUPS = """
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
"""

QUERY_LONG_RUNNING = """
SELECT
    r.session_id,
    s.login_name,
    DB_NAME(r.database_id) AS database_name,
    r.status,
    r.command,
    CAST(r.total_elapsed_time / 1000.0 AS DECIMAL(12, 2)) AS elapsed_seconds,
    CAST(r.cpu_time / 1000.0 AS DECIMAL(12, 2)) AS cpu_seconds,
    r.wait_type,
    r.blocking_session_id,
    LEFT(
        COALESCE(
            SUBSTRING(
                st.text,
                (r.statement_start_offset / 2) + 1,
                ((CASE r.statement_end_offset
                    WHEN -1 THEN DATALENGTH(st.text)
                    ELSE r.statement_end_offset
                  END - r.statement_start_offset) / 2) + 1
            ),
            ''
        ),
        300
    ) AS query_text
FROM sys.dm_exec_requests r
INNER JOIN sys.dm_exec_sessions s
    ON r.session_id = s.session_id
OUTER APPLY sys.dm_exec_sql_text(r.sql_handle) st
WHERE r.session_id <> @@SPID
  AND r.session_id > 50
  AND r.total_elapsed_time >= ?
ORDER BY r.total_elapsed_time DESC;
"""

QUERY_FAILED_LOGINS = "EXEC master.dbo.sp_readerrorlog 0, 1, N'Login failed';"


def pick_odbc_driver(preferred: str | None = None) -> str:
    installed = pyodbc.drivers()
    if preferred and preferred in installed:
        return preferred
    for candidate in (
        "ODBC Driver 18 for SQL Server",
        "ODBC Driver 17 for SQL Server",
        "SQL Server Native Client 11.0",
        "SQL Server",
    ):
        if candidate in installed:
            return candidate
    raise RuntimeError(
        f"No SQL Server ODBC driver found. Installed drivers: {installed}"
    )


def build_connection_string() -> tuple[str, str]:
    load_dotenv(PROJECT_ROOT / ".env")
    server = os.getenv("SQL_SERVER", "localhost")
    port = os.getenv("SQL_PORT", "1433")
    database = os.getenv("SQL_DATABASE", "master")
    username = os.getenv("SQL_USERNAME", "sa")
    password = os.getenv("SQL_PASSWORD")
    if not password:
        raise RuntimeError(
            "SQL_PASSWORD is not set. Copy .env.example to .env or export SQL_PASSWORD."
        )
    trust_cert = os.getenv("SQL_TRUST_SERVER_CERT", "yes")
    driver = pick_odbc_driver(os.getenv("SQL_DRIVER") or None)

    parts = [
        f"DRIVER={{{driver}}}",
        f"SERVER={server},{port}",
        f"DATABASE={database}",
        f"UID={username}",
        f"PWD={password}",
    ]
    if "ODBC Driver 18" in driver or "ODBC Driver 17" in driver:
        parts.append("Encrypt=yes")
        parts.append(f"TrustServerCertificate={trust_cert}")

    return ";".join(parts) + ";", driver


def fetch_table(
    cursor: pyodbc.Cursor, sql: str, params: tuple[Any, ...] = ()
) -> tuple[list[str], list[list[Any]]]:
    cursor.execute(sql, params)
    while cursor.description is None:
        if not cursor.nextset():
            return [], []
    columns = [col[0] for col in cursor.description]
    rows = [list(row) for row in cursor.fetchall()]
    return columns, rows


def format_value(value: Any) -> str:
    if value is None:
        return "—"
    if isinstance(value, dt.datetime):
        return value.strftime("%Y-%m-%d %H:%M:%S")
    return str(value)


def write_csv(filename: str, columns: list[str], rows: list[list[Any]]) -> Path:
    CSV_DIR.mkdir(parents=True, exist_ok=True)
    path = CSV_DIR / filename
    with path.open("w", newline="", encoding="utf-8") as fh:
        writer = csv.writer(fh)
        writer.writerow(columns)
        for row in rows:
            writer.writerow(["" if v is None else format_value(v) for v in row])
    return path


def render_table(columns: list[str], rows: list[list[Any]], empty_msg: str) -> str:
    if not rows:
        return f'<p class="empty">{html.escape(empty_msg)}</p>'
    header = "".join(f"<th>{html.escape(col)}</th>" for col in columns)
    body_rows = []
    for row in rows:
        cells = "".join(
            f"<td>{html.escape(format_value(val))}</td>" for val in row
        )
        body_rows.append(f"<tr>{cells}</tr>")
    return (
        '<div class="table-wrap"><table><thead><tr>'
        + header
        + "</tr></thead><tbody>"
        + "".join(body_rows)
        + "</tbody></table></div>"
    )


def build_html(
    generated_at: dt.datetime,
    server_version: str,
    driver_name: str,
    db_size: tuple[list[str], list[list[Any]]],
    backups: tuple[list[str], list[list[Any]]],
    long_queries: tuple[list[str], list[list[Any]]],
    failed_logins: tuple[list[str], list[list[Any]]],
    threshold_sec: float,
) -> str:
    total_dbs = len(db_size[1])
    total_size_mb = sum(float(r[5] or 0) for r in db_size[1])
    missing_full = sum(1 for r in backups[1] if r[2] is None and r[0] != "master" and r[0] != "model" and r[0] != "msdb")
    long_query_count = len(long_queries[1])
    failed_login_count = len(failed_logins[1])

    backup_badge = (
        f'<span class="badge ok">All user DBs backed up</span>'
        if missing_full == 0
        else f'<span class="badge warn">{missing_full} user DB(s) missing FULL backup</span>'
    )
    login_badge = (
        f'<span class="badge warn">{failed_login_count} event(s)</span>'
        if failed_login_count > 0
        else '<span class="badge ok">0 events</span>'
    )
    query_badge = (
        f'<span class="badge warn">{long_query_count} active</span>'
        if long_query_count > 0
        else '<span class="badge ok">0 active</span>'
    )

    return f"""<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>SQL Server Health Report</title>
  <style>
    :root {{
      --bg: #0f172a;
      --card: #1e293b;
      --border: #334155;
      --text: #f8fafc;
      --muted: #94a3b8;
      --accent: #38bdf8;
      --ok-bg: #064e3b;
      --ok-fg: #6ee7b7;
      --warn-bg: #78350f;
      --warn-fg: #fcd34d;
    }}
    * {{ box-sizing: border-box; }}
    body {{
      margin: 0;
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
      background: var(--bg);
      color: var(--text);
      line-height: 1.5;
      padding: 2rem;
    }}
    .container {{ max-width: 1180px; margin: 0 auto; }}
    header {{
      display: flex;
      justify-content: space-between;
      align-items: flex-end;
      flex-wrap: wrap;
      gap: 1rem;
      border-bottom: 1px solid var(--border);
      padding-bottom: 1rem;
      margin-bottom: 1.5rem;
    }}
    h1 {{ margin: 0; font-size: 1.75rem; color: var(--accent); }}
    .meta {{ color: var(--muted); font-size: 0.88rem; }}
    .kpi-grid {{
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(210px, 1fr));
      gap: 1rem;
      margin-bottom: 1.75rem;
    }}
    .kpi {{
      background: var(--card);
      border: 1px solid var(--border);
      border-radius: 10px;
      padding: 1rem 1.25rem;
    }}
    .kpi .label {{ color: var(--muted); font-size: 0.82rem; text-transform: uppercase; letter-spacing: 0.04em; }}
    .kpi .value {{ font-size: 1.65rem; font-weight: 700; margin-top: 0.25rem; }}
    section {{
      background: var(--card);
      border: 1px solid var(--border);
      border-radius: 10px;
      padding: 1.25rem;
      margin-bottom: 1.25rem;
    }}
    section h2 {{
      margin: 0 0 0.85rem;
      font-size: 1.15rem;
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 0.75rem;
      flex-wrap: wrap;
    }}
    .badge {{
      font-size: 0.75rem;
      font-weight: 600;
      padding: 0.2rem 0.6rem;
      border-radius: 999px;
    }}
    .badge.ok {{ background: var(--ok-bg); color: var(--ok-fg); }}
    .badge.warn {{ background: var(--warn-bg); color: var(--warn-fg); }}
    .table-wrap {{ overflow-x: auto; }}
    table {{ width: 100%; border-collapse: collapse; font-size: 0.88rem; }}
    th, td {{
      text-align: left;
      padding: 0.6rem 0.75rem;
      border-bottom: 1px solid var(--border);
      white-space: nowrap;
    }}
    th {{ color: var(--muted); font-weight: 600; background: rgba(15, 23, 42, 0.45); }}
    tr:last-child td {{ border-bottom: none; }}
    td:last-child {{ white-space: normal; max-width: 520px; }}
    .empty {{ color: var(--muted); font-style: italic; margin: 0.25rem 0; }}
    footer {{ color: var(--muted); font-size: 0.8rem; text-align: center; margin-top: 2rem; }}
  </style>
</head>
<body>
  <div class="container">
    <header>
      <div>
        <h1>SQL Server Health Report</h1>
        <div class="meta">{html.escape(server_version)}</div>
      </div>
      <div class="meta">
        Generated: {generated_at.strftime("%Y-%m-%d %H:%M:%S")}<br />
        Driver: {html.escape(driver_name)}
      </div>
    </header>

    <div class="kpi-grid">
      <div class="kpi">
        <div class="label">Databases Online</div>
        <div class="value">{total_dbs}</div>
      </div>
      <div class="kpi">
        <div class="label">Total Allocated Space</div>
        <div class="value">{total_size_mb:,.2f} MB</div>
      </div>
      <div class="kpi">
        <div class="label">Long-Running Queries (&ge; {threshold_sec:g}s)</div>
        <div class="value">{long_query_count}</div>
      </div>
      <div class="kpi">
        <div class="label">Failed Logins (Error Log)</div>
        <div class="value">{failed_login_count}</div>
      </div>
    </div>

    <section>
      <h2>1. Database Sizes (sys.master_files)</h2>
      {render_table(db_size[0], db_size[1], "No databases returned.")}
    </section>

    <section>
      <h2>2. Last Backup Dates (msdb.dbo.backupset) {backup_badge}</h2>
      {render_table(backups[0], backups[1], "No backup history found.")}
    </section>

    <section>
      <h2>3. Long-Running Queries (sys.dm_exec_requests) {query_badge}</h2>
      {render_table(long_queries[0], long_queries[1], f"No active queries running >= {threshold_sec:g} second(s).")}
    </section>

    <section>
      <h2>4. Failed Logins (sp_readerrorlog) {login_badge}</h2>
      {render_table(failed_logins[0], failed_logins[1], "No failed login attempts recorded in the current error log.")}
    </section>

    <footer>SQL Server Backup, Monitoring &amp; Maintenance Toolkit</footer>
  </div>
</body>
</html>
"""


def main() -> None:
    conn_str, driver_name = build_connection_string()
    threshold_sec = float(os.getenv("SQL_LONG_QUERY_SECONDS", "1"))
    threshold_ms = int(threshold_sec * 1000)

    REPORTS_DIR.mkdir(parents=True, exist_ok=True)
    generated_at = dt.datetime.now()

    with pyodbc.connect(conn_str, timeout=15) as conn:
        cursor = conn.cursor()
        cursor.execute("SELECT @@VERSION")
        server_version = str(cursor.fetchone()[0]).splitlines()[0]

        db_size = fetch_table(cursor, QUERY_DB_SIZE)
        backups = fetch_table(cursor, QUERY_LAST_BACKUPS)
        long_queries = fetch_table(cursor, QUERY_LONG_RUNNING, (threshold_ms,))
        failed_logins = fetch_table(cursor, QUERY_FAILED_LOGINS)

    write_csv("database_sizes.csv", *db_size)
    write_csv("last_backups.csv", *backups)
    write_csv("long_running_queries.csv", *long_queries)
    write_csv("failed_logins.csv", *failed_logins)

    report_html = build_html(
        generated_at=generated_at,
        server_version=server_version,
        driver_name=driver_name,
        db_size=db_size,
        backups=backups,
        long_queries=long_queries,
        failed_logins=failed_logins,
        threshold_sec=threshold_sec,
    )

    stamped_path = REPORTS_DIR / f"health_report_{generated_at.strftime('%Y%m%d_%H%M%S')}.html"
    latest_path = REPORTS_DIR / "health_report_latest.html"
    stamped_path.write_text(report_html, encoding="utf-8")
    latest_path.write_text(report_html, encoding="utf-8")

    print(f"HTML report: {latest_path}")
    print(f"Stamped copy: {stamped_path}")
    print(f"CSV exports: {CSV_DIR}")
    print(
        f"Summary | DBs={len(db_size[1])} | "
        f"TotalMB={sum(float(r[5] or 0) for r in db_size[1]):.2f} | "
        f"LongQueries={len(long_queries[1])} | "
        f"FailedLogins={len(failed_logins[1])}"
    )


if __name__ == "__main__":
    main()
