Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
$Config = Get-Content -Raw -LiteralPath (Join-Path $Root 'config/Environments.json') | ConvertFrom-Json
$Package = Join-Path $Root 'out/package'

function Assert-Toolchain {
    if ($Config.runnerVersion -notmatch '^3\.\d+\.\d+$' -or
        $Config.platformVersion -notmatch '^8\.3\.\d+\.\d+$') {
        throw 'Pin VRunner 3 and the full 1C platform version in Environments.json.'
    }
    $version = Invoke-VRunner -Arguments @('version') | Out-String
    if ($version -notmatch "(?<![\d.])$([regex]::Escape($Config.runnerVersion))(?![\w.-])") {
        throw "Expected VRunner $($Config.runnerVersion), got $($version.Trim())."
    }
    $env:VRUNNER_V8VERSION = $Config.platformVersion
}

function Assert-Toolchain {
    if ($Config.runnerVersion -notmatch '^3\.\d+\.\d+$' -or
        $Config.platformVersion -notmatch '^8\.3\.\d+\.\d+$') {
        throw 'Pin VRunner 3 and the full 1C platform version in Environments.json.'
    }
    $version = Invoke-VRunner -Arguments @('--version') | Out-String
    if ($version -notmatch "(?<![\d.])$([regex]::Escape($Config.runnerVersion))(?![\w.-])") {
        throw "Expected VRunner $($Config.runnerVersion), got $($version.Trim())."
    }
    $env:VRUNNER_V8VERSION = $Config.platformVersion
}

function Get-Target([string] $Environment) {
    $target = $Config.targets.$Environment
    if ($target -notmatch '^/S[^\\]+\\[^\\]+$') {
        if ($Environment -eq 'CI') { throw 'Set the CI infobase address in Environments.json.' }
        throw "Set the full $Environment infobase address on $($Config.deploymentServers.$Environment) in Environments.json."
    }
    if ($Environment -eq 'CI' -and $target -ine '/Smsk-s-00-1c04\dev-accounting-release') {
        throw 'Refusing to restore a database other than dev-accounting-release.'
    }
    if ($Environment -ne 'CI') {
        $server = [regex]::Escape($Config.deploymentServers.$Environment)
        if ($target -notmatch "^/S$server(?::[0-9]+)?\\") {
            throw "Unexpected server in the $Environment infobase address."
        }
    }
    $targetIdentity = $target -replace ':1541(?=\\)', ''
    $duplicates = @($Config.targets.PSObject.Properties | Where-Object {
        $_.Name -ne $Environment -and ($_.Value -replace ':1541(?=\\)', '') -ieq $targetIdentity
    })
    if ($duplicates.Count -and ($Environment -ne 'CI' -or ($duplicates.Name -contains 'PROD'))) {
        throw "$Environment shares its infobase with another environment. CD requires distinct targets."
    }
    return $target
}

function Get-VerifiedPackage {
    $manifest = Get-Content -Raw -LiteralPath (Join-Path $Package 'manifest.json') | ConvertFrom-Json
    $cf = Join-Path $Package 'App.cf'
    if ((Get-FileHash -LiteralPath $cf -Algorithm SHA256).Hash -cne $manifest.sha256) {
        throw 'App.cf SHA-256 does not match the manifest.'
    }
    if ($manifest.platform -ne $Config.platformVersion -or $manifest.runner -ne $Config.runnerVersion) {
        throw 'Package toolchain differs from the deployment toolchain.'
    }
    $cfe = Join-Path $Package 'AppExtension.cfe'
    if ($manifest.extension.name -cne $Config.extensionName -or
        $manifest.extension.storage -cne $Config.extensionStorage -or
        (Get-FileHash -LiteralPath $cfe -Algorithm SHA256).Hash -cne $manifest.extension.sha256) {
        throw 'Extension identity or SHA-256 does not match the manifest.'
    }
    return $manifest
}

function Install-Configuration([string] $Target) {
    Invoke-VRunner -Arguments @('cf', 'load', '--ibconnection', $Target, (Join-Path $Package 'App.cf'))
    $extensionArguments = @('cfe', 'load', '--ibconnection', $Target, '--extension-name', $Config.extensionName)
    if ($Config.extensionSafeMode) { $extensionArguments += '--safe-mode' }
    if ($Config.extensionUnsafeActionProtection) { $extensionArguments += '--unsafe-action-protection' }
    Invoke-VRunner -Arguments ($extensionArguments + (Join-Path $Package 'AppExtension.cfe'))
}

