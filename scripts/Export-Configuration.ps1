$tempIb = Join-Path $env:TEMP ("1c_ext_" + [guid]::NewGuid().ToString('N'))
$logFile = "$tempIb.log"
try {
    # 1. Создаём пустую временную базу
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

    # 2. Создаём пустое расширение с нужным именем во временной базе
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

    # 3. Выгружаем нужную версию расширения из хранилища в .cfe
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
