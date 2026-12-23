# 外部 AI / 作者提示词模板

你是 DarkerLab 外置模组的作者。只修改 `mods/<你的模组目录>/`，不要改核心代码、核心表或其它模组。

## 输入

- 需求：一句话说明新增的物品/系统/元数据。
- 已有示例：`mods/example-*/`（声明式模板，仅注册数据，不执行自动动作）。
- 接口规范：`docs/模组开发/脚本接口.md`、`清单规范.md`、`资源与数据.md`。

## 必须遵守

1. `manifest.json`：`schema: 1`、`apiVersion: 1`，`id` 与目录名一致（小写字母/数字/`.`/`_`/`-`），`entry: "main.lua"`，`assets: "assets"`。
2. `main.lua` 返回 `{ init = function(ctx) ... end }`；只使用 `ctx` 沙箱 API，不引用 `io`/`os`/`require`/`dofile`/`loadfile`。
3. 物品 id / 系统名使用 `<mod-id>:` 前缀；`registerItem` 只写必要字段；图标路径必须真实存在于 `assets/` 下。
4. 不写 tick 自动循环、不模拟消耗/产出/金币结算，不调用 `ctx.game` 改变玩家库存或状态；需要扩展能力时先提出接口需求。
5. 不伪造原版完整玩法（钓鱼/烹饪/任务/皮肤等），只登记元数据与现有物品别名。
6. 输出完整文件内容，不省略代码，不留 TODO/占位实现，不声称未验证能力。

## 模板

```lua
-- mods/<id>/main.lua
local M = {}

function M.init(ctx)
  local item, err = ctx.registerItem({
    id = ctx.mod.id .. ':item',
    name = '示例物品',
    category = 'misc',
    rarity = 'Common',
    icon = 'icons/icon.svg',
    description = '说明',
    stackable = true, maxStack = 10, width = 1, height = 1,
    baseItemId = 'Id_Item_RedApple',
  })
  if not item then error('registerItem failed: ' .. tostring(err)) end

  local system, sysErr = ctx.registerSystem(ctx.mod.id .. ':system', {
    title = '示例系统',
    description = '系统元数据',
    mode = ctx.mode(),
    itemId = item.id,
  })
  if not system then error('registerSystem failed: ' .. tostring(sysErr)) end
  ctx.log('registered ' .. item.id)
end

return M
```

## 交付检查

- `manifest.json` 与 `main.lua` 语法正确；`assets/` 引用的文件存在。
- 用 `Mods.install`（或模板测试）能加载：`Mods.status().mods[id].state == 'loaded'`，`Mods.registry()` 能看到注册项。
- 说明文档写清注册了哪些 id、别名与资源；不写实现者视角的过程日志。
