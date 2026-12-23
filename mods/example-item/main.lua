-- example-item: declarative item template (one weapon record, no runtime loop).
local M = {}

function M.init(ctx)
  local item, err = ctx.registerItem({
    id = 'example-item:oathbreaker-longsword',
    name = '断誓圣剑',
    category = 'weapon',
    rarity = 'Artifact',
    icon = 'icons/oathbreaker-longsword.svg',
    runtimeIcon = 'icons/oathbreaker-longsword.png',
    description = '断誓圣剑模板：主手长剑，别名 Id_Item_CA001XXXXXX_8001。',
    stackable = false,
    baseItemId = 'Id_Item_Longsword_7001',
    gameItemId = 'Id_Item_CA001XXXXXX_8001',
  })
  if not item then error('registerItem failed: ' .. tostring(err)) end
  ctx.log('registered item ' .. item.id)
end

return M
