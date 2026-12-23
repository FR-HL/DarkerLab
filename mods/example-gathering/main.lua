-- example-gathering: declarative herb/ore/forage metadata template.
local M = {}

function M.init(ctx)
  local item, err = ctx.registerItem({
    id = 'example-gathering:bloodroot',
    name = '血根草',
    category = 'herb',
    rarity = 'Common',
    icon = 'icons/bloodroot.svg',
    description = '草药采集产物示例；别名指向现有可堆叠物品。',
    stackable = true, maxStack = 5, width = 1, height = 1,
    baseItemId = 'Id_Item_RedApple',
  })
  if not item then error('registerItem failed: ' .. tostring(err)) end
  local system, sysErr = ctx.registerSystem('example-gathering:gathering', {
    title = '采集与种植示例',
    description = '一条种植记录与草药/矿石/场景节点元数据。',
    mode = ctx.mode(),
    icon = 'icons/gathering.svg',
    crops = {
      {
        id = 'Id_Crop_Bloodroot_01', name = '血根草', seedId = 'Id_Item_BloodrootSeed', harvestItemId = item.id,
        harvestCount = 2, growTicks = 900, waterEveryTicks = 300,
        stages = { { stage = 0, name = '播种' }, { stage = 1, name = '发芽' }, { stage = 2, name = '成熟' } },
      },
    },
    nodes = {
      { id = 'Id_GatherNode_BloodrootPatch_01', name = '野生血根草丛', kind = 'herb', interactionId = 'Id_Interaction_GatherHerb_01', icon = 'icons/herb-node.svg', respawnTicks = 600 },
      { id = 'Id_GatherNode_StarVein_01', name = '星辉矿脉', kind = 'ore', interactionId = 'Id_Interaction_MineOre_01', icon = 'icons/ore-node.svg', respawnTicks = 900, outputItemId = 'Id_Item_ArcaneEssence_3001' },
      { id = 'Id_GatherNode_ForageBush_01', name = '林间浆果丛', kind = 'scene', interactionId = 'Id_Interaction_Forage_01', icon = 'icons/forage-node.svg', respawnTicks = 480, outputItemId = 'Id_Item_RedApple' },
    },
  })
  if not system then error('registerSystem failed: ' .. tostring(sysErr)) end
  ctx.log('registered item ' .. item.id .. ' + system example-gathering:gathering')
end

return M
