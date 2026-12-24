param(
    [Parameter(Mandatory)][ValidatePattern('^[1-9][0-9]*$')][string] $Revision,
    [Parameter(Mandatory)][ValidatePattern('^[1-9][0-9]*$')][string] $ExtensionRevision,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{40,64}$')][string] $GitCommit,
    [Parameter(Mandatory)][ValidatePattern('^[1-9][0-9]*$')][string] $BuildNumber
)
. "$PSScriptRoot/Common.ps1"
Assert-Toolchain
if ($Config.storage -match '\.example(?:/|$)') { throw 'Set the 1C storage address.' }
if ($Config.extensionName -notmatch '^[\p{L}_][\p{L}\p{Nd}_]*$' -or
    [string]::IsNullOrWhiteSpace($Config.extensionStorage) -or
    $Config.extensionStorage -match '\.example(?:/|$)') {
    throw 'Set the exact extension name and the 1C extension storage address.'
}

New-Item -ItemType Directory -Force -Path $Package | Out-Null

$cf = Join-Path $Package 'App.cf'
if (Test-Path -LiteralPath $cf) { throw 'Use an empty package directory.' }
Invoke-VRunner -Arguments @('repo', 'save-cf', '--storage-name', $Config.storage, '--storage-ver', $Revision, $cf)
if ((Get-Item -LiteralPath $cf).Length -eq 0) { throw 'App.cf is empty.' }

$cfe = Join-Path $Package 'AppExtension.cfe'
if (Test-Path -LiteralPath $cfe) { throw 'Use an empty package directory.' }

$platformExe = "C:\Program Files\1cv8\$($Config.platformVersion)\bin\1cv8.exe"
if (-not (Test-Path -LiteralPath $platformExe)) {
    $platformExe = "C:\Program Files (x86)\1cv8\$($Config.platformVersion)\bin\1cv8.exe"
}
if (-not (Test-Path -LiteralPath $platformExe)) {
    throw "1cv8.exe not found for platform $($Config.platformVersion)."
}

$tempIb = Join-Path $env:TEMP ("1c_ext_" + [guid]::NewGuid().ToString('N'))
$logFile = "$tempIb.log"
try {
    $createProc = Start-Process -FilePath $platformExe -ArgumentList @(
        'CREATEINFOBASE',
        "File=`"$tempIb`";",
        '/DisableStartupDialogs',
        '/Out', "`"$logFile`""
    ) -Wait -PassThru -NoNewWindow

    if ($createProc.ExitCode -ne 0) {
        $logText = if (Test-Path -LiteralPath $logFile) { Get-Content -Raw -LiteralPath $logFile } else { '' }
        throw "Failed to create temp IB (exit $($createProc.ExitCode)): $logText"
    }

    $extCreateProc = Start-Process -FilePath $platformExe -ArgumentList @(
        'DESIGNER',
        '/F', "`"$tempIb`"",
        '/CreateExtension', "`"$($Config.extensionName)`"",
        '/DisableStartupDialogs',
        '/Out', "`"$logFile`""
    ) -Wait -PassThru -NoNewWindow

    if ($extCreateProc.ExitCode -ne 0) {
        $logText = if (Test-Path -LiteralPath $logFile) { Get-Content -Raw -LiteralPath $logFile } else { '' }
        throw "Failed to create extension in temp IB (exit $($extCreateProc.ExitCode)): $logText"
    }

    $designerProc = Start-Process -FilePath $platformExe -ArgumentList @(
        'DESIGNER',
        '/F', "`"$tempIb`"",
        '/ConfigurationRepositoryF', "`"$($Config.extensionStorage)`"",
        '/ConfigurationRepositoryN', "`"$env:VRUNNER_STORAGE_USER`"",
        '/ConfigurationRepositoryP', "`"$env:VRUNNER_STORAGE_PWD`"",
        '/ConfigurationRepositoryDumpCfg', "`"$cfe`"",
        '-v', $ExtensionRevision,
        '-Extension', "`"$($Config.extensionName)`"",
        '/DisableStartupDialogs',
        '/Out', "`"$logFile`""
    ) -Wait -PassThru -NoNewWindow

    if ($designerProc.ExitCode -ne 0) {
        $logText = if (Test-Path -LiteralPath $logFile) { Get-Content -Raw -LiteralPath $logFile } else { '' }
        throw "1cv8 failed to dump CFE (exit $($designerProc.ExitCode)): $logText"
    }
} finally {
    Remove-Item -LiteralPath $tempIb -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $logFile -Force -ErrorAction SilentlyContinue
}

if ((Get-Item -LiteralPath $cfe).Length -le 0) { throw 'AppExtension.cfe is empty.' }

@{
    revision = $Revision
    storage = $Config.storage
    gitCommit = $GitCommit
    ciBuild = $BuildNumber
    runner = $Config.runnerVersion
    platform = $Config.platformVersion
    sha256 = (Get-FileHash -LiteralPath $cf -Algorithm SHA256).Hash
    extension = @{
        name = $Config.extensionName
        storage = $Config.extensionStorage
        revision = $ExtensionRevision
        sha256 = (Get-FileHash -LiteralPath $cfe -Algorithm SHA256).Hash
    }
} | ConvertTo-Json | Set-Content -Encoding utf8 -LiteralPath (Join-Path $Package 'manifest.json')
