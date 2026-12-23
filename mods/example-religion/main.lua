-- example-religion: declarative religion/altar metadata template.
local M = {}

function M.init(ctx)
  local item, err = ctx.registerItem({
    id = 'example-religion:dawn-talisman',
    name = '晨曦护符',
    category = 'relic',
    rarity = 'Rare',
    icon = 'icons/dawn-talisman.svg',
    description = '宗教兑换奖励模板。',
    stackable = false,
    baseItemId = 'Id_Item_BearPendant_7001',
    gameItemId = 'Id_Item_BearPendant_7001',
  })
  if not item then error('registerItem failed: ' .. tostring(err)) end
  local system, sysErr = ctx.registerSystem('example-religion:religion', {
    title = '宗教与祭坛示例',
    description = '神祇、祭坛、祝福与兑换元数据。',
    mode = ctx.mode(),
    deities = {
      { id = 'Id_Deity_DawnFather', name = '晨曦之父' },
      { id = 'Id_Deity_NightMother', name = '暗夜之母' },
    },
    altars = {
      { id = 'Id_Altar_DawnShrine_01', name = '晨曦神龛', icon = 'icons/dawn-altar.svg', offeringItemId = 'Id_Item_GoldCoins', offeringCount = 10, rewardItemId = item.id },
      { id = 'Id_Altar_NightShrine_01', name = '暗夜祭坛', icon = 'icons/night-altar.svg', offeringItemId = 'Id_Item_ArcaneEssence_3001', offeringCount = 1 },
    },
    blessings = { 'Id_Blessing_DawnWard', 'Id_Blessing_DawnRenewal' },
  })
  if not system then error('registerSystem failed: ' .. tostring(sysErr)) end
  ctx.log('registered item ' .. item.id .. ' + system example-religion:religion')
end

return M
