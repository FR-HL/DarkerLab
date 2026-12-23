# Solo 10-class x map/difficulty entry and extraction matrix.

$soloClassNames = @{ 1 = 'Wizard'; 2 = 'Rogue'; 3 = 'Ranger'; 4 = 'Fighter'; 5 = 'Cleric'; 6 = 'Barbarian'; 7 = 'Bard'; 8 = 'Warlock'; 9 = 'Druid'; 10 = 'Sorcerer' }
$soloMatrix = @(
    @{ Class = 1; Map = 'crypt-vault'; Diff = 'normal'; Path = 'Ruins_5x5_HR_R_P'; Xp = 0; Structured = $false },
    @{ Class = 2; Map = 'crypt-vault'; Diff = 'highroller'; Path = 'Ruins_5x5_HR_R_P'; Xp = 0; Structured = $false },
    @{ Class = 3; Map = 'goblin-pit'; Diff = 'normal'; Path = 'GoblinCave_5x5_HR_R_P'; Xp = 0; Structured = $true },
    @{ Class = 4; Map = 'goblin-pit'; Diff = 'highroller'; Path = 'GoblinCave_5x5_HR_R_P'; Xp = 0; Structured = $false },
    @{ Class = 5; Map = 'ice-bridge'; Diff = 'normal'; Path = 'IceCavern_5x5_HR_R_P'; Xp = 0; Structured = $false },
    @{ Class = 6; Map = 'ice-bridge'; Diff = 'highroller'; Path = 'IceCavern_5x5_HR_R_P'; Xp = 0; Structured = $false },
    @{ Class = 7; Map = 'ship-graveyard'; Diff = 'normal'; Path = 'ShipGraveyard_7x7_01_HR_P'; Xp = 0; Structured = $false },
    @{ Class = 8; Map = 'ship-graveyard'; Diff = 'highroller'; Path = 'ShipGraveyard_7x7_01_HR_P'; Xp = 0; Structured = $false },
    @{ Class = 9; Map = 'crypt-vault'; Diff = 'normal'; Path = 'Ruins_5x5_HR_R_P'; Xp = 250; Structured = $false },
    @{ Class = 10; Map = 'crypt-vault'; Diff = 'highroller'; Path = 'Ruins_5x5_HR_R_P'; Xp = 0; Structured = $false }
)

$dungeonTimeoutSeconds = [int]$script:DLTestEnv.Timeouts.dungeon
foreach ($entry in $soloMatrix) {
    $case = $entry
    $classNames = $soloClassNames
    $dungeonTimeout = $dungeonTimeoutSeconds
    $testId = "solo-class-{0:d2}-{1}-{2}-{3}" -f [int]$case.Class, $classNames[[int]$case.Class].ToLowerInvariant(), $case.Map, $case.Diff
    $testName = "Enter {0} ({1}) in {2}/{3}, verify GAS and extract" -f $classNames[[int]$case.Class], $case.Class, $case.Map, $case.Diff
    Register-DLTest -Id $testId -Category 'solo' -Name $testName -Fixture 'solo' -Tags @('solo','class-matrix') -Body ({
        $cid = [int]$case.Class
        $cname = $classNames[$cid]
        $active = Read-DLKeyValues (Get-DLSoloPaths).ActiveCharacter
        if ([string]$active['class'] -ne [string]$cid) { Send-DLSoloTrainingReturn $cid }
        Assert-DLEqual ([string](Get-DLSoloState).class) ([string]$cid) "class $cid not active"
        if ($case.Structured) {
            Clear-DLSoloLogs
            $session = [string](Get-DLSoloState).session
            $sequence = "qa-enter-$cid"
            Send-DLSoloStructured @(
                "session=$session",
                "seq=$sequence",
                "action=enter",
                "class=$cid",
                "map=$($case.Map)",
                "difficulty=$($case.Diff)",
                "mode=exploration"
            )
            $expectedSeq = $sequence
            $expectedPath = [string]$case.Path
            $expectedClassPattern = "$cname\($cid\)"
            $predicate = {
                param($c)
                return ($c.State.seq -eq $expectedSeq) -and ($c.State.ok -eq '1') -and
                    ($c.State.phase -eq 'dungeon') -and ($c.State.world -like "*$expectedPath*") -and
                    ($c.UE4 -match "dungeon ready GAS=true class=$expectedClassPattern") -and ($c.State.run -ne '')
            }.GetNewClosure()
            $dungeonCtx = Wait-DLSolo "structured enter class $cid" $dungeonTimeout $predicate
        } else {
            $dungeonCtx = Invoke-DLSoloDungeon $case.Map $case.Diff "$cname\($cid\)" $case.Path
        }
        $runId = [string]$dungeonCtx.State.run
        Assert-DLTrue ($dungeonCtx.State.phase -eq 'dungeon') "phase=$($dungeonCtx.State.phase)"
        Assert-DLMatch ([string]$dungeonCtx.State.world) ([regex]::Escape($case.Path)) 'world path mismatch'
        Assert-DLMatch ([string]$dungeonCtx.Status.pawn) 'BP_PlayerCharacterDungeon_C' 'no dungeon pawn'
        Assert-DLMatch ([string]$dungeonCtx.UE4) ("dungeon ready GAS=true class=" + [regex]::Escape("$cname($cid)")) 'GAS ready log mismatch'
        $extractCtx = Invoke-DLSoloExtract $runId ([int]$case.Xp)
        Assert-DLEqual ([string]$extractCtx.State.phase) 'hall' 'hall after extract'
        Assert-DLMatch ([string]$extractCtx.Solo) ("INVENTORY saved id=char-00000001 run=" + [regex]::Escape($runId)) 'inventory save log missing'
        Assert-DLMatch ([string]$extractCtx.Solo) ("RETURN notified run=" + [regex]::Escape($runId)) 'return notified missing'
        return "run=$runId world=$($dungeonCtx.State.world) pawn=$($dungeonCtx.Status.pawn) xp=$($case.Xp)"
    }.GetNewClosure())
}

Register-DLTest -Id 'solo-xp-level-progression' -Category 'solo' -Name 'XP 250 levels character to 6 and persists in active-character' -Fixture 'solo' -Tags @('solo','progression') -Body {
    $active = Read-DLKeyValues (Get-DLSoloPaths).ActiveCharacter
    Assert-DLEqual ([string]$active['level']) '6' 'active-character level'
    Assert-DLEqual ([string]$active['exp']) '250' 'active-character experience'
    return "level=$($active['level']) exp=$($active['exp'])"
}

Register-DLTest -Id 'solo-matrix-db-records' -Category 'solo' -Name 'SQLite records 10 extracted runs and inventory rows' -Fixture 'solo' -Tags @('solo','sqlite','persistence') -Body {
    $db = Get-DLSoloDbInfo
    $characters = @($db.characters)
    $runs = @($db.runs | Where-Object { $_.result -eq 'extracted' })
    $inventoryItems = @($db.items | Where-Object { $_.container_kind -eq 'inventory' })
    Assert-DLCount $characters 1 'characters'
    Assert-DLEqual ([string]$characters[0].class_id) '10' 'character class id'
    Assert-DLEqual $runs.Count 10 'extracted runs'
    Assert-DLTrue ($inventoryItems.Count -ge 1) 'no inventory rows recorded'
    return "extracts=$($runs.Count) inventoryRows=$($inventoryItems.Count) charClass=$($characters[0].class_id)"
}
