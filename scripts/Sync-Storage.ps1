. "$PSScriptRoot/Common.ps1"
$mirror = $env:ONEC_XML_REPO
if (-not $mirror -or -not (Test-Path -LiteralPath (Join-Path $mirror '.git'))) {
    throw 'Initialize ONEC_XML_REPO with GitSync first.'
}
$src = Join-Path $mirror 'src'
if (-not (Test-Path -LiteralPath $src -PathType Container)) { throw 'Missing GitSync src folder.' }
$env:GITSYNC_STORAGE_USER = $env:VRUNNER_STORAGE_USER
$env:GITSYNC_STORAGE_PASSWORD = $env:VRUNNER_STORAGE_PWD
$env:GITSYNC_V8VERSION = $Config.platformVersion
$env:GITSYNC_EXPORT_V8VERSION = $Config.platformVersion
$ext = $env:ONEC_EXT_XML_REPO
if (-not $ext -or -not (Test-Path -LiteralPath (Join-Path $ext '.git')) -or
    (Resolve-Path $ext).Path -eq (Resolve-Path $mirror).Path) {
    throw 'Set ONEC_EXT_XML_REPO to a separate GitSync repository.'
}
$extSrc = Join-Path $ext 'src'
& gitsync sync --ext $Config.extensionName $Config.extensionStorage $extSrc
if ($LASTEXITCODE -ne 0) { throw 'Extension GitSync failed.' }
$dirty = git -C $ext status --porcelain -- src/
if ($LASTEXITCODE -ne 0 -or $dirty) { throw 'Extension XML sync incomplete.' }
& gitsync sync $Config.storage $src
if ($LASTEXITCODE -ne 0) { throw 'GitSync failed.' }
$dirty = git -C $mirror status --porcelain -- src/
if ($LASTEXITCODE -ne 0 -or $dirty) { throw 'Uncommitted XML changes after sync.' }
git -C $mirror log -1 --format=%H
if ($LASTEXITCODE -ne 0) { throw 'No GitSync history.' }

