# Training camp monsters, boss rooms, spawning and respawn tests.

Register-DLTest -Id 'training-scene-current-direwolf' -Category 'training' -Name 'Spawn DireWolf in current scene' -Fixture 'training' -Tags @('training','monsters') -Body {
    $s = Require-DLTrainingOk 'switch-scene current Id_Monster_DireWolf_Common' 150
    $s = Wait-DLLauncherCondition 'DireWolf ready' 120 {
        param($r)
        return $r.state.phase -eq 'ready' -and $r.state.active_name -eq '恐狼' -and [double]$r.state.monster_hp -gt 0
    }
    Assert-DLEqual ([string]$s.state.selected_monster) 'Id_Monster_DireWolf_Common' 'selected monster'
    Assert-DLEqual ([string]$s.state.can_reset) '1' 'monster reset availability'
    return "active=$($s.state.active_name) hp=$($s.state.monster_hp)/$($s.state.monster_max_hp)"
}

Register-DLTest -Id 'training-reset-position' -Category 'training' -Name 'Reset player/monster positions in current scene' -Fixture 'training' -Tags @('training','monsters','position') -Body {
    $s = Require-DLTrainingOk 'reset-position' 60
    $text = Get-DLTrainingStateText $s
    Assert-DLMatch $text 'Recorded training positions restored|位置已重置' 'reset-position response'
    return "reset-position acknowledged: $($s.state.command_detail)"
}

Register-DLTest -Id 'training-refresh-reset-monster' -Category 'training' -Name 'Reset/refresh current monster' -Fixture 'training' -Tags @('training','monsters') -Body {
    $s = Require-DLTrainingOk 'reset' 150
    $s = Wait-DLLauncherCondition 'DireWolf ready after refresh reset' 120 {
        param($r)
        return $r.state.phase -eq 'ready' -and $r.state.active_name -eq '恐狼'
    }
    return "refresh reset ok active=$($s.state.active_name) hp=$($s.state.monster_hp)"
}

Register-DLTest -Id 'training-clear-and-spawn-switch-scene' -Category 'training' -Name 'Clear and respawn monster in scene' -Fixture 'training' -Tags @('training','monsters') -Body {
    $s = Require-DLTrainingOk 'clear' 90
    $s = Wait-DLLauncherCondition 'monster cleared' 60 { param($r) $r.state.active_name -eq '尚未开始' }
    $s = Require-DLTrainingOk 'switch-scene current Id_Monster_DireWolf_Common' 150
    $s = Wait-DLLauncherCondition 'DireWolf ready after switch-scene' 120 {
        param($r)
        return $r.state.phase -eq 'ready' -and $r.state.active_name -eq '恐狼'
    }
    $s = Require-DLTrainingOk 'clear' 90
    $s = Wait-DLLauncherCondition 'monster cleared before boss room' 60 { param($r) $r.state.active_name -eq '尚未开始' }
    return 'clear and switch-scene current ok'
}

Register-DLTest -Id 'training-boss-room-and-boss-monster' -Category 'training' -Name 'Boss room and Banshee boss spawn' -Fixture 'training' -Tags @('training','monsters','boss') -Body {
    $room = 'Id_DungeonModule_Crypt_DarkRitualRoom_01'
    $s = Require-DLTrainingOk "boss-room $room" 180
    $s = Wait-DLLauncherCondition 'boss room ready' 150 {
        param($r)
        return $r.state.phase -eq 'room_ready' -and $r.state.boss_room -eq 'Id_DungeonModule_Crypt_DarkRitualRoom_01'
    }
    Assert-DLEqual ([string]$s.state.active_name) '尚未开始' 'boss room active monster before spawn'
    $s = Require-DLTrainingOk 'boss-monster Id_Monster_Banshee_Common' 180
    $s = Wait-DLLauncherCondition 'Banshee ready in boss room' 150 {
        param($r)
        return $r.state.phase -eq 'ready' -and $r.state.active_name -eq '报丧女妖' -and [double]$r.state.monster_hp -gt 0
    }
    Assert-DLNotNullOrWhiteSpace ([string]$s.state.boss_room) 'boss-monster did not set boss_room'
    return "boss-room=$room; boss=$($s.state.active_name) boss_room=$($s.state.boss_room) hp=$($s.state.monster_hp)/$($s.state.monster_max_hp)"
}

Register-DLTest -Id 'training-room-command-default' -Category 'training' -Name 'Default room command' -Fixture 'training' -Tags @('training','monsters','room') -Body {
    $s = Require-DLTrainingOk 'room 1' 180
    $s = Wait-DLLauncherCondition 'default room ready' 150 {
        param($r)
        return $r.state.phase -eq 'room_ready' -and $r.state.boss_room -eq 'Id_DungeonModule_Crypt_DarkRitualRoom_01'
    }
    Assert-DLEqual ([string]$s.state.active_name) '尚未开始' 'room active monster before spawn'
    return "default room ready; active=$($s.state.active_name)"
}

Register-DLTest -Id 'training-scene-original-direwolf' -Category 'training' -Name 'Spawn DireWolf in original scene' -Fixture 'training' -Tags @('training','monsters') -Body {
    $s = Require-DLTrainingOk 'switch-scene original Id_Monster_DireWolf_Common' 180
    $s = Wait-DLLauncherCondition 'DireWolf original scene ready' 150 {
        param($r)
        return $r.state.phase -eq 'ready' -and $r.state.active_name -eq '恐狼' -and [double]$r.state.monster_hp -gt 0
    }
    return "original scene active=$($s.state.active_name) hp=$($s.state.monster_hp)/$($s.state.monster_max_hp)"
}

Register-DLTest -Id 'training-respawn' -Category 'training' -Name 'Respawn command returns to initial room' -Fixture 'training' -Tags @('training','monsters','lifecycle') -Body {
    $s = Require-DLTrainingOk 'respawn' 180
    $s = Wait-DLLauncherCondition 'respawn room ready' 150 {
        param($r)
        return $r.state.has_player -eq '1' -and $r.state.phase -eq 'room_ready' -and $r.state.class_index -eq '4'
    }
    return "respawn ok; phase=$($s.state.phase) hp=$($s.state.hp)/$($s.state.max_hp)"
}
