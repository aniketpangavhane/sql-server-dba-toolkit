/*
    04_security_least_privilege.sql
    Creates a least-privilege SQL Server login, database user, and grants db_datareader only.

    Usage with sqlcmd (recommended — avoids hardcoding passwords):
      sqlcmd -S localhost -U sa -P "$SA_PASSWORD" -C -v ReadOnlyPassword="$RO_PASSWORD" -i 04_security_least_privilege.sql
*/

USE master;
GO

IF SUSER_ID(N'readonly_app') IS NULL
BEGIN
    CREATE LOGIN [readonly_app]
        WITH PASSWORD = N'$(ReadOnlyPassword)',
             CHECK_POLICY = ON,
             CHECK_EXPIRATION = OFF,
             DEFAULT_DATABASE = [AdventureWorks2022];
    PRINT N'Created login [readonly_app].';
END
ELSE
BEGIN
    ALTER LOGIN [readonly_app]
        WITH PASSWORD = N'$(ReadOnlyPassword)';
    PRINT N'Login [readonly_app] already exists; password updated.';
END
GO

USE [AdventureWorks2022];
GO

IF DATABASE_PRINCIPAL_ID(N'readonly_app') IS NULL
BEGIN
    CREATE USER [readonly_app] FOR LOGIN [readonly_app];
    PRINT N'Created database user [readonly_app].';
END
GO

IF IS_ROLEMEMBER(N'db_datareader', N'readonly_app') = 0
BEGIN
    ALTER ROLE [db_datareader] ADD MEMBER [readonly_app];
    PRINT N'Added [readonly_app] to [db_datareader].';
END
GO

-- Ensure no accidental elevated database permissions
SELECT
    dp.name AS principal_name,
    dp.type_desc,
    r.name  AS role_name
FROM sys.database_principals dp
LEFT JOIN sys.database_role_members drm
    ON dp.principal_id = drm.member_principal_id
LEFT JOIN sys.database_principals r
    ON drm.role_principal_id = r.principal_id
WHERE dp.name = N'readonly_app';
GO
