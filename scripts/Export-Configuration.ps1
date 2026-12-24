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
