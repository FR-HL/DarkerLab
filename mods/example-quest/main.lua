-- example-quest: declarative quest metadata template.
local M = {}

function M.init(ctx)
  local system, err = ctx.registerSystem('example-quest:quests', {
    title = '任务记录示例',
    description = '登记一条原版任务模板（深处秘藏）及目标与奖励元数据。',
    mode = ctx.mode(),
    quests = {
      {
        id = 'Id_Quest_Alchemist_01',
        name = '深处秘藏',
        icon = 'icons/deep-secret.svg',
        objectives = { { id = 'Id_QuestContent_Explore_Ruins_01', type = 'explore', target = 1 } },
        rewards = {
          { type = 7, id = 'Id_Item_GoldCoins', count = 30 },
          { type = 7, id = 'Id_Item_ArcaneEssence_3001', count = 2 },
          { type = 9, id = 'Id_Merchant_Alchemist', count = 25 },
        },
      },
    },
  })
  if not system then error('registerSystem failed: ' .. tostring(err)) end
  ctx.log('registered system example-quest:quests')
end

return M
