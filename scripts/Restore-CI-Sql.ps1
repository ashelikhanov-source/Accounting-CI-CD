param([switch] $Preview)

. "$PSScriptRoot/Common.ps1"
$restore = $Config.ciRestore
$null = Get-Target CI
if ($restore.sqlServer -ine 'MSK-S-00-1C04' -or $restore.database -ine 'dev-accounting-release') {
    throw 'SQL restore is limited to MSK-S-00-1C04 / dev-accounting-release.'
}

$backup = Get-ChildItem -LiteralPath $restore.backupDirectory -Filter '*.bak' -File |
    Sort-Object @{ Expression = 'LastWriteTimeUtc'; Descending = $true },
        @{ Expression = 'Name'; Descending = $true } |
    Select-Object -First 1
if (-not $backup -or $backup.Length -le 0) {
    throw 'The latest .bak is missing or empty.'
}
Write-Host "CI backup: $($backup.FullName), last changed $($backup.LastWriteTimeUtc.ToString('o'))."
if ($Preview) { return }

$sqlcmd = (Get-Command sqlcmd -CommandType Application).Source
$backupLiteral = $backup.FullName.Replace("'", "''")
$dbLiteral = $restore.database.Replace("'", "''")
$sql = @"
SET NOCOUNT ON;
DECLARE @status int;
EXEC @status = dbo.df_RestoreAnyDB
    @backupPath = N'$backupLiteral',
    @dbName = N'$dbLiteral';
IF @status <> 0
    THROW 51000, 'df_RestoreAnyDB returned an error.', 1;
IF NOT EXISTS (SELECT 1 FROM sys.databases WHERE name = N'$dbLiteral' AND state_desc = 'ONLINE')
    THROW 51001, 'CI database is not ONLINE after restore.', 1;
"@

$sqlFile = New-TemporaryFile
try {
    Set-Content -LiteralPath $sqlFile.FullName -Value $sql -Encoding utf8
    $arguments = @('-S', $restore.sqlServer, '-E', '-b', '-x', '-f', '65001', '-i', $sqlFile.FullName)
    if ($restore.procedureDatabase) { $arguments += @('-d', $restore.procedureDatabase) }
    $PSNativeCommandUseErrorActionPreference = $false
    & $sqlcmd @arguments
    if ($LASTEXITCODE -ne 0) { throw "CI SQL restore failed, sqlcmd exit $LASTEXITCODE." }
} finally {
    Remove-Item -LiteralPath $sqlFile.FullName -Force
}
