param(
    [Parameter(Mandatory)][ValidateSet('PREPROD','PROD')][string] $Environment,
    [Parameter(Mandatory)][ValidatePattern('^[1-9][0-9]*$')][string] $CiBuild,
    [switch] $ValidateOnly
)

. "$PSScriptRoot/Common.ps1"
$null = Get-Target $Environment
$backup = $Config.releaseBackup.$Environment
if ([string]::IsNullOrWhiteSpace($backup.sqlServer) -or
    [string]::IsNullOrWhiteSpace($backup.database) -or $backup.database.Length -gt 128 -or
    $backup.backupDirectory -notmatch '^(\\\\[^\\]+\\[^\\]+|[A-Za-z]:\\)' -or
    $backup.backupDirectory -match '[\r\n]') {
    throw "Set $Environment SQL instance, physical database and absolute SQL-side backup directory."
}
if ($backup.backupDirectory.TrimEnd('\') -ieq $Config.ciRestore.backupDirectory.TrimEnd('\')) {
    throw 'Release backups need a separate directory from the CI restore source.'
}
$sqlcmd = (Get-Command sqlcmd -CommandType Application).Source
if ($ValidateOnly) { return }

$stamp = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ')
$id = [guid]::NewGuid().ToString('N')
$name = '{0}_ci{1}_{2}_{3}.bak' -f $Environment, $CiBuild, $stamp, $id
$path = $backup.backupDirectory.TrimEnd('\') + '\' + $name
$dbLiteral = $backup.database.Replace("'", "''")
$pathLiteral = $path.Replace("'", "''")
$sql = @"
DECLARE @database sysname = N'$dbLiteral';
DECLARE @backupPath nvarchar(4000) = N'$pathLiteral';
IF NOT EXISTS (
    SELECT 1 FROM sys.databases
    WHERE name = @database AND database_id > 4 AND state_desc = 'ONLINE'
)
    THROW 51002, 'Release database must be an online user database.', 1;
BACKUP DATABASE @database TO DISK = @backupPath WITH COPY_ONLY, CHECKSUM;
RESTORE VERIFYONLY FROM DISK = @backupPath WITH CHECKSUM;
"@

$sqlFile = New-TemporaryFile
try {
    Set-Content -LiteralPath $sqlFile.FullName -Value $sql -Encoding utf8
    $PSNativeCommandUseErrorActionPreference = $false
    & $sqlcmd -S $backup.sqlServer -d master -E -b -x -f 65001 -i $sqlFile.FullName | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "Release backup or verification failed, sqlcmd exit $LASTEXITCODE." }
} finally {
    Remove-Item -LiteralPath $sqlFile.FullName -Force
}
return $path
