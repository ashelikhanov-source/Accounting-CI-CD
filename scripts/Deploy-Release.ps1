param(
    [Parameter(Mandatory)][ValidateSet('PREPROD','PROD')][string] $Environment,
    [Parameter(Mandatory)][string] $ExpectedBaseline,
    [Parameter(Mandatory)][string] $CiBuild
)
. "$PSScriptRoot/Common.ps1"
Assert-Toolchain
$target = Get-Target $Environment
$manifest = Get-VerifiedPackage
if ($manifest.ciBuild -cne $CiBuild -or [string]::IsNullOrWhiteSpace($ExpectedBaseline)) {
    throw 'CI build or expected baseline is invalid.'
}
# This script is managed outside the workspace by the site administrators.
$hook = $env:ONEC_DEPLOY_HOOK
if (-not $hook -or $hook -notmatch '^[A-Za-z]:[\\/]' -or
    -not (Test-Path -LiteralPath $hook -PathType Leaf)) {
    throw 'Configure ONEC_DEPLOY_HOOK on the deployment agent before releasing.'
}
$context = @{
    Environment = $Environment
    Target = $target
    ExpectedBaseline = $ExpectedBaseline
    ReleaseRevision = [string] $manifest.revision
    PackageHash = [string] $manifest.sha256
}

& "$PSScriptRoot/Backup-Release-Sql.ps1" -Environment $Environment -CiBuild $CiBuild -ValidateOnly
& $hook -Action 'Preflight' @context | Out-Host
try {
    & $hook -Action 'EnterMaintenance' @context | Out-Host
    & $hook -Action 'Preflight' @context | Out-Host
    $backupPath = & "$PSScriptRoot/Backup-Release-Sql.ps1" -Environment $Environment -CiBuild $CiBuild
    Write-Host "Recovery point: $backupPath"
    Install-Configuration -Target $target
    & $hook -Action 'Migrate' @context | Out-Host
    & $hook -Action 'Verify' @context | Out-Host
    & $hook -Action 'ExitMaintenance' @context | Out-Host
} catch {
    Write-Warning 'Deployment stopped after maintenance began. Check cluster state and the recovery point before reopening access.'
    throw
}

