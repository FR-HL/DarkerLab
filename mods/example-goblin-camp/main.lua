-- example-goblin-camp: declarative camp/altar metadata template.
local M = {}

function M.init(ctx)
  local item, err = ctx.registerItem({
    id = 'example-goblin-camp:courage-ring',
    name = '勇气之戒',
    category = 'accessory',
    rarity = 'Rare',
    icon = 'icons/courage-ring.svg',
    description = '营地祭坛祝福奖励模板。',
    stackable = false,
    baseItemId = 'Id_Item_RingOfCourage_4001',
    gameItemId = 'Id_Item_RingOfCourage_4001',
  })
  if not item then error('registerItem failed: ' .. tostring(err)) end
  local system, sysErr = ctx.registerSystem('example-goblin-camp:camps', {
    title = '哥布林营地示例',
    description = '哥布林洞穴营地与洞穴祭坛元数据。',
    mode = ctx.mode(),
    camps = {
      {
        id = 'goblin-pit', name = '哥布林洞穴', mapId = 'goblin-pit', icon = 'icons/goblin-camp.svg',
        altars = {
          {
            id = 'cave-altar-b', name = '洞穴祭坛 B', moduleId = 'Id_DungeonModule_CaveAltar_02',
            offering = { itemId = 'Id_Item_ArcaneEssence_3001', name = '奥术精华', count = 1 },
            blessing = { itemId = item.id, name = '勇气之戒', count = 1 },
          },
        },
        monsters = {
          { id = 'Id_Monster_GoblinWarrior_Common', name = '哥布林战士' },
          { id = 'Id_Monster_GoblinArcher_Common', name = '哥布林弓手' },
        },
      },
    },
  })
  if not system then error('registerSystem failed: ' .. tostring(sysErr)) end
  ctx.log('registered item ' .. item.id .. ' + system example-goblin-camp:camps')
end

return M
