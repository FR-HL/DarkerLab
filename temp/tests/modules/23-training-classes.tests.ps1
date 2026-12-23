# Training camp class selection and ability/spell/music/shapeshift tests.

$classNamesEn = @{ 1 = 'Wizard'; 2 = 'Rogue'; 3 = 'Ranger'; 4 = 'Fighter'; 5 = 'Cleric'; 6 = 'Barbarian'; 7 = 'Bard'; 8 = 'Warlock'; 9 = 'Druid'; 10 = 'Sorcerer' }

Register-DLTest -Id 'training-class-preview-all-10' -Category 'training' -Name 'Preview all 10 playable classes' -Fixture 'training' -Tags @('training','classes') -Body {
    $previews = @()
    for ($i = 1; $i -le 10; $i++) {
        $s = Require-DLTrainingOk "class-preview $i"
        $expected = $classNamesEn[$i]
        $text = Get-DLTrainingStateText $s
        Assert-DLMatch $text ('预览职业：' + [regex]::Escape($expected) + '|Preview.*' + [regex]::Escape($expected)) "preview $i expected $expected got $text"
        Assert-DLNotNullOrWhiteSpace ([string]$s.state.class_index) 'class index missing'
        $previews += "$i=$expected"
    }
    return ($previews -join ', ')
}

Register-DLTest -Id 'training-fighter-skill-and-perk' -Category 'training' -Name 'Fighter skill and perk application' -Fixture 'training' -Tags @('training','classes','abilities') -Body {
    $s = Require-DLTrainingOk 'ability apply skill Id_Skill_Sprint|Id_Skill_SecondWind' 120
    $s = Wait-DLLauncherCondition 'fighter room ready after skill apply' 90 {
        param($r)
        return $r.state.phase -eq 'room_ready' -and $r.state.class_index -eq '4'
    }
    Assert-DLMatch (Get-DLTrainingStateText $s) '槽位与原版职业行一致|已由原版初始化生成|skill' 'skill apply response'
    Assert-DLMatch (Get-DLTrainingModelText $s 'panel-ability-slots.tsv') 'skill\t1\tId_Skill_Sprint' 'Sprint slot missing'
    $s = Require-DLTrainingOk 'ability apply perk Id_Perk_SwordMastery|Id_Perk_DefenseMastery|Id_Perk_VeteranInstinct|Id_Perk_WeaponMastery' 120
    $s = Wait-DLLauncherCondition 'fighter room ready after perk apply' 90 {
        param($r)
        return $r.state.phase -eq 'room_ready' -and $r.state.class_index -eq '4'
    }
    Assert-DLMatch (Get-DLTrainingStateText $s) '槽位与原版职业行一致|已由原版初始化生成|perk' 'perk apply response'
    Assert-DLMatch (Get-DLTrainingModelText $s 'panel-ability-slots.tsv') 'perk\t1\tId_Perk_SwordMastery' 'SwordMastery slot missing'
    return 'fighter skill and perk applied'
}

Register-DLTest -Id 'training-wizard-class-and-spells' -Category 'training' -Name 'Wizard class switch, spell banks and perks' -Fixture 'training' -Tags @('training','classes','spells') -Body {
    $s = Require-DLTrainingOk 'career apply 1' 150
    $s = Wait-DLLauncherCondition 'wizard room ready' 120 {
        param($r)
        return $r.state.phase -eq 'room_ready' -and $r.state.class_index -eq '1' -and $r.state.has_player -eq '1'
    }
    $s = Require-DLTrainingOk 'ability apply skill Id_Skill_Meditation|Id_Skill_SpellMemory1' 120
    $s = Wait-DLLauncherCondition 'wizard ready after spell memory skill' 90 { param($r) $r.state.phase -eq 'room_ready' -and $r.state.class_index -eq '1' }
    $s = Require-DLTrainingOk 'ability apply spell#1 Id_Spell_Light|Id_Spell_Fireball||||' 120
    $s = Wait-DLLauncherCondition 'wizard spell slots ready' 90 { param($r) $r.state.phase -eq 'room_ready' -and $r.state.class_index -eq '1' }
    Assert-DLMatch (Get-DLTrainingStateText $s) '槽位与原版职业行一致|已由原版初始化生成|spell' 'spell apply response'
    Assert-DLMatch (Get-DLTrainingModelText $s 'panel-ability-slots.tsv') "spell#1\t1\tId_Spell_Light" 'wizard spell#1 Light missing'
    $s = Require-DLTrainingOk 'ability apply perk Id_Perk_FocusedMind|Id_Perk_IceShield|Id_Perk_IceMastery|Id_Perk_ReactiveShield' 120
    $s = Wait-DLLauncherCondition 'wizard perk ready' 90 { param($r) $r.state.phase -eq 'room_ready' -and $r.state.class_index -eq '1' }
    $s = Require-DLTrainingOk 'ability apply skill Id_Skill_SpellMemory1|Id_Skill_SpellMemory2' 120
    $s = Wait-DLLauncherCondition 'wizard both memory reload' 90 { param($r) $r.state.phase -eq 'room_ready' -and $r.state.class_index -eq '1' }
    $s = Require-DLTrainingOk 'ability apply spell#1 Id_Spell_Light|Id_Spell_Fireball||||' 120
    $s = Wait-DLLauncherCondition 'wizard multi group1 ready' 90 { param($r) $r.state.phase -eq 'room_ready' -and $r.state.class_index -eq '1' }
    Assert-DLMatch (Get-DLTrainingStateText $s) '槽位与原版职业行一致|已由原版初始化生成|spell' 'multi group1 response'
    $s = Require-DLTrainingOk 'ability apply spell#2 Id_Spell_MagicMissile|Id_Spell_IceBolt||||' 120
    $s = Wait-DLLauncherCondition 'wizard multi group2 ready' 90 { param($r) $r.state.phase -eq 'room_ready' -and $r.state.class_index -eq '1' }
    Assert-DLMatch (Get-DLTrainingStateText $s) '槽位与原版职业行一致|已由原版初始化生成|spell' 'multi group2 response'
    $model = Get-DLTrainingModelText $s 'panel-ability-slots.tsv'
    Assert-DLMatch $model "spell#1\t1\tId_Spell_Light" 'wizard multi spell#1 missing'
    Assert-DLMatch $model "spell#2\t1\tId_Spell_MagicMissile" 'wizard multi spell#2 missing'
    return 'Wizard one-bank and two-bank spell groups applied'
}

Register-DLTest -Id 'training-career-loadout-combined' -Category 'training' -Name 'Combined class, skill, perk and spell apply' -Fixture 'training' -Tags @('training','classes','abilities') -Body {
    $cmd = 'career loadout 1 skill=Id_Skill_Meditation|Id_Skill_SpellMemory1;perk=Id_Perk_FocusedMind|Id_Perk_IceShield|Id_Perk_IceMastery|Id_Perk_ReactiveShield;spell#1=Id_Spell_Light|Id_Spell_Fireball||||'
    $s = Require-DLTrainingOk $cmd 120
    $s = Wait-DLLauncherCondition 'wizard combined loadout ready' 90 {
        param($r)
        return $r.state.phase -eq 'room_ready' -and $r.state.class_index -eq '1' -and $r.state.has_player -eq '1'
    }
    $model = Get-DLTrainingModelText $s 'panel-ability-slots.tsv'
    Assert-DLMatch $model "skill\t1\tId_Skill_Meditation" 'combined skill slot missing'
    Assert-DLMatch $model "perk\t1\tId_Perk_FocusedMind" 'combined perk slot missing'
    Assert-DLMatch $model "spell#1\t1\tId_Spell_Light" 'combined spell slot missing'
    return 'combined class/abilities applied in one reload'
}

Register-DLTest -Id 'training-bard-class-and-music' -Category 'training' -Name 'Bard class switch and music banks' -Fixture 'training' -Tags @('training','classes','music') -Body {
    $s = Require-DLTrainingOk 'career apply 7' 150
    $s = Wait-DLLauncherCondition 'bard room ready' 120 {
        param($r)
        return $r.state.phase -eq 'room_ready' -and $r.state.class_index -eq '7' -and $r.state.has_player -eq '1'
    }
    $s = Require-DLTrainingOk 'ability apply skill Id_Skill_Encore|Id_Skill_MusicMemory1' 120
    $s = Wait-DLLauncherCondition 'bard ready after music memory skill' 90 { param($r) $r.state.phase -eq 'room_ready' -and $r.state.class_index -eq '7' }
    $s = Require-DLTrainingOk 'ability apply music#1 Id_Music_CleansingCadence|Id_Music_BalladOfCourage||||' 120
    $s = Wait-DLLauncherCondition 'bard music slots ready' 90 { param($r) $r.state.phase -eq 'room_ready' -and $r.state.class_index -eq '7' }
    Assert-DLMatch (Get-DLTrainingStateText $s) '槽位与原版职业行一致|已由原版初始化生成|music' 'music apply response'
    $s = Require-DLTrainingOk 'ability apply skill Id_Skill_MusicMemory1|Id_Skill_MusicMemory2' 120
    $s = Wait-DLLauncherCondition 'bard both memory reload' 90 { param($r) $r.state.phase -eq 'room_ready' -and $r.state.class_index -eq '7' }
    $s = Require-DLTrainingOk 'ability apply music#1 Id_Music_CleansingCadence|Id_Music_BalladOfCourage||||' 120
    $s = Wait-DLLauncherCondition 'bard multi group1 ready' 90 { param($r) $r.state.phase -eq 'room_ready' -and $r.state.class_index -eq '7' }
    Assert-DLMatch (Get-DLTrainingStateText $s) '槽位与原版职业行一致|已由原版初始化生成|music' 'music multi group1 response'
    $s = Require-DLTrainingOk 'ability apply music#2 Id_Music_AriaOfAlacrity|Id_Music_Accelerando||||' 120
    $s = Wait-DLLauncherCondition 'bard multi group2 ready' 90 { param($r) $r.state.phase -eq 'room_ready' -and $r.state.class_index -eq '7' }
    Assert-DLMatch (Get-DLTrainingStateText $s) '槽位与原版职业行一致|已由原版初始化生成|music' 'music multi group2 response'
    $model = Get-DLTrainingModelText $s 'panel-ability-slots.tsv'
    Assert-DLMatch $model "music#1\t1\tId_Music_CleansingCadence" 'bard music#1 missing'
    Assert-DLMatch $model "music#2\t1\tId_Music_AriaOfAlacrity" 'bard music#2 missing'
    return 'Bard one-bank and two-bank music groups applied'
}

Register-DLTest -Id 'training-druid-shapeshift-and-skills' -Category 'training' -Name 'Druid shapeshift and skill memory banks' -Fixture 'training' -Tags @('training','classes','shapeshift') -Body {
    $s = Require-DLTrainingOk 'career apply 9' 150
    $s = Wait-DLLauncherCondition 'druid room ready' 120 {
        param($r)
        return $r.state.phase -eq 'room_ready' -and $r.state.class_index -eq '9' -and $r.state.has_player -eq '1'
    }
    $s = Require-DLTrainingOk 'ability apply skill Id_Skill_ShapeShiftMemory1|Id_Skill_SpellMemory1' 120
    $s = Wait-DLLauncherCondition 'druid ready after shapeshift memory skill' 90 { param($r) $r.state.phase -eq 'room_ready' -and $r.state.class_index -eq '9' }
    Assert-DLMatch (Get-DLTrainingStateText $s) '槽位与原版职业行一致|已由原版初始化生成|skill' 'druid skill apply response'
    $s = Require-DLTrainingOk 'ability apply shift Id_ShapeShift_Penguin'
    Assert-DLMatch (Get-DLTrainingStateText $s) '变形形态由原版职业行生成|shapeshift|shift' 'druid shift response'
    Assert-DLMatch (Get-DLTrainingModelText $s 'panel-ability-slots.tsv') 'shift\t' 'druid ability model has no shift rows'
    $s = Require-DLTrainingOk 'ability apply skill Id_Skill_ShapeShiftMemory1|Id_Skill_ShapeShiftMemory2' 120
    $s = Wait-DLLauncherCondition 'druid both memory ready' 90 { param($r) $r.state.phase -eq 'room_ready' -and $r.state.class_index -eq '9' }
    Assert-DLMatch (Get-DLTrainingStateText $s) '槽位与原版职业行一致|已由原版初始化生成|skill' 'druid multi skill response'
    $model = Get-DLTrainingModelText $s 'panel-ability-slots.tsv'
    Assert-DLMatch $model "skill\t1\tId_Skill_ShapeShiftMemory1" 'druid ShapeShiftMemory1 missing'
    Assert-DLMatch $model "skill\t2\tId_Skill_ShapeShiftMemory2" 'druid ShapeShiftMemory2 missing'
    return 'Druid shapeshift + memory banks applied'
}

Register-DLTest -Id 'training-return-to-fighter' -Category 'training' -Name 'Return to Fighter class' -Fixture 'training' -Tags @('training','classes') -Body {
    $s = Require-DLTrainingOk 'career apply 4' 150
    $s = Wait-DLLauncherCondition 'fighter room ready after return' 120 {
        param($r)
        return $r.state.phase -eq 'room_ready' -and $r.state.class_index -eq '4' -and $r.state.has_player -eq '1'
    }
    Assert-DLEqual ([string]$s.state.can_start) '1' 'Fighter cannot start'
    return "Fighter restored; hp=$($s.state.hp)/$($s.state.max_hp)"
}
