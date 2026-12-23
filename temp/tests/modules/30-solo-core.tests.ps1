# Solo mode fixture and core hall/map-selection tests.

Register-DLFixture -Name 'solo' -Setup {
    Backup-DLDataRoot | Out-Null
    $env:DARKERLAB_SOLO_LAUNCH = '1'
    $env:DARKERLAB_SOLO_RES_X = [string]$script:DLTestEnv.Resolutions.width
    $env:DARKERLAB_SOLO_RES_Y = [string]$script:DLTestEnv.Resolutions.height
    Start-DLLauncherControl | Out-Null
    Initialize-DLLauncherForSolo
    $null = Invoke-DLLauncherCall 'launcher.check' @{}
    $checked = Wait-DLLauncherIdle -TimeoutSeconds 240
    if ($checked.config.soloMode -ne $true) {
        $null = Invoke-DLLauncherCall 'config.save' @{ values = @{ soloMode = $true; SourcePath = $script:DLTestEnv.SourceGame; TargetPath = $script:DLTestEnv.TargetGame } }
        $checked = Wait-DLLauncherIdle -TimeoutSeconds 120
    }
    $ctx = @{
        Check = $checked
        Initial = $null
        Session = ''
        Mods = $null
    }
    $login = Start-DLSoloGameAndWaitHall -OldSession ''
    $state = Get-DLSoloState
    $ctx.Initial = $state
    $ctx.Session = [string]$state.session
    return $ctx
} -Teardown {
    try {
        try { Stop-DLLauncherControl -StopGame } catch { }
    } finally {
        Remove-Item Env:DARKERLAB_SOLO_LAUNCH -ErrorAction SilentlyContinue
        Remove-Item Env:DARKERLAB_SOLO_RES_X -ErrorAction SilentlyContinue
        Remove-Item Env:DARKERLAB_SOLO_RES_Y -ErrorAction SilentlyContinue
        Restore-DLDataRoot
    }
}

Register-DLTest -Id 'solo-clean-init-and-check' -Category 'solo' -Name 'Clean data root initializes and passes solo check' -Fixture 'solo' -Tags @('solo','launcher','init') -Body {
    param($ctx)
    $check = $ctx.Check
    Assert-DLTrue ($check.flow.ready -eq $true) ("solo launcher check not ready: " + ($check.flow | ConvertTo-Json -Compress))
    Assert-DLTrue ($check.config.soloMode -eq $true) 'soloMode is not enabled'
    $expectedTarget = [IO.Path]::GetFullPath([string]$script:DLTestEnv.TargetGame)
    $actualTarget = [IO.Path]::GetFullPath([string]$check.config.TargetPath)
    Assert-DLEqual $actualTarget $expectedTarget 'target path'
    $withCatalog = Get-DLLauncherSnapshot -Include @('catalog')
    Assert-DLEqual ([string]$withCatalog.catalog.build) ([string]$script:DLTestEnv.GameVersion) 'catalog build'
    return "flow.ready=True soloMode=True target=$($check.config.TargetPath) catalog=$($withCatalog.catalog.build)"
}

Register-DLTest -Id 'solo-first-login-hall-default-character' -Category 'solo' -Name 'First login enters hall with default Fighter character' -Fixture 'solo' -Tags @('solo','login','character') -Body {
    param($ctx)
    $state = $ctx.Initial
    Assert-DLEqual ([string]$state.phase) 'hall' 'initial phase'
    Assert-DLEqual ([string]$state.character) 'char-00000001' 'initial character'
    Assert-DLEqual ([string]$state.class) '4' 'initial class'
    Assert-DLEqual ([string]$state.level) '1' 'initial level'
    Assert-DLMatch ([string]$state.world) 'Lobby_P' 'initial world'
    return "character=$($state.character) class=$($state.class) level=$($state.level) session=$($state.session)"
}

Register-DLTest -Id 'solo-summary-selected-character' -Category 'solo' -Name 'Solo summary returns selected character and defaults' -Fixture 'solo' -Tags @('solo','api','character') -Body {
    $summary = (Invoke-DLLauncherCall 'solo.summary' @{}).result
    $selected = @($summary.selected)[0]
    Assert-DLTrue ($summary.ok -eq $true) 'solo.summary not ok'
    Assert-DLEqual ([string]$selected.characterId) 'char-00000001' 'summary character id'
    Assert-DLEqual ([string]$selected.classId) '4' 'summary class id'
    Assert-DLEqual ([string]$selected.level) '1' 'summary level'
    Assert-DLEqual ([string]$summary.mapId) 'crypt-vault' 'summary map'
    Assert-DLEqual ([string]$summary.difficulty) 'normal' 'summary difficulty'
    return ("selected=" + ($selected | ConvertTo-Json -Compress) + " map=$($summary.mapId)/$($summary.difficulty)")
}

Register-DLTest -Id 'solo-invalid-map-rejected' -Category 'solo' -Name 'Invalid map command rejected without phase change' -Fixture 'solo' -Tags @('solo','map','errors') -Body {
    Clear-DLSoloLogs
    Send-DLSoloRaw 'setmap not-a-real-map normal'
    $ctx = Wait-DLSolo 'invalid map error logged' 20 {
        param($c)
        return $c.UE4 -match 'command failed \(setmap not-a-real-map normal\)'
    }
    $state = Get-DLSoloState
    Assert-DLEqual ([string]$state.phase) 'hall' 'phase after invalid map'
    return 'logged without phase change'
}

Register-DLTest -Id 'solo-setcrypt-command' -Category 'solo' -Name 'setcrypt legacy command selects crypt-vault' -Fixture 'solo' -Tags @('solo','map','command') -Body {
    Clear-DLSoloLogs
    Send-DLSoloRaw 'setcrypt'
    $null = Wait-DLSolo 'setcrypt command' 20 {
        param($c)
        return ($c.UE4 -match 'selected map crypt-vault') -and ($c.State.map -eq 'crypt-vault')
    }
    Assert-DLEqual ([string](Get-DLSoloState).map) 'crypt-vault' 'map after setcrypt'
    return 'map=crypt-vault'
}

Register-DLTest -Id 'solo-status-command' -Category 'solo' -Name 'status command logs current hall state' -Fixture 'solo' -Tags @('solo','command','status') -Body {
    Clear-DLSoloLogs
    Send-DLSoloRaw 'status'
    $null = Wait-DLSolo 'status command' 20 {
        param($c)
        return $c.UE4 -match 'status phase=hall'
    }
    return 'status logged phase=hall'
}

Register-DLTest -Id 'solo-charselect-and-lobby-roundtrip' -Category 'solo' -Name 'Character-select and back-to-lobby roundtrip' -Fixture 'solo' -Tags @('solo','screen') -Body {
    Clear-DLSoloLogs
    Send-DLSoloRaw 'charselect'
    $null = Wait-DLSolo 'character-select screen' 90 { param($c) return $c.State.phase -eq 'character-select' }
    Send-DLSoloRaw 'lobby'
    $null = Wait-DLSolo 'return from character-select to hall' 90 { param($c) return $c.State.phase -eq 'hall' }
    Assert-DLEqual ([string](Get-DLSoloState).phase) 'hall' 'phase after lobby return'
    return 'character-select -> lobby round-trip ok'
}
