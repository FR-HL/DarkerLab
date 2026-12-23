-- example-artifact: declarative artifact/relic record template.
local M = {}

function M.init(ctx)
  local item, err = ctx.registerItem({
    id = 'example-artifact:fulgor',
    name = '雷剑璨光',
    category = 'weapon',
    rarity = 'Artifact',
    icon = 'icons/fulgor-relic.svg',
    description = '命名神器（Artifact）长剑 Fulgor，主手槽位，6 条次要词条。',
    stackable = false,
    baseItemId = 'Id_Item_Longsword_8001',
    gameItemId = 'Id_Item_Longsword_8001',
  })
  if not item then error('registerItem failed: ' .. tostring(err)) end
  local system, sysErr = ctx.registerSystem('example-artifact:relics', {
    title = '神器与遗物示例',
    description = '单条神器记录与一条遗物祭台元数据。',
    mode = ctx.mode(),
    artifacts = {
      {
        itemId = item.id, recordId = 'Id_Item_Longsword_8001', name = '雷剑璨光', displayName = 'Fulgor',
        category = 'weapon', rarity = 'Artifact', slotType = 'Type.Item.Slot.Primary',
        baseItemId = 'Id_Item_Longsword_8001', secondaryCount = 6,
        secondaryPool = 'Id_ItemProperty_Secondary_Twohand_PhysicalWeapon', icon = 'icons/fulgor-relic.svg',
      },
    },
    reliquary = {
      id = 'altar-ruins-5x5', name = '遗物祭台', mapId = 'crypt-vault',
      moduleId = 'Id_DungeonModule_AltarRoomAB_Center',
      unseal = { itemId = 'Id_Item_ArcaneEssence_3001', name = '奥术精华', count = 1, rewardItemId = item.id, rewardCount = 1 },
      runGoldReward = 20,
    },
  })
  if not system then error('registerSystem failed: ' .. tostring(sysErr)) end
  ctx.log('registered item ' .. item.id .. ' + system example-artifact:relics')
end

return M
