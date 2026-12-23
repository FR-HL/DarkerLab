-- example-cooking: declarative recipe template (one dish + one recipe metadata).
local M = {}

function M.init(ctx)
  local item, err = ctx.registerItem({
    id = 'example-cooking:lucky-pancake',
    name = '幸运煎饼',
    category = 'dish',
    rarity = 'Common',
    icon = 'icons/lucky-pancake.svg',
    runtimeIcon = 'icons/lucky-pancake.png',
    description = '幸运 +35；料理别名模板。',
    stackable = true, maxStack = 3, width = 1, height = 1,
    baseItemId = 'Id_Item_Ale_2001',
    gameItemId = 'Id_Item_Fod_3101',
  })
  if not item then error('registerItem failed: ' .. tostring(err)) end
  local system, sysErr = ctx.registerSystem('example-cooking:cooking', {
    title = '烹饪示例',
    description = '单菜配方元数据模板。',
    mode = ctx.mode(),
    recipes = {
      {
        id = '74401', station = 'Cookhouse', stationId = 'Id_StockCraft_Cookhouse_01',
        outputItemId = item.id, outputCount = 1, rarity = 'Common',
        ingredients = {
          { itemId = 'Id_Item_FlourBag', name = '面粉', count = 2 },
          { itemId = 'Id_Item_RedApple', name = '红苹果', count = 1 },
          { itemId = 'Id_Item_HenEgg01', name = '鸡蛋', count = 1 },
        },
      },
    },
  })
  if not system then error('registerSystem failed: ' .. tostring(sysErr)) end
  ctx.log('registered item ' .. item.id .. ' + system example-cooking:cooking')
end

return M
