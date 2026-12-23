-- example-fishing: declarative fishing template (one fish, rod, bait metadata).
local M = {}

function M.init(ctx)
  local item, err = ctx.registerItem({
    id = 'example-fishing:salt-herring',
    name = '银鳞鲱鱼',
    category = 'fish',
    rarity = 'Uncommon',
    icon = 'icons/salt-herring.svg',
    runtimeIcon = 'icons/salt-herring.png',
    description = '钓鱼示例鱼类记录 SaltFish：1×1 占格，堆叠上限 10。',
    stackable = true, maxStack = 10, width = 1, height = 1,
    baseItemId = 'Id_Item_SaltFish',
    gameItemId = 'Id_Item_SaltFish',
  })
  if not item then error('registerItem failed: ' .. tostring(err)) end
  local system, sysErr = ctx.registerSystem('example-fishing:fishing', {
    title = '钓鱼示例',
    description = '单鱼/钓竿/鱼饵元数据；不包含自动计时或库存操作。',
    mode = ctx.mode(),
    fish = { { itemId = item.id, name = '银鳞鲱鱼', rarity = 'Uncommon', stack = 10 } },
    rod = { baseItemId = 'Id_Item_FishRod_2001', name = '木制钓竿', rarity = 'Common' },
    bait = { baseItemId = 'Id_Item_FishBait', name = '普通鱼饵', rarity = 'Common', stack = 20 },
  })
  if not system then error('registerSystem failed: ' .. tostring(sysErr)) end
  ctx.log('registered item ' .. item.id .. ' + system example-fishing:fishing')
end

return M
