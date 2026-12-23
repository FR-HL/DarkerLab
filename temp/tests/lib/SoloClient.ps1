# Solo-mode helpers: data-root bridge files, log capture, dungeon entry/extract and DB inspection.

function Get-DLSoloPaths {
    $root = Get-DLDataRoot
    return @{
        Root = $root
        State = Join-Path $root 'saves\hall\state.txt'
        Status = Join-Path $root 'runtime\solo\status.txt'
        Command = Join-Path $root 'saves\hall\command.txt'
        TrainingReturn = Join-Path $root 'saves\hall\training-return.txt'
        ActiveCharacter = Join-Path $root 'saves\characters\active-character.txt'
        OfflineLog = Join-Path $root 'runtime\logs\offline-lobby.log'
        Database = Join-Path $root 'darkerlab.db'
        UE4Log = Join-Path $script:DLTestEnv.TargetGame 'DungeonCrawler\Binaries\Win64\ue4ss\UE4SS.log'
    }
}

function Get-DLSoloState {
    $paths = Get-DLSoloPaths
    return Read-DLKeyValues $paths.State
}

function Get-DLSoloStatus {
    $paths = Get-DLSoloPaths
    return Read-DLKeyValues $paths.Status
}

function Initialize-DLSoloLogs {
    $paths = Get-DLSoloPaths
    $capture = New-DLLogCapture @{ ue4 = $paths.UE4Log; solo = $paths.OfflineLog }
    Initialize-DLLogCapture $capture
    $script:DLTestEnv.Capture = $capture
    return $capture
}

function Update-DLSoloLogs {
    if ($script:DLTestEnv.Capture) { Update-DLLogCapture $script:DLTestEnv.Capture }
}

function Clear-DLSoloLogs {
    if (-not $script:DLTestEnv.Capture) { Initialize-DLSoloLogs | Out-Null }
    Clear-DLLogCapture $script:DLTestEnv.Capture
}

function Get-DLSoloCapture {
    if (-not $script:DLTestEnv.Capture) { Initialize-DLSoloLogs | Out-Null }
    return $script:DLTestEnv.Capture
}

function Send-DLSoloRaw {
    param([Parameter(Mandatory = $true)][string]$Command)
    $paths = Get-DLSoloPaths
    Write-DLAtomicText $paths.Command ($Command + "`n")
}

function Send-DLSoloStructured {
    param([Parameter(Mandatory = $true)][string[]]$Lines)
    $paths = Get-DLSoloPaths
    Write-DLAtomicText $paths.Command (($Lines -join "`n") + "`n")
}

function Wait-DLSolo {
    param(
        [Parameter(Mandatory = $true)][string]$Description,
        [Parameter(Mandatory = $true)][int]$TimeoutSeconds,
        [Parameter(Mandatory = $true)][scriptblock]$Predicate
    )
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ((Get-Date) -lt $deadline) {
        Update-DLSoloLogs
        $capture = Get-DLSoloCapture
        $context = @{
            State = Get-DLSoloState
            Status = Get-DLSoloStatus
            UE4 = [string]$capture.Texts['ue4']
            Solo = [string]$capture.Texts['solo']
        }
        $ok = $false
        try { $ok = [bool](& $Predicate $context) } catch { $ok = $false }
        if ($ok) { return $context }
        Start-Sleep -Milliseconds 350
    }
    Update-DLSoloLogs
    $capture = Get-DLSoloCapture
    $state = Get-DLSoloState
    $status = Get-DLSoloStatus
    $ue4 = [string]$capture.Texts['ue4']
    $solo = [string]$capture.Texts['solo']
    $ue4Tail = if ($ue4.Length -gt 1200) { $ue4.Substring($ue4.Length - 1200) } else { $ue4 }
    $soloTail = if ($solo.Length -gt 800) { $solo.Substring($solo.Length - 800) } else { $solo }
    throw ("TIMEOUT {0} :: state={1} status={2} ue4Tail={3} soloTail={4}" -f $Description, ($state | ConvertTo-Json -Compress), ($status | ConvertTo-Json -Compress), $ue4Tail, $soloTail)
}

function Send-DLSoloTrainingReturn {
    param([Parameter(Mandatory = $true)][int]$ClassId)
    $paths = Get-DLSoloPaths
    $state = Get-DLSoloState
    $session = [string]$state.session
    Assert-DLNotNullOrWhiteSpace $session 'solo session missing before training-return'
    Write-DLAtomicText $paths.TrainingReturn ("session=$session`nclass=$ClassId`n")
    $client = [Net.Sockets.TcpClient]::new()
    try {
        $client.Connect('127.0.0.1', 29122)
        $stream = $client.GetStream()
        $frame = [byte[]](8, 0, 0, 0, 49, 0, 0, 0)
        $stream.Write($frame, 0, $frame.Length)
        $stream.Flush()
        Start-Sleep -Milliseconds 400
    } finally {
        $client.Close()
    }
    $expectedClass = [string]$ClassId
    $null = Wait-DLSolo "class $ClassId selected in DB/state" 40 {
        param($c)
        $active = Read-DLKeyValues $paths.ActiveCharacter
        return ($active['class'] -eq $expectedClass) -and ($c.State.class -eq $expectedClass)
    }
}

function Wait-DLSoloMapSelected {
    param(
        [Parameter(Mandatory = $true)][string]$Map,
        [Parameter(Mandatory = $true)][string]$Difficulty,
        [int]$TimeoutSeconds = 30
    )
    $expectedMap = $Map
    $expectedDifficulty = $Difficulty
    $predicate = {
        param($c)
        return ($c.State.map -eq $expectedMap) -and ($c.State.difficulty -eq $expectedDifficulty)
    }.GetNewClosure()
    $null = Wait-DLSolo "map $Map $Difficulty selected" $TimeoutSeconds $predicate
}

function Invoke-DLSoloDungeon {
    param(
        [Parameter(Mandatory = $true)][string]$Map,
        [Parameter(Mandatory = $true)][string]$Difficulty,
        [Parameter(Mandatory = $true)][string]$ClassPattern,
        [Parameter(Mandatory = $true)][string]$MapPath,
        [int]$TimeoutSeconds = 0
    )
    if ($TimeoutSeconds -le 0) { $TimeoutSeconds = $script:DLTestEnv.Timeouts.dungeon }
    Clear-DLSoloLogs
    Send-DLSoloRaw "setmap $Map $Difficulty"
    Wait-DLSoloMapSelected $Map $Difficulty 30
    Send-DLSoloRaw 'startgame'
    $expectedPath = $MapPath
    $expectedClass = $ClassPattern
    $predicate = {
        param($c)
        return ($c.State.phase -eq 'dungeon') -and
            ($c.State.world -like "*$expectedPath*") -and
            ($c.Status.world -like "*$expectedPath*") -and
            ($c.Status.pawn -match 'BP_PlayerCharacterDungeon_C') -and
            ($c.UE4 -match "dungeon ready GAS=true class=$expectedClass") -and
            ($c.State.run -ne '')
    }.GetNewClosure()
    return Wait-DLSolo "dungeon $Map/$Difficulty $ClassPattern" $TimeoutSeconds $predicate
}

function Invoke-DLSoloExtract {
    param(
        [Parameter(Mandatory = $true)][string]$RunId,
        [int]$Xp = 0,
        [int]$TimeoutSeconds = 0
    )
    if ($TimeoutSeconds -le 0) { $TimeoutSeconds = $script:DLTestEnv.Timeouts.extract }
    Start-Sleep -Milliseconds 1500
    Clear-DLSoloLogs
    Send-DLSoloRaw "extract 0 0 $Xp"
    $expectedRun = $RunId
    $predicate = {
        param($c)
        return ($c.State.phase -eq 'hall') -and
            ($c.Solo -match "INVENTORY saved id=char-00000001 run=$([regex]::Escape($expectedRun))") -and
            ($c.Solo -match "RETURN notified run=$([regex]::Escape($expectedRun))")
    }.GetNewClosure()
    return Wait-DLSolo "extract $RunId" $TimeoutSeconds $predicate
}

function Restart-DLSoloLauncherControl {
    Stop-DLLauncherControl
    Start-Sleep -Milliseconds 1500
    Start-DLLauncherControl | Out-Null
    $null = Invoke-DLLauncherCall 'app.consent' @{ accepted = $true }
    $null = Invoke-DLLauncherCall 'launcher.initialize' @{}
    return Wait-DLLauncherIdle -TimeoutSeconds $script:DLTestEnv.Timeouts.idle
}

function Start-DLSoloGameAndWaitHall {
    param([string]$OldSession = '')
    Initialize-DLSoloLogs | Out-Null
    $null = Invoke-DLLauncherCall 'launcher.start' @{}
    $null = Wait-DLLauncherIdle -TimeoutSeconds $script:DLTestEnv.Timeouts.idle
    $previousSession = $OldSession
    $predicate = {
        param($c)
        $session = [string]$c.State.session
        $phase = [string]$c.State.phase
        return ($session -ne '' -and $session -ne $previousSession -and ($phase -eq 'character-select' -or $phase -eq 'hall'))
    }.GetNewClosure()
    $ctx = Wait-DLSolo 'login state' $script:DLTestEnv.Timeouts.login $predicate
    if ($ctx.State.phase -eq 'character-select') {
        Send-DLSoloRaw 'lobby'
        $hallPredicate = { param($c) return $c.State.phase -eq 'hall' }.GetNewClosure()
        $ctx = Wait-DLSolo 'lobby hall' 120 $hallPredicate
    }
    return $ctx
}

function Get-DLSoloDbInfo {
    $paths = Get-DLSoloPaths
    if (-not (Test-Path -LiteralPath $paths.Database -PathType Leaf)) { throw "SQLite DB missing: $($paths.Database)" }
    $inspector = Join-Path $script:DLTestEnv.TestsRoot 'lib\db-inspect.js'
    $json = & node $inspector $paths.Database
    if ($LASTEXITCODE -ne 0) { throw 'node db-inspect.js failed' }
    return ($json | ConvertFrom-Json)
}
