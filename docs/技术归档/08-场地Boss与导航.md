# 场地、Boss 与导航

> 本归档基线：应用 0.6.0，游戏 build 0.18.162.11076。归档日期：2026-12-11。
>
> 本文只覆盖训练场地的空间侧：Arena 持久图与模块子关卡规则、current/original/room 三种场地模式、Boss 房入口、召唤物落点、PlayerStart 与玩家落点、七点导航就绪判定、450 单位空圈到原版胶囊的落点修正，以及场地切换与清理。刷怪器的基础数据链、GAS 与 AIStart 生命周期、伤害与掉落不在本文范围。
>
> 主证据是 0.18.155.10192 的固定离线副本；0.18.161 的自动重开与 0.18.162 的冰龙房入口属于历史或当前入口证据；所有坐标、边界和导航计数都对应一次具体运行。

## 一、目标与边界

场地侧要解决的问题不是“再造一个地牢”，而是让原版 World 里的原版刷怪器、导航和玩家出生点按原版规则工作。训练始终停留在 Tutorial World：没有独立 Dungeon Server，没有 NetDriver，也没有完整的匹配、撤离与结算。Tutorial GameMode 在本地创建一个可运行的 standalone authority，HasAuthority 和本地角色 Role=3 成立，这一点是所有场地实验的前提。

场地与选怪解耦。current 复用所在 World 的原版 Spawner，按目录选 MonsterId 与 LootDropGroupId，生成在玩家附近，不换顶层 World，不重建库存；original 加载目录对应的原版 DungeonModule 子关卡，准备导航，传送玩家，再走原版刷怪器；room 是 Boss 房模块加载与传送，Boss 由后续开始训练生成，不自动生成。三者都不创建独立服务器 World。

不做的事：不自己算刷怪点替代原版刷怪器；不把玩家瞬移到未加载区域；不在导航未就绪时初始化怪物；不因为“怪刷不出来”就换一张图；不把子关卡名直接塞进加载入口；不自动扫描并初始化整张地图的怪物。

## 二、地图规则与宿主

地牢或竞技场地图如果直接加载，会在世界初始化阶段死亡，而且通常早于 GameMode 解析，没有崩溃转储。可用的进入方式是把目标地图的 GameMode 覆盖为教程的自足 GameMode：

```text
SwitchLevel("<地图路径>?Name=Player?AccountId=1?game=/Game/DungeonCrawler/Core/Game/BP_GameModeTutorial.BP_GameModeTutorial_C")
```

判定成功的标志是日志出现 Game class is 'BP_GameModeTutorial_C'。游戏内共有 17 个 GameMode 蓝图，全部位于 /Game/DungeonCrawler/Core/Game/，包括教程、地牢、测试和大厅等类型。训练世界实际宿主是 Arena_Crypt_Vault_P，它是本地 standalone authority，没有 NetDriver。

地图加载规则很硬：

- 只能直接加载 _P 持久图。
- _D、_A、_S、_B、_HR_D 都是子关卡，不能独立加载。
- 模块路径形如 /Game/DungeonCrawler/Maps/Dungeon/Modules/<主题>/<模块>/<模块>_P。
- 日志出现 SkipPackage 就说明路径错误。

历史上只使用 7 个 Arena 持久图，后来扩展到 14 个；具体数量以数据链生成的场地目录为准。这 7 个房间曾逐一验证可加载、可游玩、进程稳定，来自 pakchunk2200 的挂载点字符串：

| 序号 | 名称 | 持久图 |
|---|---|---|
| 1 | Crypt_Vault | Arena_Crypt_Vault_P |
| 2 | Crypt_GuardPost | Arena_Crypt_GuardPost_P |
| 3 | Crypt_TreasureRoom | Arena_Crypt_TreasureRoom_P |
| 4 | IceCavern_Bridge | Arena_IceCavern_Bridge_P |
| 5 | GoblinCave_PitHall | Arena_GoblinCave_PitHall_P |
| 6 | Ruins_Square_01 | Arena_Ruins_Square_01_P |
| 7 | Inferno_Obelisk | Arena_Inferno_Obelisk_P |

Crypt 另有 75 个房间子关卡，命名形如 Crypt_{Room}_{A,D,S,HR_D}，例如 Chapel、Atrium、Vault、GreatWalkway；这些是子关卡，不能独立加载。Arena 系列是这些房间的持久图版本。面板上能列出的房间，必须是持久图或可正确流送的模块，不能把子关卡名直接塞进加载入口。

进入地图的 URL 必须带 ?AccountId=1，否则 GameMode::PreLogin 会报 Invalid Account 并崩溃。GameMode 覆盖具有粘滞性；从训练房间回大厅时必须显式指定大厅 GameMode：

```text
?game=/Game/DungeonCrawler/Core/Game/BP_GameModeLobby.BP_GameModeLobby_C
```

否则大厅会以 Tutorial GameMode 加载，表现为黑屏、没有几何体。返回大厅走 LoadMap 到 Lobby_P 再指定 BP_GameModeLobby_C。

0.6.0 最终包仍以 Arena_Crypt_Vault_P 为宿主、流式加载仪式间；船长、BossTest 和 Crypt 布局宿主都不再使用。Boss 房地图开关属于地图对象本身，直接调用 InteractSucceed 会崩，这条路径已删除。

## 三、三种场地模式

| 模式 | 做法 | 不做的部分 |
|---|---|---|
| current | 复用所在 World 的原版 Spawner，按目录选 MonsterId 与 LootDropGroupId，在玩家附近生成 | 不换顶层 World，不重建库存，不自己算刷怪点 |
| original | 加载目录对应的原版 DungeonModule 子关卡，准备导航，传送玩家，再走原版刷怪器 | 不保证等价于完整地牢流程 |
| room | 加载 Boss 房模块并传送；Boss 由后续开始训练生成 | 不自动生成 Boss，不自动连刷 |

current 的搜索距离默认是 300/450/600 游戏单位，体积大的怪物按自身/玩家胶囊尺寸增加间隔；碰撞或导航不合格时提示移动到开阔位置，不自动改用远处、不自动传送。用户反馈“怪要刷近一点”后，近距离生成成为默认；正常路径按玩家前方近距离生成，一次可用地面测量只用于高度对齐，测不到也不拒绝，不再搜索 24 个候选或要求导航圈通过。

original 的关键是“先就绪，再初始化或传送”。加载模块后导航从 0/7 变为 7/7 才进入原版初始化；传送后玩家与怪都在房间范围内。原版场地的刷怪器来自模块自身，不是训练侧另建。仪式间 Id_DungeonModule_Crypt_DarkRitualRoom_01 的定位结果是：291 个模块扫描不可读 0；仪式间子关卡 Crypt_DarkRitualRoom_01_D/HR_D 含 BP_GameSpawner_C_0，引用同一个 Id_Spawner_New_Monster_Lich 及 Id_LootDropGroup_Lich，按难度选 Common/Elite 记录。首轮以完整 Id_Monster_Lich_Common 查询没有匹配，是查询接口的检索词差异，不能写成原版地图没有巫妖。

room 与 original 是两件事：Boss 房是子关卡或模块加载与传送；原版场地是选怪后加载对应 DungeonModule。两者都保持 Tutorial World，不是独立 Dungeon Server。

## 四、七点导航就绪

原版场地的关键做法是：

1. 先把边界根组件设为 Movable。
2. 移动校验后请求原版导航更新。
3. 用七点地面与导航覆盖判定就绪。
4. 全部站立才初始化或传送。
5. 30 秒超时恢复，阻止“假就绪”。

历史上连续加载尝试一直是 0/7，快照显示边界位置仍在原点附近且 Mobility=0，原因就是根组件不可移动、导航没有重建。早期“0/7 就初始化”是错误的，已经改为 7/7 后才初始化。

已记录的场地数据：

| 场地 | 边界 | Mobility | 导航 | 备注 |
|---|---|---|---|---|
| 仪式间 | 150000,0,80.250 | 2 | 7/7 | Boss 与六只召唤物都在房间范围内 |
| 恶魔监军之殿 | 200000,0,401.907 | 2 | 7/7 | 切换后 14 条库存保持 |
| 仪式间重开 | 同一 World | 2 | 立即 7/7 | 复用已载入房间；玩家与 Boss 距离约 300.042；14 条库存逐条相同 |
| 巫妖公共路径 | 训练区 | 未单独记录 | 七点全通过 | 玩家 (6.0858,1.2115,91.0819)，Lich (197.546,-223.792,75.499)，水平距离 300 |

七点判定不是“有一个点能站”就够。它要求边界、地面与导航同时成立；单点可站立不代表六个召唤点都有效，也不代表玩家有地板。

冰龙房的玩家落点暴露过另一条边界：玩家曾从约 Z=1256 下落到 Z=-3559，离开战斗区；飞行导航就绪不等于玩家有地板。后续改为按原版 HR 玩法层补齐 A/S 层，玩家才稳定在 Z=1095.1。这条修正属于场地层，不是飞行 AI 层。

162 的 current 模式还出现过一次场景选择状态机卡住：开关场景后导航只有 4/7 projected、5/7 walkable，后续 spawn 被“A selection is already in progress”拒绝。导航未满 7/7 时不能把状态标成 ready，也不能用下一次 spawn 强行覆盖。

## 五、450 单位空圈到原版胶囊

旧落点规则要求每只怪四周至少 450 单位的完整六点导航/地面。DemonOverseer 原版胶囊半径 80、半高 150；placement-attempt 记录里，起始位置 24 个候选中，7 个本体地面失败、6 个中心导航失败，剩余 11 个被外围 450 空圈拦截。于是旧规则报“没有合格位置”，但这不是怪物不存在，也不需要独立刷怪实现。

修正后的规则：

- 按原版胶囊尺寸检查本体落点，而不是统一的 450 空圈。
- 关联或召唤怪各自在初始化前检查实际地面与导航。
- 删除隐式 450 默认半径。
- 缺少原版尺寸时明确拒绝，不猜一个尺寸放行。
- 所有类型共用同一公共落点模块 native_training_surface.lua，按原版胶囊检查，不改原版 AI、技能或 HP。

同一入口随后找到本体七点合格位置，完成原版初始化；本次约 450 单位水平距离，更近候选被真实地面或导航拒绝，玩家没有被工具传送。原版 HP 5000、Brain 运行、Mode.Alive.Combat；观察到原版 FlameBreath 等动画与追踪/移动，用户反馈正常。这里的 450 是这一次实际落点距离，不是规则半径。

旧规则把 11 个可用候选全部拦掉，现象像“怪刷不出来”，实际是规则过严。把“怪刷不出来”归因于刷怪器或资产缺失，会走向错误修复；先看 placement-attempt 的三类失败计数，再决定是地面、导航还是外围空圈。

落地证据不是猜的：原版 floor query 命中 `BP_Roaster01On_C.Roaster` 时，起点穿透约 61.328、法线约 (0.7071,0.7071,0)、不可站立；X+100 候选穿透 0、法线朝上。恢复 `bNoSkeletonUpdate` 和组件更新后仍 Falling。限时跟踪里 Movement Tick 与父类 Tick 各 1120 次，`valid_no=0`、`skip_yes=0`，PerformMovement/StartPhysics/PhysFalling 各 550 次，重力 −1225，角色、Controller、UpdatedComponent 均有效——排除了“组件未更新/无重力”。当前落地由 `monster.lua` 的 `Grounding` 模块承担（历史单文件为 `native_training_grounding.lua`）：`prepare` 只在怪物活着且已初始化时，按胶囊半径在原点及 ±100/±150 邻点做 `K2_ComputeFloorDist`，要求 walkable、blocking 且起始穿透不超过 0.1；找不到就报错、不移动原对象，找到才一次性 `K2_SetActorLocation`，再恢复 Mesh、CharacterMovement 和 OptimizeComponent 的骨骼/Tick；不写 HP、MovementMode、Role、死亡标签或碰撞档位。`enableUpdates` 也用于 BT 启动前。巫妖同类：原始落点 (500,2680,87.99) 穿透 56.328，邻点 (600,2680,102.99) 恢复更新后自然 Walking。

落点失败是干净失败：巫妖近距离 24 点均无完整地面/七点导航覆盖时，公共入口拒绝启动并清理新建的未初始化巫妖及其所属武器/控制器，玩家不被传送，旧训练尸体保留。不能把这次拒绝解释为“该怪只能在原版房间”。

## 六、Boss 房

Boss 房来自 11 个普通首领关联的原版模块。点“进入 Boss 房”只加载或传送，不自动生成 Boss；回怪物页每次“开始训练”生成一只，不自动连刷。

玩家落点优先级是：房间真实 PlayerStart；其次首领原版生成点；都没有则拒绝，不把玩家留在别的房间。这个优先级是硬规则，不能为了“先让流程跑通”把玩家放到相邻房间或世界原点。

162/0.6.0 的冰龙房实机暴露过一次入口问题：Id_DungeonModule_IceAbyss_WyvernLair 的 4 个层已加载、q=true，但没有该房自己的 PlayerStart；旧 roomPoint 必须先找到 PlayerStart 才放玩家，于是 boss-room 报“Boss room has no PlayerStart or boss spawn anchor”，boss-monster 15 秒后报“Original room entry unavailable”。

修复是：roomPoint 在 allowAny 时找不到 PlayerStart 或地板也返回该房刷怪点 q；boss-room 使用 allowAny；boss-monster 先刷冰龙，再用 playerPoint 按冰龙实际锚点放玩家。实机结果是 boss-room 返回 ok、phase=room_ready、room_ready=1；boss-monster 返回 ok、phase=ready、冰龙 3600/3600、玩家 104/104；同轮回滚巫妖 2087.9 HP、鬼王 2509 HP 均 ready。

这只验证入口、生成和血量，没有重测冰龙三阶段战斗。Boss 房的通过口径必须限定在 room_ready、生成与玩家落点，不能写成 Boss 战通过。

手动换怪流程也被观察过一次：进训练营→切到 Boss 对应原版模块→清除当前 Boss→选择其他怪物生成，结果与正常流程一致，可正常出现与运行。边界是只此一次组合，不外推 291 个模块/441 只怪；原版 Spawner 是否会把 Boss 重新刷回、跨进程与重启均未验证。

## 七、召唤物落点

Lich 的原版行为不是“生成一个 Boss”就完整。BP_Lich_Common_C 的 OnAsyncInitialized 自行创建 4 只召唤弓手、2 只召唤护卫，并设置 Lich/TargetProvider 与 LinkedMonstersArray；代理没有手造六只替代怪。原版召唤使用半径 450、6 个角度的导航投影，失败输出可能是 (0,0,0)；首轮确有召唤弓手落至原点附近。

这里的 450 是原版召唤半径，不是落点规则。单点可站立不代表六个召唤点都有效；六个点要各自做导航与地面检查，全部通过才初始化。旧组初始化过晚、部分骨骼更新仍禁用时，只重建这组失败巫妖及与其明确关联的 6 只召唤物，不清无关测试尸体、不覆盖玩家库存、不模拟玩家输入，保留用户视角与位置。

重建前按原版导航查询验证 6/6 召唤点，使用训练房间中心候选 (800,2600)；这是训练场地准备，不是声称该坐标来自原版仪式间。预先检查朝向的 450 半径六点导航全通过后，Boss 13 能力、六只召唤物原始能力与各自 BT 完成，Boss BT_Lich 启动。

公共路径的另一次完整循环是：新 Lich 放到 (197.546,-223.792,75.499)，生成前玩家在 (6.0858,1.2115,91.0819)，水平距离 300，七点导航全部通过；六只原版召唤物先完成 GAS/专用控制器，再启动 Boss；旧哥布林尸体保留。只读快照记录六只召唤物全部属于本组、位于同一训练区；Boss 与召唤物进入原版战斗状态；用户对召唤物/近身/击杀反馈“正常，已完成测试”。

这证明召唤物落点与依赖顺序在训练场地可复现，不证明训练房间完整等价于原版仪式间，也不证明六只召唤物的全部技能阶段。

## 八、场地切换与清理

原版场地切换的记录是：由统一入口加载原版 Inferno_DemonOverseersDominion_A、S、D，使用该房间自身生成的 BP_DemonOverseer_Common_C（source=original_scene_spawn）；原版导航从 0/7 变为 7/7 后才原版初始化；随后完成传送。原版 GAS 22 个 handle，HP 5000，Brain 运行。只读快照：边界 200000,0,401.907、Mobility=2、7/7；玩家同一 Pawn、实际库存 14 条，跨切换保持。随后观察到 FlameToss、FlamePush、FlameBreath、HorizontalSlash、OverheadSlam、Quick_Stab、WingDiveSweep 等原版 montage。用户反馈“场地正常，已完成测试”“原版场地测试通过”。

仪式间的切换记录是：加载后初次 0/7；导航就绪才进入原版初始化；传送并完成切换；快照边界 150000,0,80.250、Mobility=2、7/7，Boss 与六只召唤物都在房间范围内；用户反馈“场景和走动正常，怪物也在这里”。重开该局时保留 original 模式并复用已载入仪式间，七点导航立即通过，新 Boss 及六召唤物准备完成；玩家与 Boss 距离约 300.042 单位，仍为同一 Pawn 和 World，14 条实际库存逐条相同。

切换的硬约束：

- 导航未满 7/7 不初始化、不传送。
- 30 秒超时恢复，阻止假就绪。
- 不自动改用远处、不自动传送玩家。
- 一次训练只加载用户选择的模块，只接管该模块里与所选怪物关联的刷怪器。
- 切换后库存按原规则保留，不重建。

清理规则与切换相邻但语义不同。清理只处理本工具管理的训练组及组内生成者、所有者、关联对象，退出时删除自己创建的对象；不自动扫描并初始化整图怪物，也不能在清理时误删原版对象。清理怪物或尸体不清玩家背包。

位置重置让玩家与当前训练组回到记录的初始位置，原实例保留，不重刷、不复活、不恢复 HP、不改装备、不冻结 AI。位置原点不是世界 (0,0,0)：原版场地在实际入场后记录玩家点；current 模式在本场地首次开始训练时建立点；怪物在本轮生成或接管、AI 开始前逐个记录。记录按 World 和场地实例区分，仅在当前运行内保留，重启后重新建立；从未记录的历史坐标不猜测。

“重开本轮”按当前训练记录重新准备怪物并保留场地模式，没有记录时不应启用；它与“重置位置”不是同一件事。半切换会留下旧对象，重置也可能丢配装，这两类状态必须在切换前后分别核对。

历史 161 的自动重开行为只作为边界：玩家死亡后原版 Tutorial 生成新 Pawn，顺序出现 RESET player death、original respawn detected、reloading current room、ROOM-SPAWN，玩家回房间入口且同一 Boss 重刷；Boss HP 归零后 5 秒 command=reset，仪式间重新生成 BP_Bladehand_Common_C，HP 2700，不换图。162 需要重跑，不能直接沿用。

## 九、验收矩阵

| 项目 | 已验证 | 未验证或边界 |
|---|---|---|
| current 场地 | 原版 Spawner 在玩家附近生成；近距离默认；碰撞/导航不合格提示 | 全怪物、全距离、全遮挡 |
| original 仪式间 | 0/7→7/7 后初始化；边界 150000,0,80.250；Boss 与六召唤物在房内；重开复用同一 World | 与原版完整地牢流程等价性 |
| original 恶魔监军之殿 | 0/7→7/7；边界 200000,0,401.907；库存 14 条跨切换保持；原版 montage 执行 | 死亡、掉落、完整阶段 |
| Boss 房冰龙 | room_ready=1；冰龙 3600/3600；玩家 104/104；allowAny 修复入口 | 冰龙三阶段战斗 |
| Boss 房回滚 | 巫妖 2087.9、鬼王 2509 均 ready | 只到生成与血量 |
| 落点规则 | 原版胶囊 80/150；24 候选的分类失败；七点合格后初始化 | 其他体型、其他模块 |
| 召唤物落点 | 6/6 导航；六只同组；训练区中心 (800,2600) | 与原版仪式间坐标等价 |
| 导航 | 7/7、Mobility=2、30 秒超时；冰龙玩家地板修正到 Z=1095.1 | 全部 14 个房间、全部模块 |
| 切换与清理 | 库存保持；只清训练组；位置重置同实例 | 跨进程、连续多轮无残留 |

## 十、失败清单

- 直接加载地牢或竞技场地图会在世界初始化阶段死亡，且早于 GameMode 解析；必须覆盖为 BP_GameModeTutorial_C。
- 把 _D、_A、_S、_B、_HR_D 当独立地图加载会 SkipPackage；只能加载 _P 持久图或正确流送的模块。
- 进入地图不带 ?AccountId=1 会触发 Invalid Account 崩溃。
- 回大厅不显式指定 BP_GameModeLobby_C 会黑屏、没有几何体。
- 边界根组件不可移动时导航一直 0/7，边界留在原点附近、Mobility=0；先设 Movable 再请求导航更新。
- 0/7 就初始化是错误路线；必须 7/7 后才初始化或传送，30 秒超时恢复。
- 统一 450 空圈套所有怪已经移除；DemonOverseer 的 24 个候选中 11 个被空圈误拦，改为按原版胶囊并各自检查。
- 单点可站立不等于六个召唤点都有效；召唤使用 450 半径、6 个角度，失败可能落在 (0,0,0)。
- 飞行导航就绪不等于玩家有地板；冰龙房玩家曾从 Z=1256 落到 Z=-3559，必须补齐 A/S 层。
- 把 Boss 房入口通过写成 Boss 战通过，不成立；room_ready、3600/3600 与 104/104 只证明入口、生成和血量。
- 把训练房间中心 (800,2600) 当成原版仪式间坐标，是误读；它只是训练场地准备。
- 直接调用 Boss 房地图开关的 InteractSucceed 会崩，路径已删除。
- 场景选择未完成时再次 spawn 会被“A selection is already in progress”拒绝；导航 4/7 projected、5/7 walkable 时不能标 ready。
- 把 291 个模块、14 个房间都当成已验证可玩，是错误的；一次训练只加载用户选择的模块。

## 十一、未验证项

162 上未验证的项包括：全部 11 个 Boss 房的 PlayerStart 与回滚锚点；全部 14 个 Arena 持久图的 7/7 与玩家地板；原版场地与训练房间的完整等价性；冰龙三阶段、巫妖全阶段与六召唤物全部技能；切换后的死亡、掉落与搜刮；连续切换、连续重开、跨进程库存与位置重置；独立 Dungeon World 的创建链与本地权威。

所有“已支持”只对文中固定 build 的已记录运行成立。旧 build 的通过只在其固定 EXE 哈希下成立，不能当作 162 的结论；162 的 current 场景选择卡在 preparing_scene 也说明场地状态机仍需单独复测。
