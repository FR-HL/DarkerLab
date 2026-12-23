# Training camp basic controls: speed, toggles, recover/attack and character reset.

Register-DLTest -Id 'training-speed-valid' -Category 'training' -Name 'Player/monster speed commands' -Fixture 'training' -Tags @('training','speed') -Body {
    $s = Require-DLTrainingOk 'speed player 1.2'
    Assert-DLEqual ([string]$s.state.player_speed) '1.2' 'player speed'
    $s = Require-DLTrainingOk 'speed monster 0.8'
    Assert-DLEqual ([string]$s.state.monster_speed) '0.8' 'monster speed'
    $s = Require-DLTrainingOk 'speed both 1.5 0.5'
    Assert-DLTrue ($s.state.player_speed -eq '1.5' -and $s.state.monster_speed -eq '0.5') "both speed=$($s.state.player_speed)/$($s.state.monster_speed)"
    return 'player=1.2 monster=0.8 then both=1.5/0.5'
}

Register-DLTest -Id 'training-speed-invalid-and-query' -Category 'training' -Name 'Invalid speed rejected and query returns current values' -Fixture 'training' -Tags @('training','speed','errors') -Body {
    $errorText = Require-DLTrainingError 'speed player 0'
    Assert-DLMatch $errorText 'positive|正数|speed' "unexpected error: $errorText"
    $s = Require-DLTrainingOk 'speed'
    Assert-DLTrue ($s.state.player_speed -eq '1.5' -and $s.state.monster_speed -eq '0.5') 'invalid speed changed state'
    $s = Require-DLTrainingOk 'speed both 1.0 1.0'
    Assert-DLMatch (Get-DLTrainingStateText $s) '速度已设置|Speed' 'speed restore response missing'
    return "invalid rejected: $errorText"
}

$toggleCases = @(
    @{ id = 'training-toggle-guard'; name = 'Guard off/on'; off = 'guard off'; on = 'guard on'; field = 'guard'; offValue = '0'; onValue = '1' },
    @{ id = 'training-toggle-autoheal'; name = 'Auto-heal off/on'; off = 'autoheal off'; on = 'autoheal on'; field = 'auto_heal'; offValue = '0'; onValue = '1' },
    @{ id = 'training-toggle-autorecover'; name = 'Auto-recover on/off'; off = 'autorecover on'; on = 'autorecover off'; field = 'auto_recover'; offValue = '1'; onValue = '0' },
    @{ id = 'training-toggle-repeat'; name = 'Repeat training off/on'; off = 'repeat off'; on = 'repeat on'; field = 'repeat_training'; offValue = '0'; onValue = '1' },
    @{ id = 'training-toggle-infinite'; name = 'Infinite stackables on/off'; off = 'infinite on'; on = 'infinite off'; field = 'infinite_stackables'; offValue = '1'; onValue = '0' },
    @{ id = 'training-toggle-monster-healthbar'; name = 'Monster healthbar off/on'; off = 'monster-healthbar off'; on = 'monster-healthbar on'; field = 'monster_healthbar'; offValue = '0'; onValue = '1' }
)
foreach ($case in $toggleCases) {
    $c = $case
    Register-DLTest -Id $c.id -Category 'training' -Name $c.name -Fixture 'training' -Tags @('training','toggle') -Body ({
        $s = Require-DLTrainingOk $c.off
        Assert-DLEqual ([string]$s.state.($c.field)) $c.offValue "$($c.off) field $($c.field)"
        $s = Require-DLTrainingOk $c.on
        Assert-DLEqual ([string]$s.state.($c.field)) $c.onValue "$($c.on) field $($c.field)"
        return "$($c.field): $($c.offValue) -> $($c.onValue)"
    }.GetNewClosure())
}

Register-DLTest -Id 'training-recover-attack-and-reset-character' -Category 'training' -Name 'Recover attack and reset character commands' -Fixture 'training' -Tags @('training','controls') -Body {
    $s = Require-DLTrainingOk 'recover-attack'
    $recover = Get-DLTrainingStateText $s
    $s = Require-DLTrainingOk 'reset-character'
    Assert-DLMatch (Get-DLTrainingStateText $s) 'Character state reset|角色' 'reset-character response missing'
    return "recover=${recover}; reset=$($s.state.raw_action)"
}
