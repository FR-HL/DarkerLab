# 怪物 UMG 血条与 HUD

> 本归档基线：应用 0.6.0，游戏 build 0.18.162.11076。归档日期：2026-12-11。
>
> 这份记录覆盖怪物 UMG 血条的技术面：实现入口、GAS 属性读取、live HUD 定位、四控件创建、开关链路、实测结果和禁止路线。2026-11-17 和 11-18 的实机证据来自 build 0.18.160.10688 与当时的 WPF 启动器，属于历史验证；本归档 0.18.162.11076 没有重新做血条实机验收，本文是归档，血条结论只对固定 build 的已记录运行成立。

## 一、目标与不变量

在玩家原版 HUD 的 live CanvasPanel 下创建一组独立 UMG 子控件，显示当前训练怪的名称、当前生命与最大生命、红色剩余条和固定最大范围框。

不变条件有六条。生命值只读原版 GAS，不向怪物写 HP，不改变战斗、AI、死亡和掉落。不覆盖、不替换玩家原版 HUD，只向筛选出的 live CanvasPanel 追加子控件。不新增自写生命系统；没有原版 GAS 数据时隐藏，而不是显示推算值。只展示已经提交的当前训练怪（S.activeMonster 或 _G.__NATIVE_TRAINING_MONSTER），不把启动器的候选选中项当成活动目标。所有坐标和尺寸都是 UMG 布局单位，不承诺在任何窗口尺寸或 DPI 下等于物理像素。血条开关是会话级，只影响显示，不触发战斗逻辑。

这六条同时也是排查顺序。先确认读的是不是当前训练怪，再确认读的是不是原版 GAS，再确认挂的是不是 live HUD，最后才看布局和开关。任何一步跳到“直接写 HP 制造画面”都会把只读功能变成第二个写入系统。

## 二、历史与边界

早期训练面板并不是 UMG。2026-10-22 的面板原型用 ReceiveDrawHUD 挂原生 HUD 绘制 hook，再注册 F9 显隐、F10 本机保护、F11 回满血；那一轮没有构造或挂载 UMG WidgetTree，界面是 Canvas HUD 文本加热键，不是鼠标可点击窗口。更早还有一次替换原版 UMG 根控件的实验，替换后 UE4SS 日志中断，这条实验没有重试，也没有成为正式路线。

2026-11-17 的居中血条是第一条完整的 UMG 证据：四个独立控件、读真实 GAS 生命、钉手船长显示 2474/2700、缺血段由金色外框和暗槽保持全长；重启后自动显示；约 60 秒内执行 clear、spawn、两次 reset，同进程只有一条 widgets=4 创建日志，没有残留旧框。2026-11-18 用当时的隔离 WPF 构建做了开关端到端验收，操作的是真实 ToggleButton 控件事件而不是管道命令。这两轮都在 0.18.160.10688 上完成，测试时游戏 PID 31552、启动时间 00:23:32、命令窗口 00:25:46–00:26:09。

当前应用已经从 WPF 换成 Qt 与 WebView2 启动器，历史 WPF 前端（0.4.x）已从源码、构建和交付物删除，只能作为 11-18 验收的背景，不再是现行开关入口。本归档 0.18.162.11076 没有重做血条验收；158 和 161 曾出现“新版血条缺失”的用户反馈，直接原因之一是运行时目录把 build 硬编码为 0.18.155.10192，修复后仍需游戏内确认，不能把代码回归当成实机通过。

## 三、运行链路与代码入口

链路分层是：训练逻辑在 src/mod/lua/training/panel.lua，负责读 GAS 生命、定位 live HUD、创建更新清理四控件、处理 monster-healthbar 命令；状态发布在 training/panel_view.lua，发布 monster_healthbar=1 或 0，生成命令结果文案；管道绑定在 training/panel_runtime.lua，用 package.loadlib 绑定 gui.dll 的 take、ack、publish_state、publish_model 导出；原生管道在 src/mod/native/gui.cpp，负责 DarkerLabTrainingV2 命名管道、CMD、SUBSCRIBE、STATE 和命令队列；启动器开关在 src/app/launcher/webview/app.js 与 src/app/launcher/core/offline_training.cpp，设置页的“怪物血条”开关和开局预设都从这里下发。

| 入口 | 职责 |
|---|---|
| panel.lua：health / monsterLabel | 遍历 ASC.SpawnedAttributes 找 DCAttributeSet，读 Health.CurrentValue 与 MaxHealth.CurrentValue；Catalog.records[S.activeMonster] 提供已提交怪物名 |
| panel.lua：buildUmgBar / updateUmgBar / syncUmgBar / clearUmgBar | 找 live HUD、创建四控件、更新 setter、统一清理与错误退避 |
| panel.lua：tick 的 __NATIVE_TRAINING_MONSTER 读取 | 仅 actor、ASC 有效且 bGASInitilized 为真时读怪物生命，调用 syncUmgBar(m,mh,mm)，不向怪物写 HP |
| panel.lua：S.monsterHealthBar / monster-healthbar 命令 | 会话开关默认 true，off 立即隐藏，on 允许恢复并清掉创建退避时间 |
| panel_view.lua | 发布 monster_healthbar=1 或 0，生成 monster-healthbar 操作结果文案 |
| panel_runtime.lua | package.loadlib 绑定 gui.dll 的 take/ack/publish_state/publish_model，不使用命令或状态文件 |
| gui.cpp | DarkerLabTrainingV2 管道、命令队列、bridgePublishState 与 SUBSCRIBE 状态发布；F9 原生面板不新增本开关 |
| webview/app.js 与 offline_training.cpp | 设置页“怪物血条”开关与开局预设下发 |

250ms 控制 tick 复用现有调度，不另建轮询定时器。这个 tick 同时承担训练状态、怪物生成进度和血条同步；血条的更新频率因此由既有调度决定，不能为了“更顺滑”单独加一个高频定时器，否则会和训练命令的 1.1 秒节流、面板刷新互相干扰。

## 四、GAS 数据入口与显示规则

读取路径是：__NATIVE_TRAINING_MONSTER 到 m.AbilitySystemComponent，到 ASC.SpawnedAttributes（UE4SS 数组为 1-based），到类名为 DCAttributeSet 的集合，再到 Health.CurrentValue 与 MaxHealth.CurrentValue。读取前同时要求 actor 有效、AbilitySystemComponent 有效且 bGASInitilized 为真；任一不满足就按“无目标”隐藏，不读旧值。

SpawnedAttributes 在 UE4SS 里是 1-based 数组，必须遍历找到 DCAttributeSet；按下标 0 取会拿不到或拿到错误的属性集，表现为“有属性但数值不对”或“读不到”。Health 和 MaxHealth 是 FGameplayAttributeData，CurrentValue 是浮点；转换只在显示层做，不把取整后的整数写回任何对象。

名称优先取 Catalog.records[S.activeMonster].name；目录没有记录时回退到怪物对象全名，并去掉蓝图 _C 后缀，不手写译名。名称按 activeMonster 而不是 selectedMonster，这一条来自“启动器候选选中项不等于已提交目标”的边界：启动器切换怪物卡片时，训练怪还没生成，血条不应提前显示新名字。

文本整数用 floor(max(hp, 0)) 和 floor(max)；红色条用 clamp(hp / max, 0, 1)，使用真实浮点比，不用屏幕整数反推；最大生命 max 小于等于 0、生命缺失或目标无效时，隐藏全部控件。真实 HP 2536.3901367188/2700 显示为 2536/2700，比例 0.93940377235413，取整与比例分开处理，这条在更早的 setter 实测里确认过。

这里不使用 UMG 属性绑定。血条控件是运行时用 SpawnObject 创建的原生 TextBlock 与 ProgressBar，没有对应的 Widget Blueprint 资产，也没有可编译的属性绑定函数。显示更新由 Lua 在数值变化时显式调用 SetText 和 SetPercent；既有实测确认这两个 setter 会刷新 Slate。只在构造时写 Text 或 Percent，不足以支撑后续变化，这也是“第一次显示正常、受伤后不动”的常见原因。

## 五、live HUD 定位

FindAllOf('Object') 同时返回资产模板和运行实例，不能把扫描到的第一个 WB_DungeonGroupMain_C 当成 live HUD。正式筛选条件有四条：对象类名恰为 WB_DungeonGroupMain_C；o.WidgetTree 有效，WidgetTree.RootWidget 有效且根控件类名为 CanvasPanel；o:IsVisible() 为真；在同一 root 的完整路径下能找到 WB_GamePlayerCharacter_C，其全名包含 rootPath 加 .WidgetTree，且 NickNameTextBlock 与 HealthProgressBar 有效。

模板对象的 WidgetTree:IsValid() 为 false，因此只判断 Lua 非 nil 不够。模板也满足“类名对”，但它没有可用的 root、不可见、也没有同路径的玩家控件，四条件会把它全部挡掉。找不到 live root 或样式控件时，本轮不创建，等待后续 tick；不能退回往模板挂控件，否则控件挂在资产模板上，游戏里永远不显示，还会污染后续扫描。

实际层级是：WB_DungeonGroupMain_C 的 live 实例，其 WidgetTree 有效，RootWidget 是 CanvasPanel，作为新控件挂载点；同一 root 路径下有 WB_GamePlayerCharacter_C，其 WidgetTree 包含 NickNameTextBlock（字体只读提供方）和 HealthProgressBar（样式只读提供方）。这两者只提供字体与样式，不是血条载体。

类名在 0.18.160 和 161 可用；当前 162 没有重新验收，如果类名变化，筛选会安全地找不到，而不是误挂。这里只依赖蓝图类名和控件属性名，不硬编码 /Game 资产路径；换 build 时先确认两个类名与两个控件名是否存在。

## 六、四控件创建

创建工厂是 /Script/Engine.Default__GameplayStatics，用 GameplayStatics:SpawnObject 创建 /Script/UMG.TextBlock、ProgressBar、Border、Border。Outer 必须是实时 root.WidgetTree，不能用模板 WidgetTree 或临时对象；Outer 错了控件会挂在错误的世界或资产上。

S.umgBar 在开始创建前登记，后续任一步失败都能把已创建控件统一 RemoveFromParent，避免只剩外框或半个血条。每个创建成功的对象立即加入 b.widgets；成功拿到有效 CanvasPanelSlot 后，才设置锚点、对齐、位置、尺寸和 ZOrder。字体和 ProgressBar 样式从同一 live HUD 的玩家控件只读复制，然后只修改新控件；不向 source.NickNameTextBlock 或 source.HealthProgressBar 写文字、Percent 或布局。

创建按 TextBlock、ProgressBar、Border、Border 的次序进行，每个创建成功的对象立即加入 b.widgets，取得有效 CanvasPanelSlot 后才设锚点、位置、尺寸与 ZOrder。这样任何一步返回 nil 时，之前已经成功的控件都在同一集合里，清理不会漏。

StaticConstructObject 构造 UMG 的既有探针返回无效对象，不进入正式创建链；WidgetBlueprintLibrary.Create 加 AddToViewport 没有可作为正式血条的成功证据，不启用。这两条都是“函数存在”与“可用”之间的差异，不能拿来绕开 live HUD。

## 七、四控件几何

顶部居中布局使用水平锚点 Minimum.X 与 Maximum.X 都为 0.5，Alignment.X 为 0.5，Position.X 为 0，顶部 Y 锚定 0。四控件共用这个水平锚点，只改 Position.Y 和 Size。

| 控件 | Position.Y | Size | ZOrder | 表现 |
|---|---:|---|---:|---|
| 金色外框 Border | 190 | 1296 × 44 | 78 | 固定完整最大范围，不随剩余比例缩短 |
| 暗色底槽 Border | 194 | 1288 × 36 | 79 | 红色填充缩短后仍显示缺血段 |
| 红色填充 ProgressBar | 198 | 1280 × 28 | 80 | SetPercent(hp/max)，左到右填充 |
| 名称与生命 TextBlock | 108 | 1280 × 76 | 81 | 字号 48，居中，白字黑影 |

外框和底槽使用实心矩形（Background.DrawAs=3），颜色分别固定为金色和近黑，避免 ProgressBar 的百分比把最大范围一起缩短。三种宽度的差值是 8 与 4：外框 1296、底槽 1288、红条 1280，形成两层可见边框；高度 44、36、28 同理。Y 方向 190、194、198 也是 4 的等差，红条在底槽内居中，底槽在外框内居中。

ZOrder 78 到 81 的递增保证文字在最上、红条在最下；如果反过来，红条会盖住文字，表现为“名字时有时无”。文字框的 Position.Y 是 108，比外框高 82，是给名字与数值留出的独立一行，不参与血条比例。

旧版左上角 640 宽、字号 30 的布局只是历史对照，不是本归档实现。改成顶部居中后，1280 宽与 48 字号是为了在常见分辨率下与玩家 HUD 的顶部信息区对齐；所有数字都是 UMG 布局单位，窗口缩放时由 CanvasPanel 的锚点决定实际位置。

## 八、生命周期与显隐

b.widgets 同时包含 text、bar、frame、track；有效性检查、隐藏、恢复和失败清理必须遍历同一集合。集合少一个成员，就会出现“文字消失但金框还在”或“红条隐藏但底槽残留”。

无目标、生命缺失、MaxHP 小于等于 0、旅行等待、玩家未就绪或 S.monsterHealthBar 为 false 时，四个控件全部 SetVisibility(1)（Collapsed），b.visible=false，不改变怪物或玩家生命。Collapsed 而不是 Hidden，因为 Collapsed 不占布局空间，Hidden 仍占位；用 Hidden 会在顶部留下空白，后续布局也可能偏移。

重新有目标且开关开启时，四控件 SetVisibility(3)（可见、不参与命中），复用已有控件。只有 actor 地址、HP、MaxHP 变化时才更新 SetText 与 SetPercent，避免每 tick 重复写 Slate；每 250ms 无条件 SetText 会让文本反复重建，长时运行会看到帧时间抖动。

root、canvas 或任一控件失效，或目标 World 地址变化时，clearUmgBar 逐个 RemoveFromParent，清掉 S.umgBar，在下一个 live HUD 重建。世界切换后旧控件的 Outer 已经失效，继续 SetText 会报错或静默失败；用 World 地址变化作为重建信号，比等控件自己失效更早。

syncUmgBar 用 pcall 收敛 Lua 错误；只在错误文本变化时记录 [MONSTER-UMG]，失败后清理所有已创建控件，并至少隔 3 秒再尝试，不能每个 tick 连续构造。monster-healthbar on 会清除重试时间；off 立即同步隐藏。错误文本去重是为了避免 250ms 一条同样的错误把日志刷满，3 秒退避是为了避免在一个持续失败的 HUD 上反复 SpawnObject。

开关是会话状态：重开怪或切图保留当前值，新进程恢复默认开启；不写 `launcher.config`（SQLite `settings`）、旧 `config.json`、数据库记录或跨进程偏好。关闭期间 reset 后新怪仍不显示，显式开启才恢复，这条在 11-18 验收里单独测过。

## 九、开关端到端

开关链路是：启动器设置页“怪物血条”到预设或启动命令，或即时命令 monster-healthbar on/off，到命名管道 DarkerLabTrainingV2 的 CMD <base64>，到 gui.cpp 入队，到 panel_runtime.take 和 panel.lua 执行，到 S.monsterHealthBar 更新与 syncUmgBar，到 panel_view 发布 monster_healthbar=1 或 0，到 publish_state 与常驻 SUBSCRIBE 连接推送 STATE <base64>，最后启动器回写开关。

历史 WPF 链路（0.4.3）的形状是：TrainingMonsterHealthBarToggle 触发 TrainingToggle_Changed，经 SendTrainingCommand 走独立命令连接发 CMD，再用常驻 SUBSCRIBE 连接解析 STATE，最后由 ApplyTrainingState 在 _applyingTrainingState 门控下回写开关。_applyingTrainingState 的作用是防止“状态回推触发控件事件、控件事件又发一条命令”的循环；没有这个门控会出现 off 之后紧跟一条反向 on。

CMD 的 OK <id> 只代表命令已入队，不代表 Lua 已执行或 UMG 已显隐。确认结果必须同时核对 Lua 状态、启动器回推和游戏内四控件。正式实现没有定时 STATE 轮询，也没有 Node 或 HTTP 控制面中转，不靠 panel-command.jsonl / panel-state.json 文件交换；状态只走常驻订阅。

本归档启动器是 Qt 与 WebView2，开关在设置页与开局预设里；历史 WPF 的隔离验证构建、一次性 host、原控件 AutomationPeer 操作都已经移除，不作为现行实现描述。验证本归档版本时，开关的最终判据仍然是“游戏内四控件是否随开关隐藏与恢复”，不是“启动器开关图标变了”。

## 十、实测记录

2026-11-17 的居中血条实机通过（build 0.18.160.10688，历史）：真实攻击下显示 2474/2700，缺血段由金色外框和暗槽保持全长；更早的 setter 实测中，真实 HP 2536.3901367188/2700 显示为 2536/2700，比例 0.93940377235413，确认取整和浮点比例分开处理；重启后自动显示；约 60 秒内执行 clear、spawn、两次 reset，同进程只有一条 widgets=4 创建日志，没有残留旧框；日志形状是 [MONSTER-UMG] built centered width=1280 font=48 widgets=4 root=... label=...。

同一轮的有界冒烟还核对了 Responding=True 和玩家原生 HUD 不变。这条记录来自既有运行历史，不是当前 162 的重新运行；“约 60 秒”只是有界观察窗，不能外推成长时稳定。

161 上做过一次六分钟长稳：启动 Node 与 Tavern，自动进入 Arena，自动生成 Id_Monster_FrostSkeletonAxeman_Common；UMG 血条 4 widgets 创建，AI 运行，自动治疗持续，进程 360 秒未退出，没有新的 Application Error 或 Crash dump。这说明“定时器加 UMG 基础路径”在 161 上没有必现崩溃，但不能把用户环境的闪退归到这条路径上；同一轮的四份用户日志都是“启动前游戏退出”，不是进入游戏后的闪退。

2026-11-24 的容器口径测试里，血条两次都通过：一次使用原始完整 278 容器（pakchunk100 为原始 1.2 MB），RUNTIME_DISCOVERY failures=0/0/0，面板、宿主与 MONSTER-UMG 均通过；另一次使用全支撑加 min2，合成容器约 20 GiB，同样 failures=0/0/0，血条通过。这两条证明“资源容器完整度”会影响 HUD 与血条构建，不能拿缺资源的测试副本判定功能回归。

0.18.162.11076 上归档记录中只有“构建出四控件并显示标签”的记录，没有开关与比例验收：2026-12-10 13:57 的实机里，房间 Id_DungeonModule_IceAbyss_WyvernLair、怪物 Id_Monster_FrostWyvern_Common、血量 3600/3600、血条名称“冰霜飞龙”，last_ack 正常递增；同轮左键攻击未扣血、HUD 显示“空手”，原因未定位。2026-12-10 的 0.5.9 重打也记录过冰龙血条 `label=冰霜飞龙 3600 / 3600`，但那轮同样没有验证战斗扣血。

2026-12-05 的 162 首轮适配里，直接进图后 Boss 钉手船长的 UMG 血条 2700/2700 可见；同一轮 57 条训练命令包含 monster-healthbar，回执 ok，但没有单独核对开关后的显隐。这些记录只能证明“控件能建出来并显示正确数值”，不能替代开关端到端与长时稳定性。

## 十一、11-18 开关端到端验收

这一轮使用当时的隔离 WPF 构建，通过原控件事件（ToggleButtonAutomationPeer）操作开关，而不是只发管道命令冒充 UI 验收。隔离构建命令为 `dotnet build src/app/launcher/DarkerLab.Launcher.csproj -c Debug --nologo -p:PublishSingleFile=false -p:SelfContained=false -o <TEMP>/darkerlab-toggle-validation`，结果 0 警告 0 错误；Lua 两模块语法检查通过。一次性 host 引用真实程序集，使用原控件、命令桥与状态回推，只隔离安装与更新启动副作用；host 与验证构建都不是第二个发布入口，验收后清理。

| 项目 | 操作与判定 | 结果 |
|---|---|---|
| 默认值 | 新进程读取 monster_healthbar=1，WPF 开关为开，HUD 自动显示 | 通过 |
| WPF 关闭 | 实际控件切至关，状态回推 0，游戏四控件全隐藏，玩家原生 HUD 不变 | 通过，截图确认 |
| WPF 开启 | 实际控件切至开，状态回推 1，恢复钉手船长 2700/2700 与红条外框 | 通过，截图确认 |
| 命令回推 | 另发 monster-healthbar off，WPF 跟随状态关闭，再操作控件开启 | 通过，无额外反向命令 |
| 会话保持 | 关闭期间 reset，新怪出现仍无四控件，显式开启才恢复 | 通过，关闭期间 clear/spawn/切图未单独验证 |
| 新进程恢复 | 本轮重启后首次状态为 1，未实现跨进程偏好 | 通过默认值，不称持久化 |
| 残留与重复 | off→reset→on→off→on，同进程 widgets=4 仅构建一次 | 通过短时范围，未覆盖长时 |
| 部署 | build 0.18.160.10688，游戏 PID 31552，00:23:32 启动，00:25:46–00:26:09 命令日志 | 开发副本 Lua 同步，Responding=True，发布 EXE 未重打、清单未改 |

可复核的记录是 `MONSTER-UMG built centered width=1280 font=48 widgets=4`，以及 `command=monster-healthbar off/on`、`command=reset`。入队 OK 不作为通过依据，使用真实状态回推和游戏截图共同确认。短时组合只覆盖 off、reset、on、off、on 这一段，长时反复切换没有验证。

这一轮的 8 行表格是当前唯一完整的开关证据。它的前提是“实际控件事件 + 状态回推 + 游戏内显隐”三者同时成立；只做其中一项（例如只发命令看回执）不构成开关验收。

## 十二、失败路线与禁止回退

| 路线或现象 | 已有依据 | 正式处理 |
|---|---|---|
| 只判断扫描对象非 nil | 资产模板和 live 实例同时存在，模板 WidgetTree 无效 | 走完整的四条件 live HUD 筛选 |
| StaticConstructObject 构造 UMG | 既有探针返回无效对象 | 不进入正式创建链，保留 SpawnObject 加实时 WidgetTree |
| WidgetBlueprintLibrary.Create 加 AddToViewport | 没有可作为正式血条的成功证据 | 不启用，不用它绕开 live HUD |
| 替换原版 UMG 根控件 | 既有实验后 UE4SS 日志中断 | 不替换根控件，不重试，只追加独立子控件 |
| 复制或覆盖玩家原控件 | 玩家 HUD 只是只读样式参照 | 创建独立控件，只复制展示样式 |
| 只写 Text 或 Percent 后等待刷新 | 动态变化依赖 setter | 变化时调用 SetText 与 SetPercent |
| 只清理文字和红条 | 金框和底槽会残留 | 四控件同集合、同清理、同显隐 |
| 恢复 UMG 调试命令 | umg-build、umg-scan、umg-inspect、umg-party 已删除 | 不把一次性探针写回复现前提 |
| 为验证直接写怪物 HP | 本功能只读，既有验证用真实受伤 | 用原版攻击与真实 GAS，失败保留边界 |

其他子系统的危险写法也不能借用来“顺手修血条”。160 的职业 TArray 逐元素写会崩溃；本 mod 曾注册 DCGameSpawner:SpawnMonster hook 引发 ReturnValue 的 Value must be UObject or nil，已删除，不重新挂钩。这两条与血条无关，但经常在同一次调试里被误当成修复手段。

还有一条容易忽略的失败：把“控件创建成功”当成“显示正确”。控件可以建在错误的 HUD 上、用错的字号、被别的控件盖住，日志仍然是 widgets=4。判据必须是游戏内肉眼看到名称、整数、红条比例、金框与底槽同时正确。

## 十三、复现条件

复现需要：可进入训练房的 NoAC 副本、原版玩家 HUD 已创建、当前训练怪的原版 GAS 已完成初始化、Lua 模块与 gui.dll 版本匹配。历史流程是通过启动器进入训练房，确认 ready ... original_controller_started 后，再观察 MONSTER-UMG built 日志；Lua 没有热重载，改脚本必须重启进程。

部署顺序是：确认活动 profile 与 build（历史轮为 0.18.160.10688），准备独立 NoAC 副本，不改原版；同步 Lua 后启动新进程；等玩家、HUD、训练怪与原版 GAS 真正就绪；看到 `[HOST] ready target=...` 与 `ready ... original_controller_started`；再看 `MONSTER-UMG built centered width=1280 font=48 widgets=4`。

四个控件的验收动作是：真实攻击让 GAS 生命下降，名称保持活动目标、整数值更新、红条缩短，金框与暗槽保持全长；玩家原生 HUD 不变；关闭开关后四控件一起消失；spawn Id_Monster_Bladehand_Common 后恢复；reset 两次不重复创建、不残留旧框。

本归档缺少 162 的血条实机记录；要补做，先按安装/修复流程从原版复制生成训练副本。0.6.0 的启动器安装与启动链有记录，但开关与战斗比例没有在 162 重跑，160 的结果只能当作历史证据。

## 十四、版本回归与未验证

158 和 161 的“新版血条缺失”是一次真实的版本回归：运行时目录把 build 硬编码为 0.18.155.10192，导致新副本走不到正确的扫描与 HUD 定位路径；修复后仍需游戏内确认。这类问题不会在语法检查里暴露，只会在实机表现为“日志没有 MONSTER-UMG 行”。

本归档版本状态是：0.18.162.11076 没有重新做 UMG 血条实机验收；本文是归档，血条结论只对固定 build 的已记录运行成立；要复跑先按安装/修复流程从原版复制生成训练副本。未验证的部分包括换世界或跨房间重建、目标类型切换、死亡后自动下一轮、长时稳定性、全部分辨率与 DPI、关闭期间 clear、spawn、切图。

有效性检查与世界重建代码存在不能当实机证据。日志里出现一次 widgets=4 只证明当次构建成功；要证明重建正确，必须看到旧控件 RemoveFromParent 后新 HUD 上重新出现四控件，并且旧控件不再响应数值变化。
