param(
    [Parameter(Mandatory)][string] $Tasks,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{40}$')][string] $Base,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{40}$')][string] $ExtensionBase,
    [ValidatePattern('^([0-9a-f]{40})?$')][string] $Until = '',
    [ValidatePattern('^([0-9a-f]{40})?$')][string] $ExtensionUntil = ''
)
. "$PSScriptRoot/Common.ps1"
$wanted = @($Tasks.Trim() -split '[,\s;]+' | Sort-Object -Unique)
foreach ($task in $wanted) {
    if ($task -cnotmatch '^#[0-9]{5}$') { throw "Invalid task: $task" }
}

function Select-Component([string] $Component, [string] $Mirror, [string] $Base, [string] $Until) {
    $tree = Join-Path $Root "out/$Component"
    $patch = Join-Path $Root "out/$Component.patch"
    if (-not $Mirror -or -not (Test-Path -LiteralPath (Join-Path $Mirror '.git'))) {
        throw "Missing GitSync repository for $Component."
    }
    function Invoke-SourceGit {
        & git -C $tree @args
        if ($LASTEXITCODE -ne 0) { throw "Git failed: $($args[0])" }
    }
    git clone --quiet --no-local --no-checkout -- $mirror $tree
    if ($LASTEXITCODE -ne 0) { throw 'Cannot clone XML repository.' }
    $head = Invoke-SourceGit rev-parse HEAD
    if (-not $Until) { $Until = $head }
    Invoke-SourceGit merge-base --is-ancestor $Until $head
    Invoke-SourceGit merge-base --is-ancestor $Base $Until
    if (Invoke-SourceGit rev-list --merges "$Base..$Until") { throw 'Expected linear GitSync history.' }
    Invoke-SourceGit checkout --quiet --detach $Base
    $found = @()
    $selected = @()
    $commits = @(Invoke-SourceGit rev-list --reverse "$Base..$Until")
    foreach ($commit in $commits) {
        $message = (Invoke-SourceGit show -s --format=%B $commit) -join "`n"
        $tags = @([regex]::Matches($message, '(?<![\w#])#[0-9]{5}(?!\w)') |
            ForEach-Object { $_.Value } | Sort-Object -Unique)
        if (-not ($tags | Where-Object { $_ -in $wanted })) { continue }
        if ($tags | Where-Object { $_ -notin $wanted }) { throw "Mixed tasks in $commit : $tags" }
        $paths = @('src/', ':(exclude)src/ConfigDumpInfo.xml')
        Invoke-SourceGit diff --binary --no-ext-diff --no-renames "--output=$patch" "$commit^" $commit -- @paths
        if ((Get-Item -LiteralPath $patch).Length -eq 0) { continue }
        Write-Host "Applying $commit for $tags"
        Invoke-SourceGit apply --index --whitespace=nowarn -- $patch
        $found += $tags
        $selected += [ordered]@{ commit = $commit; tasks = $tags }
    }
    if (-not (Test-Path -LiteralPath "$tree/src/Configuration.xml")) { throw "Missing $Component Configuration.xml" }
    if (Test-Path -LiteralPath "$tree/src/ConfigDumpInfo.xml") {
        Invoke-SourceGit rm --quiet -- src/ConfigDumpInfo.xml
    }
    $treeId = Invoke-SourceGit write-tree
    $sourceId = Invoke-SourceGit rev-parse "$treeId`:src"
    $different = Invoke-SourceGit diff --cached --name-only $Base -- src/ ':(exclude)src/ConfigDumpInfo.xml'
    return [ordered]@{
        base = $Base
        until = $Until
        tasks = @($found | Sort-Object -Unique)
        changes = $selected
        gitTree = $sourceId
        changed = [bool]$different
    }
}

$main = Select-Component 'main' $env:ONEC_XML_REPO $Base $Until
$extension = Select-Component 'extension' $env:ONEC_EXT_XML_REPO $ExtensionBase $ExtensionUntil
foreach ($task in $wanted) {
    if ($task -notin $main.tasks -and $task -notin $extension.tasks) {
        throw "No source changes in either repository for $task"
    }
}
if (-not ($main.changed -or $extension.changed)) { throw 'No effective source changes.' }
[ordered]@{ tasks = $wanted; main = $main; extension = $extension } |
    ConvertTo-Json -Depth 8 | Set-Content -LiteralPath "$Root/out/selection.json" -Encoding utf8
