# Environment discovery, configuration, data-root isolation and artifact helpers.

function Resolve-DLTestEnvironment {
    param(
        [Parameter(Mandatory = $true)][string]$TestsRoot,
        [string]$ConfigPath = '',
        [string]$RunId = ''
    )
    $repoRoot = Split-Path -Parent (Split-Path -Parent $TestsRoot)
    if ([string]::IsNullOrWhiteSpace($ConfigPath)) { $ConfigPath = Join-Path $TestsRoot 'config.json' }
    $config = @{}
    if (Test-Path -LiteralPath $ConfigPath -PathType Leaf) {
        $loaded = Get-Content -LiteralPath $ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($property in $loaded.PSObject.Properties) { $config[$property.Name] = $property.Value }
    }
    $gameConfig = Get-Content -LiteralPath (Join-Path $repoRoot 'src\mod\adapt\game.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $softwareConfig = Get-Content -LiteralPath (Join-Path $repoRoot 'src\build\config\software.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $gameVersion = [string]$gameConfig.active.gameVersion
    $appVersion = [string]$softwareConfig.version

    $launcherExe = if ($env:DARKERLAB_TEST_EXE) { $env:DARKERLAB_TEST_EXE } elseif ($config.ContainsKey('launcherExe') -and $config['launcherExe']) { [string]$config['launcherExe'] } else { '' }
    if ([string]::IsNullOrWhiteSpace($launcherExe)) {
        $manifestPath = Join-Path $repoRoot 'release\manifest.json'
        if (Test-Path -LiteralPath $manifestPath -PathType Leaf) {
            $manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($manifest.file) { $launcherExe = Join-Path 'release' ([string]$manifest.file) }
        }
    }
    if ([string]::IsNullOrWhiteSpace($launcherExe)) { $launcherExe = Join-Path 'release' ("冒险者营地v$appVersion.exe") }
    if (-not [IO.Path]::IsPathRooted($launcherExe)) { $launcherExe = Join-Path $repoRoot $launcherExe }
    $launcherExe = [IO.Path]::GetFullPath($launcherExe)

    $sourceCandidates = @()
    if ($env:DARKERLAB_TEST_SOURCE) { $sourceCandidates += $env:DARKERLAB_TEST_SOURCE }
    if ($config.ContainsKey('sourceGame') -and $config['sourceGame']) { $sourceCandidates += [string]$config['sourceGame'] }
    $sourceCandidates += @(
        (Join-Path ${env:ProgramFiles(x86)} 'Steam\steamapps\common\Dark and Darker'),
        (Join-Path $env:ProgramFiles 'Steam\steamapps\common\Dark and Darker')
    )
    $sourceGame = ''
    foreach ($candidate in $sourceCandidates) {
        if ($candidate -and (Test-Path -LiteralPath (Join-Path $candidate 'Tavern.exe') -PathType Leaf)) { $sourceGame = [IO.Path]::GetFullPath($candidate); break }
    }

    $targetCandidates = @()
    if ($env:DARKERLAB_TEST_TARGET) { $targetCandidates += $env:DARKERLAB_TEST_TARGET }
    if ($config.ContainsKey('targetGame') -and $config['targetGame']) { $targetCandidates += [string]$config['targetGame'] }
    $targetCandidates += @()
    $targetGame = ''
    foreach ($candidate in $targetCandidates) {
        if ($candidate -and (Test-Path -LiteralPath (Join-Path $candidate 'DungeonCrawler\Binaries\Win64\DungeonCrawler.exe') -PathType Leaf)) { $targetGame = [IO.Path]::GetFullPath($candidate); break }
    }

    $dataRoot = Join-Path $env:LOCALAPPDATA 'DarkerLab'
    if ($config.ContainsKey('dataRoot') -and $config['dataRoot']) { $dataRoot = [string]$config['dataRoot'] }
    if ($env:DARKERLAB_TEST_DATA_ROOT) { $dataRoot = $env:DARKERLAB_TEST_DATA_ROOT }

    $artifactRoot = if ($config.ContainsKey('artifactRoot') -and $config['artifactRoot']) { [string]$config['artifactRoot'] } else { 'src\build\tmp\feature-tests' }
    if (-not [IO.Path]::IsPathRooted($artifactRoot)) { $artifactRoot = Join-Path $repoRoot $artifactRoot }
    if ($env:DARKERLAB_TEST_ARTIFACT_ROOT) { $artifactRoot = $env:DARKERLAB_TEST_ARTIFACT_ROOT }
    if ([string]::IsNullOrWhiteSpace($RunId)) { $RunId = (Get-Date -Format 'yyyyMMdd-HHmmss') }
    $artifactDir = Join-Path $artifactRoot $RunId
    New-Item -ItemType Directory -Force -Path $artifactDir | Out-Null

    $resolutions = @{ width = 1280; height = 720 }
    if ($config.ContainsKey('resolutions') -and $config['resolutions']) {
        if ($config['resolutions'].width) { $resolutions.width = [int]$config['resolutions'].width }
        if ($config['resolutions'].height) { $resolutions.height = [int]$config['resolutions'].height }
    }
    if ($env:DARKERLAB_SOLO_RES_X) { $resolutions.width = [int]$env:DARKERLAB_SOLO_RES_X }
    if ($env:DARKERLAB_SOLO_RES_Y) { $resolutions.height = [int]$env:DARKERLAB_SOLO_RES_Y }

    $timeouts = @{
        login = 150
        dungeon = 110
        extract = 100
        command = 150
        idle = 330
        stop = 180
    }
    if ($config.ContainsKey('timeouts') -and $config['timeouts']) {
        foreach ($property in $config['timeouts'].PSObject.Properties) { $timeouts[$property.Name] = [int]$property.Value }
    }

    return [pscustomobject]@{
        RepoRoot = [IO.Path]::GetFullPath($repoRoot)
        TestsRoot = [IO.Path]::GetFullPath($TestsRoot)
        ConfigPath = $ConfigPath
        RunId = $RunId
        ArtifactRoot = [IO.Path]::GetFullPath($artifactRoot)
        ArtifactDir = [IO.Path]::GetFullPath($artifactDir)
        GameVersion = $gameVersion
        AppVersion = $appVersion
        LauncherExe = $launcherExe
        SourceGame = $sourceGame
        TargetGame = $targetGame
        DataRoot = [IO.Path]::GetFullPath($dataRoot)
        Resolutions = $resolutions
        Timeouts = $timeouts
        SoloDataBackup = $null
        LauncherProcess = $null
        CurrentFixture = $null
        FixtureContext = @{}
        Capture = $null
    }
}

function Get-DLDataRoot {
    return $script:DLTestEnv.DataRoot
}

function Backup-DLDataRoot {
    if ($script:DLTestEnv.SoloDataBackup) { throw 'data root backup already active' }
    $root = Get-DLDataRoot
    $backup = $root + '.tests-backup-' + $script:DLTestEnv.RunId
    if (Test-Path -LiteralPath $backup) { throw "backup path already exists: $backup" }
    if (Test-Path -LiteralPath $root) {
        Move-Item -LiteralPath $root -Destination $backup
    }
    $script:DLTestEnv.SoloDataBackup = $backup
    return $backup
}

function Restore-DLDataRoot {
    $root = Get-DLDataRoot
    $backup = $script:DLTestEnv.SoloDataBackup
    if (-not $backup) { return }
    try {
        if (Test-Path -LiteralPath $backup) {
            for ($attempt = 0; $attempt -lt 40; $attempt++) {
                if (-not (Test-Path -LiteralPath $root)) { break }
                try {
                    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction Stop
                    break
                } catch {
                    Stop-DLTestProcesses
                    Start-Sleep -Milliseconds 250
                }
            }
            if (Test-Path -LiteralPath $root) {
                throw "test data root is still locked; backup retained at $backup"
            }
            Move-Item -LiteralPath $backup -Destination $root -ErrorAction Stop
        }
    } finally {
        $script:DLTestEnv.SoloDataBackup = $null
    }
}

function Save-DLArtifactCopy {
    param(
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][string]$Name
    )
    if (-not (Test-Path -LiteralPath $Source)) { return $false }
    $dest = Join-Path $script:DLTestEnv.ArtifactDir $Name
    $dir = Split-Path -Parent $dest
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    try {
        $stream = [IO.File]::Open($Source, 'Open', 'Read', 'ReadWrite')
        try {
            $out = [IO.File]::Open($dest, 'Create', 'Write', 'None')
            try { $stream.CopyTo($out) } finally { $out.Dispose() }
        } finally {
            $stream.Dispose()
        }
        return $true
    } catch {
        try { Copy-Item -LiteralPath $Source -Destination $dest -Force -ErrorAction Stop; return $true } catch { return $false }
    }
}

function Copy-DLArtifacts {
    param([string]$Prefix = '')
    $target = Get-DLDataRoot
    $items = @(
        @((Join-Path $target 'saves\hall\state.txt'), 'state.txt'),
        @((Join-Path $target 'runtime\solo\status.txt'), 'status.txt'),
        @((Join-Path $target 'saves\characters\active-character.txt'), 'active-character.txt'),
        @((Join-Path $target 'runtime\logs\offline-lobby.log'), 'offline-lobby.log'),
        @((Join-Path $target 'runtime\launcher.log'), 'launcher.log'),
        @((Join-Path $target 'runtime\DarkerLab.txt'), 'DarkerLab.txt'),
        @((Join-Path $target 'runtime\mod-registry.json'), 'mod-registry.json'),
        @((Join-Path $target 'runtime\mods-disabled.json'), 'mods-disabled.json'),
        @((Join-Path $target 'runtime\native-class-binding.log'), 'native-class-binding.log'),
        @((Join-Path $target 'darkerlab.db'), 'darkerlab.db'),
        @((Join-Path $target 'runtime\logs\solo-service.log'), 'solo-service.log')
    )
    if ($script:DLTestEnv.TargetGame) {
        $items += @((Join-Path $script:DLTestEnv.TargetGame 'DungeonCrawler\Binaries\Win64\ue4ss\UE4SS.log'), 'UE4SS.log')
        $items += @((Join-Path $script:DLTestEnv.TargetGame 'DungeonCrawler\Binaries\Win64\ue4ss\ue4ss-delay.log'), 'ue4ss-delay.log')
    }
    if ($env:LOCALAPPDATA) {
        $items += @((Join-Path $env:LOCALAPPDATA 'DungeonCrawler\Saved\Logs\DungeonCrawler.log'), 'engine.log')
    }
    foreach ($pair in $items) {
        $name = if ($Prefix) { Join-Path $Prefix $pair[1] } else { $pair[1] }
        $null = Save-DLArtifactCopy $pair[0] $name
    }
}

function Get-DLProcessDiagnostic {
    try {
        $parts = @()
        foreach ($name in @('DungeonCrawler', 'Tavern', 'DarkerLabLauncher')) {
            $procs = @(Get-Process -Name $name -ErrorAction SilentlyContinue)
            foreach ($p in $procs) {
                $parts += ("{0}:{1}:responding={2}" -f $name, $p.Id, $p.Responding)
            }
        }
        if ($parts.Count -eq 0) { return 'no game/launcher processes' }
        return ($parts -join ', ')
    } catch { return ("diagnostic error: " + $_.Exception.Message) }
}

function Stop-DLTestProcesses {
    $names = @('DungeonCrawler', 'Tavern', 'TavernWorker', 'DarkerLabLauncher')
    foreach ($name in $names) {
        try { Get-Process -Name $name -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue } catch { }
    }
    try {
        Get-CimInstance Win32_Process -Filter "Name='msedgewebview2.exe'" -ErrorAction SilentlyContinue |
            Where-Object { $_.CommandLine -match 'DarkerLab.*runtime[\\/]webview[\\/]smoke-' } |
            ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    } catch { }
}
