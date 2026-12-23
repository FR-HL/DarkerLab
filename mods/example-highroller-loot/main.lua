-- example-highroller-loot: declarative high-roller loot metadata template.
local M = {}

function M.init(ctx)
  local item, err = ctx.registerItem({
    id = 'example-highroller-loot:gilded-hart',
    name = '鎏金鹿首',
    category = 'treasure',
    rarity = 'Legend',
    icon = 'icons/gilded-hart.svg',
    description = '豪客掉落遗物模板。',
    stackable = false,
    baseItemId = 'Id_Item_GildedHart',
    gameItemId = 'Id_Item_GildedHart',
  })
  if not item then error('registerItem failed: ' .. tostring(err)) end
  local system, sysErr = ctx.registerSystem('example-highroller-loot:highroller', {
    title = '豪客掉落示例',
    description = '入场徽章、掉落遗物与地图难度元数据。',
    mode = ctx.mode(),
    icon = 'icons/gilded-hart.svg',
    entryToken = { itemId = 'Id_Item_GoldenSkulltoken', name = '金骷髅徽章', rarity = 'Unique' },
    relics = { { itemId = item.id, name = '鎏金鹿首', rarity = 'Legend' } },
    dungeons = {
      { mapId = 'crypt-vault', name = '遗忘城堡', id = 'Id_Dungeon_RandomRuins_HR_Solo' },
      { mapId = 'goblin-pit', name = '哥布林洞穴', id = 'Id_Dungeon_RandomGoblinCave_HR_Solo' },
      { mapId = 'ice-bridge', name = '冰雪洞穴', id = 'Id_Dungeon_RandomIceCavern_HR_Solo' },
      { mapId = 'ship-graveyard', name = '沉船墓地', id = 'Id_Dungeon_RandomShipGraveyard_HR_Solo' },
    },
  })
  if not system then error('registerSystem failed: ' .. tostring(sysErr)) end
  ctx.log('registered item ' .. item.id .. ' + system example-highroller-loot:highroller')
end

return M
