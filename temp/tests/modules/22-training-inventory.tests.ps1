# Training camp item, equipment and loadout preset tests.

Register-DLTest -Id 'training-item-add-and-stack' -Category 'training' -Name 'Add item and stack item in training bag' -Fixture 'training' -Tags @('training','inventory','items') -Body {
    $s = Require-DLTrainingOk 'item Id_Item_Ale_2001'
    Assert-DLMatch (Get-DLTrainingStateText $s) 'Added to original bag|已添加' 'item response missing'
    $s = Require-DLTrainingOk 'item Id_Item_Ale_2001'
    Assert-DLMatch (Get-DLTrainingStateText $s) 'Added to original bag|已添加' 'stack item response missing'
    return 'item added twice'
}

Register-DLTest -Id 'training-equip-slot-with-affixes-and-clear' -Category 'training' -Name 'Equip slot item with affixes and unequip' -Fixture 'training' -Tags @('training','inventory','equipment') -Body {
    $s = Require-DLTrainingOk 'equip-slot 2 Id_Item_LeatherCap_4001 Effect_Strength=2|Effect_Vigor=1'
    Assert-DLMatch (Get-DLTrainingStateText $s) 'Equipped original item: Id_Item_LeatherCap_4001|已装备' 'equip response missing'
    $s = Require-DLTrainingOk 'equip-slot 2 clear Id_Item_LeatherCap_4001'
    Assert-DLMatch (Get-DLTrainingStateText $s) '已卸回背包|returned' 'unequip response missing'
    return 'equip-slot with affixes and clear ok'
}

Register-DLTest -Id 'training-loadout-save-clear-load-apply' -Category 'training' -Name 'Save, clear, load and apply loadout preset' -Fixture 'training' -Tags @('training','inventory','loadouts') -Body {
    $s = Require-DLTrainingOk 'save-loadout DemoLoadout'
    Assert-DLMatch (Get-DLTrainingStateText $s) 'Saved .*preset "DemoLoadout"|已保存' 'save-loadout response missing'
    Assert-DLMatch ([string]$s.state.presets) '(^|\|)DemoLoadout(\||$)' 'preset list missing DemoLoadout'
    $s = Require-DLTrainingOk 'inventory-clear'
    Assert-DLMatch (Get-DLTrainingStateText $s) 'Initial inventory cleared|已清除初始背包' 'inventory-clear response missing'
    $s = Require-DLTrainingOk 'load-loadout DemoLoadout'
    Assert-DLMatch (Get-DLTrainingStateText $s) 'restored to bag|已载入' 'load-loadout response missing'
    $s = Require-DLTrainingOk 'apply-loadout DemoLoadout'
    Assert-DLMatch (Get-DLTrainingStateText $s) 'equipped to slots|已应用' 'apply-loadout response missing'
    return "save/clear/load/apply; loadoutCount=$($s.state.loadoutCount)"
}
