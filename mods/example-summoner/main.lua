-- example-summoner: declarative summoner class metadata template.
local M = {}

function M.init(ctx)
  local item, err = ctx.registerItem({
    id = 'example-summoner:summoners-pact',
    name = '召唤师契约',
    category = 'utility',
    rarity = 'Unique',
    icon = 'icons/summoners-pact.svg',
    description = '召唤师职业扩展契约模板。',
    stackable = false,
    baseItemId = 'Id_Item_EmberGem',
    gameItemId = 'Id_Item_EmberGem',
  })
  if not item then error('registerItem failed: ' .. tostring(err)) end
  local system, sysErr = ctx.registerSystem('example-summoner:summoner', {
    title = '召唤师示例',
    description = '召唤师职业与契约召唤物元数据。',
    mode = ctx.mode(),
    icon = 'icons/summoners-pact.svg',
    class = { id = 'Id_PlayerCharacter_Summoner', name = '召唤师' },
    pactItemId = item.id,
    summons = {
      { id = 'Id_Monster_DemonLord_Summoned', name = '恶魔领主' },
      { id = 'Id_Monster_Hydra_Summoned', name = '九头蛇' },
      { id = 'Id_Monster_EarthElemental_Summoned', name = '土元素' },
      { id = 'Id_Monster_Treant_Summoned', name = '被召唤的树人' },
    },
  })
  if not system then error('registerSystem failed: ' .. tostring(sysErr)) end
  ctx.log('registered item ' .. item.id .. ' + system example-summoner:summoner')
end

return M
