-- example-skin: declarative skin metadata template (no automatic actions).
local M = {}

function M.init(ctx)
  local system, err = ctx.registerSystem('example-skin:skins', {
    title = '皮肤列表示例',
    description = '登记哥布林皮肤条目；实际换肤由宿主能力或后续版本接口提供。',
    mode = ctx.mode(),
    skins = {
      { id = 'Id_CharacterSkin_Goblin', name = '哥布林皮肤', category = 'CharacterSkin', icon = 'icons/goblin-skin.svg' },
    },
  })
  if not system then error('registerSystem failed: ' .. tostring(err)) end
  ctx.log('registered system example-skin:skins')
end

return M
