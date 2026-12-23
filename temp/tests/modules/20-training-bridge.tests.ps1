# Training camp fixture, bridge readiness and startup command tests.

Register-DLFixture -Name 'training' -Setup {
    Backup-DLDataRoot | Out-Null
    Remove-Item Env:DARKERLAB_SOLO_LAUNCH -ErrorAction SilentlyContinue
    Start-DLLauncherControl -ShowTraining | Out-Null
    Initialize-DLLauncherForTraining
    $userDir = Join-Path (Get-DLDataRoot) 'user'
    New-Item -ItemType Directory -Force -Path $userDir | Out-Null
    Write-DLAtomicText (Join-Path $userDir 'selected-class.txt') '4'
    $loadouts = Join-Path $userDir 'loadouts.lua'
    if (Test-Path -LiteralPath $loadouts) { Remove-Item -LiteralPath $loadouts -Force }
    $null = Invoke-DLLauncherCall 'launcher.install' @{}
    $installSnapshot = Wait-DLLauncherIdle -TimeoutSeconds 300
    $null = Invoke-DLLauncherCall 'launcher.check' @{}
    $checkSnapshot = Wait-DLLauncherIdle -TimeoutSeconds 180
    $null = Invoke-DLLauncherCall 'launcher.start' @{}
    $null = Wait-DLLauncherIdle -TimeoutSeconds 300
    $ready = Wait-DLLauncherCondition 'training bridge and initial room' 180 {
        param($r)
        return $r.running -eq $true -and $r.connected -eq $true -and
            $r.state.has_player -eq '1' -and $r.state.phase -eq 'room_ready'
    }
    return @{
        Install = $installSnapshot
        Check = $checkSnapshot
        Ready = $ready
    }
} -Teardown {
    try { Stop-DLLauncherControl -StopGame } finally { Restore-DLDataRoot }
}

Register-DLTest -Id 'training-install-check-start' -Category 'training' -Name 'Training install/check/start and bridge ready' -Fixture 'training' -Tags @('training','launcher') -Body {
    param($ctx)
    Assert-DLTrue ($ctx.Install.flow.ready -eq $true) ("install check flow not ready: " + ($ctx.Install.flow | ConvertTo-Json -Compress))
    $ready = $ctx.Ready
    Assert-DLTrue ($ready.running -eq $true) 'training game not running'
    Assert-DLTrue ($ready.connected -eq $true) 'training bridge not connected'
    Assert-DLTrue ($ready.state.has_player -eq '1') 'no training player pawn'
    Assert-DLEqual ([string]$ready.state.phase) 'room_ready' 'initial training phase'
    Assert-DLEqual ([string]$ready.state.class_index) '4' 'initial class index'
    Assert-DLEqual ([string]$ready.state.gameinfo) '1' 'GameInfo fallback flag'
    Assert-DLEqual ([string]$ready.state.can_start) '1' 'can_start'
    return "class=$($ready.state.class_name) hp=$($ready.state.hp)/$($ready.state.max_hp) phase=$($ready.state.phase)"
}

Register-DLTest -Id 'training-built-in-loadouts' -Category 'training' -Name 'Training built-in loadouts available through launcher' -Fixture 'training' -Tags @('training','loadouts') -Body {
    $builtin = Invoke-DLLauncherCall 'app.builtInLoadouts' @{}
    Assert-DLCount @($builtin.result) 10 'built-in loadouts'
    return "count=$(@($builtin.result).Count)"
}

Register-DLTest -Id 'training-bridge-configuration-and-game-info' -Category 'training' -Name 'Training bridge state and GameInfo fallback' -Fixture 'training' -Tags @('training','bridge') -Body {
    $snapshot = Wait-DLLauncherIdle -TimeoutSeconds 30
    Assert-DLTrue ($snapshot.connected -eq $true) 'bridge disconnected unexpectedly'
    Assert-DLTrue ($snapshot.state.gameinfo -eq '1') 'GameInfo fallback not installed'
    Assert-DLTrue ($snapshot.state.can_start -eq '1') 'training cannot start'
    return "phase=$($snapshot.state.phase) gameinfo=$($snapshot.state.gameinfo) class=$($snapshot.state.class_name)"
}
