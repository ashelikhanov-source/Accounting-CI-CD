. "$PSScriptRoot/Common.ps1"
Assert-Toolchain
$target = Get-Target CI
$null = Get-VerifiedPackage
if (-not $Config.vanessaEpf) {
    throw 'Configure the Vanessa Automation EPF before restoring CI.'
}
$null = Get-Item -LiteralPath $Config.vanessaEpf
& "$PSScriptRoot/Restore-CI-Sql.ps1"
Install-Configuration -Target $target

