param(
    [string[]]$Suite = @('all'),
    [string[]]$Test = @(),
    [string]$ConfigPath = '',
    [string]$RunId = '',
    [switch]$List,
    [switch]$KeepArtifacts
)

$ErrorActionPreference = 'Stop'
$testsRoot = $PSScriptRoot

. (Join-Path $testsRoot 'lib\Framework.ps1')
. (Join-Path $testsRoot 'lib\Environment.ps1')
. (Join-Path $testsRoot 'lib\Logs.ps1')
. (Join-Path $testsRoot 'lib\LauncherClient.ps1')
. (Join-Path $testsRoot 'lib\TrainingClient.ps1')
. (Join-Path $testsRoot 'lib\SoloClient.ps1')

$script:DLTestEnv = Resolve-DLTestEnvironment -TestsRoot $testsRoot -ConfigPath $ConfigPath -RunId $RunId

$moduleDir = Join-Path $testsRoot 'modules'
foreach ($module in @(Get-ChildItem -LiteralPath $moduleDir -Filter '*.tests.ps1' -File | Sort-Object Name)) {
    . $module.FullName
}

$allTests = @($script:DLTestRegistry)
$categoryAliases = @{
    all = @('static', 'launcher', 'training', 'solo', 'mods')
    static = @('static')
    launcher = @('launcher')
    training = @('training')
    solo = @('solo', 'mods')
    mods = @('mods')
}
$selectedCategories = New-Object System.Collections.Generic.List[string]
foreach ($suiteName in $Suite) {
    $key = ([string]$suiteName).Trim().ToLowerInvariant()
    if (-not $categoryAliases.ContainsKey($key)) {
        throw "unknown suite '$suiteName'; valid: all, static, launcher, training, solo, mods"
    }
    foreach ($category in $categoryAliases[$key]) {
        if (-not $selectedCategories.Contains($category)) { $selectedCategories.Add($category) }
    }
}

$selected = @($allTests | Where-Object { $selectedCategories -contains $_.Category })
if ($Test.Count -gt 0) {
    $selected = @($selected | Where-Object {
        $id = $_.Id
        $matched = $false
        foreach ($pattern in $Test) {
            if ($id -like $pattern) { $matched = $true; break }
        }
        return $matched
    })
}

if ($List) {
    Write-Output ("TEST-MODULE env: root={0} launcher={1} source={2} target={3} gameVersion={4}" -f $script:DLTestEnv.RepoRoot, $script:DLTestEnv.LauncherExe, $script:DLTestEnv.SourceGame, $script:DLTestEnv.TargetGame, $script:DLTestEnv.GameVersion)
    foreach ($t in $selected) {
        $fixtureText = if ($t.Fixture) { $t.Fixture } else { '-' }
        Write-Output ("{0}`t{1}`tfixture={2}`t{3}" -f $t.Category, $t.Id, $fixtureText, $t.Name)
    }
    Write-Output ("TOTAL {0} test(s)" -f $selected.Count)
    exit 0
}

$startedAt = (Get-Date).ToString('o')
$consoleLines = New-Object System.Collections.Generic.List[string]
$results = New-Object System.Collections.Generic.List[object]
$activeFixture = ''
$activeFixtureData = $null
$fixtureFailure = $null
$runFailure = $null

function Write-DLConsole {
    param([string]$Line)
    $script:consoleLines.Add($Line) | Out-Null
    Write-Output $Line
}

function Read-DLFileTailShared {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [int]$MaxChars = 8000
    )
    try {
        if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
        $fs = [IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
        try {
            $length = $fs.Length
            $start = [Math]::Max(0L, $length - [long]($MaxChars * 4))
            $null = $fs.Seek($start, [IO.SeekOrigin]::Begin)
            $sr = [IO.StreamReader]::new($fs, [Text.Encoding]::UTF8)
            try { $text = $sr.ReadToEnd() } finally { $sr.Dispose() }
        } finally { $fs.Dispose() }
        if ($text.Length -gt $MaxChars) { $text = $text.Substring($text.Length - $MaxChars) }
        return $text
    } catch {
        return ("<read failed: " + $_.Exception.Message + ">")
    }
}

function Save-DLFailureArtifact {
    param(
        [Parameter(Mandatory = $true)]$TestItem,
        [Parameter(Mandatory = $true)][string]$Message
    )
    try {
        $snapshot = $null
        try { $snapshot = Get-DLLauncherSnapshot } catch { }
        $diagnostic = [ordered]@{
            test = $TestItem.Id
            name = $TestItem.Name
            error = $Message
            time = (Get-Date).ToString('o')
            gameDiagnostic = Get-DLProcessDiagnostic
            snapshot = $snapshot
            state = Get-DLSoloState
            status = Get-DLSoloStatus
        }
        if ($script:DLTestEnv.TargetGame) {
            $ue4Log = Join-Path $script:DLTestEnv.TargetGame 'DungeonCrawler\Binaries\Win64\ue4ss\UE4SS.log'
            $diagnostic['tail-ue4'] = Read-DLFileTailShared $ue4Log 8000
        }
        $capture = $script:DLTestEnv.Capture
        if ($capture) {
            Update-DLLogCapture $capture
            foreach ($key in $capture.Texts.Keys) {
                $text = [string]$capture.Texts[$key]
                if ($text.Length -gt 6000) { $text = $text.Substring($text.Length - 6000) }
                $diagnostic[("tail-" + $key)] = $text
            }
        }
        $engineLog = Join-Path $env:LOCALAPPDATA 'DungeonCrawler\Saved\Logs\DungeonCrawler.log'
        $diagnostic['tail-engine'] = Read-DLFileTailShared $engineLog 8000
        if ($script:DLTestEnv.LauncherExe) {
            $runtimeDir = Join-Path (Get-DLDataRoot) 'runtime'
            foreach ($file in @('launcher.log', 'DarkerLab.txt')) {
                $logPath = Join-Path $runtimeDir $file
                $diagnostic[("tail-" + $file)] = Read-DLFileTailShared $logPath 6000
            }
        }
        $path = Join-Path $script:DLTestEnv.ArtifactDir ("failure-{0}.json" -f $TestItem.Id)
        $diagnostic | ConvertTo-Json -Depth 12 | Set-Content -Encoding UTF8 $path
    } catch {
        # Diagnostic capture must never hide the primary failure.
    }
}

function Invoke-DLTeardown {
    if (-not $script:activeFixture) { return }
    $name = $script:activeFixture
    try {
        Copy-DLArtifacts -Prefix ("fixture-" + $name)
        Copy-DLArtifacts -Prefix 'final'
    } catch { }
    $fixture = $script:DLFixtureRegistry[$name]
    if ($fixture -and $fixture.Teardown) {
        try {
            & $fixture.Teardown $script:activeFixtureData | Out-Null
        } catch {
            $teardownMessage = ("fixture teardown failed ({0}): {1}" -f $name, $_.Exception.Message)
            $script:consoleLines.Add($teardownMessage) | Out-Null
            Write-Output $teardownMessage
            if (-not $script:fixtureFailure) { $script:fixtureFailure = $teardownMessage }
        }
    }
    $script:activeFixture = ''
    $script:activeFixtureData = $null
}

try {
    foreach ($testItem in $selected) {
        $fixtureName = [string]$testItem.Fixture
        if ($fixtureName -ne $script:activeFixture) {
            Invoke-DLTeardown
            if ($fixtureName) {
                if (-not $script:DLFixtureRegistry.ContainsKey($fixtureName)) {
                    throw "test $($testItem.Id) references unknown fixture '$fixtureName'"
                }
                $fixture = $script:DLFixtureRegistry[$fixtureName]
                $script:activeFixture = $fixtureName
                $script:activeFixtureData = $null
                Write-DLConsole ("FIXTURE setup {0}" -f $fixtureName)
                $output = @(& $fixture.Setup $null)
                if ($output.Count -eq 1) { $script:activeFixtureData = $output[0] }
                elseif ($output.Count -gt 1) { $script:activeFixtureData = $output[-1] }
            }
        }

        $start = Get-Date
        $status = 'pass'
        $detail = ''
        try {
            if ($testItem.Body) {
                $output = @(& $testItem.Body $script:activeFixtureData)
                if ($output.Count -gt 0) {
                    $detail = (($output | Where-Object { $null -ne $_ } | ForEach-Object {
                        if ($_ -is [string]) { $_ } else { $_ | ConvertTo-Json -Depth 8 -Compress }
                    }) -join ' | ')
                }
            }
        } catch {
            if ($_.Exception -and $_.Exception.Data -and $_.Exception.Data['DLTestSkip']) {
                $status = 'skip'
                $detail = $_.Exception.Message
            } else {
                $status = 'fail'
                $message = $_.Exception.Message
                if ($_.ScriptStackTrace) { $message = $message + " :: " + $_.ScriptStackTrace }
                $detail = $message
                Save-DLFailureArtifact $testItem $message
            }
        }
        $durationMs = [int]((Get-Date) - $start).TotalMilliseconds
        $result = [pscustomobject]@{
            id = $testItem.Id
            category = $testItem.Category
            name = $testItem.Name
            description = $testItem.Description
            fixture = $testItem.Fixture
            tags = @($testItem.Tags)
            status = $status
            durationMs = $durationMs
            detail = $detail
        }
        $results.Add($result) | Out-Null
        $label = switch ($status) { 'pass' { 'PASS' } 'fail' { 'FAIL' } 'skip' { 'SKIP' } default { 'INFO' } }
        $line = "[{0}] {1}/{2} {3} ({4} ms) :: {5}" -f $label, $testItem.Category, $testItem.Id, $testItem.Name, $durationMs, $detail
        Write-DLConsole $line
    }
} catch {
    $runFailure = $_.Exception.Message
    Write-DLConsole ("RUN-ERROR " + $runFailure)
} finally {
    Invoke-DLTeardown
}

$finishedAt = (Get-Date).ToString('o')
$passed = @($results | Where-Object { $_.status -eq 'pass' }).Count
$failed = @($results | Where-Object { $_.status -eq 'fail' }).Count
$skipped = @($results | Where-Object { $_.status -eq 'skip' }).Count
$summary = [ordered]@{
    schema = 1
    runId = $script:DLTestEnv.RunId
    started = $startedAt
    finished = $finishedAt
    gameVersion = $script:DLTestEnv.GameVersion
    appVersion = $script:DLTestEnv.AppVersion
    launcherExe = $script:DLTestEnv.LauncherExe
    sourceGame = $script:DLTestEnv.SourceGame
    targetGame = $script:DLTestEnv.TargetGame
    dataRoot = $script:DLTestEnv.DataRoot
    selectedSuites = @($Suite)
    selectedTests = @($Test)
    total = $results.Count
    passed = $passed
    failed = $failed
    skipped = $skipped
    runError = $runFailure
    fixtureError = $script:fixtureFailure
    results = $results.ToArray()
}
$summaryPath = Join-Path $script:DLTestEnv.ArtifactDir 'results.json'
$summary | ConvertTo-Json -Depth 15 | Set-Content -Encoding UTF8 $summaryPath
$summary | ConvertTo-Json -Depth 15 | Set-Content -Encoding UTF8 (Join-Path $script:DLTestEnv.ArtifactRoot 'latest-results.json')
$consoleLines.ToArray() | Set-Content -Encoding UTF8 (Join-Path $script:DLTestEnv.ArtifactDir 'console.log')
$consoleLines.ToArray() | Set-Content -Encoding UTF8 (Join-Path $script:DLTestEnv.ArtifactRoot 'latest-console.log')
$summaryText = @(
    '# DarkerLab test run ' + $script:DLTestEnv.RunId,
    '',
    "- Game: $($script:DLTestEnv.GameVersion) / App: $($script:DLTestEnv.AppVersion)",
    "- Launcher: $($script:DLTestEnv.LauncherExe)",
    "- Target: $($script:DLTestEnv.TargetGame)",
    "- Total: $($results.Count), Passed: $passed, Failed: $failed, Skipped: $skipped",
    ''
) -join "`n"
$summaryText | Set-Content -Encoding UTF8 (Join-Path $script:DLTestEnv.ArtifactDir 'summary.md')

Write-DLConsole ("SUMMARY total={0} passed={1} failed={2} skipped={3} artifacts={4}" -f $results.Count, $passed, $failed, $skipped, $script:DLTestEnv.ArtifactDir)
if ($failed -gt 0 -or $runFailure -or $script:fixtureFailure) { exit 1 }
exit 0
