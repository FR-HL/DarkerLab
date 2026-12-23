# Solo death settlement, back-without-save, DB totals and cross-restart persistence.

Register-DLTest -Id 'solo-death-settlement-and-return' -Category 'solo' -Name 'Death settles in hall and logs death settlement' -Fixture 'solo' -Tags @('solo','death','lifecycle') -Body {
    $dungeonCtx = Invoke-DLSoloDungeon 'crypt-vault' 'normal' 'Sorcerer\(10\)' 'Ruins_5x5_HR_R_P'
    $deathRun = [string]$dungeonCtx.State.run
    Clear-DLSoloLogs
    Send-DLSoloRaw 'die'
    $deathCtx = Wait-DLSolo 'death settlement' 110 {
        param($c)
        return ($c.State.phase -eq 'hall') -and
            ($c.Solo -match 'DEATH settled id=char-00000001 class=10 run=') -and
            ($c.UE4 -match 'death settlement confirmed') -and
            ($c.UE4 -match 'die handled=true')
    }
    Assert-DLEqual ([string]$deathCtx.State.phase) 'hall' 'phase after death settlement'
    Assert-DLMatch ([string]$deathCtx.Solo) 'DEATH settled id=char-00000001 class=10' 'death settlement log missing'
    Assert-DLMatch ([string]$deathCtx.UE4) 'death settlement confirmed' 'death confirmation missing'
    return "run=$deathRun phase=$($deathCtx.State.phase)"
}

Register-DLTest -Id 'solo-back-without-save' -Category 'solo' -Name 'Leave dungeon with back without saving inventory' -Fixture 'solo' -Tags @('solo','back','lifecycle') -Body {
    $dungeonCtx = Invoke-DLSoloDungeon 'crypt-vault' 'normal' 'Sorcerer\(10\)' 'Ruins_5x5_HR_R_P'
    $backRun = [string]$dungeonCtx.State.run
    Clear-DLSoloLogs
    Send-DLSoloRaw 'back'
    $expectedRun = $backRun
    $backCtx = Wait-DLSolo 'back without save' 90 ({
        param($c)
        return ($c.State.phase -eq 'hall') -and
            ($c.Solo -match 'RETURN notified run=\s*(\r?\n|$)') -and
            ($c.Solo -notmatch ("INVENTORY saved id=char-00000001 run=" + [regex]::Escape($expectedRun)))
    }.GetNewClosure())
    Assert-DLEqual ([string]$backCtx.State.phase) 'hall' 'phase after back'
    Assert-DLNotMatch ([string]$backCtx.Solo) ("INVENTORY saved id=char-00000001 run=" + [regex]::Escape($backRun)) 'back unexpectedly saved inventory'
    return "run=$backRun returned without save"
}

Register-DLTest -Id 'solo-death-back-run-counts' -Category 'solo' -Name 'SQLite records 10 extracts, 1 death, 0 warehouse rows' -Fixture 'solo' -Tags @('solo','sqlite','lifecycle') -Body {
    $db = Get-DLSoloDbInfo
    $extracted = @($db.runs | Where-Object { $_.result -eq 'extracted' }).Count
    $deaths = @($db.runs | Where-Object { $_.result -eq 'death' }).Count
    $warehouseRows = 0
    foreach ($container in @($db.containers)) {
        if ($container.kind -eq 'warehouse') { $warehouseRows += [int]$container.item_rows }
    }
    Assert-DLEqual $extracted 10 'extracted run count'
    Assert-DLEqual $deaths 1 'death run count'
    Assert-DLEqual $warehouseRows 0 'warehouse rows'
    return "extracts=$extracted deaths=$deaths warehouseRows=$warehouseRows"
}

Register-DLTest -Id 'solo-restart-db-persistence' -Category 'solo' -Name 'Restart launcher/game and preserve character progress' -Fixture 'solo' -Tags @('solo','persistence','restart') -Body {
    param($ctx)
    $null = Restart-DLSoloLauncherControl
    $login = Start-DLSoloGameAndWaitHall -OldSession ([string]$ctx.Session)
    $state = $login.State
    Assert-DLEqual ([string]$state.phase) 'hall' 'phase after restart login'
    Assert-DLEqual ([string]$state.character) 'char-00000001' 'character after restart'
    Assert-DLEqual ([string]$state.class) '10' 'class after restart'
    Assert-DLEqual ([string]$state.level) '6' 'level after restart'
    $summary = (Invoke-DLLauncherCall 'solo.summary' @{}).result
    $selected = @($summary.selected)[0]
    Assert-DLEqual ([string]$selected.classId) '10' 'summary class after restart'
    Assert-DLEqual ([string]$selected.level) '6' 'summary level after restart'
    Assert-DLEqual ([string]$selected.experience) '250' 'summary experience after restart'
    $ctx.Session = [string]$state.session
    return "session=$($state.session) class=$($state.class) level=$($state.level) exp=$($selected.experience)"
}
