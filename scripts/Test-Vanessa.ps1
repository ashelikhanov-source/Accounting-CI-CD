param([Parameter(Mandatory)][ValidateSet('smoke','regression')][string] $Suite)
. "$PSScriptRoot/Common.ps1"
Assert-Toolchain
$target = Get-Target CI
$runner = (Get-Item -LiteralPath $Config.vanessaEpf).FullName
$features = Join-Path $Root 'features'
$reportDir = Join-Path $Root "out/junit/$Suite"
if (Test-Path -LiteralPath $reportDir) { throw "Report directory already exists: $Suite." }
New-Item -ItemType Directory -Path $reportDir -Force | Out-Null

$settings = Get-Content -Raw -LiteralPath (Join-Path $Root 'config/VAParams.json') | ConvertFrom-Json
$settings.'КаталогВыгрузкиJUnit' = $reportDir
$profile = Join-Path $Root "out/VAParams.$Suite.json"
$settings | ConvertTo-Json -Depth 40 | Set-Content -LiteralPath $profile -Encoding utf8
try {
    Invoke-VRunner -Arguments @('test', 'vanessa', '--ibconnection', $target,
        '--bddrunner-path', $runner, '--vanessasettings', $profile,
        '--feature-path', $features, '--tags-filter', "@$Suite",
        '--report-format', 'junit', '--report-path', $reportDir)
} finally {
    Remove-Item -LiteralPath $profile -Force
}

$cases = @(
    Get-ChildItem -LiteralPath $reportDir -Filter '*.xml' -File -Recurse | ForEach-Object {
        [xml] $report = Get-Content -Raw -LiteralPath $_.FullName
        $report.SelectNodes('//testcase')
    }
)
if ($cases.Count -eq 0) { throw "JUnit contains no test cases: $Suite." }
foreach ($case in $cases) {
    if ($case.SelectSingleNode('failure|error|skipped')) {
        throw "JUnit case did not pass: $($case.GetAttribute('name'))."
    }
}
$requiredFile = Join-Path $Root "config/required-$Suite.txt"
if (Test-Path -LiteralPath $requiredFile) {
    $actual = @($cases | ForEach-Object { $_.GetAttribute('name') })
    foreach ($required in (Get-Content -LiteralPath $requiredFile | Where-Object { $_.Trim() })) {
        if ($actual -cnotcontains $required.Trim()) { throw "Required case absent: $required." }
    }
}

