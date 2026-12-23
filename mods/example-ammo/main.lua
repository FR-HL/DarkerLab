-- example-ammo: declarative ammo/throwable/consumable metadata template.
local M = {}

function M.init(ctx)
  local item, err = ctx.registerItem({
    id = 'example-ammo:explosive-bottle',
    name = '爆炸瓶（示例）',
    category = 'throwable',
    rarity = 'Common',
    icon = 'icons/explosive-bottle.svg',
    runtimeIcon = 'icons/explosive-bottle.png',
    description = '爆炸瓶别名模板；占格、堆叠与效果仅作元数据示例。',
    stackable = true, maxStack = 3, width = 1, height = 2,
    baseItemId = 'Id_Item_ExplosiveBottle_1001',
    gameItemId = 'Id_Item_ExplosiveBottle_1001',
  })
  if not item then error('registerItem failed: ' .. tostring(err)) end
  local system, sysErr = ctx.registerSystem('example-ammo:ammo', {
    title = '弹药与投掷物示例',
    description = '弹药/投掷物/消耗品三类元数据模板。',
    mode = ctx.mode(),
    ammo = { { baseItemId = 'Id_Item_Arrow_2001', name = '箭矢', rarity = 'Common', stack = 20 } },
    throwables = { { itemId = item.id, baseItemId = 'Id_Item_ExplosiveBottle_1001', name = '爆炸瓶', rarity = 'Common' } },
    consumables = { { baseItemId = 'Id_Item_HealingPotion_1001', name = '治疗药水', rarity = 'Common', stack = 3 } },
  })
  if not system then error('registerSystem failed: ' .. tostring(sysErr)) end
  ctx.log('registered item ' .. item.id .. ' + system example-ammo:ammo')
end

return M
