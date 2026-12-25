param(
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{40,64}$')][string] $GitCommit,
    [Parameter(Mandatory)][ValidatePattern('^[1-9][0-9]*$')][string] $BuildNumber
)
. "$PSScriptRoot/Common.ps1"
Assert-Toolchain
if ($Config.storage -match '\.example(?:/|$)') { throw 'Set the 1C storage address.' }
New-Item -ItemType Directory -Force -Path $Package | Out-Null
$cf = Join-Path $Package 'App.cf'
if (Test-Path -LiteralPath $cf) { throw 'Use an empty package directory.' }
$selection = Get-Content -Raw -LiteralPath "$Root/out/selection.json" | ConvertFrom-Json
Invoke-VRunner -Arguments @('cf', 'compile', '--src', "$Root/out/main/src", '--temp-db', $cf)
if ((Get-Item -LiteralPath $cf).Length -eq 0) { throw 'App.cf is empty.' }
$cfe = Join-Path $Package 'AppExtension.cfe'
$buildDb = "/F$Root/out/extension-build-db"
Invoke-VRunner -Arguments @('infobase','init','--ibconnection',$buildDb)
Invoke-VRunner -Arguments @('cf','load','--ibconnection',$buildDb,$cf)
Invoke-VRunner -Arguments @('cfe','load','--ibconnection',$buildDb,'--extension-name',
    $Config.extensionName,'--safe-mode','--unsafe-action-protection',"$Root/out/extension/src")
Invoke-VRunner -Arguments @('cfe','unload','--ibconnection',$buildDb,'--extension-name',$Config.extensionName,$cfe)
if ((Get-Item -LiteralPath $cfe).Length -eq 0) { throw 'AppExtension.cfe is empty.' }
@{
    revision = "xml-$($selection.main.gitTree)-$($selection.extension.gitTree)"
    selection = $selection
    storage = $Config.storage
    gitCommit = $GitCommit
    ciBuild = $BuildNumber
    runner = $Config.runnerVersion
    platform = $Config.platformVersion
    sha256 = (Get-FileHash -LiteralPath $cf -Algorithm SHA256).Hash
    extension = @{
        name = $Config.extensionName
        storage = $Config.extensionStorage
        revision = $selection.extension.gitTree
        sha256 = (Get-FileHash -LiteralPath $cfe -Algorithm SHA256).Hash
    }
} | ConvertTo-Json -Depth 10 | Set-Content -Encoding utf8 -LiteralPath (Join-Path $Package 'manifest.json')


