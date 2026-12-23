window.DARKERLAB_MANUALS = {
  "zh:usage": "冒险者营地 · 使用教程\n\n一、第一次打开\n\n1. 关闭游戏本体、Steam、铁锤端（Blacksmith），以及代理、VPN、加速器等会占用游戏文件或本地端口的程序。\n2. 打开冒险者营地，阅读并同意免责声明。\n3. 主页会自动查找原版游戏；也可以手动选择原版目录。训练副本默认建在原版旁边，并以“-NoAC”结尾；已有副本位置不会被覆盖，可以点“选择”或“保存目录”修改。\n4. 等待主页完成启动前检查。检查表会显示游戏版本、磁盘空间、训练连接、训练副本、游戏组件、系统权限和文件夹写入权限。\n5. 有未通过项时先处理对应问题。首次使用点“安装训练营”：软件会按需准备训练副本、安装运行组件、验证文件并扫描本机资源。进度显示在按钮内部，扫描不会启动游戏。\n6. 准备完成后按钮变为“启动训练营”。点击后启动训练连接、启动训练副本并连接训练营；进入默认训练房间后再从“怪物训练”和“职业与装备”配置本轮内容。\n7. 结束训练时回到主页点“停止训练营”，游戏和训练连接会一起停止。\n\n二、主页\n\n· “重新检查”：重新读取目录、版本、空间、组件、权限和占用状态，不修改游戏文件。\n· “安装修复”：只修复训练副本里的运行组件，不改原版目录。\n· “重新检查”：重新读取本地游戏资源并更新怪物、装备和技能目录，不启动游戏。\n· “重建副本”：删除并从原版重新复制训练副本；会弹出确认，日常使用不需要点。\n· 红色检查项会附带原因；具体底层错误在“运行日志”。\n· 安装、扫描、启动的进度显示在启动按钮内；扫描或启动期间不要重复点击。\n\n三、训练页\n\n· 顶部导航：主页、怪物训练、职业与装备、设置、使用必读、运行日志。\n· 怪物训练、职业与装备、设置共用底部训练栏。主按钮在未启动时为“启动训练营”；已连接但未进入房间时为“进入训练房间”；在房间内为“原地刷新”或“切换 Boss 房”。\n· 未启动游戏时，怪物选择、职业与技能、装备与背包、辅助设置都会保存为开局配置；启动后按游戏回执应用，不把“已保存”当成“已生效”。\n· 游戏内不注册 F9、Esc、Tab 等训练快捷键；所有训练操作在启动器完成。\n\n四、常用流程\n\n1. 打开冒险者营地，确认原版游戏和训练副本目录。\n2. 首次点“安装训练营”，等待检查、安装和资源扫描完成。\n3. 去“怪物训练”选择一只怪物；在底栏选择训练难度和生成位置。\n4. 需要换房间时选“切换 Boss 房”；需要留在当前房间时选“原地刷新”。\n5. 点底栏右侧的“启动训练营”进入训练；已经在房间内时按钮会变成“原地刷新”或“切换 Boss 房”。\n6. 需要重新开始同一目标时点“重开本轮”；角色或怪物卡住时使用“重置位置”“清除怪物”“重置状态”或“恢复攻击”。\n7. 结束训练回主页点“停止训练营”。\n\n五、路径与日志\n\n· 游戏目录和软件目录尽量使用纯英文路径，避免中文和特殊符号造成的路径识别问题。\n· “运行日志”可以刷新日志、打开日志目录或清空日志；启动失败时先看最后一条错误。\n· 游戏版本升级后，原版目录、训练副本和本机资源扫描缓存可能都需要更新；按主页检查提示重新扫描或重建。\n\n六、常见问题\n\n· 原版目录无效：重新选择包含 DungeonCrawler 的完整游戏目录；软件也会自动查找可用的原版。\n· 训练副本未通过：点“安装修复”；需要从原版重做时再点“重建副本”。\n· 扫描失败：点“重新检查”，并查看运行日志；扫描不会启动游戏。\n· 游戏已启动但训练页无法操作：等“训练连接”通过；如果被其他程序占用，关闭占用程序后点“重新检查”。\n· 被防火墙或杀毒软件拦截：允许冒险者营地和训练副本运行，再重新检查。\n· 提示训练连接未就绪：启动器会中止启动；等训练连接恢复或查看日志，不要反复点启动。\n· 想确认是否已进入游戏：看右上角“游戏状态”和底栏主按钮文案；只有游戏实际回执才算应用成功。\n· 没有 F9 面板热键：当前版本不需要游戏内热键，训练页就是启动器里的页面。\n",
  "zh:training": "冒险者营地 · 面板手册\n\n定位\n\n· 本工具是外部启动器 + 本机训练桥，不提供私服、正式服务器、PVP、经济系统或独立 World。\n· 只在独立 NoAC 训练副本里复用原版职业、装备、怪物、AI、技能和战斗机制；原版目录不被训练过程修改。\n· 游戏内不注册快捷键；F9、Esc、Tab 不再用于训练面板。所有训练操作都在启动器页面完成。\n· 可编辑的是原版职业、技能、天赋、记忆槽、装备和训练辅助。\n\n\n一、主页\n\n游戏目录\n· “原版游戏”是复制来源；“训练副本”是实际训练目录。\n· 默认在原版旁边创建独立副本；也可以手动选择。修改目录后点“保存目录”。\n· 选择原版或副本时，路径必须是完整游戏目录，不能只选到 Binaries 或 Paks。\n\n检查详情与维护\n· 检查项：游戏版本、磁盘空间、训练连接、训练副本、游戏组件、系统权限、文件夹写入权限。\n· “重新检查”只读取状态，不修改游戏。\n· “安装修复”修复训练副本里的组件；不改原版。\n· “重新检查”重新生成怪物、装备、技能和图标目录，不启动游戏。游戏版本或资源目录变化后使用。\n· “重建副本”会删除并从原版重抄训练副本，需在弹窗确认。\n\n右侧启动区\n· 未安装：主按钮为“安装训练营”。安装会按需准备副本、安装组件、验证并扫描。\n· 已准备：主按钮为“启动训练营”。\n· 正在运行：主按钮为“停止训练营”，同时停止游戏和训练连接。\n· 安装、扫描、启动的进度都在主按钮内部；扫描期间不会启动游戏。\n\n\n二、怪物训练\n\n目录\n· 搜索框按名称查找怪物。\n· “怪物类型”筛选首领、副首领或普通怪物。\n· 卡片显示怪物图片和名称；点击卡片选中本轮目标。\n· 选中怪物后，底部出现“训练难度”分段：普通、精英、噩梦。\n\n生成位置\n· “原地刷新”：在当前房间生成训练目标，不切换地图。\n· “切换 Boss 房”：加载所选目标对应的 Boss 模块房后再生成。\n· 底栏右侧主按钮会随状态变化：未启动=启动训练营；未进房=进入训练房间；在房间内按生成位置显示“原地刷新”或“切换 Boss 房”。\n\n本轮操作\n· 重开本轮：重新开始当前训练目标。\n· 重置位置：把玩家和当前训练组放回记录位置，不改变生命和装备。\n· 清除怪物：清理当前训练怪和尸体，保留玩家背包。\n· 重置状态：原地清理临时技能、效果、冷却和动作锁，不改变职业、装备、位置和怪物。\n· 恢复攻击：只尝试结束卡住的攻击状态，不跳过技能冷却；未进入房间时不可执行。\n\n怪物生命\n· 启动器不单独显示生命面板。\n· 在“设置 → 训练辅助”打开“怪物血条”后，游戏内 HUD 会显示当前训练怪的名称和生命；这是游戏内显示，不是启动器页面。\n· 没有生成目标或切换房间时，血条可能隐藏。\n\n\n三、职业与装备\n\n职业与技能\n· 左侧选择原版职业，再选择 4 个天赋、2 个技能和对应的法术/音乐记忆槽。\n· 点击槽位打开卡片选择器；右键已选槽位可清空。同类槽位已选项目会禁用，避免重复。\n· 未连接游戏时按钮为“保存职业配置”，只保存开局预设；已连接时为“应用职业配置”，通过本机命令桥提交，以游戏回执为准。\n· 切换职业会按本机扫描的职业默认值重建技能和天赋；不会提供自定义技能数值或私服技能。\n\n装备槽位\n· 装备面板保留两组武器、身体槽、腰包和快捷栏。点“1 / 2”切换武器组；腰包和快捷栏只展示。\n· 点击装备槽会锁定对应部位并筛选右侧“装备与背包”；点“浏览全部”可解除锁定。\n· 装备卡可以按名称搜索、按部位和稀有度筛选；词条在选中物品后生成/编辑。\n· 未连接时点“保存开局装备”只保存本轮开局预选；连接后点“确认穿戴”才发送装备命令。\n· 未锁定槽位时，装备页提供“加入背包”和“穿戴装备”。\n· 右键已穿戴槽位：未连接时移除开局装备；连接时尝试卸回背包，结果以游戏回执为准。\n\n已保存配装\n· “保存当前配装”保存命名快照；“已保存配装”下拉列出神器套和自定义配装。\n· “穿戴”把所选配装载入当前目标；“恢复到背包”只对游戏内保存的配装可用，未连接或只保存开局预设时不可用。\n· 开局配置和命名配装是两件事：保存成功不等于已经在游戏内穿戴。\n\n\n四、设置\n\n训练辅助\n· 无敌免伤、自动回复、自动恢复攻击、无限训练模式、无限消耗品、怪物血条可以单独开关。\n· 玩家速度和怪物速度使用下拉框保存；未连接时保存为开局配置，连接后提交。\n· “无限消耗品”默认关闭；需要正常丢弃装备时保持关闭。\n· “自动恢复攻击”和底栏手动“恢复攻击”不同：前者按条件自动尝试，后者由你手动触发，都不跳过冷却。\n\n外观\n· 语言：简体中文 / English。\n· 黑夜模式：切换界面主题。\n\n启动器 / 软件更新\n· 当前版本、更新线路（自动 / GitHub / 服务器备用）、检查更新和下载并应用更新。\n· 训练营运行时不能应用更新；先停止训练营。\n\n\n五、运行日志\n\n· “刷新日志”读取最新统一日志。\n· “打开日志目录”打开本机日志所在文件夹。\n· “清空日志”只清空显示/日志文件，不影响训练配置。\n· 启动失败、扫描失败、连接失败时，先看最后一条错误和相邻阶段。\n\n\n六、常见问题\n\n怪物不动、不刷或攻击无反应\n1. 停止攻击，等待 1–2 秒。\n2. 点“清除怪物”。\n3. 角色也卡住时点“重置状态”；需要回位再点“重置位置”。\n4. 仍异常时重新选择目标，必要时“切换 Boss 房”，再点一次“原地刷新”。\n\n出现双 Boss 或旧 Boss 没清掉\n1. 先点“清除怪物”。\n2. 必要时“切换 Boss 房”重新加载目标房间。\n3. 只选一只 Boss，点一次“原地刷新”，不要连续点击。\n4. 仍异常时重启训练营并保留日志。\n\n装备扔不掉或丢弃后回来\n1. 打开“设置 → 训练辅助”。\n2. 关闭“无限消耗品”。\n3. 回到游戏背包重新丢弃。\n\n为什么没有 F9 / Esc / Tab 面板热键\n· 当前版本不在游戏内注册训练快捷键；训练页、怪物选择、装备和辅助设置都在启动器。游戏内快捷键已全部移除。\n\n为什么没有私服、离线服或伤害测试\n· 本工具只把原版怪物/Boss放进训练副本，复用原版战斗；不提供私服玩法、经济、任务、PVP或自定义技能数值。它不是独立服务器。\n\n为什么扫描后目录仍不可用\n· 先确认原版/训练副本路径正确，再点“重新检查”；扫描失败时看“运行日志”，不要用旧目录代替当前版本。\n",
  "zh:architecture": "冒险者营地 · 工作原理\n\n一句话说明\n\n把原版游戏复制成一份独立的 NoAC 训练副本，训练只发生在副本里；启动器负责本机检查、资源扫描、训练连接和游戏连接，原版目录保持不变。\n\n\n完整流程\n\n1. 选择原版：主页自动查找或手动选择完整的原版游戏目录；训练副本默认建在原版旁边，也可以另选。\n2. 准备副本：首次“安装训练营”会按需创建训练副本；原版只作为复制来源，不被训练过程修改。\n3. 安装组件：启动器只向训练副本写入所需的运行组件、UE4SS/Lua/native 桥接文件和配置。\n4. 扫描本机资源：扫描器读取用户选择的游戏目录，生成本机怪物、装备、技能和图标目录；扫描不启动游戏。\n5. 保存开局配置：未启动时选择的职业、技能、装备、训练辅助和生成位置保存为开局预设，不冒充已经应用。\n6. 启动：启动训练连接，再启动训练副本；启动器通过本机命令桥连接训练营，启动后进入默认训练房间。\n7. 训练：怪物和 Boss 只在训练副本内生成；地图、怪物和房间由训练栏操作，不连接官方服务器。\n8. 停止：主页“停止训练营”同时停止游戏和训练连接。\n\n\n主要组成部分\n\n· 启动器：外部 WebView2 页面，负责主页检查、资源扫描、安装/修复、启动/停止、训练页面、日志和更新。\n· 本机服务：Node.js 本地登录/服务进程，只在当前机器运行，不面向公网。\n· 训练桥：启动器通过本机命名管道把训练命令交给游戏内的 Lua/native 组件，并以状态回执更新页面。\n· 游戏内组件：复用原版 SpawnMonster、GAS、AI、命中、伤害和死亡逻辑；不另写一套战斗系统。\n· 扫描器：只读取本机游戏资源和当前 profile，生成紧凑目录和图标缓存；扫描结果绑定版本、路径和资源指纹。\n\n\n隔离与边界\n\n· 原版目录只读；复制完成后，安装、扫描和训练只修改独立训练副本、启动器配置和本机缓存，不修改原版目录。\n· 训练不连接官方游戏服务，不提供官方账号、官方资产或正式服务器。\n· 当前训练由原版 Tutorial/本地 authority 承载，不是独立 World 或社区服务器；不提供 PVP、经济系统、任务或自定义技能数值。\n· 游戏内不注册训练快捷键；所有训练操作从启动器页面发出。\n· 训练副本损坏时可以“重建副本”；这不影响原版。重建会删除当前副本，需在弹窗确认。\n· 开启“无限消耗品”会影响正常丢弃装备；需要正常丢弃时在“设置 → 训练辅助”关闭。\n\n\n房间与生成\n\n· 启动后进入默认训练房间；在底栏“生成位置”选择“原地刷新”就在当前房间生成目标。\n· 选择“切换 Boss 房”会加载所选怪物对应的 Boss 模块房，再生成目标。\n· “进入训练房间”用于游戏已连接但角色尚未进入训练房间的情况。\n· 重开本轮、重置位置、清除怪物、重置状态和恢复攻击都是针对当前训练会话的操作；具体区别见面板手册。\n\n\n这样设计的原因\n\n· 原版安全：原版目录不被训练过程修改。\n· 可重建：副本损坏时从原版重抄，不污染原版。\n· 本机运行：训练服务、扫描和命令桥都在本机，不连接官方服务器。\n· 可回退：停止训练营会同时停止游戏和训练连接，避免残留进程影响下一次启动。\n· 配置可预览：未启动时可以保存开局预设，启动后以游戏回执确认是否真正应用。\n",
  "zh:disclaimer": "冒险者营地 · 免责声明\n\n使用即同意：您下载、安装、使用或分发本软件的任何行为，均视为已阅读、理解并无条件同意本声明全部内容。如不同意，请立即停止使用并删除本软件。\n\n一、软件性质\n\n冒险者营地是第三方玩家自制工具，与 Ironmace、《Dark and Darker》及其开发者、发行商、代理商不存在任何形式的隶属、关联、授权、认可或合作关系。\n本工具仅用于个人学习、研究与娱乐目的。软件不提供官方账号、官方服务或在线游戏资产；具体发布包是否携带固定游戏副本，以对应发布说明为准。用户需自行确认其使用方式符合当地法律和游戏条款。作者不运营、不销售任何官方游戏服务。\n\n二、游戏账号风险（请务必阅读）\n\n因使用本工具导致的任何账号处罚，全部风险与后果由使用者自行承担，包括但不限于：临时或永久封禁账号、限制交易/拍卖行/组队等功能、限制登录或强制下线、降低账号信用或声誉。\n游戏官方协议可能禁止第三方工具；使用者需自行确认合规性，并承担由此产生的全部后果。\n\n三、功能与使用风险\n\n本工具会在本机复制游戏目录、扫描用户选择的游戏资源、向训练副本写入运行文件、启动本地运行组件和训练副本。可能因游戏版本变化、权限、防火墙、杀毒软件、端口占用或操作失误导致复制失败、扫描失败、安装失败、游戏崩溃、存档或虚拟财产损失。\n本机资源扫描只读取用户主动选择的游戏目录及软件工作区，不启动游戏、不连接官方服务器；扫描结果只保存在本机。使用前请自行备份存档、设置和重要数据；作者不保证数据可以恢复。\n请仅从官方渠道获取本软件；从非官方渠道下载的修改版可能包含恶意代码，由此造成的一切损失作者不承担任何责任。\n\n四、使用许可与限制\n\n本软件仅供个人、非商业、合法用途使用。不得将本软件用于违法、侵权、破坏游戏公平、损害他人权益或违反游戏条款的行为；不得删除或隐藏软件中的版权、许可标识。\n本软件包含并依赖的第三方开源组件，按其各自许可证提供；本声明不限制这些许可证赋予您的权利。\n\n五、用户责任与赔偿\n\n用户应自行确保使用行为符合当地法律、游戏条款及第三方权利。未成年人应在监护人同意和指导下使用。\n因用户违反上述规定、误用软件或操作失误导致第三方索赔、处罚或损失的，由用户自行承担；在法律允许的范围内，用户同意赔偿作者因此产生的合理损失。\n\n六、数据与准确性\n\n本工具展示的数据可能来自本机游戏文件、扫描缓存、命令回执或本机日志，可能存在延迟、错误或过时。作者不保证数据的准确性、完整性、时效性，相关内容不构成任何游戏、交易或投资建议。\n\n七、知识产权\n\n游戏中出现的名称、美术、数据等知识产权归 Ironmace 或其授权方所有；本软件名称与图标为作者品牌标识。\n\n八、隐私\n\n本工具不收集、不上传个人信息；设置、扫描缓存、日志与运行记录仅保存在本机。除用户主动选择的本地路径、游戏目录和软件工作区外，不读取其他个人数据。\n\n九、责任免除（最大程度）\n\n本软件按「现状」（AS IS）提供，作者不作任何明示或暗示担保，包括但不限于适销性、特定用途适用性、无侵权。不担保软件无错误、无中断、无病毒，也不担保与您的系统或游戏版本兼容。\n在法律允许的最大范围内，作者对因使用或无法使用本软件造成的任何直接、间接、偶然、特殊或惩罚性损害概不负责，包括但不限于利润损失、数据丢失、硬件损坏、游戏账号损失。\n\n十、条款更新与效力\n\n本声明自本软件版本发布之日起生效。作者保留随时修改本声明的权利，更新后不再另行通知；继续使用即视为接受更新后的条款。\n若任何条款被认定无效或不可执行，其余条款继续有效。本声明构成双方关于本软件使用的完整约定，并取代此前的相关说明。作者未行使本声明项下权利，不构成对该权利的放弃。\n\n最后提醒：使用第三方工具始终存在未知风险。如您对游戏账号十分珍视，建议谨慎使用；任何因使用本工具产生的问题，请第一时间停止使用，但作者不承担任何赔偿义务。\n",
  "en:usage": "Adventurer's Camp · Usage Guide\n\n1. First Launch\n\n1. Close the game, Steam, the Blacksmith launcher, and any proxy, VPN or accelerator that may occupy game files or local ports.\n2. Open Adventurer's Camp and accept the disclaimer.\n3. The Home page finds the original game automatically. You can also choose its folder manually. The training copy is created next to the original with a \"-NoAC\" suffix by default; an existing copy path is kept unless you choose another one.\n4. Wait for the preflight checks to finish. The check table covers game version, disk space, training connection, training copy, game components, system permissions and folder write permission.\n5. Fix any failed check first. On first use, select \"Install training camp\": the app prepares the training copy as needed, installs runtime components, verifies files and scans local resources. Progress is shown inside the button; scanning does not start the game.\n6. When preparation is complete the button changes to \"Start training camp\". This starts the training connection, launches the training copy and connects the camp. Use Monsters and Class and gear to configure the session after the default training room opens.\n7. To finish, return to Home and select \"Stop training camp\". The game and training connection stop together.\n\n2. Home\n\n· \"Check again\" rereads folders, version, disk space, components, permissions and port usage without modifying game files.\n· \"Repair installation\" repairs runtime components in the training copy only.\n· \"Check again\" rebuilds the local monster, equipment, skill and icon catalog without starting the game.\n· \"Rebuild copy\" deletes and recopies the training copy from the original; it asks for confirmation and is not needed for normal use.\n· A failed check includes a reason; open Logs for the underlying error.\n· Install, scan and launch progress appear inside the main button. Do not click it repeatedly while busy.\n\n3. Training Pages\n\n· Top navigation: Home, Monsters, Class and gear, Settings, Guide, Logs.\n· Monsters, Class and gear, and Settings share the bottom training bar. The main button reads \"Start training camp\" before launch, \"Enter training room\" when connected but not in a room, and \"Refresh in place\" or \"Switch boss room\" inside a room.\n· While the game is not running, monster choices, class and skills, equipment and bag, and training helpers are saved as a starting preset. After launch they are applied through game receipts; \"saved\" does not mean \"applied\".\n· No F9, Esc or Tab training hotkeys are registered in game. All training actions come from the launcher.\n\n4. Common Flow\n\n1. Open Adventurer's Camp and choose the original game.\n2. On first use select \"Install training camp\" and wait for checks, installation and resource scanning.\n3. Open Monsters, choose a target, then choose training difficulty and spawn location in the bottom bar.\n4. Choose \"Switch boss room\" to load the target's boss module room, or \"Refresh in place\" to stay in the current room.\n5. Select \"Start training camp\" at the bottom right. Inside a room the main button becomes \"Refresh in place\" or \"Switch boss room\".\n6. Use \"Restart run\", \"Reset position\", \"Clear monsters\", \"Reset state\" or \"Recover attack\" when needed.\n7. Stop from Home with \"Stop training camp\".\n\n5. Paths and Logs\n\n· Prefer plain English paths for the game and the app; Chinese characters and special symbols can confuse path handling.\n· Logs can be refreshed, opened in their folder, or cleared. If launch fails, read the last error first.\n· After a game-version change, the original folder, training copy and local scan cache may need updating. Follow the Home checks and rescan or rebuild when needed.\n\n6. FAQ\n\n· Invalid original folder: choose the full game folder containing DungeonCrawler, or let the app find it again.\n· Training copy failed: select \"Repair installation\"; use \"Rebuild copy\" only when the copy must be recreated from the original.\n· Scan failed: select \"Check again\" and open Logs. Scanning never starts the game.\n· Game running but training pages do nothing: wait for \"Training connection\"; if another program holds it, close that program and select \"Check again\".\n· Blocked by firewall or antivirus: allow Adventurer's Camp and the training copy, then check again.\n· Local service not ready: the launcher aborts the launch; check Logs instead of repeatedly clicking Start.\n· To confirm the game is connected: check the \"Game status\" badge and the bottom main button. Only a real game receipt proves the preset was applied.\n· There is no F9 panel hotkey in the current version; the training pages are inside the launcher.\n",
  "en:training": "Adventurer's Camp · Panel Manual\n\nPositioning\n\n· This is an external launcher plus a local training bridge. It is not a private server, an official server, PVP, an economy system or an independent World.\n· It reuses the original classes, equipment, monsters, AI, skills and combat inside an isolated NoAC training copy; the original folder is not modified by training.\n· The game does not register training hotkeys. F9, Esc and Tab are no longer used for the panel. All training actions are in the launcher pages.\n· You can edit the original class, skills, perks, memory slots, equipment and training helpers.\n\n\n1. Home\n\nGame folders\n· \"Original game\" is the copy source; \"Training copy\" is the actual training folder.\n· By default a separate copy is created next to the original; you can choose another folder and select \"Save folders\".\n· Choose a complete game folder, not just Binaries or Paks.\n\nChecks and maintenance\n· Checks cover game version, disk space, training connection, training copy, game components, system permissions and folder write permission.\n· \"Check again\" only reads state; it does not modify the game.\n· \"Repair installation\" repairs components in the training copy only.\n· \"Check again\" rebuilds the local monster, equipment, skill and icon catalog without starting the game. Use it after a game-version or resource-folder change.\n· \"Rebuild copy\" deletes and recopies the training copy from the original; confirm it in the dialog.\n\nRight-hand launch area\n· Not installed: the main button is \"Install training camp\". It prepares the copy, installs components, verifies and scans as needed.\n· Ready: \"Start training camp\".\n· Running: \"Stop training camp\", which stops both the game and the training connection.\n· Install, scan and launch progress is inside the main button. Scanning never starts the game.\n\n\n2. Monsters\n\nCatalog\n· The search box filters monsters by name.\n· \"Monster type\" filters bosses, mini-bosses or normal monsters.\n· Cards show the monster image and name; click a card to select the target.\n· After selection, the bottom bar shows \"Training difficulty\": Common, Elite or Nightmare.\n\nSpawn location\n· \"In place\": spawn the target in the current room.\n· \"Boss room\": load the selected target's boss module room first, then spawn.\n· The main button follows the state: Start training camp before launch; Enter training room when connected but outside a room; Refresh in place or Switch boss room inside a room.\n\nSession actions\n· Restart run: restart the current training target.\n· Reset position: move the player and current training group back to the recorded position without changing health or equipment.\n· Clear monsters: clear the current training monsters and corpses; keep the player inventory.\n· Reset state: clear temporary skills, effects, cooldowns and action locks without changing class, equipment, position or monsters.\n· Recover attack: try to end a stuck attack state without skipping cooldowns; disabled outside a room.\n\nMonster health\n· The launcher does not have a separate health panel.\n· Enable \"Monster health bar\" in Settings → Training helpers to show the current training monster's name and health in the in-game HUD. This is an in-game display, not a launcher page.\n· The bar may hide when no target exists or while changing rooms.\n\n\n3. Class and Gear\n\nClass and skills\n· Choose an original class on the left, then choose 4 perks, 2 skills and the matching spell/music memory slots.\n· Click a slot to open its card picker; right-click a selected slot to clear it. Choices already used in the same group are disabled.\n· While disconnected the button reads \"Save class preset\" and only saves the starting preset. While connected it reads \"Apply class preset\" and submits through the local bridge; a game receipt is authoritative.\n· Changing class rebuilds skills and perks from the scanned class defaults. It does not provide custom skill values or private-server skills.\n\nEquipment slots\n· The equipment panel keeps two weapon sets, body slots, pouches and quick slots. Use \"1 / 2\" to switch weapon sets; pouches and quick slots are display-only.\n· Click an equipment slot to lock the matching slot filter in Equipment and bag; choose \"Browse all\" to unlock.\n· Item cards can be searched by name and filtered by slot and rarity; affixes are generated/edited after selection.\n· While disconnected, \"Save starting item\" only saves a starting selection. While connected, \"Equip selected\" sends the equipment command.\n· With no slot locked, the page offers \"Add to bag\" and \"Equip item\".\n· Right-click an equipped slot: while disconnected it removes the starting item; while connected it tries to unequip to the bag. The game receipt is authoritative.\n\nSaved loadouts\n· \"Save current loadout\" saves a named snapshot; the \"Saved loadouts\" dropdown lists artifact sets and custom loadouts.\n· \"Equip\" applies the selected loadout; \"Restore to bag\" is only available for game-saved loadouts while connected.\n· A starting preset and a named loadout are different: saved does not mean already equipped in game.\n\n\n4. Settings\n\nTraining helpers\n· Invulnerable, Auto heal, Auto recover attack, Endless training, Infinite consumables and Monster health bar can be toggled independently.\n· Player speed and Monster speed use dropdowns. While disconnected they are saved into the starting preset; while connected they are submitted.\n· Infinite consumables is off by default; keep it off when you need to drop equipment normally.\n· Auto recover attack is automatic; Recover attack in the bottom bar is manual. Neither skips cooldowns.\n\nAppearance\n· Language: Simplified Chinese / English.\n· Dark mode: switch the interface theme.\n\nLauncher / Software updates\n· Current version, update route (Automatic / GitHub / Server fallback), Check for updates, and Apply update.\n· Updates cannot be applied while the training camp is running; stop it first.\n\n\n5. Logs\n\n· Refresh logs reads the latest unified log.\n· Open log folder opens the local folder.\n· Clear logs only clears the shown/log file; it does not reset training configuration.\n· When launch, scan or connection fails, read the last error and the adjacent stage first.\n\n\n6. FAQ\n\nMonster does not move, spawn, or react to attacks\n1. Stop attacking and wait 1–2 seconds.\n2. Select Clear monsters.\n3. If the character is also stuck, select Reset state; select Reset position if you need to return.\n4. If it persists, reselect the target, optionally switch boss room, then refresh in place once.\n\nDouble boss or previous boss not cleared\n1. Select Clear monsters first.\n2. If needed, select Switch boss room to reload the target room.\n3. Select one boss and click Refresh in place once; do not click repeatedly.\n4. If it still occurs, restart the camp and keep the logs.\n\nEquipment cannot be dropped or comes back\n1. Open Settings → Training helpers.\n2. Turn off Infinite consumables.\n3. Drop the item again in the game inventory.\n\nWhy are there no F9 / Esc / Tab panel hotkeys\n· The current version does not register training hotkeys in game. Training pages, monster selection, equipment and helpers are in the launcher. In-game shortcuts have been removed.\n\nWhy is there no private server, offline server or damage test\n· The tool only puts original monsters/bosses into a training copy and reuses original combat. It does not provide private-server gameplay, economy, quests, PVP or custom skill values. It is not an independent server.\n\nWhy is the catalog still unavailable after scanning\n· Confirm the original/training-copy folders, then select Check again. If scanning fails, open Logs; do not use an old catalog as the current version.\n",
  "en:architecture": "Adventurer's Camp · How It Works\n\nIn One Sentence\n\nCopy the original game into a separate NoAC training copy; training happens only inside that copy. The launcher handles local checks, resource scanning, the training connection and the game bridge, while the original folder stays unchanged.\n\n\nFull Flow\n\n1. Choose the original: Home finds the full original game folder automatically, or you choose it manually. The training copy is created next to the original by default, or in another folder you choose.\n2. Prepare the copy: the first \"Install training camp\" creates the training copy as needed. The original is only a copy source and is not modified by training.\n3. Install components: the launcher writes only the required runtime components, UE4SS/Lua/native bridge files and configuration into the training copy.\n4. Scan local resources: the scanner reads the selected game folder and builds the local monster, equipment, skill and icon catalog. Scanning does not start the game.\n5. Save the starting preset: class, skills, equipment, training helpers and spawn location selected while disconnected are saved as a starting preset. They are not claimed as applied.\n6. Launch: start the training connection, then the training copy. The launcher connects to the camp through the local command bridge and opens the default training room.\n7. Train: monsters and bosses spawn only inside the training copy. Room and target actions come from the training bar; no official server is contacted.\n8. Stop: \"Stop training camp\" on Home stops both the game and the training connection.\n\n\nMain Parts\n\n· Launcher: external WebView2 pages for Home checks, resource scanning, install/repair, start/stop, training pages, logs and updates.\n· Local service: a Node.js local login/service process that runs only on this machine and is not exposed to the internet.\n· Training bridge: the launcher sends training commands through a local named pipe to the in-game Lua/native components and updates pages from state receipts.\n· In-game components: reuse the original SpawnMonster, GAS, AI, hit, damage and death logic; there is no second combat system.\n· Scanner: reads only the local game resources and current profile, producing a compact catalog and icon cache bound to the version, path and resource fingerprint.\n\n\nIsolation and Boundaries\n\n· The original folder is read-only; after copying, installation, scanning and training only modify the separate training copy, launcher configuration and local cache, never the original folder.\n· Training does not connect to official game services and does not provide official accounts, official assets or an official server.\n· The current training is hosted by the original Tutorial/local authority, not an independent World or community server. It does not provide PVP, an economy, quests or custom skill values.\n· The game does not register training hotkeys; all training actions are sent from the launcher pages.\n· A broken training copy can be rebuilt from the original. Rebuilding deletes the current copy and requires confirmation in the dialog.\n· Infinite consumables can interfere with dropping equipment normally; turn it off in Settings → Training helpers when needed.\n\n\nRooms and Spawning\n\n· After launch, the default training room opens. Choose \"In place\" in the bottom \"Spawn location\" to spawn the target in the current room.\n· Choose \"Boss room\" to load the selected monster's boss module room, then spawn the target.\n· \"Enter training room\" is used when the game is connected but the character has not entered the training room.\n· Restart run, Reset position, Clear monsters, Reset state and Recover attack apply to the current training session; see the Panel Manual for their differences.\n\n\nWhy It Is Designed This Way\n\n· Original stays safe: the original folder is not modified by training.\n· Rebuildable: if the copy is damaged, recopy it from the original without affecting the original.\n· Local execution: the service, scanner and command bridge run locally; no official server is contacted.\n· Clean stop: Stop training camp stops both the game and the training connection, avoiding leftover processes.\n· Previewable configuration: a starting preset can be saved before launch and is confirmed by game receipts after launch.\n",
  "en:disclaimer": "Adventurer's Camp · Disclaimer\n\nUsing means agreeing: any act of downloading, installing, using or distributing this software is deemed to mean that you have read, understood and unconditionally agreed to all contents of this disclaimer. If you do not agree, please stop using it immediately and delete this software.\n\n1. Nature of the Software\n\nAdventurer's Camp is a third-party, player-made tool and has no affiliation, association, authorization, endorsement or cooperation of any form with Ironmace, \"Dark and Darker\" or its developers, publishers or agents.\nThis tool is for personal study, research and entertainment purposes only. The software does not provide official accounts, official services or online game assets; whether a specific release carries a fixed game copy is governed by that release's notes. Users must ensure their use complies with local law and the game's terms. The author does not operate or sell any official game service.\n\n2. Game Account Risk (Please Read Carefully)\n\nAll risks and consequences of any account penalty caused by using this tool are borne solely by the user, including but not limited to: temporary or permanent account bans, restrictions on trading/auction house/party features, login restrictions or forced disconnection, and lowered account credit or reputation.\nThe game's official agreements may prohibit third-party tools; users must confirm compliance themselves and bear all consequences arising from this.\n\n3. Feature and Usage Risks\n\nThis tool copies the game directory locally, scans the game resources selected by the user, writes runtime files into the training copy, and starts local runtime components and the training copy. Changes in the game version, permissions, firewall, antivirus, port occupation or operational mistakes may cause copy failure, scan failure, installation failure, game crashes, or loss of saves or virtual property.\nLocal resource scanning reads only the game folders and workspace actively selected by the user, does not start the game and does not connect to official servers; results are stored locally. Back up your saves, settings and important data before use; the author does not guarantee that data can be recovered.\nPlease obtain this software only from official channels; modified versions downloaded from unofficial channels may contain malicious code, and the author bears no responsibility for any losses caused thereby.\n\n4. License and Restrictions\n\nThis software is for personal, non-commercial, lawful use only. It must not be used for illegal acts, infringement, undermining game fairness, harming the rights of others or violating the game's terms; copyright and license notices in the software must not be deleted or hidden.\nThird-party open-source components included in and relied upon by this software are provided under their respective licenses; this disclaimer does not limit the rights those licenses grant you.\n\n5. User Responsibility and Indemnity\n\nUsers must themselves ensure that their use complies with local laws, the game's terms and third-party rights. Minors should use it with the consent and guidance of a guardian.\nClaims, penalties or losses against third parties caused by the user's violation of the above provisions, misuse of the software or operational mistakes are borne by the user; to the extent permitted by law, the user agrees to indemnify the author for reasonable losses incurred as a result.\n\n6. Data and Accuracy\n\nData displayed by this tool may come from local game files, scan caches, command receipts or local logs and may be delayed, erroneous or outdated. The author does not guarantee the accuracy, completeness or timeliness of the data, and the related content does not constitute any game, trading or investment advice.\n\n7. Intellectual Property\n\nIntellectual property such as names, art and data appearing in the game belongs to Ironmace or its licensors; the name and icon of this software are the author's brand identifiers.\n\n8. Privacy\n\nThis tool does not collect or upload personal information; settings, scan caches, logs and run records are stored only on the local machine. No other personal data is read except local paths, game folders and the software workspace actively selected by the user.\n\n9. Limitation of Liability (Maximum Extent)\n\nThis software is provided \"AS IS\", and the author makes no express or implied warranties, including but not limited to merchantability, fitness for a particular purpose and non-infringement. There is no warranty that the software is error-free, uninterrupted or virus-free, nor that it is compatible with your system or game version.\nTo the maximum extent permitted by law, the author is not liable for any direct, indirect, incidental, special or punitive damages caused by the use of or inability to use this software, including but not limited to loss of profits, loss of data, hardware damage and loss of game accounts.\n\n10. Updates and Effect of Terms\n\nThis disclaimer takes effect from the release date of this software version. The author reserves the right to modify this disclaimer at any time, and updates take effect without further notice; continued use is deemed acceptance of the updated terms.\nIf any provision is held invalid or unenforceable, the remaining provisions remain in effect. This disclaimer constitutes the complete agreement between the parties regarding the use of this software and supersedes prior related statements. The author's failure to exercise a right under this disclaimer does not constitute a waiver of that right.\n\nFinal reminder: using third-party tools always involves unknown risks. If you value your game account highly, use it with caution; for any problem arising from using this tool, stop using it immediately, but the author assumes no obligation to compensate.\n"
};

/* ===== Local host bridge ===== */
const uiText = (zh, en) => document.documentElement.lang === 'en' ? en : zh;
const hostApi = (() => {
  'use strict';
  const transport = window.chrome?.webview;
  const pending = new Map();
  const subscribers = new Map();
  let id = 0;
  transport?.addEventListener('message', ({data}) => {
    if (data?.type === 'event') {
      for (const listener of subscribers.get(data.name) || []) listener(data.data);
      return;
    }
    if (data?.type !== 'reply') return;
    const entry = pending.get(data.id);
    if (!entry) return;
    pending.delete(data.id);
    clearTimeout(entry.timer);
    if (data.ok) entry.resolve(data.result); else entry.reject(new Error(data.error));
  });
  return Object.freeze({
    available: !!transport,
    request(method, params = {}) {
      if (!transport) return Promise.reject(new Error(uiText('请从“冒险者营地”启动器打开这个功能。', 'Open this feature from the Adventurer\'s Camp launcher.')));
      return new Promise((resolve, reject) => {
        const requestId = ++id;
        const timer = setTimeout(() => {
          pending.delete(requestId);
          reject(new Error(uiText('本地服务没有响应，这次操作没有重发。', 'The local service did not respond; the action was not resent.')));
        }, 180000);
        pending.set(requestId, {resolve, reject, timer});
        try { transport.postMessage(JSON.stringify({id:requestId, method, params})); }
        catch (error) { clearTimeout(timer); pending.delete(requestId); reject(error); }
      });
    },
    on(name, listener) {
      if (!subscribers.has(name)) subscribers.set(name, new Set());
      const set = subscribers.get(name);
      set.add(listener);
      return () => set.delete(listener);
    }
  });
})();
/* ===== Catalog parser ===== */
/* Scanner contract: src/app/launcher/core/offline_resources.cpp and scanner models; no game data embedded. */
const catalogApi = (() => {
  'use strict';
  const names = ['主武器', '副武器', '头部', '胸部', '手部', '腿部', '脚部', '项链', '背部', '装饰', '左戒指', '右戒指', '主武器', '副武器'];
  const types = ['Primary', 'Secondary', 'Head', 'Chest', 'Hands', 'Legs', 'Foot', 'Necklace', 'Back', 'Sash', 'Ring', 'Ring', 'Primary', 'Secondary'];
  const slotDefinitions = names.map((label, index) => Object.freeze({index, label, key: 'Type.Item.Slot.' + types[index]}));
  const rarityOrder = Object.freeze(['Poor','Common','Uncommon','Rare','Epic','Legend','Unique','Artifact']);
  const grades = ['Common','Elite','Nightmare'];
  const gradeRanks = new Map([
    ['普通级别',0],['普通',0],['Common Grade',0],['Type.Monster.Grade.Common',0],
    ['精锐级别',1],['精英',1],['Elite Grade',1],['Type.Monster.Grade.Elite',1],
    ['梦魇级别',2],['噩梦',2],['Nightmare Grade',2],['Type.Monster.Grade.Nightmare',2]
  ]);
  const monsterRanks = new Map([
    ['首领怪物',0],['首领',0],['Boss Monster',0],['Type.Monster.Class.Boss',0],
    ['次级首领怪物',1],['次级首领',1],['Sub Boss Monster',1],['Type.Monster.Class.SubBoss',1],
    ['普通怪物',2],['普通',2],['Normal Monster',2],['Type.Monster.Class.Normal',2]
  ]);
  const monsterRank = kind => monsterRanks.get(kind) ?? 3;
  function families(rows,keyOf,rankOf){
    const groups=new Map(), byVariant=new Map();
    for(const row of rows){
      const key=keyOf(row);
      let group=groups.get(key);
      if(!group){group={variants:[]};groups.set(key,group);}
      group.variants.push(row);byVariant.set(row.id,group);
    }
    for(const group of groups.values()){
      group.variants.sort((a,b)=>rankOf(a)-rankOf(b));
      Object.assign(group,group.variants[0]);
    }
    return {groups:[...groups.values()],byVariant};
  }
  function parse(text) {
    const source = typeof text === 'string' ? JSON.parse(text) : text;
    if (!source || source.schema !== 1 || typeof source.build !== 'string' || typeof source.fingerprint !== 'string' || !source.fingerprint || !source.models) throw new Error('文件不是受支持的本地扫描目录（schema 1）。');
    function rows(name, header) {
      const content = source.models[name];
      if (typeof content !== 'string') throw new Error('目录缺少 ' + name);
      const lines = content.replace(/\r/g, '').split('\n');
      if (lines.shift() !== header) throw new Error('目录表头不受支持：' + name);
      return lines.filter(line => line.trim()).map(line => line.split('\t'));
    }
    const properties = Object.create(null);
    for (const row of rows('panel-property-pools.tsv', 'DARKERLAB_POOLS_V2')) {
      if (row.length < 5 || !row[0] || !row[1] || !row[2] || !row[3].trim() || !row[4].trim()) throw new Error('属性池记录不完整。');
      const minimum = Number(row[3]), maximum = Number(row[4]);
      if (!Number.isSafeInteger(minimum) || !Number.isSafeInteger(maximum) || minimum > maximum) throw new Error('属性池原始范围无效：' + row[0]);
      const pool = properties[row[0]] || (properties[row[0]] = []);
      if (pool.some(entry => entry.key === row[1])) throw new Error('属性池中存在重复属性：' + row[0]);
      pool.push({key: row[1], name: row[2], minimum, maximum});
    }
    const ids = new Set();
    const items = [];
    for (const row of rows('panel-items.tsv', 'DARKERLAB_ITEMS_V2')) {
      if (row.length < 9 || !row[0] || !row[8]) throw new Error('物品记录缺少原始标识或槽位。');
      if (ids.has(row[0])) throw new Error('目录中存在重复物品：' + row[0]);
      ids.add(row[0]);
      items.push({id: row[0], name: row[1] || row[0], rarity: row[4], rarityLabel: row[7] || row[4], slotType: row[8], poolIds: (row[9] || '').split('|').filter(Boolean)});
    }
    if (!items.length) throw new Error('扫描目录中没有带槽位的物品。');
    const monsterRows = rows('panel-monsters.tsv','DARKERLAB_MONSTERS_V2').map(([id,name,kind,grade,,scene])=>({id,name:name||id,kind:monsterRank(kind),grade:grade||'',scene:scene||'',difficulty:gradeRanks.get(grade)??grades.length}));
    const monsterFamilies=families(monsterRows,monster=>{
      const suffix=grades[monster.difficulty],tail='_'+suffix;
      const base=suffix&&monster.id.endsWith(tail)?monster.id.slice(0,-tail.length):monster.id;
      return monster.kind+'\t'+base;
    },monster=>monster.difficulty);
    monsterFamilies.groups.sort((a,b)=>a.kind-b.kind);
    const itemFamilies=families(items,item=>{
      const rank=rarityOrder.indexOf(item.rarity),tail=`_${rank+1}001`;
      const base=rank>=0&&item.id.endsWith(tail)?item.id.slice(0,-tail.length):item.id;
      // Named artifacts retain their identity instead of inheriting the base item's name.
      return `${item.slotType}\t${item.rarity==='Artifact'?item.id:base}`;
    },item=>rarityOrder.indexOf(item.rarity));
    const classes = rows('panel-classes.tsv', 'DARKERLAB_CLASSES_V2').map(row => ({id:row[0],name:row[1]||row[0],index:Number(row[2])}));
    const abilities = Object.create(null);
    let classId = '';
    for (const line of String(source.models['panel-abilities-all.tsv'] || '').replace(/\r/g,'').split('\n')) {
      if(line.startsWith('class=')){classId=line.slice(6).trim();abilities[classId] ||= Object.create(null);continue;}
      if(!classId||line.startsWith('#'))continue;
      const row=line.split('\t');if(row.length<5||!['skill','perk','spell','music','shift'].includes(row[0]))continue;
      (abilities[classId][row[0]] ||= []).push({id:row[4],name:row[3],available:row[1]==='1'});
    }
    return {version: source.build, fingerprint: source.fingerprint, items, properties, monsterFamilies, itemFamilies, classes, abilities, defaults:source.classDefaults||{}, raw:source};
  }
  return Object.freeze({parse, slotDefinitions: Object.freeze(slotDefinitions), rarityOrder});
})();

/* ===== Custom select ===== */
const choiceApi = (() => {
  'use strict';
  let menu, retiring;
  const reducedMotion=matchMedia('(prefers-reduced-motion: reduce)');
  function retire(){if(retiring){retiring.animation?.cancel();retiring.list.remove();retiring=null;}}
  reducedMotion.addEventListener('change',()=>{if(reducedMotion.matches){menu?.animation?.finish();retire();}});
  function motion(list,frames){
    if(reducedMotion.matches)return null;
    const css=getComputedStyle(document.documentElement);
    return list.animate(frames,{duration:parseFloat(css.getPropertyValue('--motion-fast')),easing:css.getPropertyValue('--ease-out').trim()});
  }
  function close(){
    retire();if(!menu)return;
    const {trigger,list,animation,upwards}=menu;menu=null;
    trigger.setAttribute('aria-expanded','false');trigger.removeAttribute('aria-activedescendant');trigger.removeAttribute('aria-controls');
    const current=getComputedStyle(list),opacity=current.opacity,transform=current.transform;animation?.cancel();
    list.removeAttribute('id');for(const option of list.children)option.removeAttribute('id');
    list.inert=true;list.setAttribute('aria-hidden','true');list.style.pointerEvents='none';
    const exit=motion(list,[{opacity,transform},{opacity:0,transform:`translateY(${upwards?4:-4}px)`}]);
    if(!exit){list.remove();return;}
    const record={list,animation:exit};retiring=record;
    void exit.finished.then(()=>{list.remove();if(retiring===record)retiring=null;},()=>{});
  }

  function highlight(index) {
    const { trigger, list } = menu;
    index = Math.max(0, Math.min(list.children.length - 1, index));
    list.children[menu.index].classList.remove('active');
    const item = list.children[index];
    menu.index = index;
    item.classList.add('active');
    trigger.setAttribute('aria-activedescendant', item.id);
    if (item.offsetTop < list.scrollTop) list.scrollTop = item.offsetTop;
    else if (item.offsetTop + item.offsetHeight > list.scrollTop + list.clientHeight) {
      list.scrollTop = item.offsetTop + item.offsetHeight - list.clientHeight;
    }
  }

  function open(trigger) {
    close();retire();
    const choices = JSON.parse(trigger.dataset.choices);
    const list = document.createElement('div');
    list.id = 'choice-list';
    list.className = 'choice-list';
    list.popover = 'manual';
    list.setAttribute('role', 'listbox');
    const labelId = trigger.getAttribute('aria-labelledby');
    if (labelId) list.setAttribute('aria-labelledby', labelId);
    else list.setAttribute('aria-label', trigger.getAttribute('aria-label') || trigger.textContent);
    let selected = 0;
    for (const [index, [value, label]] of choices.entries()) {
      const option = document.createElement('div');
      option.id = `choice-${index}`;
      option.className = 'choice-option';
      option.dataset.choiceIndex = index;
      option.setAttribute('role', 'option');
      const checked = String(value) === trigger.value;
      option.setAttribute('aria-selected', checked);
      if (checked) selected = index;
      option.textContent = label;
      list.append(option);
    }
    (trigger.closest('dialog') || document.getElementById('app')).append(list);
    const rect = trigger.getBoundingClientRect();
    const below = innerHeight - rect.bottom - 12, above = rect.top - 12;
    const upwards = below < Math.min(264, above);
    const width = Math.min(innerWidth - 16, Math.max(180, rect.width));
    list.style.width = `${width}px`;
    list.style.left = `${Math.max(8, Math.min(rect.left, innerWidth - width - 8))}px`;
    list.style.maxHeight = `${Math.min(264, upwards ? above : below)}px`;
    if (upwards) list.style.bottom = `${innerHeight - rect.top + 6}px`;
    else list.style.top = `${rect.bottom + 6}px`;
    list.showPopover();
    const animation=motion(list,[{opacity:0,transform:`translateY(${upwards?6:-6}px) scaleY(.98)`},{opacity:1,transform:'none'}]);
    if(animation)void animation.finished.catch(()=>{});
    menu={trigger,list,choices,index:0,search:'',lastKey:0,animation,upwards};
    trigger.setAttribute('aria-controls', list.id);
    trigger.setAttribute('aria-expanded', 'true');
    highlight(selected);
    list.style.transformOrigin=upwards?'bottom':'top';
  }

  function choose(index) {
    const { trigger, choices } = menu;
    const value = String(choices[index][0]);
    close();
    if (trigger.value === value) return;
    trigger.value = value;
    trigger.firstElementChild.textContent = choices[index][1];
    trigger.dispatchEvent(new Event('change', { bubbles: true }));
  }

  document.addEventListener('click', event => {
    const option = event.target.closest('[data-choice-index]');
    if (menu && option && menu.list.contains(option)) { choose(Number(option.dataset.choiceIndex)); return; }
    const trigger = event.target.closest('.select');
    if (!trigger || trigger.disabled || menu?.trigger === trigger) close();
    else open(trigger);
  });
  document.addEventListener('mousedown', event => {
    if (menu?.list.contains(event.target)) event.preventDefault();
  });
  document.addEventListener('focusin', event => {
    if (menu && event.target !== menu.trigger) close();
  });
  document.addEventListener('scroll', event => {
    if (menu && event.target !== menu.list) close();
  }, true);
  window.addEventListener('resize', close);
  document.addEventListener('keydown', event => {
    const trigger = event.target;
    if (!trigger.matches('.select') || trigger.disabled || event.isComposing) return;
    const key = event.key, expanded = menu?.trigger === trigger;
    if (expanded && key === 'Tab') { close(); return; }
    if (expanded && key === 'Escape') { event.preventDefault(); close(); return; }
    const move = ['ArrowDown', 'ArrowUp', 'Home', 'End', 'PageUp', 'PageDown'].includes(key);
    const commit = key === 'Enter' || key === ' ';
    const type = key.length === 1 && !event.ctrlKey && !event.altKey && !event.metaKey;
    if (!move && !commit && !type) return;
    event.preventDefault();
    if (!expanded) open(trigger);
    const { index, choices } = menu;
    if (commit) { if (expanded) choose(index); return; }
    if (key === 'Home' || key === 'End') highlight(key === 'Home' ? 0 : choices.length - 1);
    else if (key === 'ArrowDown' || key === 'ArrowUp') { if (expanded) highlight(index + (key === 'ArrowDown' ? 1 : -1)); }
    else if (key === 'PageDown' || key === 'PageUp') highlight(index + (key === 'PageDown' ? 8 : -8));
    else {
      const text = key.toLocaleLowerCase(), now = performance.now();
      const previous = now - menu.lastKey < 600 ? menu.search : '';
      menu.search = previous === text ? text : previous + text;
      menu.lastKey = now;
      for (let n = 0; n < choices.length; n++) {
        const next = (index + (menu.search.length === 1 ? 1 : 0) + n) % choices.length;
        if (choices[next][1].toLocaleLowerCase().startsWith(menu.search)) { highlight(next); break; }
      }
    }
  });

  return {close,beforeRender(container){if(menu&&container.contains(menu.trigger))close();}};
})();
/* ===== Application ===== */
(() => {
  'use strict';
  const host = hostApi, api = catalogApi;
  const $ = selector => document.querySelector(selector);
  const esc = value => String(value ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  const routes = {home:['训练营','Training camp'], solo:['单机模式','Solo mode'], mods:['外置模块','External modules'], monsters:['怪物训练','Monsters'], equipment:['职业与装备','Class and gear'], settings:['设置','Settings'], guide:['使用必读','Guide'], logs:['运行日志','Logs']};
  const soloModule=()=>((s&&s.config&&s.config.Modules)||[]).find(m=>m&&m.id==='solo');
  const soloAvailable=()=>{const m=soloModule();return !!(m&&m.available);};
  const iconPaths = {
    home:'M3 10 12 3l9 7v10H3z',logs:'M5 4h14v16H5z M8 8h8m-8 4h8m-8 4h5',
    monsters:'M12 1v4m0 14v4M1 12h4m14 0h4 M12 3a9 9 0 1 1 0 18 9 9 0 1 1 0-18z M12 8a4 4 0 1 1 0 8 4 4 0 1 1 0-8z',
    equipment:'M12 2l8 4v6c0 4-4 8-8 10-4-2-8-6-8-10V6z',
    settings:'M2 7h4m6 0h10M2 17h10m6 0h4 M9 4a3 3 0 1 1 0 6 3 3 0 1 1 0-6z M15 14a3 3 0 1 1 0 6 3 3 0 1 1 0-6z',
    guide:'M4 4h16v16H4z M9 4v16m3-12h5m-5 4h5',
    mods:'M4 4h7v7H4zM13 4h7v7h-7zM4 13h7v7H4zM13 13h7v7h-7z',
    server:'M4 5h16v6H4zM4 13h16v6H4z M7 8h.01M7 16h.01',
    save:'M5 4h12l2 2v14H5z M8 4v6h8V4 M8 14h8v6H8z',
    user:'M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8z M4 21a8 8 0 0 1 16 0',
    refresh:'M20 12a8 8 0 0 1-13.8 5.5M4 12a8 8 0 0 1 13.8-5.5 M18 2v5h-5 M6 22v-5h5',
    chevron:'m6 9 6 6 6-6',folder:'M2 6h7l2 2h11v12H2z',plus:'M5 12h14m-7-7v14',
    swords:'M3 3l5 1 10 10-4 4L4 8z M13 19l6-6 M16 16l4 4 M18 22l4-4 M12 8l4-4 5-1-1 5-4 4 M8 12l-2 2 M12 16l-2 2 M5 13l6 6 M8 16l-4 4 M2 18l4 4',
    inspect:'m9 11 2 2 4-4 M7 4h10v15H7z M10 4V2h4v2',copy:'M7 7h13v13H7z M4 16H3V3h13v1',
    scan:'M8 3H4v4m12-4h4v4m-4 14h4v-4M8 21H4v-4M4 12h16',check:'m5 12 4 4L19 6',play:'M8 4v16l12-8z',link:'M9 7H7a5 5 0 0 0 0 10h2m6-10h2a5 5 0 0 1 0 10h-2m-7-5h8',
    minimize:'M5 12h14',maximize:'M5 5h14v14H5z',restore:'M3 8h13v13H3z M8 5V3h13v13h-2',close:'m6 6 12 12M18 6 6 18'
  };
  const icon = key => `<svg class="icon" viewBox="0 0 24 24" aria-hidden="true" focusable="false" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="${iconPaths[key]}"/></svg>`;
  const art = name => window.DARKERLAB_ART?.[name] || '';
  const campArt=`<img class="camp-banner" src="${art('camp-banner.webp')}" alt="">`;
  const help = {usage:['使用教程','User guide'],training:['面板手册','Panel manual'],architecture:['工作原理','Architecture'],disclaimer:['免责声明','Disclaimer']};
  const slotNames = ['Main hand','Off hand','Head','Chest','Hands','Legs','Feet','Necklace','Back','Sash','Left ring','Right ring','Main hand','Off hand'];
  const gearSlots = [2,7,3,9,8,10,11,4,5,6];
  const weaponGroups = [[0,1],[12,13]];
  const slotArt = {7:'slot-neck.webp',9:'slot-sash.webp',10:'slot-ring.webp',11:'slot-ring.webp'};
  let mountedSlotImages = new WeakSet();
  // A different token makes older game runtimes reject group 2 instead of writing group 1.
  const secondWeaponTokens = ['set2-main','set2-off'];
  const slotToken = slot => secondWeaponTokens[slot-12] ?? String(slot);
  const presetSlot = token => secondWeaponTokens.includes(token) ? 12+secondWeaponTokens.indexOf(token) : Number(token);
  const toggles = [['guard','guard','无敌免伤','Invulnerable'],['auto_heal','autoheal','自动回复','Auto heal'],['auto_recover','autorecover','自动恢复攻击','Auto recover attack'],['repeat_training','repeat','无限训练模式','Endless training'],['infinite_stackables','infinite','无限消耗品','Infinite consumables'],['monster_healthbar','monster-healthbar','怪物血条','Monster health bar']];
  const speedOptions = Array.from({length:20},(_,i)=>[(2-i/10).toFixed(1),(2-i/10).toFixed(1)+' ×']);
  const defaultSettings = {guard:true,auto_heal:true,auto_recover:false,repeat_training:true,infinite_stackables:false,monster_healthbar:true,player_speed:'1.0',monster_speed:'1.0'};
  const modelKeys = ['panel-items.tsv','panel-property-pools.tsv','panel-monsters.tsv','panel-classes.tsv','panel-boss-rooms.tsv','panel-abilities-all.tsv'];
  const s = {config:{}, flow:{}, route:'home', manual:'usage', manuals:{}, state:{}, models:{}, checks:[], logText:'', images:new Map(), scan:null, scanProgress:{}, catalog:null, preset:{}, pathDraft:null, loadout:'', loadoutName:'', update:null, builtin:[], filters:{monsters:{},inventory:{}}, fit:null, progress:{}, careerDirty:false, settingsDirty:false, soloSummary:null, modFilter:'all', modQuery:'', modBusy:false};
  let actionPending = false, observer, catalogTail, navSignature, windowSignature, initializing = false, taskResultPending = false;
  const loadoutsStorageKey='darkerlab.namedLoadouts';
  let namedLoadouts=[];
  let weaponSet=0;
  const reducedMotion=matchMedia('(prefers-reduced-motion: reduce)'), animations=new Map();
  const indicators=new WeakMap();
  let mainMarkup='', viewKey='', dialogClosing=false, selectionFrame=0;
  const selectionTrack='<span class="selection-indicator" aria-hidden="true"></span>';
  const catalogBatch=48, catalogViews=new Map(), mountedCatalogs=new WeakMap(), emptyItems=[];
  const preferenceKey='darkerlab.catalogChoices';
  let preferences={};
  /* ===== Persisted view choices ===== */
  function restoreChoices(){
    try{const saved=JSON.parse(localStorage.getItem(preferenceKey));if(saved&&typeof saved==='object'&&!Array.isArray(saved))preferences=saved;}catch{preferences={};}
    for(const [kind,keys] of [['monsters',['kind','selected']],['inventory',['slotType','rarity','selected']]])for(const key of keys){
      const value=preferences[kind]?.[key];if(typeof value==='string')s.filters[kind][key]=value;
    }
  }
  function rememberChoices(){
    const {monsters,inventory}=s.filters;
    const {kind,selected:monster}=monsters,{slotType,selected:item,rarity}=inventory;
    preferences.monsters={kind,selected:monster};preferences.inventory={slotType,rarity,selected:item};
    try{localStorage.setItem(preferenceKey,JSON.stringify(preferences));}catch(error){toast(t('未能记住目录选择：','Could not remember catalog choices: ')+error.message,true);}
  }
  const trainingRoutes=new Set(['monsters','equipment','settings']);
  let trainingBarMarkup='';
  let spawnModeTarget = '';
  const isBossTarget = target => s.catalog?.monsterFamilies?.byVariant.get(target)?.kind === 0;
  const defaultSpawnMode = target => isBossTarget(target) ? 'boss' : 'current';
  const spawnMode = () => {
    const target = monsterTarget();
    if (target !== spawnModeTarget) {
      spawnModeTarget = target;
      s.spawnModeOwner = '';
      s.spawnMode = '';
    }
    if (!isBossTarget(target)) return 'current';
    if (target && s.spawnModeOwner === target && (s.spawnMode === 'boss' || s.spawnMode === 'current')) return s.spawnMode;
    return defaultSpawnMode(target);
  };
  const zhPlain = text => String(text)
    .replace(/游戏已回执/g, '操作完成')
    .replace(/游戏回执/g, '游戏里的实际结果')
    .replace(/状态回执/g, '游戏返回的状态')
    .replace(/命令回执/g, '游戏返回的结果')
    .replace(/回执/g, '结果')
    .replace(/切换 Boss 房/g, '切换到首领房')
    .replace(/Boss/g, '首领')
    .replace(/BOSS/g, '首领')
    .replace(/GitHub/g, '官方更新源')
    .replace(/本地 C\+\+ 大厅服务/g, '本地大厅服务')
    .replace(/本地 C\+\+ 服务/g, '本地服务')
    .replace(/C\+\+ /g, '')
    .replace(/SQLite 存档/g, '本地存档')
    .replace(/SQLite/g, '本地数据库')
    .replace(/\s*DarkerLab 网络规则/g, '本软件的网络规则')
    .replace(/DarkerLab/g, '本软件')
    .replace(/并以“-NoAC”结尾/g, '并自动生成')
    .replace(/独立的 NoAC 训练副本/g, '独立的训练副本')
    .replace(/独立 NoAC 训练副本/g, '独立训练副本')
    .replace(/NoAC\s*/g, '')
    .replace(/mods\/example-\*/g, '模组目录中的示例')
    .replace(/mods\//g, '模组目录')
    .replace(/runtime\/mods-disabled\.json/g, '本地配置文件')
    .replace(/manifest\.json/g, '模组清单')
    .replace(/UE4SS\/Lua\/native/g, '游戏运行组件')
    .replace(/Lua\/native/g, '运行组件')
    .replace(/UE4SS/g, '游戏运行组件')
    .replace(/WebView2/g, '界面窗口')
    .replace(/Node\.js/g, '本机服务')
    .replace(/SpawnMonster/g, '原版刷怪')
    .replace(/DungeonCrawler/g, '游戏主程序')
    .replace(/Binaries 或 Paks/g, '游戏程序或资源目录')
    .replace(/PVP/g, '玩家对战')
    .replace(/World/g, '独立世界')
    .replace(/GAS/g, '技能系统')
    .replace(/\bHUD\b/g, '游戏画面')
    .replace(/简体中文 \/ English/g, '简体中文 / 英文')
    .replace(/铁锤端（Blacksmith）/g, '铁锤端')
    .replace(/Steam、/g, '')
    .replace(/、VPN/g, '')
    .replace(/\bprofile\b/g, '版本配置')
    .replace(/Tutorial\/本地 authority/g, '原版训练模式')
    .replace(/F9\s*\/\s*Esc\s*\/\s*Tab/g, '快捷键')
    .replace(/F9、Esc、Tab/g, '快捷键')
    .replace(/F9、Esc 和 Tab/g, '快捷键')
    .replace(/F9、Esc/g, '快捷键')
    .replace(/\bF9\b|\bEsc\b|\bTab\b/g, '快捷键')
    .replace(/\bAI\b/g, '怪物行为')
    .replace(/本机训练桥/g, '游戏内辅助组件')
    .replace(/训练桥/g, '游戏内辅助组件')
    .replace(/命名管道/g, '内部通信')
    .replace(/整图重载/g, '重新载入地图')
    .replace(/开局预设/g, '启动设置')
    .replace(/开局配置/g, '启动设置')
    .replace(/与 Ironmace、《Dark and Darker》及其开发者、发行商、代理商/g, '与本游戏及其开发商、发行商、代理商')
    .replace(/归 Ironmace 或其授权方所有/g, '归其权利人所有')
    .replace(/（AS IS）/g, '');
  function t(zh,en) { return s.config.Language === 'en' ? en : zhPlain(zh); }
  const tr = pair => t(...pair);
  const slotName = i => t(api.slotDefinitions[i].label,slotNames[i]);
  const weaponGroupName = i => t('武器组 '+(i+1),'Weapon set '+(i+1));
  const slotTitle = i => i<2||i>=12 ? `${weaponGroupName(i>=12?1:0)} · ${slotName(i)}` : slotName(i);
  const secondWeaponsAvailable = () => !live() || /^DARKERLAB_EQUIPMENT_V3\r?\n/.test(s.models['panel-equipment.tsv']||'');
  function typeName(key) { const slot=api.slotDefinitions.find(row=>row.key===key); return slot?.index===10?t('戒指','Ring'):slot?slotName(slot.index):key.split('.').at(-1); }
  const live = () => !!s.connected;
  const offline = () => !!s.scan && !live() && !s.scanBusy;
  const ready = () => s.consent && !actionPending && !s.busy && !s.sequence;
  const playable = () => ready() && live() && s.state.has_player==='1';
  const canEdit = () => ready() && (offline() || playable());
  const setupBusy=()=>!!s.flow.active||!!s.scanBusy;
  const actionProgress=()=>s.scanBusy&&s.scanProgress&&s.scanProgress.total>0?s.scanProgress:s.progress&&s.progress.total>0?s.progress:null;
  const actionPercent=progress=>progress?Math.round(100*Math.max(0,Math.min(1,progress.current/progress.total))):0;
  const busyStageLabel=()=>{const stage=s.scanBusy?'scan':s.flow.stage;const labels={check:['正在检查游戏与目录','Checking game and folders'],copy:['正在准备训练副本','Preparing training copy'],components:['正在安装训练组件','Installing training components'],verify:['正在验证安装','Verifying installation'],scan:['正在扫描本机资源','Scanning local assets'],service:['正在启动训练副本','Starting training game'],game:['正在启动训练副本','Starting training copy'],connect:['正在连接训练营','Connecting to camp']};return t(...(labels[stage]||['正在准备','Preparing']));};
  const campReady=()=>!!s.flow.ready&&!setupBusy()&&!s.pathDraft;
  function selectedMonsterName(){
    const id=monsterTarget();
    return id?(s.catalog?.monsterFamilies?.byVariant.get(id)?.name||id):'';
  }
  function launchAction(){
    const home=s.route==='home',busy=!!s.busy||setupBusy(),installed=campReady(),inRoom=live()&&s.state.has_player==='1';
    const progress=actionProgress(),percent=actionPercent(progress),pct=percent?` ${percent}%`:'';
    const mode=home?null:spawnMode();
    const monster=home?'':selectedMonsterName();
    let label;
    if(home)label=busy?busyStageLabel():s.running?t('停止训练营','Stop training camp'):installed?t('启动训练营','Start training camp'):t('安装训练营','Install training camp');
    else if(busy)label=busyStageLabel();
    else if(!live())label=monster?t('启动并训练 · ','Start and train · ')+monster:campReady()?t('启动训练营','Start training camp'):t('安装训练营','Install training camp');
    else if(!inRoom)label=monster?t('进入房间并训练 · ','Enter and train · ')+monster:t('进入训练房间','Enter training room');
    else if(s.route==='monsters'||s.route==='equipment')label=monster?t('切换怪物 · ','Switch monster · ')+monster:t('切换怪物','Switch monster');
    else label=mode==='boss'?t('切换 Boss 房','Switch boss room'):t('原地刷新','Refresh in place');
    const canStart=home?!busy&&ready():!busy&&ready()&&(live()?(!inRoom||!!monster):!s.running&&!setupBusy());
    return {home,busy,label,iconKey:home?(s.running?'close':installed?'swords':'copy'):'swords',disabled:!canStart,percent,pct};
  }
  function launchMarkup(id,className,action=launchAction()){
    return `<button type="button" id="${id}" class="button ${className}${action.home&&s.running?' danger':''}${action.busy&&!s.running?' is-busy':''}${action.percent>0&&action.busy?' is-progressing':''}" data-action="camp" ${action.disabled?'disabled':''}><span class="button-fill" aria-hidden="true"><span class="button-sheen"></span><span class="button-edge"></span></span>${icon(action.iconKey)}<span class="action-label"><span class="action-text">${esc(action.label)}</span><span class="action-percent" data-action-percent>${action.pct}</span></span></button>`;
  }
  const call = (method,params) => host.request(method,params);
  const send = command => call('training.send',{command});
  const batch = commands => call('training.batch',{commands});
  const button = (text,action,{role='',disabled=false,attrs=''}={}) => `<button type="button" class="button ${role}" data-action="${action}" ${disabled?'disabled':''} ${attrs}>${esc(text)}</button>`;
  const labeled = (layout,id,label,control) => `<div class="${layout}"><span class="label" id="${esc(id)}-label">${esc(label)}</span>${control(`aria-labelledby="${esc(id)}-label"`)}</div>`;
  const input = (id,value='',attrs='') => `<input class="input" id="${id}" value="${esc(value)}" ${attrs}>`;
  const numberInput = (id,value,attrs,disabled=false,split=false) => {
    const step=(direction,label,key)=>`<button type="button" class="number-step" data-step="${direction}" aria-label="${esc(label)}" ${disabled?'disabled':''}>${icon(key)}</button>`;
    return split?`<div class="number-field split">${step(-1,t('减少','Decrease'),'minimize')}${input(id,value,`type="number" step="1" ${attrs} ${disabled?'disabled':''}`)}${step(1,t('增加','Increase'),'plus')}</div>`:`<div class="number-field">${input(id,value,`type="number" step="1" ${attrs} ${disabled?'disabled':''}`)}<span class="number-steps">${step(-1,t('减少','Decrease'),'minimize')}${step(1,t('增加','Increase'),'plus')}</span></div>`;
  };
  const toggleInput = (id,checked,disabled,attrs) => `<input class="toggle-control" type="checkbox" role="switch" id="${id}" ${attrs} ${checked?'checked':''} ${disabled?'disabled':''}>`;
  const select = (id,choices,value,attrs='') => {
    const current=choices.find(([key])=>String(key)===String(value))||choices[0];
    return `<button class="select" type="button" role="combobox" id="${id}" value="${esc(current?.[0])}" data-choices="${esc(JSON.stringify(choices))}" aria-expanded="false" aria-haspopup="listbox" ${attrs} ${choices.length<2?'disabled':''}><span>${esc(current?.[1])}</span>${icon('chevron')}</button>`;
  };
  const option = label => [['',label]];
  function segments(id,label,choices,value,locked=false){
    const selectedIndex=Math.max(0,choices.findIndex(([key])=>key===value));
    return `<div id="${id}" class="tabs segments" role="radiogroup" aria-label="${esc(label)}">${selectionTrack}${choices.map(([key,text,rarity],index)=>`<button id="${id}-${index}" type="button" class="tab" role="radio" aria-checked="${index===selectedIndex}" tabindex="${index===selectedIndex?0:-1}" data-action="segment" data-value="${esc(key)}" ${rarity?`data-rarity="${esc(rarity)}"`:''} ${locked||choices.length<2?'disabled':''}>${esc(text)}</button>`).join('')}</div>`;
  }
  const blank = text => `<div class="empty-state">${esc(text)}</div>`;
  const row = content => `<div class="action-row">${content}</div>`;
  const section = (heading,content,description='') => `<section class="section"><div><h2 class="section-heading">${esc(heading)}</h2>${description?`<p class="section-description">${esc(description)}</p>`:''}</div>${content}</section>`;
  const lookupItem = id => s.catalog?.items.find(item=>item.id===id);
  const lookupClass = id => s.catalog?.classes.find(cls=>cls.id===id);
  const idRefs = value => [...new Set(JSON.stringify(value ?? '').match(/Id_[A-Za-z0-9_]+/g) || [])];
  function itemWearable(id, classId) {
    const raw = s.catalog?.raw, item = raw?.items?.[id];
    if (!item || !classId) return true;
    for (const requirementId of idRefs(item.Requirement)) {
      const allowed = idRefs(raw.requirements?.[requirementId]?.ClassRequirements);
      if (allowed.length && !allowed.includes(classId)) return false;
    }
    return true;
  }
  const unavailable = () => s.scanBusy ? t('正在扫描本机资源…','Scanning local game resources…') : t('等待本机资源扫描或游戏目录','Waiting for a local scan or live game catalog');
  const selected = (kind) => s.filters[kind].selected || '';
  const monsterKinds=[['首领','Boss'],['副首领','Sub-boss'],['普通','Normal'],['未分类','Unclassified']];
  const monsterGrades=[['普通级别','Common'],['精英级别','Elite'],['梦魇级别','Nightmare']];
  const monsterTarget=()=>s.catalog?.monsterFamilies.byVariant.has(selected('monsters'))?selected('monsters'):'';
  function monsterDifficulty(){
    const target=monsterTarget();
    const tokens=['Common','Elite','Nightmare'];
    const family=s.catalog?.monsterFamilies?.byVariant.get(target);
    const choices=family?family.variants.map(variant=>[variant.id,monsterGrades[variant.difficulty]?tr(monsterGrades[variant.difficulty]):variant.grade||variant.id,tokens[variant.difficulty]||'Common']):option(t('全部','All'));
    return segments('monster-difficulty',t('训练难度','Training difficulty'),choices,target);
  }
  function fail(zh,en) { throw new Error(t(zh,en)); }
  function animate(node,frames,speed='normal'){
    animations.get(node)?.cancel();
    if(reducedMotion.matches)return Promise.resolve();
    const css=getComputedStyle(document.documentElement);
    const animation=node.animate(frames,{duration:parseFloat(css.getPropertyValue('--motion-'+speed)),easing:css.getPropertyValue('--ease-out').trim()});
    animations.set(node,animation);
    return animation.finished.finally(()=>{if(animations.get(node)===animation)animations.delete(node);});
  }
  function enter(node){if(node){const current=animations.has(node)?getComputedStyle(node):null;const first=current?{opacity:Math.max(.35,Number(current.opacity)),transform:current.transform}:{opacity:0,transform:'translateY(8px)'};void animate(node,[first,{opacity:1,transform:'none'}]).catch(()=>{});}}
  reducedMotion.addEventListener('change',()=>{if(reducedMotion.matches)for(const animation of animations.values())animation.finish();});
  function patchChildren(parent,next){
    let current=parent.firstChild;
    while(next.firstChild){
      const fresh=next.firstChild;
      if(!current){parent.append(fresh);continue;}
      const after=current.nextSibling;
      if(current.nodeType!==fresh.nodeType||current.nodeName!==fresh.nodeName||(current.nodeType===1&&(current.id!==fresh.id||current.getAttribute('data-item')!==fresh.getAttribute('data-item'))))current.replaceWith(fresh);
      else if(current.nodeType===3){if(current.data!==fresh.data)current.data=fresh.data;fresh.remove();}
      else {
        if(!current.classList.contains('selection-indicator')){
          for(let i=current.attributes.length-1;i>=0;i--){
            const name=current.attributes[i].name;
            if(!fresh.hasAttribute(name)&&!(name==='src'&&fresh.matches('img[data-image]'))&&!(name==='open'&&current instanceof HTMLDetailsElement))current.removeAttribute(name);
          }
          for(const attr of fresh.attributes)if(current.getAttribute(attr.name)!==attr.value)current.setAttribute(attr.name,attr.value);
          if(current instanceof HTMLInputElement){if(current.type==='checkbox')current.checked=fresh.checked;else if(current!==document.activeElement&&current.value!==fresh.value)current.value=fresh.value;}
          if(!current.hasAttribute('data-catalog'))patchChildren(current,fresh);
        }
        fresh.remove();
      }
      current=after;
    }
    while(current){const after=current.nextSibling;current.remove();current=after;}
  }
  function updateMarkup(node,html){const template=document.createElement('template');template.innerHTML=html;patchChildren(node,template.content);}
  function updateSelections(){
    for(const group of document.querySelectorAll('.tabs,.nav-group,.top-nav')){
      const active=group.querySelector('[aria-selected="true"],[aria-current="page"],[aria-checked="true"]'),indicator=group.querySelector('.selection-indicator');
      if(!indicator)continue;
      indicator.hidden=!active;if(!active||!group.clientWidth)continue;
      const next={x:active.offsetLeft,y:active.offsetTop,width:active.offsetWidth,height:active.offsetHeight};
      let previous=indicators.get(group);
      group.classList.add('has-indicator');
      if(group.classList.contains('segments')&&previous?.active!==active){
        if(next.x<group.scrollLeft)group.scrollLeft=next.x;
        else if(next.x+next.width>group.scrollLeft+group.clientWidth)group.scrollLeft=next.x+next.width-group.clientWidth+4;
      }
      if(previous&&previous.x===next.x&&previous.y===next.y&&previous.width===next.width&&previous.height===next.height){previous.active=active;continue;}
      if(previous&&animations.has(indicator)){const box=indicator.getBoundingClientRect(),base=group.getBoundingClientRect();previous={x:box.left-base.left+group.scrollLeft-group.clientLeft,y:box.top-base.top+group.scrollTop-group.clientTop,width:box.width};}
      indicators.set(group,{...next,active});
      indicator.style.width=next.width+'px';indicator.style.height=next.height+'px';indicator.style.left=next.x+'px';indicator.style.top=next.y+'px';
      if(previous)void animate(indicator,[{transform:`translate(${previous.x-next.x}px,${previous.y-next.y}px) scaleX(${previous.width/next.width})`},{transform:'none'}]).catch(()=>{});
    }
  }
  function scheduleSelections(){if(!selectionFrame)selectionFrame=requestAnimationFrame(()=>{selectionFrame=0;updateSelections();});}
  function plainZh(value){return s.config.Language==='en'?String(value||''):zhPlain(value);}
  function plainError(message){
    let text=String(message||'').replace(/\r/g,'').trim();
    text=text.replace(/(?:\.\.\.\/|\/)?[^\s:]*\.(?:lua|cpp|h|js):\d+:\s*/g,'').replace(/^[:\s]+|[:\s]+$/g,'').trim();
    if(!text||!/[\u4e00-\u9fff]/.test(text))return t('操作没有成功，请查看“运行日志”了解详情。','The operation did not succeed; see Logs for details.');
    return plainZh(text);
  }
  function toast(message,error=false){
    if(error)message=plainError(message);
    const region=$('#toast-region');if(!region)return;
    const node=document.createElement('div');
    node.className='toast';node.setAttribute('role',error?'alert':'status');
    const text=document.createElement('span');text.className='toast-message';text.textContent=message;node.append(text);
    const dismiss=()=>{node.classList.add('leaving');const remove=()=>node.remove();node.addEventListener('animationend',remove,{once:true});setTimeout(remove,260);};
    if(error){
      const close=document.createElement('button');close.type='button';close.className='toast-close';close.setAttribute('aria-label',t('关闭提示','Dismiss notification'));close.textContent='×';close.addEventListener('click',dismiss);node.append(close);
    }
    region.append(node);
    while(region.children.length>3)region.firstElementChild.remove();
    if(!error)setTimeout(dismiss,4000);
  }
  /* ===== Shared shell, navigation and rendering ===== */
  function updateChrome(){
    document.documentElement.lang=s.config.Language==='en'?'en':'zh-CN';
    const brand=$('#brand-name');if(brand)brand.textContent=t('冒险者营地','Adventurer\'s Camp');
    const author=$('#author');if(author)author.textContent=t('作者：DarkerLab','Author: DarkerLab');
    document.documentElement.dataset.theme=s.config.DarkMode===false?'light':'dark';
    const navKey=[document.documentElement.lang,soloAvailable()?'1':'0'].join('/');
    if(navSignature!==navKey){
      const focusedNav=document.activeElement?.closest('.nav-item')?.closest('.top-nav');
      navSignature=navKey;
      $('.top-nav').innerHTML=selectionTrack+Object.keys(routes).map(nav).join('');
      $('.top-nav').setAttribute('aria-label',t('页面导航','Page navigation'));
      focusedNav?.querySelector('[aria-current="page"]')?.focus({preventScroll:true});
    }
    for(const link of document.querySelectorAll('.nav-item')){if(link.hash==='#'+s.route)link.setAttribute('aria-current','page');else link.removeAttribute('aria-current');}
    const windowKey=[s.config.Language,s.maximized].join('/');
    if(windowSignature!==windowKey){
      windowSignature=windowKey;
      const controls=[['minimize',t('最小化','Minimize')],['maximize',s.maximized?t('还原','Restore'):t('最大化','Maximize')],['close',t('关闭','Close')]];
      for(const [action,label] of controls){
        const control=$(`[data-window="${action}"]`);
        control.setAttribute('aria-label',label);control.title=label;
        control.innerHTML=icon(action==='maximize'&&s.maximized?'restore':action);
      }
    }
    const connection=$('#connection');
    const soloRunning=!!s.running&&!!(s.config&&s.config.soloMode);
    connection.textContent=live()?t('游戏状态 · 已连接','Game status · Connected'):s.running?(soloRunning?t('游戏状态 · 单机运行中','Game status · Solo running'):t('游戏状态 · 连接中','Game status · Connecting')):t('游戏状态 · 未启动','Game status · Not started');
    connection.className='badge '+(live()||soloRunning?'success':s.running?'warning':'');
  }
  function nav(key){return `<a class="nav-item" href="#${key}"${s.route===key?' aria-current="page"':''}>${icon(key)}<span>${esc(tr(routes[key]))}</span></a>`;}
  function renderTrainingBar(){
    const footer=$('#training-bar');footer.hidden=!trainingRoutes.has(s.route);if(footer.hidden)return;
    const mode=spawnMode(),available=ready(),inRoom=live()&&s.state.has_player==='1';
    const location=segments('spawn-mode',t('生成位置','Spawn location'),[['current',t('原地刷新','In place')],['boss',t('切换 Boss 房','Boss room')]],mode,!isBossTarget(monsterTarget()));
    const actions=button(t('重开本轮','Restart run'),'reset',{disabled:!inRoom||!available||s.state.can_reset!=='1'})+button(t('重置位置','Reset position'),'reset-position',{disabled:!inRoom||!available||s.state.can_reset_position!=='1'})+button(t('清除怪物','Clear monsters'),'clear',{disabled:!inRoom||!available||s.state.can_clear!=='1'})+button(t('重置状态','Reset state'),'reset-state',{disabled:!inRoom||!available});
    const recoveryHelp=t('尝试结束卡住的技能，不跳过冷却。重置状态还会清除临时效果和冷却。','Try ending a stuck ability without skipping cooldowns. Reset state also clears temporary effects and cooldowns.');
    const recover=button(t('恢复攻击','Recover attack'),'recover-attack',{disabled:!inRoom||!available,attrs:`title="${esc(recoveryHelp)}"`});
    const action=launchAction();
    const markup=`<div class="training-secondary">${s.route==='monsters'?monsterDifficulty():''}${location}${actions}${recover}</div>${launchMarkup('training-action','training-launch',action)}`;
    if(markup!==trainingBarMarkup){updateMarkup(footer,markup);trainingBarMarkup=markup;}
    const launchButton=footer.querySelector('#training-action');
    if(launchButton)launchButton.style.setProperty('--action-progress',String(action.percent/100));
  }
  function render(){
    updateChrome();
    const main=$('#main-content'),nextKey=s.route==='guide'?'guide/'+s.manual:s.route;
    const label=tr(routes[s.route]);if(main.getAttribute('aria-label')!==label)main.setAttribute('aria-label',label);
    const changed=nextKey!==viewKey,routeChanged=nextKey.split('/')[0]!==viewKey.split('/')[0];
    main.classList.toggle('catalog-page',['monsters','equipment','logs','guide'].includes(s.route));
    main.classList.toggle('home-page',s.route==='home');
    const markup=({home,monsters,equipment,logs,settings,guide,solo:soloPage,mods:modsPage})[s.route]();
    if(markup!==mainMarkup){
      const active=document.activeElement,activeId=main.contains(active)?active.id:'';
      const scroll=main.scrollTop,grid=main.querySelector('[data-catalog]');
      choiceApi.beforeRender(main);
      updateMarkup(main,markup);mainMarkup=markup;
      main.scrollTop=routeChanged?0:scroll;
      if(grid&&!grid.isConnected)releaseCatalog(grid);
      for(const image of main.querySelectorAll('[data-image]'))if(!mountedSlotImages.has(image)){mountedSlotImages.add(image);void attachImage(image);}
      if(changed&&s.route==='guide')$('#manual-content').scrollTop=0;
      if(routeChanged&&s.route==='equipment')$('#equipment-panel').scrollTop=0;
      if(activeId&&active!==document.activeElement){const replacement=document.getElementById(activeId);if(replacement&&!replacement.disabled)replacement.focus({preventScroll:true});}
    }
    updateHomeActionProgress();
    syncCatalog(main);
    renderTrainingBar();
    if(changed)enter(routeChanged?main:main.querySelector('[role="tabpanel"]'));
    viewKey=nextKey;scheduleSelections();
  }
  function loadTrainingCatalog(){
    if(!s.consent||s.busy||setupBusy()||s.catalog||live()||s.running||!['monsters','equipment'].includes(s.route))return;
    if(!(s.config.TargetPath||s.config.SourcePath)||s.flow.error)return;
    void call('catalog.scan',{force:false}).catch(error=>toast(error.message,true));
  }
  async function refreshModules(){
    try{
      const result=await call('app.modules');
      if(Array.isArray(result.modules)){s.config={...s.config,Modules:result.modules};if(s.route==='mods')render();return true;}
      return false;
    }catch(error){toast(error.message,true);return false;}
  }
  async function loadSoloSummary(){
    if(s.soloLoading)return;
    s.soloLoading=true;
    try{
      const result=await call('solo.summary');
      s.soloSummary=result&&typeof result==='object'?result:{ok:false,error:t('读取单机存档失败。','Failed to read solo save data.')};
    }catch(error){s.soloSummary={ok:false,error:error.message};}
    finally{s.soloLoading=false;if(s.route==='solo')render();}
  }
  function route(){
    const key=location.hash.slice(1);let next=Object.hasOwn(routes,key)?key:'home';
    if(next!==s.route&&s.consent)closeDialog(true);
    s.route=next;render();
    if(s.consent&&next==='logs')void loadLogs();
    if(s.consent&&next==='mods')void refreshModules();
    if(s.consent&&next==='solo')void loadSoloSummary();
    if(next==='guide')void loadManual(s.manual);
    loadTrainingCatalog();
  }
  /* ===== Pages ===== */
  function formatBytes(value){
    let bytes=Math.max(0,Number(value)||0);
    if(bytes<1024)return bytes+' B';
    const units=['KB','MB','GB'];let unit=0;
    while(bytes>=1024&&unit<units.length-1){bytes/=1024;unit++;}
    return bytes.toFixed(bytes>=10?0:1)+' '+units[unit];
  }
  const soloMapLabels={
    'crypt-vault':['遗忘城堡','Forgotten Castle'],
    'goblin-pit':['哥布林洞穴','Goblin Cave'],
    'ice-bridge':['冰霜洞穴','Ice Cavern'],
    'ship-graveyard':['沉船墓地','Ship Graveyard'],
  };
  const soloClassLabels=['','法师','盗贼','游侠','战士','牧师','野蛮人','吟游诗人','邪术师','德鲁伊','术士'];
  const soloClassLabelsEn=['','Wizard','Rogue','Ranger','Fighter','Cleric','Barbarian','Bard','Warlock','Druid','Sorcerer'];
  const soloMapName=id=>soloMapLabels[id]?t(...soloMapLabels[id]):String(id||'—');
  const soloClassName=id=>{const n=Number(id)||0;return n>0&&n<soloClassLabels.length?t(soloClassLabels[n],soloClassLabelsEn[n]):t('未知职业','Unknown class');};
  const soloDifficultyName=id=>id==='highroller'?t('豪客赛','High Roller'):id==='normal'?t('普通模式','Normal'):'—';
  function soloActionState(){
    const running=!!s.running,busy=!!s.busy,available=soloAvailable();
    const percent=actionPercent(s.progress&&s.progress.total>0?s.progress:null);
    const label=busy?(running?t('正在停止单机模式…','Stopping solo mode…'):t('正在启动单机模式…','Starting solo mode…')):running?t('停止单机游戏','Stop solo game'):t('启动单机模式','Start solo mode');
    return {running,busy,available,percent,label,disabled:busy||(!running&&(!available||!s.consent))};
  }
  function soloLaunchMarkup(){
    const st=soloActionState();
    return `<button type="button" id="solo-action" class="button camp-action solo-launch${st.running?' danger':''}${st.busy?' is-busy':''}${st.percent>0&&st.busy?' is-progressing':''}" data-action="${st.running?'solo-stop':'solo-start'}" ${st.disabled?'disabled':''}><span class="button-fill" aria-hidden="true"><span class="button-sheen"></span><span class="button-edge"></span></span>${icon(st.busy?'scan':st.running?'close':'play')}<span class="action-label"><span class="action-text">${esc(st.label)}</span><span class="action-percent" data-action-percent>${st.percent>0&&st.busy?' '+st.percent+'%':''}</span></span></button>`;
  }
  function soloPage(){
    const available=soloAvailable(),running=!!s.running,busy=!!s.busy;
    const summary=s.soloSummary&&typeof s.soloSummary==='object'?s.soloSummary:null;
    const dbOk=!!(summary&&summary.ok===true);
    const selected=summary&&summary.selected&&typeof summary.selected==='object'?summary.selected:null;
    const charCount=summary&&Number.isFinite(Number(summary.characterCount))?Number(summary.characterCount):0;
    const tables=summary?.catalog?.tables||{};
    const itemCount=Number(tables.catalog_items)||0;
    const monsterCount=Number(tables.catalog_monsters)||0;
    const selectedMap=summary?.mapId||'';
    const difficulty=summary?.difficulty||'';
    const heroState=!available?{tone:'error',label:t('模块不可用','Module unavailable')}:busy?{tone:'warning',label:running?t('正在停止…','Stopping…'):t('正在启动…','Starting…')}:running?{tone:'success',label:t('游戏运行中','Game running')}:{tone:'accent',label:t('待启动','Ready to start')};
    const steps=[
      {iconKey:'mods',label:t('单机模块就绪','Solo module ready'),detail:available?t('core/solo 与地图适配已部署','core/solo and map adapters deployed'):t('未找到单机模块文件','Solo module files missing'),state:available?'done':'failed'},
      {iconKey:'server',label:t('启动本地大厅','Start local lobby'),detail:running?t('本地 C++ 服务与游戏进程运行中','Local C++ service and game process running'):busy?t('正在启动服务与游戏…','Starting service and game…'):t('等待启动','Waiting to start'),state:running?'done':busy?'active':'waiting'},
      {iconKey:'play',label:t('登录并进入大厅','Sign in to the lobby'),detail:running?t('登录已推进到角色选择/大厅','Login advanced to character select / lobby'):t('启动后自动等待游戏登录','Waits for game login after start'),state:running?'done':busy?'active':'waiting'},
      {iconKey:'swords',label:t('大厅与地牢流程','Lobby and dungeon flow'),detail:running?t('在游戏内选图、进图、撤离或死亡回大厅','Pick a map, enter, extract or die back to lobby in game'):t('由本地服务接管整条流程','Handled by the local service'),state:running?'active':'waiting'},
    ];
    const stepHtml=steps.map(step=>`<li data-state="${step.state}" ${step.state==='active'?'aria-current="step"':''}><span class="home-step-icon">${icon(step.state==='done'?'check':step.state==='failed'?'close':step.iconKey)}</span><span class="home-step-label"><strong>${esc(step.label)}</strong><small>${esc(step.detail)}</small></span></li>`).join('');
    const selectedHtml=selected
      ?`<strong>${esc(selected.name||t('未命名角色','Unnamed'))}</strong><span class="helper">${esc(soloClassName(selected.classId))} · ${esc(t('等级','Level'))} ${esc(selected.level||1)} · ${esc(selected.gender===2?t('女性','Female'):t('男性','Male'))}</span>`
      :`<strong>${esc(dbOk?t('尚未创建角色','No character yet'):t('等待读取…','Loading…'))}</strong><span class="helper">${esc(dbOk?t('首次进入单机会自动创建默认角色','A default character is created on first solo entry'):'')}</span>`;
    const problem=!available?`<div class="home-next-step" data-tone="error" role="status">${icon('close')}<span>${esc(t('单机模块文件缺失，请重新安装或使用完整发布包。','Solo module files are missing; reinstall or use the complete release package.'))}</span></div>`:'';
    const summaryProblem=summary&&!dbOk&&summary.error?`<p class="helper error-text">${esc(summary.error)}</p>`:'';
    const statusHint=busy?t('正在准备本机运行组件，请稍候…','Preparing local runtime components…'):running?t('游戏已启动。在游戏内完成登录与大厅流程；结束后回到这里停止本机服务。','Game is running. Finish login and lobby flow in game; return here to stop local services.'):t('启动游戏后自动跳过训练管道并进入本地大厅。','Start the game to skip the training pipeline and enter the local lobby.');
    return `<div class="solo-page">
      <section class="section solo-hero" aria-labelledby="solo-title">
        <div class="solo-hero-glow" aria-hidden="true"></div>
        <div class="solo-hero-copy">
          <span class="eyebrow">${icon('swords')}<span>${esc(t('原版流程 · 本地大厅','Vanilla flow · local lobby'))}</span></span>
          <h1 class="section-heading" id="solo-title">${esc(t('单机模式','Solo mode'))}</h1>
          <p class="section-description">${esc(t('不准备训练副本，直接启动本地 C++ 大厅服务与原版游戏：登录、角色、选图、进图、撤离与死亡全部在本机闭环。','Starts the local C++ lobby service and the original game without preparing a training copy: login, character, map pick, dungeon, extract and death stay local.'))}</p>
          <div class="meta-row">
            <span class="meta-chip" data-tone="${heroState.tone}" data-dot>${esc(heroState.label)}</span>
            <span class="meta-chip">${esc(t('本地 C++ 服务','Local C++ service'))}</span>
            <span class="meta-chip">${esc(t('SQLite 存档','SQLite saves'))}</span>
          </div>
        </div>
        <div class="solo-hero-action">
          ${soloLaunchMarkup()}
          <p class="helper">${esc(statusHint)}</p>
        </div>
      </section>
      ${problem}
      <div class="solo-grid">
        <div class="solo-column">
          <section class="section">
            <div class="flow-head"><h2 class="section-heading">${esc(t('启动流程','Launch flow'))}</h2><span class="helper">${esc(t('本机闭环','Local end-to-end'))}</span></div>
            <ol class="home-flow solo-flow" role="list">${stepHtml}</ol>
            <div class="action-row">
              ${button(t('刷新状态','Refresh status'),'solo-refresh',{role:'compact',disabled:!!s.soloLoading})}
              <a class="button compact solo-link" href="#logs">${esc(t('运行日志','Logs'))}</a>
              <a class="button compact solo-link" href="#mods">${esc(t('外置模块','External modules'))}</a>
            </div>
          </section>
          <section class="section">
            <div class="flow-head"><h2 class="section-heading">${esc(t('存档与角色','Saves & character'))}</h2><span class="helper">${esc(t('darkerlab.db','darkerlab.db'))}</span></div>
            ${summaryProblem}
            <div class="stat-grid">
              <div class="stat-card"><span class="stat-label">${esc(t('当前角色','Current character'))}</span><div class="stat-character">${selectedHtml}</div></div>
              <div class="stat-card"><span class="stat-label">${esc(t('角色档案','Characters'))}</span><strong class="stat-value">${dbOk?esc(charCount):'—'}</strong><span class="helper">${esc(t('角色、背包与仓库共存于 SQLite','Characters, bag and warehouse in SQLite'))}</span></div>
              <div class="stat-card"><span class="stat-label">${esc(t('当前地图','Selected map'))}</span><strong class="stat-value stat-value-sm">${esc(soloMapName(selectedMap))}</strong><span class="helper">${esc(soloDifficultyName(difficulty))}</span></div>
              <div class="stat-card"><span class="stat-label">${esc(t('本地目录','Local catalog'))}</span><strong class="stat-value">${dbOk?esc(itemCount):'—'}</strong><span class="helper">${esc(t(`物品 · ${monsterCount} 种怪物`,`Items · ${monsterCount} monsters`))}</span></div>
            </div>
          </section>
        </div>
        <div class="solo-column">
          <section class="section solo-scope">
            <h2 class="section-heading">${esc(t('职责边界','Responsibility boundary'))}</h2>
            <ul class="scope-list" role="list">
              <li><span class="scope-icon">${icon('server')}</span><div><strong>${esc(t('本地大厅与协议','Local lobby & protocol'))}</strong><p class="helper">${esc(t('本地 C++ 服务负责登录、大厅、选图进入、背包与仓库结算；不启动训练管道。','The local C++ service handles login, lobby, map entry, inventory and warehouse settlement; no training pipeline is started.'))}</p></div></li>
              <li><span class="scope-icon">${icon('save')}</span><div><strong>${esc(t('唯一持久存储','Single persistent store'))}</strong><p class="helper">${esc(t('角色、背包、仓库、地牢记录与模组键值都写入 darkerlab.db；桥文件只做运行期瞬时 IPC。','Characters, bags, warehouse, dungeon runs and mod key-values live in darkerlab.db; bridge files are transient runtime IPC only.'))}</p></div></li>
              <li><span class="scope-icon">${icon('mods')}</span><div><strong>${esc(t('非原版能力交给外置模块','Non-vanilla features stay in external modules'))}</strong><p class="helper">${esc(t('皮肤、额外物品、经济与任务由 mods/ 模块提供，不进入单机核心。','Skins, extra items, economy and quests are provided by mods/ and stay out of the solo core.'))}</p><a class="inline-link" href="#mods">${esc(t('管理外置模块 →','Manage external modules →'))}</a></div></li>
            </ul>
          </section>
          ${running?'':`<div class="solo-tip">${icon('inspect')}<span>${esc(t('第一次启动会准备本机运行组件并自动登录；请勿同时开启占用游戏文件的加速器或代理。','The first start prepares local runtime components and signs in automatically; avoid tools that lock game files.'))}</span></div>`}
        </div>
      </div>
    </div>`;
  }
  const MOD_ASSET_ERRORS={
    'assets directory missing':['资源目录缺失','Assets directory missing'],
    'invalid assets path':['资源路径无效','Invalid assets path'],
    'invalid mod id':['模组 ID 无效','Invalid mod ID'],
  };
  function modInfo(m,index){
    const manifestOn=m.manifestEnabled!==false;
    const runtimeOff=m.runtimeDisabled===true;
    const enabled=manifestOn&&!runtimeOff&&m.enabled!==false;
    const error=manifestOn&&!runtimeOff&&m.available===false;
    const state=error?'error':enabled?'enabled':(manifestOn?'disabled':'manifest-disabled');
    const byName=(a,b)=>String(a?.title||a?.name||a?.id||'').localeCompare(String(b?.title||b?.name||b?.id||''),s.config.Language||'zh');
    const items=(Array.isArray(m.items)?m.items:[]).slice().sort(byName);
    const systems=(Array.isArray(m.systems)?m.systems:[]).slice().sort(byName);
    const id=m.modId||String(m.id||'').replace(/^external:/,'');
    return {
      index,id,name:m.name||id,version:typeof m.moduleVersion==='string'?m.moduleVersion:'',
      author:typeof m.author==='string'?m.author:'',description:typeof m.description==='string'?m.description:'',
      statusText:typeof m.status==='string'?m.status:'',
      assets:m.assets&&typeof m.assets==='object'?m.assets:null,
      iconData:typeof m.iconDataUri==='string'?m.iconDataUri:'',
      manifestOn,runtimeOff,enabled,error,state,items,systems,
    };
  }
  function modStateLabel(info){
    if(info.state==='error')return {label:t('不可用','Unavailable'),tone:'error'};
    if(info.state==='enabled')return {label:t('已启用','Enabled'),tone:'success'};
    if(info.state==='manifest-disabled')return {label:t('清单已停用','Disabled in manifest'),tone:'warning'};
    return {label:t('已停用','Disabled'),tone:'neutral'};
  }
  function modMatchesQuery(info,query){
    if(!query)return true;
    const itemText=info.items.map(entry=>[entry?.name,entry?.id].filter(Boolean).join(' '));
    const systemText=info.systems.map(entry=>[entry?.title,entry?.name].filter(Boolean).join(' '));
    return [info.name,info.id,info.author,info.description,info.statusText,...itemText,...systemText].join(' ').toLocaleLowerCase().includes(query);
  }
  function modChips(list,max){
    const shown=list.slice(0,max).map(entry=>{
      const label=entry?.title||entry?.name||entry?.id||'';
      return `<span class="mod-chip" title="${esc(label)}">${esc(label)}</span>`;
    }).join('');
    return shown+(list.length>max?`<span class="mod-chip mod-chip-more">+${list.length-max}</span>`:'');
  }
  function modAssetsInfo(info){
    const assets=info.assets;
    if(!assets)return {text:t('无资源目录','No asset folder'),tone:''};
    const files=Number.isFinite(Number(assets.files))?Number(assets.files):0;
    const bytes=Number.isFinite(Number(assets.bytes))?Number(assets.bytes):0;
    if(assets.ok)return {text:t(`资源已暂存 · ${files} 个文件 · ${formatBytes(bytes)}`,`Assets staged · ${files} files · ${formatBytes(bytes)}`),tone:'success'};
    if(assets.error){
      const mapped=MOD_ASSET_ERRORS[assets.error]?t(...MOD_ASSET_ERRORS[assets.error]):assets.error;
      return {text:t(`资源未暂存 · ${mapped}`,`Assets not staged · ${mapped}`),tone:'warning'};
    }
    if(!info.enabled)return {text:t('停用时不复制资源','Assets are not copied while disabled'),tone:''};
    if(files)return {text:t(`资源文件 ${files} 个（下次启动暂存）`,`${files} asset files (staged on next start)`),tone:''};
    return {text:t('等待下次启动暂存资源','Staged on next start'),tone:''};
  }
  function modsPage(){
    const all=((s.config&&s.config.Modules)||[]).filter(m=>m&&m.kind==='external').map(modInfo);
    const counts={all:all.length,enabled:0,disabled:0,error:0};
    for(const info of all){
      if(info.state==='error')counts.error++;
      else if(info.state==='enabled')counts.enabled++;
      else counts.disabled++;
    }
    const query=(s.modQuery||'').trim().toLocaleLowerCase();
    const filter=s.modFilter||'all';
    const matchesFilter=info=>filter==='all'||(filter==='enabled'&&info.state==='enabled')||(filter==='disabled'&&(info.state==='disabled'||info.state==='manifest-disabled'))||(filter==='error'&&info.state==='error');
    const stateOrder={enabled:0,error:1,disabled:2,'manifest-disabled':3};
    const visible=all.filter(info=>matchesFilter(info)&&modMatchesQuery(info,query))
      .sort((a,b)=>(stateOrder[a.state]-stateOrder[b.state])||a.name.localeCompare(b.name,s.config.Language||'zh'));
    const itemTotal=all.reduce((sum,info)=>sum+info.items.length,0);
    const systemTotal=all.reduce((sum,info)=>sum+info.systems.length,0);
    const stat=(value,label,sub='')=>`<div class="mod-stat" role="listitem"><strong>${esc(value)}</strong><span>${esc(label)}</span>${sub?`<small>${esc(sub)}</small>`:''}</div>`;
    const filterChoices=[
      ['all',`${t('全部','All')} ${counts.all}`],
      ['enabled',`${t('已启用','Enabled')} ${counts.enabled}`],
      ['disabled',`${t('已停用','Disabled')} ${counts.disabled}`],
      ['error',`${t('异常','Issues')} ${counts.error}`],
    ];
    const cards=visible.map(info=>{
      const state=modStateLabel(info);
      const toggleDisabled=!info.manifestOn||!!s.busy||!!s.modBusy;
      const toggle=toggleInput(`mod-toggle-${info.index}`,info.enabled,toggleDisabled,`data-mod-toggle="${esc(info.id)}" aria-label="${esc(t(`${info.name} 启用开关`,`Enable ${info.name}`))}"`);
      const description=info.description?`<p class="mod-desc">${esc(info.description)}</p>`:'';
      let detail='';
      if(info.state==='error'){
        detail=`<p class="mod-error" role="status">${icon('close')}<span>${esc(info.statusText||t('模块不可用','Module unavailable'))}</span></p>`;
      }else if(info.state==='manifest-disabled'){
        detail=`<p class="mod-note">${icon('inspect')}<span>${esc(t('manifest.json 中 enabled=false，启用开关已被清单锁定。','enabled=false in manifest.json; the switch is locked by the manifest.'))}</span></p>`;
      }
      const registered=(info.items.length||info.systems.length)
        ?`<div class="mod-data">
            ${info.items.length?`<div class="mod-data-row"><span class="mod-data-label">${esc(t('物品','Items'))} <b>${info.items.length}</b></span><div class="mod-chip-list">${modChips(info.items,4)}</div></div>`:''}
            ${info.systems.length?`<div class="mod-data-row"><span class="mod-data-label">${esc(t('系统','Systems'))} <b>${info.systems.length}</b></span><div class="mod-chip-list">${modChips(info.systems,4)}</div></div>`:''}
          </div>`
        :`<p class="mod-empty helper">${esc(info.state==='enabled'?t('启动游戏加载本模块后会生成注册表快照。','Start the game with this module enabled to generate the registry snapshot.'):t('启用模块并在下次启动后登记物品与系统。','Enable the module and restart to register items and systems.'))}</p>`;
      const assetInfo=modAssetsInfo(info);
      const iconBlock=info.iconData?`<img src="${esc(info.iconData)}" alt="">`:icon('mods');
      return `<article class="mod-card" data-state="${info.state}" aria-labelledby="mod-title-${esc(info.id)}">
        <header class="mod-card-head">
          <span class="mod-icon" aria-hidden="true">${iconBlock}</span>
          <div class="mod-ident">
            <h2 class="mod-name" id="mod-title-${esc(info.id)}">${esc(info.name)}</h2>
            <div class="mod-meta">
              ${info.version?`<span>v${esc(info.version)}</span>`:''}
              ${info.author?`<span>${esc(info.author)}</span>`:''}
              <code>${esc(info.id)}</code>
            </div>
          </div>
          <div class="mod-control">
            <span class="meta-chip" data-tone="${state.tone}" data-dot>${esc(state.label)}</span>
            <label class="mod-switch"><span>${esc(info.manifestOn?t('启用','Enable'):t('已锁定','Locked'))}</span>${toggle}</label>
          </div>
        </header>
        ${description}${detail}
        ${registered}
        <footer class="mod-card-foot"><span class="mod-assets${assetInfo.tone?' mod-assets-'+assetInfo.tone:''}">${icon('folder')}<span>${esc(assetInfo.text)}</span></span></footer>
      </article>`;
    }).join('');
    const empty=all.length
      ?`<div class="empty-state"><strong>${esc(t('没有符合条件的模块','No matching modules'))}</strong><span>${esc(t('调整筛选条件或搜索关键词后再试。','Adjust the filter or search query and try again.'))}</span></div>`
      :`<div class="empty-state"><strong>${esc(t('还没有外置模块','No external modules yet'))}</strong><span>${esc(t('把模组目录放入 mods/（每个目录包含 manifest.json）后点「刷新列表」。','Place module folders under mods/ (each with manifest.json) and select Refresh.'))}</span></div>`;
    const notes=`<div class="mods-notes">
      <div class="launcher-settings-card"><h3>${icon('folder')}<span>${esc(t('挂载与生效','Mount & activation'))}</span></h3><p class="helper">${esc(t('模组外置在 mods/，不进入训练营和单机核心。开关写入 runtime/mods-disabled.json，下次启动加载时生效。','Modules live under mods/ outside the training camp and solo core. Switches write runtime/mods-disabled.json and apply on next start.'))}</p></div>
      <div class="launcher-settings-card"><h3>${icon('server')}<span>${esc(t('注册表与资源','Registry & assets'))}</span></h3><p class="helper">${esc(t('物品/系统来自 runtime/mod-registry.json 快照；启用模块的资源复制到 runtime/mod-assets/<id>/，只做文件拷贝，不导入 UE DataAsset/Pak。','Items and systems come from the runtime/mod-registry.json snapshot; enabled module assets are copied to runtime/mod-assets/<id>/ as plain files only.'))}</p></div>
      <div class="launcher-settings-card"><h3>${icon('inspect')}<span>${esc(t('开发规范与示例','Authoring guide & samples'))}</span></h3><p class="helper">${esc(t('12 个声明式示例位于 mods/example-*，清单、脚本接口与资源边界见 docs/模组开发/。','12 declarative samples live in mods/example-*; see docs/模组开发/ for manifests, ctx API and asset boundaries.'))}</p></div>
    </div>`;
    return `<div class="mods-page">
      <section class="section mods-head" aria-labelledby="mods-title">
        <div class="mods-head-glow" aria-hidden="true"></div>
        <div class="mods-head-copy">
          <span class="eyebrow">${icon('mods')}<span>${esc(t('声明式数据扩展','Declarative data extensions'))}</span></span>
          <h1 class="section-heading" id="mods-title">${esc(t('外置模块','External modules'))}</h1>
          <p class="section-description">${esc(t('独立挂载于 mods/ 目录，通过 manifest.json 与 ctx 数据接口接入，不修改训练营或单机核心。','Mounted independently from mods/ through manifest.json and the ctx data API, without modifying the training camp or solo core.'))}</p>
        </div>
        <div class="mods-stats" role="list">
          ${stat(counts.all,t('已安装','Installed'))}
          ${stat(counts.enabled,t('已启用','Enabled'))}
          ${stat(counts.disabled,t('已停用','Disabled'))}
          ${stat(itemTotal+systemTotal,t('注册数据','Registered'),`${t('物品','Items')} ${itemTotal} · ${t('系统','Systems')} ${systemTotal}`)}
        </div>
        <div class="mods-toolbar">
          ${input('mods-query',s.modQuery||'',`type="search" placeholder="${esc(t('搜索模块、物品或系统…','Search modules, items or systems…'))}" aria-label="${esc(t('搜索外置模块','Search external modules'))}" autocomplete="off"`)}
          ${segments('mods-filter',t('筛选模块','Filter modules'),filterChoices,filter)}
          ${button(t('刷新列表','Refresh'),'mods-refresh',{role:'compact',disabled:!!s.busy})}
        </div>
      </section>
      ${visible.length?`<div class="mods-grid">${cards}</div>`:empty}
      ${notes}
    </div>`;
  }
  function homeChecks(){
    const checks=new Map(s.checks.map(check=>[check.id,check]));
    const rows=[];
    const add=(label,ok,content,status=ok?t('通过','Pass'):t('未通过','Not passed'))=>rows.push(`<tr><th scope="row">${esc(label)}</th><td>${esc(content)}</td><td><span class="home-check-status ${ok?'check-pass':'check-install'}">${esc(status)}</span></td></tr>`);
    // Only use backend details for outcomes whose text does not include paths or raw errors.
    const show=(id,label,content,status)=>{
      const check=checks.get(id);if(check)add(label,check.ok,content?content(check):check.detail,status?.(check));
    };
    const install=check=>check.ok?undefined:t('待安装','Not installed');
    show('version',t('游戏版本','Game version'),check=>!s.config.SourcePath&&check.neutral?t('选好原版游戏目录后检查版本。','Choose the original game folder to check its version.'):check.detail);
    show('space',t('磁盘空间','Disk space'),null,check=>check.neutral?t('待选择原版','Choose original'):undefined);
    show('localService',t('训练连接','Local service'));
    const connection=checks.get('connection');
    if(connection){
      const programs=connection.programs||[];
      const hint=programs.length?t(`请关闭 ${programs.join('、')}，再检查。`,`Close ${programs.join(', ')} and check again.`):t('请重新检查；仍不通过时，查看运行日志。','Check again. If this still fails, open Logs.');
      add(t('训练连接','Training connection'),connection.ok,connection.ok?connection.detail:hint);
    }
    show('copy',t('训练副本','Training copy'),check=>check.ok?check.detail:t('副本尚未通过文件校验，请点「安装训练营」。','The copy has not passed file verification. Select Install training camp.'),install);
    show('components',t('游戏组件','Game components'),check=>check.ok?t('训练组件和运行库齐全。','Training components and runtime libraries are present.'):t('缺少训练组件或运行库，请点「安装训练营」。','Training components or runtime libraries are missing. Select Install training camp.'),install);
    show('permission',t('系统权限','System permissions'),check=>check.ok?t('已用管理员身份打开。','Running as administrator.'):t('右键软件，选「以管理员身份运行」。','Right-click the app and choose Run as administrator.'));
    show('writable',t('文件夹写入权限','Folder write permission'));
    return rows.join('');
  }
  function home(){
    const source=s.pathDraft?.source??s.config.SourcePath??'';
    const automatic=s.pathDraft?.target!==undefined?!s.pathDraft.target.trim():s.config.TargetPathDefault!==false;
    const target=automatic?(s.pathDraft?.source!==undefined?(source.trim()?source.trim().replace(/[\\/]+$/,'')+'-NoAC':''):s.config.TargetPath??''):(s.pathDraft?.target??s.config.TargetPath??'');
    const controlsDisabled=!ready()||s.running||setupBusy(),pathsDisabled=controlsDisabled;
    const compact=(text,action,disabled,attrs='')=>button(text,action,{role:'compact',disabled,attrs});
    const pathRow=(key,label,value,placeholder)=>`<div class="home-path"><label for="${key}-path">${esc(label)}</label><div class="path-row">${input(key+'-path',value,`placeholder="${esc(placeholder)}" ${key==='target'&&automatic?'readonly':''} ${pathsDisabled?'disabled':''}`)}${compact(t('选择','Browse'),'browse-'+key,pathsDisabled,`aria-label="${esc(t('选择','Browse')+' · '+label)}"`)}</div></div>`;
    const directories=pathRow('source',t('原版游戏','Original game'),source,t('自动查找，也可手动选择','Find automatically or choose a folder'))+pathRow('target',t('训练副本','Training copy'),target,t('找到原版后自动填写','Filled in after finding the original'));
    const mode=automatic?t('默认在原版旁边创建独立副本，不覆盖原版。','By default, a separate copy is created next to the original. The original is not overwritten.'):t('正在使用你选择的副本目录。','Using your chosen training-copy folder.');
    const maintenance=`${compact(t('重新检查','Check again'),'check',controlsDisabled)}${compact(t('安装修复','Repair installation'),'repair',controlsDisabled)}${compact(t('重建副本','Rebuild copy'),'rebuild',pathsDisabled)}`;
    const checks=homeChecks();
    const headings=[t('检查项','Check'),t('内容','Details'),t('状态','Status')];
    const table=`<table class="home-checks" aria-label="${esc(t('安装检查','Installation checks'))}"><thead><tr>${headings.map(label=>`<th scope="col">${esc(label)}</th>`).join('')}</tr></thead><tbody>${checks||`<tr><td colspan="3">${esc(t('打开后自动检查游戏目录和安装状态。','Game folders and installation are checked automatically.'))}</td></tr>`}</tbody></table>`;
    const savePath=s.pathDraft?row(compact(t('保存目录','Save folders'),'save-paths',pathsDisabled)):'';
    const paths=section(t('游戏目录','Game folders'),`<div class="paths">${directories}<p class="helper">${esc(mode)}</p>${savePath}</div><div class="home-details"><h3 class="section-heading">${esc(t('检查详情与维护','Checks and maintenance'))}</h3>${table}${row(maintenance)}</div>`,t('打开软件后自动查找原版，也可以手动选择。','The original game is found automatically when the app opens. You can also choose its folder.'));
    return `<div class="home-grid">${paths}${homeFlow()}</div>`;
  }
  function homeFlow(){
    const steps=[['check','inspect',t('检查游戏与目录','Check game and folders')],['copy','copy',t('准备训练副本','Prepare training copy')],['components','settings',t('安装训练组件','Install training components')],['verify','equipment',t('验证安装','Verify installation')]];
    steps.push(['scan','scan',t('扫描本机资源','Scan local assets')]);
    const setupCount=steps.length;
    steps.push(['service','play',t('启动训练连接','Start training connection')],['game','swords',t('启动训练副本','Start training copy')],['connect','link',t('连接训练营','Connect to camp')]);
    const flow=s.flow,active=steps.findIndex(([id])=>id===flow.stage);
    const connected=s.running&&live();
    const offlineScan=flow.stage==='scan'&&!flow.checked;
    const completed=connected?steps.length:flow.ready?setupCount:flow.checked?setupCount:s.checks.length?1:0;
    const reached=offlineScan?completed:Math.max(completed,active);
    const source=s.pathDraft?.source??s.config.SourcePath,target=s.pathDraft?.target??s.config.TargetPath;
    const needsSource=!source&&(!target||(!flow.checked&&s.checks.some(row=>row.id==='space'&&row.neutral&&!row.ok)));
    const blocked=s.checks.some(row=>['space','writable','connection'].includes(row.id)&&!row.ok&&!row.neutral);
    const next=flow.active||flow.error||s.running||s.busy||blocked||needsSource?-1:flow.ready&&!s.pathDraft?setupCount:s.checks.length?1:0;
    const states=steps.map(([id],index)=>index===active&&(flow.active||flow.error)?(flow.error?'failed':'active'):index<reached||(id==='scan'&&s.scan&&!s.scanBusy)?'done':index===next?'next':'waiting');
    const stepStatus={done:t('已完成','Complete'),active:t('进行中','In progress'),next:t('下一步','Next'),waiting:t('待处理','Pending'),failed:t('未完成','Incomplete')};
    const timeline=steps.map(([id,glyph,label],index)=>{
      const state=states[index];
      return `<li data-stage="${id}" data-state="${state}" ${state==='active'?'aria-current="step"':''}><span class="home-step-icon">${icon(state==='done'?'check':state==='failed'?'close':glyph)}</span><span class="home-step-label"><strong>${esc(label)}</strong><small>${esc(stepStatus[state])}</small></span></li>`;
    }).join('');
    const busy=setupBusy()||s.busy,installed=campReady();
    let summary;
    if(flow.error)summary=t('资源目录加载失败，请使用完整发布包或重新安装。','The resource catalog failed to load; use the complete release package or reinstall.');
    else if(busy)summary=t('当前任务正在运行，暂不需要操作。','The current task is running. No action needed.');
    else if(s.running)summary=connected?t('已连接。现在可以进入怪物训练或配置装备。','Connected. Open Monsters or Class and gear to continue.'):t('游戏已运行，等待连接训练营。','The game is running. Waiting for the camp connection.');
    else if(installed)summary=t('准备完毕。下一步：点「启动训练营」。','Ready. Next: select Start training camp.');
    else if(needsSource)summary=t('下一步：在左侧选择原版游戏目录。','Next: choose the original game folder on the left.');
    else if(blocked&&!s.pathDraft)summary=t('请先处理左侧未通过的目录、磁盘或连接检查。','Resolve the folder, disk or connection checks that did not pass.');
    else summary=t('下一步：点「安装训练营」准备副本和组件。','Next: select Install training camp to prepare the copy and its components.');
    const guidance=!flow.error&&!busy&&!s.running&&installed
      ?`<div class="home-next-step" data-tone="ready" role="status">${icon('swords')}<span>${t('准备完毕：去 ','Ready: open ')}<a href="#monsters">${esc(t('怪物训练','Monsters'))}</a>${t('选怪物，或去 ',' to choose a monster, or ')}<a href="#equipment">${esc(t('职业与装备','Class and gear'))}</a>${t('配装；用下方主按钮继续训练。',' to gear up; use the main button below to continue.')}</span></div>`
      :`<div class="home-next-step" data-tone="${flow.error?'error':busy?'busy':s.running?'running':'next'}" role="status">${icon(flow.error?'close':busy?'scan':installed?'swords':'copy')}<span>${esc(summary)}${flow.error?` <a href="#logs">${esc(t('查看运行日志','Open Logs'))}</a>`:''}</span></div>`;
    const primary=launchMarkup('camp-action','camp-action');
    const cancel=(s.busy||s.scanBusy)&&!s.running?button(t('取消任务','Cancel task'),'cancel',{role:'compact'}):'';
    return `<section class="section camp-panel" aria-label="${esc(t('训练营进度','Training camp progress'))}"><div class="camp-hero">${campArt}</div><div class="camp-steps"><ol class="home-flow" role="list">${timeline}</ol></div><div class="camp-now">${guidance}</div><div class="home-primary">${primary}${cancel}</div></section>`;
  }
  function updateHomeActionProgress(){
    if(s.route!=='home')return;
    const button=$('#camp-action');if(!button)return;
    const action=launchAction();
    button.style.setProperty('--action-progress',String(action.percent/100));
    button.classList.toggle('is-progressing',action.percent>0&&action.busy);
    button.classList.toggle('is-busy',action.busy&&!s.running);
    button.classList.toggle('danger',!!s.running);
    if(button.disabled!==action.disabled)button.disabled=action.disabled;
    const text=button.querySelector('.action-text');if(text&&text.textContent!==action.label)text.textContent=action.label;
    const label=button.querySelector('[data-action-percent]');if(label)label.textContent=action.percent?` ${action.percent}%`:'';
  }
  function listView(kind,families,filters,variants,f=s.filters[kind]){
    const query=(f.query||'').trim().toLocaleLowerCase();
    const filterKey=JSON.stringify([query,...filters.map(({key})=>f[key]||'')]);
    const items=families?.groups||emptyItems;
    const matches=item=>filters.every(({key})=>{
      if(!f[key])return true;
      if(key==='rarity')return (item.variants||[item]).some(variant=>variant.rarity===f[key]);
      return String(item[key])===f[key];
    })&&(!query||item.variants.some(variant=>[variant.name,variant.id,variant.scene,variant.slotType,variant.rarityLabel].some(value=>value?.toLocaleLowerCase().includes(query))));
    const family=families?.byVariant.get(f.selected);
    const selectedVariant=kind!=='inventory'?null:(f.rarity&&family?.variants?family.variants.find(variant=>variant.rarity===f.rarity):null)||lookupItem(f.selected);
    const grid=catalogGrid(kind,items,filterKey,families?.byVariant.get(f.selected)?.id,matches,s.catalog?t('没有匹配的记录。','No matching records.'):unavailable(),selectedVariant,kind==='inventory'?f.rarity||'':'');
    const controls=filters.filter(filter=>!filter.locked).map(filter=>{
      const id=kind+'-'+filter.key;
      const filterItems=filter.key==='rarity'?items.flatMap(item=>item.variants||[item]):items;
      const entries=[...new Map(filterItems.map(item=>[String(item[filter.key]),filter.name(item)]))];
      if(filter.order)entries.sort((a,b)=>filter.order.indexOf(a[0])-filter.order.indexOf(b[0]));
      const choices=[...option(t('全部','All')),...entries];
      return kind==='inventory'?select(id,choices,f[filter.key]||'',`aria-label="${esc(filter.label)}" title="${esc(filter.label)}"`):segments(id,filter.label,choices,f[filter.key]||'');
    }).join('');
    const placeholder=kind==='inventory'?t('搜索装备','Search gear'):t('搜索名称或原始标识','Search name or original ID');
    const toolbar=`<div class="toolbar catalog-tools">${input(kind+'-query',f.query||'',`aria-label="${esc(t('搜索目录','Search catalog'))}" placeholder="${esc(placeholder)}"`)}${controls}${variants}</div>`;
    return toolbar+grid;
  }
  function catalogGrid(kind,items,filterKey,selected,matches,empty,variant=null,filterRarity=''){
    let view=catalogViews.get(kind);
    if(!view||view.items!==items||view.filterKey!==filterKey){view={items,filterKey,entries:items.filter(matches)};catalogViews.set(kind,view);}
    view.selected=selected;view.empty=empty;
    view.variant=variant;view.filterRarity=filterRarity;
    return `<div class="catalog-grid" id="${kind}-grid" data-catalog="${kind}" role="region" tabindex="0" aria-label="${esc(t('目录','Catalog'))}"></div>`;
  }
  // The grid owns its appended cards; routine renders only update selection.
  function releaseCatalog(grid){
    const mounted=mountedCatalogs.get(grid);if(!mounted)return;
    if(mounted.tail)catalogTail.unobserve(mounted.tail);
    for(const image of grid.querySelectorAll('[data-image]'))observer.unobserve(image);
    mountedCatalogs.delete(grid);
  }
  function appendCatalog(grid,mounted){
    if(mounted.tail){catalogTail.unobserve(mounted.tail);mounted.tail.remove();mounted.tail=null;}
    const {entries,selected}=mounted.view,kind=grid.dataset.catalog;
    const end=Math.min(mounted.count+catalogBatch,entries.length);
    let html='';
    for(let i=mounted.count;i<end;i++)html+=card(entries[i],kind,entries[i].id===selected,mounted.view.variant,mounted.view.filterRarity);
    const previous=grid.lastElementChild;
    grid.insertAdjacentHTML('beforeend',html);
    for(let node=previous?previous.nextElementSibling:grid.firstElementChild;node;node=node.nextElementSibling){const image=node.firstElementChild;if(image){observer.observe(image);void attachImage(image);}}
    mounted.count=end;
    if(end<entries.length){
      const tail=document.createElement('div');tail.className='catalog-tail';tail.setAttribute('aria-hidden','true');grid.append(tail);
      mounted.tail=tail;catalogTail.observe(tail);
    }
  }
  function syncCatalog(root){
    const grid=root.querySelector('[data-catalog]');if(!grid)return;
    const view=catalogViews.get(grid.dataset.catalog);let mounted=mountedCatalogs.get(grid);
    if(mounted?.view!==view||(!view.entries.length&&mounted.empty!==view.empty)){
      releaseCatalog(grid);grid.replaceChildren();grid.scrollTop=0;
      mounted={view,selected:view.selected,variant:view.variant,empty:view.empty,count:0,tail:null};mountedCatalogs.set(grid,mounted);
      if(view.entries.length)appendCatalog(grid,mounted);else grid.innerHTML=blank(view.empty);
    }else if(mounted.selected!==view.selected||mounted.variant!==view.variant){
      const old=grid.querySelector('[aria-pressed="true"]');
      const next=view.selected?grid.querySelector(`[data-item="${CSS.escape(view.selected)}"]`):null;
      if(old&&old!==next){old.setAttribute('aria-pressed','false');if(mounted.variant)updateRarity(old,view.entries.find(item=>item.id===old.dataset.item));}
      if(next){next.setAttribute('aria-pressed','true');if(view.variant)updateRarity(next,view.variant);}
      mounted.selected=view.selected;mounted.variant=view.variant;
    }
  }
  function updateRarity(card,item){
    const chip=card.querySelector('.rarity-chip');
    card.dataset.rarity=item.rarity;chip.dataset.rarity=item.rarity;chip.textContent=item.rarityLabel;
  }
  function card(item,kind,active,variant,filterRarity=''){
    const monster=kind==='monsters',forced=filterRarity?(item.variants||[]).find(entry=>entry.rarity===filterRarity):null,rarity=forced||(active&&variant?variant:item),shown=forced||item;
    const name=`<span class="item-name">${esc(shown.name||item.name)}</span>`;
    const caption=monster?`<span class="monster-caption">${name}<span class="monster-kind" data-kind="${item.kind}">${esc(tr(monsterKinds[item.kind]))}</span></span>`:`<span class="item-caption">${name}<span class="rarity-chip" data-rarity="${esc(rarity.rarity)}">${esc(rarity.rarityLabel)}</span></span>`;
    const tone=monster?'':` data-rarity="${esc(rarity.rarity)}"`;
    return `<button type="button" class="item-card" data-action="select-item" data-list="${kind}" data-item="${esc(monster?item.id:shown.id)}" aria-pressed="${active}"${tone}${monster?'':` title="${esc(item.name+' · '+item.id)}"`}><span class="item-image" data-image="${esc(monster?item.id:shown.id)}">${monster?'':esc(t('暂无图片','No image'))}</span>${caption}</button>`;
  }
  async function attachImage(node){
    const id=node.dataset.image;
    if(!s.images.has(id))s.images.set(id,call('app.image',{id}).then(result=>result.url).catch(()=>''));
    const url=await s.images.get(id);if(!url||!node.isConnected){if(!url){s.images.delete(id);mountedSlotImages.delete(node);}return;}
    if(node instanceof HTMLImageElement){node.src=url;return;}
    const img=new Image();img.alt='';img.onload=()=>{if(node.isConnected)node.replaceChildren(img);};img.src=url;
  }
  function monsters(){
    const filters=[{key:'kind',label:t('怪物类型','Monster type'),name:item=>tr(monsterKinds[item.kind])}];
    return `<div class="tab-panel">${listView('monsters',s.catalog?.monsterFamilies,filters,'')}</div>`;
  }
  function classDefaults(cls){
    const defaults=s.scan?.defaults[cls?.id]||{};
    return {abilities:{skill:Array.from({length:2},(_,i)=>defaults.skills?.[i]||''),perk:Array.from({length:4},(_,i)=>defaults.perks?.[i]||'')},memories:{spell:defaults.spells||[],music:defaults.musics||[],shift:defaults.shapeShifts||[]}};
  }
  function builtinForClass(cls){
    if(!cls)return null;
    return (s.builtin||[]).find(spec=>spec.classId===cls.id)
      ||(s.builtin||[]).find(spec=>spec.className===cls.name||spec.name.startsWith(cls.name))||null;
  }
  function builtinCommands(spec){
    return spec.gear.flatMap((id,slot)=>{
      if(!id)return [];
      const item=lookupItem(id);
      if(!item||api.slotDefinitions[slot].key!==item.slotType)throw new Error(t('目录缺少配装所需物品：','Required loadout item is missing: ')+id);
      return [equipCommand(slot,item,newAffixes(item,spec.primary))];
    });
  }
  function builtinMatches(spec,commands){
    if(!spec)return false;
    const expected=spec.gear.flatMap((id,slot)=>id?[slotToken(slot)+' '+id]:[]);
    const actual=new Set((commands||[]).map(command=>{const parts=command.split(' ');return parts[1]&&parts[2]?parts[1]+' '+parts[2]:'';}).filter(Boolean));
    return expected.length===actual.size&&expected.every(key=>actual.has(key));
  }
  function wearableCommands(commands,cls){
    return (commands||[]).filter(command=>{const id=command.split(' ')[2];return !id||itemWearable(id,cls?.id);});
  }
  function fitWearableCommands(cls){return wearableCommands(s.preset.equipmentCommands,cls);}
  function setClass(id){
    const cls=lookupClass(id);if(!cls)return;
    const changed=s.preset.classId!==cls.id;
    const defaults=classDefaults(cls);
    s.preset.classId=cls.id;s.preset.classIndex=cls.index;s.preset.abilities=defaults.abilities;s.preset.memories=defaults.memories;
    const spec=builtinForClass(cls);
    if(changed||!(s.preset.equipmentCommands||[]).length){
      if(spec){try{s.preset.equipmentCommands=builtinCommands(spec);}catch(error){s.preset.equipmentCommands=fitWearableCommands(cls);}}
      else s.preset.equipmentCommands=fitWearableCommands(cls);
    }
    if(changed)s.preset.bagCommands=[];
  }
  function memoryGroups(){const used={};return (s.preset.abilities?.skill||[]).map((id,index)=>{const kind=/SpellMemory|Sorcery/.test(id)?'spell':/MusicMemory/.test(id)?'music':/ShapeShiftMemory/.test(id)?'shift':'';if(!kind)return null;used[kind]=(used[kind]||0)+1;return {kind,index,group:used[kind],key:kind+'#'+used[kind]};}).filter(Boolean);}
  const abilityEntries=kind=>s.catalog?.abilities[s.preset.classId]?.[kind]||emptyItems;
  const abilityKind=kind=>kind==='perk'?t('天赋','Perk'):t('技能','Skill');
  function abilityIcon(entry){
    return entry?`<img data-image="${esc(entry.id)}" data-item="${esc(s.catalog.fingerprint+':'+entry.id)}" alt="">`:'';
  }
  function abilitySlot(kind,index){
    const id=s.preset.abilities?.[kind]?.[index],entry=abilityEntries(kind).find(row=>row.id===id);
    const name=entry?.name||t(kind==='perk'?'选择天赋':'选择技能',kind==='perk'?'Choose perk':'Choose skill');
    const label=`${abilityKind(kind)} ${index+1} · ${name}`;
    const title=id?`${label}\n${t('右键清空','Right-click to clear')}`:label;
    return `<button type="button" class="ability-slot" id="ability-${kind}-${index}" data-action="ability-picker" data-kind="${kind}" data-index="${index}" aria-haspopup="dialog" aria-label="${esc(label)}" title="${esc(title)}" ${!canEdit()||!s.preset.classId?'disabled':''}><span class="ability-slot-frame${entry?' filled':''}">${abilityIcon(entry)||(kind==='skill'?'+':'')}</span><span class="ability-slot-name">${esc(name)}</span></button>`;
  }
  function setAbilitySlot(kind,index,id){
    const slots=s.preset.abilities[kind];
    if(slots[index]===id)return;
    slots[index]=id;s.careerDirty=true;render();
  }
  const memoryKind=kind=>kind==='spell'?t('法术','Spell'):kind==='music'?t('音乐','Music'):t('变形','Shape-shift');
  function memoryValue(group,index){
    return s.preset.abilities?.[group.key]?.[index] ?? s.preset.memories?.[group.kind]?.[(group.group-1)*5+index] ?? '';
  }
  function setMemorySlot(group,index,id){
    const values=Array.from({length:5},(_,i)=>memoryValue(group,i));
    if(values[index]===id)return;
    values[index]=id;(s.preset.abilities||={})[group.key]=values;s.careerDirty=true;render();
  }
  function memorySlot(group,index){
    const id=memoryValue(group,index),entry=abilityEntries(group.kind).find(row=>row.id===id);
    const placeholder=group.kind==='spell'?t('选择法术','Choose spell'):group.kind==='music'?t('选择音乐','Choose music'):t('选择变形','Choose shape');
    const name=entry?.name||placeholder;
    const label=`${memoryKind(group.kind)} ${group.group} · ${t('槽','Slot')} ${index+1} · ${name}`;
    return `<button type="button" class="ability-slot memory-slot" id="memory-${esc(group.key.replace('#','-'))}-${index}" data-action="memory-picker" data-group="${esc(group.key)}" data-kind="${esc(group.kind)}" data-group-index="${group.group}" data-index="${index}" aria-haspopup="dialog" aria-label="${esc(label)}" title="${esc(label)}" ${!canEdit()||!s.preset.classId?'disabled':''}><span class="ability-slot-frame${entry?' filled':''}">${abilityIcon(entry)||'+'}</span><span class="ability-slot-name">${esc(name)}</span></button>`;
  }
  function memoryGroup(group){
    const title=`${memoryKind(group.kind)}${t('记忆',' memory')} ${group.group}`;
    return `<div class="ability-memory-group" role="group" aria-label="${esc(title)}"><h3 class="label ability-memory-title">${esc(title)}</h3><div class="ability-memory-slots">${Array.from({length:5},(_,i)=>memorySlot(group,i)).join('')}</div></div>`;
  }
  function openMemoryPicker(groupKey,kind,groupIndex,index){
    const group={key:groupKey,kind,group:groupIndex},current=memoryValue(group,index),used=new Set();
    for(const [key,values] of Object.entries(s.preset.abilities||{}))if(Array.isArray(values))for(const [i,id] of values.entries())if(id&&!(key===groupKey&&i===index))used.add(id);
    for(const other of memoryGroups().filter(row=>row.kind!=='shift'))for(let i=0;i<5;i++){const id=memoryValue(other,i);if(id&&!(other.key===groupKey&&i===index))used.add(id);}
    const cards=abilityEntries(kind).filter(entry=>entry.available).map(entry=>{
      const description=s.catalog.raw.abilityDescriptions?.[entry.id];
      return `<button type="button" class="ability-option" data-memory-id="${esc(entry.id)}" aria-pressed="${current===entry.id}" ${used.has(entry.id)?'disabled':''}><span class="ability-option-head"><span class="ability-option-icon">${abilityIcon(entry)}</span><strong>${esc(entry.name)}</strong></span>${description?`<span class="ability-option-description">${esc(description)}</span>`:''}</button>`;
    }).join('');
    const title=`${memoryKind(kind)}${t('记忆',' memory')} ${groupIndex} · ${t('槽','Slot')} ${index+1}`;
    showDialog(title,`<div class="ability-options">${cards||blank(t('该职业没有可选项目。','No choices for this class.'))}</div>`,row(button(t('清空槽位','Clear slot'),'memory-clear',{role:'compact',disabled:!current})+button(t('取消','Cancel'),'close-dialog',{role:'compact'})));
    const dialog=$('#dialog'),images=dialog.querySelectorAll('img[data-image]');
    for(const img of images)observer.observe(img);
    dialogLifetime.signal.addEventListener('abort',()=>{for(const img of images)observer.unobserve(img);},{once:true});
    dialog.addEventListener('click',event=>{
      const option=event.target.closest('button[data-memory-id],button[data-action="memory-clear"]');
      if(!option||option.disabled||!canEdit())return;
      const id=option.dataset.memoryId||'';
      if(id&&used.has(id))return;
      setMemorySlot(group,index,id);closeDialog();
    },{signal:dialogLifetime.signal});
  }
  function openAbilityPicker(kind,index){
    const classId=s.preset.classId,slots=s.preset.abilities[kind],current=slots[index];
    const cards=abilityEntries(kind).filter(entry=>entry.available).map(entry=>{
      const used=slots.some((id,i)=>i!==index&&id===entry.id);
      const description=s.catalog.raw.abilityDescriptions?.[entry.id];
      return `<button type="button" class="ability-option" data-ability-id="${esc(entry.id)}" aria-pressed="${current===entry.id}" ${used?'disabled':''}><span class="ability-option-head"><span class="ability-option-icon">${abilityIcon(entry)}</span><strong>${esc(entry.name)}</strong></span>${description?`<span class="ability-option-description">${esc(description)}</span>`:''}</button>`;
    }).join('');
    const title=kind==='perk'?t('选择天赋','Choose perk'):t('选择技能','Choose skill');
    showDialog(`${title} · ${index+1}`,`<div class="ability-options">${cards||blank(t('该职业没有可选项目。','No choices for this class.'))}</div>`,row(button(t('清空槽位','Clear slot'),'ability-clear',{role:'compact',disabled:!current})+button(t('取消','Cancel'),'close-dialog',{role:'compact'})));
    const dialog=$('#dialog');
    const images=dialog.querySelectorAll('img[data-image]');
    for(const img of images)observer.observe(img);
    dialogLifetime.signal.addEventListener('abort',()=>{for(const img of images)observer.unobserve(img);},{once:true});
    dialog.addEventListener('click',event=>{
      const option=event.target.closest('button[data-ability-id],button[data-action="ability-clear"]');
      if(!option||option.disabled||!canEdit()||s.preset.classId!==classId)return;
      const id=option.dataset.abilityId||'';
      if(id&&s.preset.abilities[kind].some((selected,i)=>i!==index&&selected===id))return;
      setAbilitySlot(kind,index,id);closeDialog();
    },{signal:dialogLifetime.signal});
  }
  function careerPanel(){
    const classes=s.catalog?.classes||[];const noEdit=!canEdit();
    const classChoice=select('class-id',[...option(t('选择职业','Choose class')),...classes.map(cls=>[cls.id,cls.name])],s.preset.classId||'',`aria-label="${esc(t('职业','Class'))}" ${noEdit?'disabled':''}`);
    const classAction=button(live()?t('应用职业配置','Apply class preset'):t('保存职业配置','Save class preset'),'career-apply',{role:'primary compact',disabled:noEdit||!s.preset.classId});
    const slots=(kind,count)=>`<div class="ability-slots" role="group" aria-label="${esc(abilityKind(kind))}">${Array.from({length:count},(_,i)=>abilitySlot(kind,i)).join('')}</div>`;
    const memories=memoryGroups().map(memoryGroup).join('');
    const content=`<div class="equipment-form-row">${classChoice}${classAction}</div><h3 class="label career-subheading">${esc(t('技能与天赋','Skills and perks'))}</h3>${slots('perk',4)}${slots('skill',2)}${memories}`;
    return section(t('职业与技能','Class and skills'),content);
  }
  function equipmentModel(){
    const result={};
    if(live())for(const line of (s.models['panel-equipment.tsv']||'').split(/\r?\n/).slice(1)){const [index,id,name,rarity,affixes]=line.split('\t');if(id)result[index]={id,name,rarity,affixes};}
    else for(const command of s.preset.equipmentCommands||[]){const [,token,id]=command.split(' ');const item=lookupItem(id);if(item)result[presetSlot(token)]=item;}
    return result;
  }
  function equipmentDoll(eq,target){
    const disabled=!canEdit(),second=secondWeaponsAvailable();
    const empty='<span class="b2-slot-empty"><span class="b2-plus">+</span></span>';
    const slot=(i,armor=false)=>{
      const item=eq[i],title=item?`${slotTitle(i)}: ${item.name}`:slotTitle(i);
      const artwork=item?`<img class="b2-item" data-image="${esc(item.id)}" data-item="${esc(item.id)}" alt="${esc(item.name)}">`:slotArt[i]?`<span class="b2-slot-icon"><img src="${art(slotArt[i])}" alt=""></span>`:empty;
      const hint=item?(live()?t('右键卸回背包','Right-click to unequip to bag'):t('右键移除开局装备','Right-click to remove starting gear')):'';
      return `<button type="button" id="equipment-slot-${i}" ${armor?'class="b2-slot-hit" ':''}data-action="slot" data-slot="${i}" aria-pressed="${i===target}" aria-controls="equipment-browser" aria-label="${esc(title)}" title="${esc(hint?`${title}\n${hint}`:title)}" ${disabled||(i>=12&&!second)?'disabled':''}>${artwork}</button>`;
    };
    const group=(slots,i)=>`<div class="b2-weapon-group" data-position="${i+1}"><button type="button" class="b2-weapon-switch" id="equipment-set-${i+1}" data-action="weapon-set" data-set="${i}" aria-pressed="${(second?weaponSet:0)===i}" aria-label="${esc(weaponGroupName(i))}" ${i===1&&!second?'disabled':''}>${i+1}</button><div class="b2-weapon-holder b2-hand-primary">${slot(slots[0])}</div><div class="b2-weapon-holder b2-hand-secondary">${slot(slots[1])}</div></div>`;
    const gear=gearSlots.map(i=>`<div class="b2-slot b2-framed" data-position="${i}"><div class="b2-slot-frame" aria-hidden="true"></div>${slot(i,true)}</div>`).join('');
    const pouch=(i,side)=>`<div class="b2-slot b2-pouch" data-position="pouch-${side}"><div class="b2-slot-empty" role="img" aria-label="${esc(t(`腰包 ${i}`,`Pouch ${i}`))}"><img src="${art('slot-pouch.webp')}" alt=""></div></div>`;
    const utility=Array.from({length:6},(_,i)=>`<div class="b2-slot b2-utility" data-position="${i+1}"><div class="b2-slot-empty" role="img" aria-label="${esc(t(`快捷栏 ${i+1}`,`Quick slot ${i+1}`))}"><span class="b2-plus">+</span></div></div>`).join('');
    return `<div class="section equipment-v2-host"><div class="equipment-v2-canvas"><section class="b2-gear" aria-label="${esc(t('装备面板','Equipment panel'))}"><img class="b2-body-art" src="${art('equipment-art.webp')}" alt=""><img class="b2-belt-art" data-position="1" src="${art('utility-column.svg')}" alt=""><img class="b2-belt-art" data-position="2" src="${art('utility-column.svg')}" alt="">${weaponGroups.map(group).join('')}${gear}${pouch(1,'left')}${pouch(2,'right')}<span class="b2-belt-index" data-position="3">3</span><span class="b2-belt-index" data-position="4">4</span>${utility}</section></div>${!second&&live()?`<p class="helper">${esc(t('当前游戏副本未提供武器组 2；安装或修复运行组件后重新进入。','This game copy does not provide weapon set 2. Install or repair its runtime and re-enter.'))}</p>`:''}</div>`;
  }
  function equipment(){
    const eq=equipmentModel(),fit=activeFit();
    const choices=loadoutOptions();
    const chosen=choices.find(entry=>entry.key===s.loadout);
    const name=t('自定义配装名称','Custom loadout name');
    const loadoutName=input('loadout-name',s.loadoutName,`maxlength="64" aria-label="${esc(name)}" placeholder="${esc(name)}"`);
    const savedChoice=select('loadout-select',[...option(t('选择已保存配装','Choose a saved loadout')),...choices.map(entry=>[entry.key,entry.name])],chosen?.key,`aria-label="${esc(t('已保存配装','Saved loadouts'))}"`);
    const loadouts=`<div class="equipment-form-row">${loadoutName}${button(t('保存当前配装','Save current loadout'),'save-loadout',{role:'compact',disabled:!canEdit()||(!live()&&!s.preset.equipmentCommands?.length)})}</div><div class="equipment-form-row">${savedChoice}${button(t('穿戴','Equip'),'apply-saved',{role:'compact',disabled:!canEdit()||!chosen})}${button(t('恢复到背包','Restore to bag'),'restore-loadout',{role:'compact',disabled:!playable()||chosen?.source!=='game'})}</div>`;
    const view=fit?{query:fit.query,selected:fit.itemId,slotType:api.slotDefinitions[fit.slot].key,rarity:s.filters.inventory.rarity||''}:s.filters.inventory;
    const filters=[{key:'slotType',label:t('装备部位','Equipment slot'),name:item=>typeName(item.slotType),locked:!!fit},{key:'rarity',label:t('装备稀有度','Equipment rarity'),name:item=>item.rarityLabel,order:api.rarityOrder}];
    const item=lookupItem(view.selected),disabled=!canEdit()||!item;
    const target=fit?`<div class="equipment-target"><strong id="equipment-target" role="status">${esc(slotTitle(fit.slot))}</strong>${button(t('浏览全部','Browse all'),'clear-slot',{role:'compact',attrs:'id="equipment-browse-all"'})}</div>`:'';
    const actions=fit?row(button(live()?t('确认穿戴','Equip selected'):t('保存开局装备','Save starting item'),'equip-confirm',{role:'primary compact',disabled})):row(button(t('加入背包','Add to bag'),'bag',{role:'compact',disabled})+button(t('穿戴装备','Equip item'),'equip',{role:'compact',disabled:disabled||!api.slotDefinitions.some(slot=>slot.key===item.slotType)}));
    const catalog=listView('inventory',s.catalog?.itemFamilies,filters,'',view);
    const heading=t('装备与背包','Equipment and bag');
    const presets=section(t('已保存配装','Saved loadouts'),loadouts);
    return `<div id="equipment-panel" class="equipment-workbench"><div class="equipment-career">${careerPanel()}</div><div class="equipment-center">${equipmentDoll(eq,fit?.slot)}<div id="equipment-loadouts">${presets}</div></div><div class="equipment-catalog"><section class="section" id="equipment-browser" aria-labelledby="equipment-browser-title"><h2 class="section-heading" id="equipment-browser-title">${esc(heading)}</h2>${target}${catalog}${fit&&item?equipmentAffixes(fit):''}${actions}</section></div></div>`;
  }
  function trainingSection(){
    const values=s.preset.settings||defaultSettings,noEdit=!canEdit();
    const switches=toggles.map(([key,,zh,en])=>labeled('training-option','toggle-'+key,t(zh,en),name=>toggleInput('toggle-'+key,values[key],noEdit,`${name} data-training-setting="${key}"`))).join('');
    const speeds=[['player_speed',t('玩家速度','Player speed')],['monster_speed',t('怪物速度','Monster speed')]].map(([key,label])=>labeled('training-option',key,label,name=>select(key,speedOptions,values[key]||'1.0',`${name} data-training-setting="${key}" ${noEdit?'disabled':''}`))).join('');
    return section(t('训练辅助','Training helpers'),`<div class="training-options">${switches}${speeds}</div>`);
  }
  function logs(){
    const actions=button(t('刷新日志','Refresh logs'),'read-logs',{disabled:!s.consent})+button(t('打开日志目录','Open log folder'),'open-logs',{disabled:!s.consent})+button(t('清空日志','Clear logs'),'clear-logs',{role:'danger',disabled:!s.consent});
    return `<div class="action-row log-actions">${actions}</div><pre class="log-view" id="live-log" tabindex="0">${esc(s.logText||t('尚未收到日志。','No log entries received.'))}</pre>`;
  }
  function settings(){
    const config=s.config,disabled=!ready();
    const choice=(key,label,items,value)=>labeled('form-row','config-'+key,label,name=>select('config-'+key,items,value,`${name} data-config="${key}" ${disabled?'disabled':''}`));
    const toggle=(key,label,value)=>labeled('form-row','config-'+key,label,name=>toggleInput('config-'+key,value,disabled,`${name} data-config="${key}"`));
    const appearance=choice('Language',t('语言','Language'),[['zh','简体中文'],['en','English']],config.Language||'zh')+toggle('DarkMode',t('黑夜模式','Dark mode'),config.DarkMode!==false);
    const route=choice('UpdateSource',t('更新线路','Update route'),[['GitHub',t('GitHub','GitHub')]],config.UpdateSource||'GitHub');
    const update=s.update;
    const check=button(t('检查更新','Check for updates'),'check-updates',{disabled});
    const apply=update?button(t('下载并应用更新','Apply update'),'apply-update',{disabled:disabled||s.running,role:'primary'}):'';
    const details=update?`<div class="launcher-update-notes"><strong>${esc(t('可用更新','Available update'))} · ${esc(update.version)}</strong>${update.notes?`<p class="helper">${esc(update.notes)}</p>`:''}${s.running?`<p class="helper">${esc(t('停止训练营后可应用更新。','Stop the training camp before applying the update.'))}</p>`:''}</div>`:'';
    const launcher=`<div class="launcher-settings"><div class="launcher-settings-card"><h3>${esc(t('软件更新','Software updates'))}</h3><p class="launcher-version"><span class="label">${esc(t('当前版本','Current version'))}</span> <strong>${esc(s.version)}</strong></p>${details}${row(check+apply)}</div><div class="launcher-settings-card launcher-settings-route">${route}<p class="helper">${esc(t('选择检查和下载更新使用的线路。','Choose the route used to check for and download updates.'))}</p></div></div>`;
    return trainingSection()+section(t('外观','Appearance'),appearance)+section(t('启动器','Launcher'),launcher);
  }
  function guide(){return `<div class="tabs" role="tablist" aria-label="${esc(tr(routes.guide))}">${selectionTrack}${Object.entries(help).map(([id,label])=>`<button class="tab" id="manual-${id}" type="button" role="tab" aria-selected="${s.manual===id}" aria-controls="manual-content" tabindex="${s.manual===id?0:-1}" data-action="manual" data-manual="${id}">${esc(tr(label))}</button>`).join('')}</div><pre class="manual-view" id="manual-content" role="tabpanel" tabindex="0" aria-labelledby="manual-${s.manual}">${esc(s.manuals[(s.config.Language||'zh')+':'+s.manual]||t('正在读取手册…','Reading manual…'))}</pre>`;}
  let dialogLifetime;
  function showDialog(title,content,footer){
    const dialog=$('#dialog');animations.get(dialog)?.cancel();dialogClosing=false;dialog.inert=false;delete dialog.dataset.closing;
    dialogLifetime?.abort();dialogLifetime=new AbortController();
    if(dialog.open)dialog.close();
    dialog.innerHTML=`<div class="dialog-layout"><header class="dialog-header"><h2 id="dialog-title" class="section-heading">${esc(title)}</h2></header><div class="dialog-body" id="dialog-body">${content}</div><footer class="dialog-footer">${footer}</footer></div>`;
    dialog.setAttribute('closedby',s.consent?'closerequest':'none');
    dialog.showModal();
    void animate(dialog,[{opacity:0,transform:'translateY(12px) scale(.98)'},{opacity:1,transform:'none'}]).catch(()=>{});
  }
  function closeDialog(immediate=false){
    choiceApi.close();const dialog=$('#dialog');
    if(!dialog.open||dialogClosing&&!immediate)return;
    const finish=()=>{dialogLifetime.abort();dialog.close();dialog.inert=false;dialogClosing=false;delete dialog.dataset.closing;};
    if(immediate){animations.get(dialog)?.cancel();finish();return;}
    const current=getComputedStyle(dialog),from={opacity:current.opacity,transform:current.transform};
    dialogClosing=true;dialog.inert=true;dialog.dataset.closing='true';
    return animate(dialog,[from,{opacity:0,transform:'translateY(8px) scale(.98)'}],'fast').then(finish,()=>{});
  }
  function confirm(title,text){return new Promise(resolve=>{
    showDialog(title,`<p>${esc(text)}</p>`,row(button(t('取消','Cancel'),'confirm-no')+button(t('确认','Confirm'),'confirm-yes',{role:'primary'})));
    const dialog=$('#dialog');let accepted=false;
    dialog.querySelector('[data-action="confirm-yes"]').addEventListener('click',()=>{accepted=true;closeDialog();},{once:true});
    dialog.querySelector('[data-action="confirm-no"]').addEventListener('click',()=>closeDialog(),{once:true});
    dialog.addEventListener('close',()=>resolve(accepted),{once:true});
  });}
  function replaceDialogBody(content,motion=false){choiceApi.close();const body=$('#dialog-body');updateMarkup(body,content);if(motion)enter(body);}
  function browseDirectory(title,initialPath){
    return new Promise(resolve=>{
      showDialog(title,`<p class="helper" role="status">${esc(t('正在读取文件夹…','Reading folders…'))}</p>`,row(button(t('取消','Cancel'),'directory-cancel')+button(t('使用此文件夹','Use this folder'),'directory-accept',{role:'primary',disabled:true})));
      const dialog=$('#dialog'),accept=dialog.querySelector('[data-action="directory-accept"]');
      let selected='',result='';
      const load=async(path,initial=false)=>{
        const body=$('#dialog-body');body.setAttribute('aria-busy','true');accept.disabled=true;
        try{
          const folder=await call('files.listDirectories',{path,initial});
          if(!dialog.open||!accept.isConnected)return;
          selected=folder.path;
          const rows=folder.entries.map(entry=>`<button type="button" class="folder-link" data-folder="${esc(entry.path)}">${icon('folder')}<span>${esc(entry.name)}</span></button>`).join('');
          replaceDialogBody(`<div class="directory-head">${button(t('上一级','Up one level'),'directory-up',{role:'compact',disabled:!selected,attrs:`data-folder="${esc(folder.parent)}"`})}<p class="directory-path" tabindex="-1">${esc(selected||t('此电脑','This PC'))}</p></div><div class="directory-list">${rows||blank(t('没有子文件夹','No subfolders'))}</div><p id="directory-error" class="error-text" role="alert" hidden></p>`,true);
          accept.disabled=!selected;$('#dialog .directory-path').focus({preventScroll:true});
        }catch(error){
          if(!dialog.open||!accept.isConnected)return;
          const message=$('#directory-error')||body.firstElementChild;message.hidden=false;message.classList.add('error-text');message.textContent=error.message;
          accept.disabled=!selected;
        }finally{body.removeAttribute('aria-busy');}
      };
      dialog.querySelector('[data-action="directory-cancel"]').onclick=()=>closeDialog();
      accept.onclick=()=>{result=selected;closeDialog();};
      const navigate=event=>{
        const entry=event.target.closest('[data-folder]');
        if(entry&&!entry.disabled&&!$('#dialog-body').hasAttribute('aria-busy'))void load(entry.dataset.folder);
      };
      dialog.addEventListener('click',navigate);
      dialog.addEventListener('close',()=>{dialog.removeEventListener('click',navigate);resolve(result);},{once:true});
      void load(initialPath,true);
    });
  }
  function activeFit(){return s.fit&&(s.fit.slot<12||secondWeaponsAvailable())?s.fit:null;}
  function equipmentAffixes(fit){
    if(!fit.affixes.length)return `<p class="helper">${esc(t('没有可编辑的随机词条。','No editable affixes.'))}</p>`;
    const rows=fit.affixes.map((affix,i)=>{const entries=s.catalog.properties[affix.pool],current=entries.find(entry=>entry.key===affix.key);return `<div class="affix-row">${select('affix-key-'+i,entries.map(entry=>[entry.key,`${entry.name}【${entry.minimum}-${entry.maximum}】`]),affix.key,`data-affix-key="${i}" aria-label="${esc(t('词条','Affix'))} ${i+1}" ${!canEdit()?'disabled':''}`)}${numberInput('affix-value-'+i,affix.value,`min="${current.minimum}" max="${current.maximum}" data-affix-value="${i}" aria-label="${esc(t('词条值','Affix value'))} ${i+1}"`,!canEdit(),true)}</div>`;}).join('');
    return `<div class="equipment-affixes"><h3 class="label">${esc(t('随机词条','Random affixes'))}</h3>${rows}</div>`;
  }
  function selectEquipmentItem(fit,id){
    if(fit.itemId===id)return;
    const item=lookupItem(id);
    if(item?.slotType!==api.slotDefinitions[fit.slot].key)return;
    fit.affixes=newAffixes(item,'',true);fit.itemId=id;
    (preferences.picker||={})[fit.slot]=id;rememberChoices();
  }
  function newAffixes(item,preferred='',random=false){
    const used=new Set();return item.poolIds.map(pool=>{
      const entries=(s.catalog.properties[pool]||[]).filter(entry=>!used.has(entry.key));
      if(!entries.length)fail('属性池缺少可选且不重复的词条。','No distinct affix is available in the property pool.');
      const entry=random?entries[Math.floor(Math.random()*entries.length)]:entries.find(row=>row.key===preferred||row.key==='Effect_'+preferred)||entries.find(row=>row.key==='Primitive')||entries[0];
      used.add(entry.key);return {pool,key:entry.key,value:random?entry.minimum+Math.floor(Math.random()*(entry.maximum-entry.minimum+1)):entry.maximum};
    });
  }
  function targetEquipmentSlot(slot,itemId){
    const equipped=equipmentModel()[slot],recent=lookupItem(preferences.picker?.[slot]);
    const item=lookupItem(itemId)||lookupItem(equipped?.id)||(recent?.slotType===api.slotDefinitions[slot].key?recent:null);
    const fit={slot,itemId:item?.id||'',query:'',affixes:item?newAffixes(item,'',true):[]};
    const line=item&&!live()?(s.preset.equipmentCommands||[]).find(command=>command.startsWith(`equip-slot ${slotToken(slot)} ${item.id} `)):null;
    const stored=line?line.split(' ').slice(3).join(' '):(equipped?.id===item?.id?equipped?.affixes:'');
    if(stored)for(const [i,pair] of stored.split('|').entries()){const [key,value]=pair.split('=');const affix=fit.affixes[i];if(affix&&(s.catalog.properties[affix.pool]||[]).some(row=>row.key===key))Object.assign(affix,{key,value:Number(value)});}
    s.fit=fit;if(slot<2||slot>=12)weaponSet=slot>=12?1:0;
    render();const search=$('#inventory-query');search.focus({preventScroll:true});search.scrollIntoView({block:'nearest'});
  }
  function equipCommand(slot,item,affixes){
    const seen=new Set();
    const values=affixes.map(({pool,key,value})=>{const row=s.catalog.properties[pool]?.find(entry=>entry.key===key);if(!row||!Number.isSafeInteger(value)||value<row.minimum||value>row.maximum||seen.has(key))fail('词条重复或超出原始范围。','An affix is duplicated or outside its original range.');seen.add(key);return `${key}=${value}`;});
    return `equip-slot ${slotToken(slot)} ${item.id}${values.length?' '+values.join('|'):''}`;
  }
  function presetValue(){
    if(!s.scan)fail('等待本机目录扫描完成。','Wait for a valid local catalog.');
    const cls=lookupClass(s.preset.classId);if(!cls)fail('请选择训练职业。','Choose a training class.');
    return {schema:1,build:s.scan.version,classId:cls.id,classIndex:cls.index,monsterId:monsterTarget(),spawnMode:spawnMode(),abilityCommands:abilityCommands(),equipmentCommands:s.preset.equipmentCommands||[],bagCommands:s.preset.bagCommands||[],settings:s.preset.settings||defaultSettings};
  }
  function wearableEquipment(preset){
    const cls=lookupClass(preset.classId);
    return (preset.equipmentCommands||[]).filter(command=>{const id=command.split(' ')[2];return !id||itemWearable(id,cls?.id);});
  }
  function abilityCommands(){
    const build=(key,count,kind=key,group=1)=>{const values=Array.from({length:count},(_,i)=>s.preset.abilities?.[key]?.[i]??s.preset.memories?.[kind]?.[(group-1)*5+i]??'');if(new Set(values.filter(Boolean)).size!==values.filter(Boolean).length)fail('同组能力不能重复。','Abilities in a group cannot be duplicated.');return `ability apply ${key} ${values.join('|')}`;};
    return [build('skill',2),build('perk',4),...memoryGroups().map(group=>build(group.key,5,group.kind,group.group))];
  }
  async function save(values){s.config=await call('config.save',{values});}
  async function loadBuiltIn(){try{s.builtin=await call('app.builtInLoadouts');applyDefaultArtifact();render();}catch(error){toast(error.message,true);}}
  function applyDefaultArtifact(){
    if(!s.catalog||!s.preset.classId)return;
    const cls=lookupClass(s.preset.classId);const spec=builtinForClass(cls);if(!spec)return;
    if((s.preset.equipmentCommands||[]).length&&!builtinMatches(spec,s.preset.equipmentCommands))return;
    try{s.preset.equipmentCommands=builtinCommands(spec);}catch(error){}
  }
  function loadoutOptions(){
    const game=live()?(s.state.presets||'').split('|').filter(Boolean).map(name=>({key:'game:'+name,name,source:'game'})):[];
    const local=namedLoadouts.filter(row=>row.build===s.catalog?.version&&row.classId===s.preset.classId).map(row=>({...row,key:'local:'+row.name,source:'local'}));
    return [...s.builtin.map((spec,index)=>({key:'builtin:'+index,name:spec.name,source:'builtin',spec})),...game,...local].sort((a,b)=>a.name.localeCompare(b.name,s.config.Language));
  }
  function restoreNamedLoadouts(){
    const json=localStorage.getItem(loadoutsStorageKey);
    if(!json)return;
    const data=JSON.parse(json);
    if(!Array.isArray(data)||data.some(row=>!row||typeof row.name!=='string'||typeof row.build!=='string'||typeof row.classId!=='string'||!Array.isArray(row.equipmentCommands)||row.equipmentCommands.some(command=>typeof command!=='string'||!/^equip-slot (?:[0-9]|1[01]|set2-(?:main|off)) Id_Item_\w+(?: [\w=|\-]+)?$/.test(command))))fail('无法读取已保存配装。','Could not read saved loadouts.');
    namedLoadouts=data;
  }
  function saveCurrentLoadout(){
    const name=validName();
    if(live())return send('save-loadout '+name);
    const {classId,equipmentCommands}=s.preset,build=s.scan.version;
    if(!equipmentCommands.length)fail('请先选择要保存的装备。','Choose equipment before saving a loadout.');
    const remaining=namedLoadouts.filter(row=>row.name!==name||row.build!==build||row.classId!==classId);
    const next=[...remaining,{name,build,classId,equipmentCommands:[...equipmentCommands]}];
    localStorage.setItem(loadoutsStorageKey,JSON.stringify(next));
    namedLoadouts=next;s.loadout='local:'+name;
    toast(t(`已保存配装：${name}`,`Loadout saved: ${name}`));
  }
  async function applySelectedLoadout(){
    const entry=loadoutOptions().find(row=>row.key===s.loadout);
    if(entry.source==='game'){await send('apply-loadout '+entry.name);return;}
    if(entry.source==='local'){
      const equipmentCommands=entry.equipmentCommands;
      if(live()){
        if(!secondWeaponsAvailable()&&equipmentCommands.some(command=>command.startsWith('equip-slot set2-')))fail('当前游戏副本不支持武器组 2。','This game copy does not support weapon set 2.');
        await batch(equipmentCommands);
      }else{
        await savePreset({...presetValue(),equipmentCommands});
        s.preset.equipmentCommands=equipmentCommands;
      }
    }else{
      const {spec}=entry;
      await equipmentCommands(builtinCommands(spec));
    }
    s.fit=null;
  }
  async function savePreset(preset=presetValue()){
    const equipmentCommands=wearableEquipment(preset);
    preset={...preset,equipmentCommands};
    await save({TrainingPreset:preset});
    if(preset.classId===s.preset.classId)s.preset.equipmentCommands=equipmentCommands;
    toast(t('已保存开局配置，尚未在游戏内应用。','Startup preset saved; not applied in game yet.'));
  }
  async function equipmentCommands(commands){
    if(live()){await batch(commands);return;}
    let equipment=s.preset.equipmentCommands||[];
    for(const command of commands){const slot=command.split(' ')[1];equipment=equipment.filter(existing=>existing.split(' ')[1]!==slot).concat(command);}
    await savePreset({...presetValue(),equipmentCommands:equipment});
    s.preset.equipmentCommands=equipment;
  }
  function restorePreset(){
    const saved=s.config.TrainingPreset;
    const usable=saved?.build===s.scan?.version?saved:null;
    const cls=lookupClass(usable?.classId)||s.catalog?.classes.find(row=>row.index===4)||s.catalog?.classes[0];
    s.preset={settings:{...defaultSettings},equipmentCommands:[],bagCommands:[]};
    setClass(cls?.id);
    const savedMonster=typeof usable?.monsterId==='string'?usable.monsterId:'';
    if(savedMonster&&s.catalog?.monsterFamilies?.byVariant.has(savedMonster)){
      if(!monsterTarget())s.filters.monsters.selected=savedMonster;
      const mode=usable.spawnMode;
      if(monsterTarget()===savedMonster&&isBossTarget(savedMonster)&&(mode==='boss'||mode==='current')){
        spawnModeTarget=savedMonster;s.spawnModeOwner=savedMonster;s.spawnMode=mode;
      }
    }
    if(!usable)return;
    const savedEquipment=wearableCommands(usable.equipmentCommands,cls);
    Object.assign(s.preset,{settings:{...defaultSettings,...usable.settings},bagCommands:[...usable.bagCommands]});
    if(savedEquipment.length){
      const spec=builtinForClass(cls);
      if(spec&&builtinMatches(spec,savedEquipment)){try{s.preset.equipmentCommands=builtinCommands(spec);}catch(error){s.preset.equipmentCommands=savedEquipment;}}
      else s.preset.equipmentCommands=savedEquipment;
    }
    for(const command of usable.abilityCommands){const [,key,values]=command.match(/^ability apply (\S+) (.*)$/)||[];if(key)s.preset.abilities[key]=values.split('|');}
  }
  function syncLive(){
    if(!live()||s.sequence)return;
    if(!s.careerDirty){
      const cls=s.catalog?.classes.find(row=>row.index===Number(s.state.class_index));if(cls&&cls.id!==s.preset.classId)setClass(cls.id);
      if(s.preset.abilities&&s.models['panel-ability-slots.tsv'])for(const line of s.models['panel-ability-slots.tsv'].split(/\r?\n/)){const [key,index,id]=line.split('\t');if(!/^(skill|perk|spell|music|shift)(#[12])?$/.test(key)||!/^\d+$/.test(index))continue;(s.preset.abilities[key]||=[])[Number(index)-1]=id||'';}
    }
    if(!s.settingsDirty){s.preset.settings||={...defaultSettings};for(const [key]of toggles)if(key in s.state)s.preset.settings[key]=s.state[key]==='1';for(const key of ['player_speed','monster_speed'])if(s.state[key])s.preset.settings[key]=s.state[key];}
  }
  function refreshCatalog(){
    const base=s.scan?.raw;
    const models=Object.assign({},base?.models,live()?s.models:{});
    if(!modelKeys.every(key=>typeof models[key]==='string')){s.catalog=s.scan;return;}
    const source={...base,schema:1,build:base?.build||s.gameBuild||'',fingerprint:base?.fingerprint||'live',models};
    try{s.catalog=api.parse(source);}catch(error){s.catalog=s.scan;toast(error.message,true);}
    syncLive();
  }
  function receiveCatalog(raw){
    const fingerprint=s.scan?.fingerprint;
    if(raw?.fingerprint!==fingerprint&&$('#dialog[open] .ability-options'))closeDialog(true);
    s.images.clear();
    mountedSlotImages=new WeakSet();
    s.scan=raw?.schema===1?api.parse(raw):null;
    refreshCatalog();
    if(!live()&&s.scan&&(fingerprint!==s.scan.fingerprint||!s.preset.classId))restorePreset();
    s.fit=null;
    render();
  }
  async function loadManual(name){
    const language=s.config.Language||'zh',key=language+':'+name;
    if(!s.manuals[key])s.manuals[key]=window.DARKERLAB_MANUALS?.[key]||'';
    if(s.manuals[key]&&language!=='en')s.manuals[key]=zhPlain(s.manuals[key]);
    if(!s.manuals[key]){toast(t('使用手册缺失。','The manual is missing.'),true);return;}
    if(s.route==='guide'&&s.manual===name&&(s.config.Language||'zh')===language){render();enter($('#manual-content'));}
  }
  async function loadLogs(){try{s.logText=(await call('logs.read')).text;renderLog();}catch(error){toast(error.message,true);}}
  function renderLog(){const log=$('#live-log');if(log){const stick=log.scrollHeight-log.clientHeight-log.scrollTop<48;log.textContent=s.logText;if(stick)log.scrollTop=log.scrollHeight;}}
  async function savePaths(){
    const source=(s.pathDraft?.source??s.config.SourcePath??'').trim();
    const target=(s.pathDraft?.target??s.config.TargetPath??'').trim();
    const automatic=s.pathDraft?.target!==undefined?!target:s.config.TargetPathDefault!==false;
    await save({SourcePath:source,TargetPath:automatic?'':target,LatestSourcePath:source,LatestTargetPath:automatic?'':target,TargetPathDefault:automatic,AutoDetectSteam:!source});
    s.pathDraft=null;
  }
  async function startOrInstall(){
    const start=campReady();
    if(s.pathDraft)await savePaths();
    if(!start){await call('launcher.install');return;}
    if(offline())await savePreset();
    if(s.config.soloMode)await save({soloMode:false});
    await call('launcher.start');
  }
  function validName(){
    const name=s.loadoutName.trim();
    if(!name||name==='__auto__'||/[|\t\r\n\0]/.test(name))fail('请输入有效的配装名称，不能包含竖线、制表符或换行。','Enter a valid loadout name without pipes, tabs or newlines.');
    if(new TextEncoder().encode(name).length>64)fail('配装名称过长。','The loadout name is too long.');
    return name;
  }
  async function runAction(action,node){
    switch(action){
      case 'accept': await call('app.consent',{accepted:true});s.consent=true;closeDialog();void loadBuiltIn();initializing=true;await call('launcher.initialize');break;
      case 'decline': await call('window.action',{action:'close'});break;
      case 'browse-source':case 'browse-target':{
        const key=action.endsWith('source')?'source':'target';
        const path=await browseDirectory(key==='source'?t('选择原版客户端','Choose the original client'):t('选择训练副本','Choose the training copy'),s.pathDraft?.[key]??(key==='source'?s.config.SourcePath:s.config.TargetPath)??'');
        if(path){s.pathDraft||={};s.pathDraft[key]=path;await savePaths();await call('launcher.check');}break;
      }
      case 'save-paths':await savePaths();await call('launcher.check');break;
      case 'check':if(s.pathDraft)await savePaths();await call('launcher.check');break;
      case 'repair':case 'rebuild':if(await confirm(t('安装训练副本','Install training copy'),action==='rebuild'?t('全量重建会清空用户配置、旧运行目录和 DarkerLab 网络规则，并重新复制训练副本，继续？','A full rebuild clears user configuration, old runtime state and DarkerLab network rules, then recreates the training copy. Continue?'):t('安装或修复独立训练副本？','Install or repair the standalone training copy?'))){if(s.pathDraft)await savePaths();await call('launcher.install',{rebuild:action==='rebuild'});}break;
      case 'camp':
        if(s.route==='home'){
          if(s.running){if(await confirm(t('停止训练','Stop training'),t('结束当前训练和本机服务？','Stop this training session and training connection?')))await call('launcher.stop');}else await startOrInstall();
        }else if(!live()){
          await startOrInstall();
        }else if(s.state.has_player!=='1')await send('room 1');
        else if(s.route==='monsters'||s.route==='equipment')await send((spawnMode()==='boss'?'boss-monster ':'switch-scene current ')+monsterTarget());
        break;
      case 'solo-start':
        await save({soloMode:true});
        await call('launcher.start');
        break;
      case 'solo-stop':await call('launcher.stop');break;
      case 'solo-refresh':await loadSoloSummary();break;
      case 'mods-refresh':{
        const refreshed=await refreshModules();
        if(refreshed!==false)toast(t('外置模块列表已刷新。','External module list refreshed.'));
        break;
      }
      case 'cancel':await call('launcher.cancel');break;
      case 'reset-state':await send('reset-character');break;
      case 'reset':case 'reset-position':case 'clear':case 'recover-attack':await send(action);break;
      case 'career-apply':{
        await savePreset();
        s.careerDirty=false;
        if(live()){
          toast(t('职业配置已保存，正在游戏内应用…','Class preset saved; applying in game…'));
          const payload=abilityCommands().map(command=>{const match=command.match(/^ability apply (\S+) (.*)$/);return match?match[1]+'='+match[2]:'';}).filter(Boolean).join(';');
          await send('career loadout '+s.preset.classIndex+(payload?' '+payload:''));
        }
        break;
      }
      case 'unequip':{
        const slot=Number(node.dataset.slot),item=equipmentModel()[slot];
        if(item){
          const token=slotToken(slot);
          if(live())await send(`equip-slot ${token} clear ${item.id}`);
          else{
            const equipmentCommands=s.preset.equipmentCommands.filter(command=>command.split(' ')[1]!==token);
            await savePreset({...s.config.TrainingPreset,equipmentCommands});
            s.preset.equipmentCommands=equipmentCommands;
          }
        }
        if(s.fit?.slot===slot)s.fit=null;
        break;
      }
      case 'equip-confirm':{const {slot,itemId,affixes}=activeFit();await equipmentCommands([equipCommand(slot,lookupItem(itemId),affixes)]);break;}
      case 'bag':{const command='item '+selected('inventory');if(live())await send(command);else{const bagCommands=[...(s.preset.bagCommands||[]),command];await savePreset({...presetValue(),bagCommands});s.preset.bagCommands=bagCommands;}break;}
      case 'save-loadout':await saveCurrentLoadout();break;
      case 'apply-saved':await applySelectedLoadout();break;
      case 'restore-loadout':await send('load-loadout '+s.loadout.slice('game:'.length));break;
      case 'read-logs':await loadLogs();break;
      case 'open-logs':await call('files.openDirectory',{path:s.root+'/runtime'});break;
      case 'clear-logs':if(await confirm(t('清空日志','Clear logs'),t('清空当前统一日志？','Clear the current unified log?')))await call('logs.clear');break;
      case 'check-updates':await call('launcher.checkUpdates');break;
      case 'apply-update':if(await confirm(t('应用更新','Apply update'),s.update.version+'\n'+s.update.notes))await call('launcher.applyUpdate');break;
    }
  }
  function routeAction(event){
    const stepControl=event.target.closest('[data-step]');
    if(stepControl&&!stepControl.disabled){
      const entry=stepControl.closest('.number-field').querySelector('input');
      if(stepControl.dataset.step==='1')entry.stepUp();else entry.stepDown();
      entry.dispatchEvent(new Event('input',{bubbles:true}));return;
    }
    const windowControl=event.target.closest('[data-window]');
    if(windowControl){if(host.available)void call('window.action',{action:windowControl.dataset.window}).catch(error=>toast(error.message,true));return;}
    const node=event.target.closest('[data-action]');if(!node||node.disabled)return;
    const action=node.dataset.action,list=node.dataset.list;
    if(action==='manual'){const name=node.dataset.manual;if(s.manual===name)return;s.manual=name;render();void loadManual(name);return;}
    if(action==='confirm-no'||action==='confirm-yes'||action==='ability-clear'||action.startsWith('directory-'))return;
    if(action==='close-dialog'){closeDialog();return;}
    if(action==='ability-picker'){if(canEdit())openAbilityPicker(node.dataset.kind,Number(node.dataset.index));return;}
    if(action==='memory-picker'){if(canEdit())openMemoryPicker(node.dataset.group,node.dataset.kind,Number(node.dataset.groupIndex),Number(node.dataset.index));return;}
    if(action==='segment'){
      if(node.getAttribute('aria-checked')==='true')return;
      const id=node.parentElement.id,value=node.dataset.value;
      if(id==='spawn-mode'){
        const target=monsterTarget();
        if(!isBossTarget(target))return;
        spawnModeTarget=target;
        s.spawnModeOwner=target;
        s.spawnMode=value;
      }
      else if(id==='monster-difficulty')s.filters.monsters.selected=value;
      else if(id==='monsters-kind')s.filters.monsters.kind=value;
      else if(id==='mods-filter'){s.modFilter=value;render();return;}
      rememberChoices();render();return;
    }
    if(action==='clear-slot'){if(actionPending)return;s.fit=null;render();$('#inventory-query').focus({preventScroll:true});return;}
    if(action==='slot'||action==='equip'||action==='weapon-set'){
      if(actionPending)return;
      const fit=activeFit();
      try{
        if(action==='slot')targetEquipmentSlot(Number(node.dataset.slot));
        else if(action==='equip'){
          const item=lookupItem(selected('inventory')),slot=api.slotDefinitions.find(slot=>slot.key===item.slotType).index;
          targetEquipmentSlot(slot<2?weaponGroups[secondWeaponsAvailable()?weaponSet:0][slot]:slot,item.id);
        }else{
          weaponSet=Number(node.dataset.set);
          if(fit&&(fit.slot<2||fit.slot>=12)){
            const slot=weaponGroups[weaponSet][fit.slot%2];
            if(slot!==fit.slot)targetEquipmentSlot(slot,fit.itemId);
          }
          else render();
        }
      }catch(error){toast(error.message,true);}return;
    }
    if(action==='select-item'){
      const id=node.dataset.item;
      const fit=list==='inventory'&&activeFit();
      if(fit){
        if(s.catalog.itemFamilies.byVariant.get(fit.itemId)?.id!==id)try{selectEquipmentItem(fit,id);render();}catch(error){toast(error.message,true);}
        return;
      }
      const families=list==='monsters'?s.catalog.monsterFamilies:s.catalog.itemFamilies;
      if(families.byVariant.get(selected(list))?.id!==id){s.filters[list].selected=id;rememberChoices();}
      render();return;
    }
    dispatchAction(action,node);
  }
  function handleContextMenu(event){
    event.preventDefault();
    const node=event.target.closest('[data-action="ability-picker"],[data-action="slot"]');
    if(!node)return;
    if(node.disabled||!canEdit())return;
    if(node.dataset.action==='ability-picker')setAbilitySlot(node.dataset.kind,Number(node.dataset.index),'');
    else dispatchAction('unequip',node);
  }
  function dispatchAction(action,node){
    if(actionPending)return;
    actionPending=true;
    void runAction(action,node).catch(error=>toast(error.message,true)).finally(()=>{actionPending=false;render();});
  }
  function editInput(event){
    const node=event.target;
    if(node.id==='source-path'||node.id==='target-path'){s.pathDraft||={};s.pathDraft[node.id.split('-')[0]]=node.value;render();}
    else if(node.id==='loadout-name')s.loadoutName=node.value;
    else if(node.id==='mods-query'){s.modQuery=node.value;render();}
    else if(node.id==='inventory-query'&&activeFit()){activeFit().query=node.value;render();}
    else if(node.id.endsWith('-query')){const list=node.id.replace('-query','');s.filters[list].query=node.value;render();}
    else if(node.dataset.affixValue!==undefined)activeFit().affixes[Number(node.dataset.affixValue)].value=node.valueAsNumber;
    else if(node.id==='disclaimer-consent')$('#dialog [data-action="accept"]').disabled=!node.checked;
  }
  async function change(event){
    const node=event.target;
    if(node.matches('input[type="text"], input:not([type]), input[type="number"]'))return;
    if(node.dataset.modToggle!==undefined){
      if(s.modBusy){render();return;}
      const enabled=node.checked;
      s.modBusy=true;
      try{
        const result=await call('mods.setEnabled',{modId:node.dataset.modToggle,enabled});
        if(Array.isArray(result.modules))s.config={...s.config,Modules:result.modules};
        toast(enabled?t('已启用外置模块；下次启动生效。','External module enabled; applies on next start.'):t('已停用外置模块；下次启动生效。','External module disabled; applies on next start.'));
      }catch(error){toast(error.message,true);}
      finally{s.modBusy=false;render();}
      return;
    }
    if(node.dataset.config){const key=node.dataset.config,value=node.type==='checkbox'?node.checked:node.value;await save({[key]:value});if(key==='Language')void loadBuiltIn();}
    else if(node.id==='loadout-select')s.loadout=node.value;
    else if(node.id==='inventory-slotType'){s.filters.inventory.slotType=node.value;rememberChoices();}
    else if(node.id==='inventory-rarity'){s.filters.inventory.rarity=node.value;rememberChoices();}
    else if(node.dataset.affixKey!==undefined){const row=activeFit().affixes[Number(node.dataset.affixKey)];const entry=s.catalog.properties[row.pool].find(item=>item.key===node.value);row.key=entry.key;row.value=entry.minimum;}
    else if(node.id==='class-id'){setClass(node.value);s.fit=null;s.careerDirty=true;if(live()&&s.preset.classIndex)await send('class-preview '+s.preset.classIndex);}
    else if(node.dataset.trainingSetting){
      const key=node.dataset.trainingSetting;s.preset.settings||={...defaultSettings};s.preset.settings[key]=node.type==='checkbox'?node.checked:node.value;
      if(live()){s.settingsDirty=true;const command=toggles.find(row=>row[0]===key);try{await send(command?`${command[1]} ${node.checked?'on':'off'}`:`speed both ${s.preset.settings.player_speed} ${s.preset.settings.monster_speed}`);}finally{s.settingsDirty=false;}}else await savePreset();
    }
    render();
  }
  /* ===== Events and boot ===== */
  function subscribe(){
    host.on('windowState',value=>{s.maximized=value.maximized;updateChrome();});
    host.on('busy',value=>{
      if(value){s.progress={};taskResultPending=false;}
      else if(s.busy){taskResultPending=!initializing;initializing=false;}
      s.busy=value;render();
    });
    for(const key of ['running','scanBusy','checks','sequence','update','flow'])host.on(key,value=>{if(key==='flow'&&s.flow.stage!==value.stage)s.progress={};if(key==='scanBusy')s.scanProgress={};s[key]=value;render();if(key==='flow')loadTrainingCatalog();});
    host.on('config',value=>{s.config=value;render();});
    host.on('status',value=>{if(!s.busy&&taskResultPending){taskResultPending=false;if(s.route!=='home')toast(plainZh(value));}if(s.route==='home')updateHomeActionProgress();if(trainingRoutes.has(s.route))renderTrainingBar();updateChrome();});
    host.on('progress',value=>{s.progress=value;if(s.route==='home')updateHomeActionProgress();if(s.route==='solo')render();if(trainingRoutes.has(s.route))renderTrainingBar();updateChrome();});
    host.on('scanProgress',value=>{s.scanProgress=value;if(s.route==='home')updateHomeActionProgress();if(trainingRoutes.has(s.route))renderTrainingBar();});
    host.on('log',line=>{s.logText=(s.logText+'\n'+line).slice(-250000);renderLog();});host.on('logReset',()=>{s.logText='';renderLog();});
    host.on('state',value=>{const before=JSON.stringify([s.preset.classId,s.preset.settings,s.state.can_reset,s.state.can_reset_position,s.state.can_clear,s.state.has_player,s.state.presets]);s.state=value;syncLive();if(JSON.stringify([s.preset.classId,s.preset.settings,value.can_reset,value.can_reset_position,value.can_clear,value.has_player,value.presets])!==before)render();});
    host.on('connection',value=>{s.connected=value;s.fit=null;if(!value){s.models={};s.state={};}refreshCatalog();render();});
    host.on('catalog',raw=>{try{receiveCatalog(raw);}catch(error){s.scan=null;s.catalog=null;s.fit=null;render();toast(error.message,true);}});
    host.on('model',({name,text})=>{s.models[name]=text;if(modelKeys.includes(name)){
      if(name==='panel-items.tsv'||name==='panel-property-pools.tsv')s.fit=null;
      refreshCatalog();
    }else syncLive();render();});
    host.on('error',({title,detail})=>{taskResultPending=false;if(s.route!=='home'||!s.flow.active)toast(plainZh(title)+(detail?'：'+plainError(detail):''),true);});host.on('commandFailed',({message})=>toast(message,true));
    host.on('receipt',({title,detail})=>{const heading=plainZh(title||'').trim(),body=plainZh(detail||'').trim();let text=heading&&body&&!body.includes(heading)&&!heading.includes(body)?heading+'：'+body:(heading||body);if(!text||!/[\u4e00-\u9fff]/.test(text))text=t('操作完成','Done');toast(text);syncLive();render();});
    host.on('showTraining',()=>{location.hash='monsters';});host.on('panelToggle',()=>{if(s.state.panel_visible==='1'){location.hash='monsters';void call('window.action',{action:'show-training'});}});
  }
  async function start(){
    $('#app').innerHTML='<div class="app-shell"><header class="titlebar"><div class="brand"><img src="https://assets.darkerlab.local/logo.ico" alt="" draggable="false"><span id="brand-name">冒险者营地</span></div><div class="header-actions"><span id="connection" role="status"></span><span id="author" class="author-badge">作者：DarkerLab</span><div class="window-controls"><button type="button" class="icon-button" data-window="minimize"></button><button type="button" class="icon-button" data-window="maximize"></button><button type="button" class="icon-button" data-window="close"></button></div></div></header><div class="workspace"><nav class="top-nav"></nav><main id="main-content" class="main"></main><footer id="training-bar" class="training-bar" hidden></footer></div></div><dialog class="dialog" aria-labelledby="dialog-title" id="dialog"></dialog><div class="feedback" id="toast-region" role="region" aria-live="polite"></div>';
    observer=new IntersectionObserver(entries=>{for(const entry of entries)if(entry.isIntersecting){observer.unobserve(entry.target);void attachImage(entry.target);}});
    catalogTail=new IntersectionObserver(entries=>{
      for(const {target,isIntersecting} of entries){
        const grid=target.parentElement,mounted=mountedCatalogs.get(grid);
        if(isIntersecting&&grid?.isConnected&&mounted?.tail===target&&!grid.closest('dialog[data-closing]'))appendCatalog(grid,mounted);
      }
    });
    document.addEventListener('click',routeAction);document.addEventListener('input',editInput);document.addEventListener('change',event=>void change(event).catch(error=>{toast(error.message,true);render();}));
    document.addEventListener('click',event=>{
      if(s.route!=='equipment'||!s.fit||actionPending)return;
      const path=typeof event.composedPath==='function'?event.composedPath():[];
      if(path.some(node=>node instanceof Element&&(node.id==='equipment-browser'||node.matches('[data-action="slot"],[data-action="weapon-set"],[data-action="clear-slot"]')||node.tagName==='DIALOG')))return;
      const target=event.target instanceof Element?event.target:null;if(!target)return;
      if(target.closest('#equipment-browser,[data-action="slot"],[data-action="weapon-set"],[data-action="clear-slot"],dialog'))return;
      s.fit=null;render();
    });
    document.addEventListener('contextmenu',handleContextMenu);
    document.addEventListener('dragstart',event=>event.preventDefault());
    document.addEventListener('auxclick',event=>event.preventDefault());
    document.addEventListener('mousedown',event=>{if(event.button===1)event.preventDefault();});
    document.addEventListener('keydown',event=>{
      const role=event.target.getAttribute('role');
      if(!['tab','radio'].includes(role)||!['ArrowLeft','ArrowRight','ArrowUp','ArrowDown','Home','End'].includes(event.key))return;
      if(role==='tab'&&['ArrowUp','ArrowDown'].includes(event.key))return;
      const options=[...event.target.parentElement.querySelectorAll(`[role="${role}"]:not(:disabled)`)];
      const index=options.indexOf(event.target);if(index<0)return;
      const next=event.key==='Home'?0:event.key==='End'?options.length-1:(index+(['ArrowLeft','ArrowUp'].includes(event.key)?-1:1)+options.length)%options.length;
      event.preventDefault();const id=options[next].id;options[next].click();document.getElementById(id)?.focus({preventScroll:true});
    });
    $('#dialog').addEventListener('close',()=>{if(!$('#dialog').open)choiceApi.close();});window.addEventListener('hashchange',route);
    $('#dialog').addEventListener('cancel',event=>{event.preventDefault();if(s.consent)closeDialog();});
    new ResizeObserver(scheduleSelections).observe($('.workspace'));
    window.addEventListener('resize',scheduleSelections);
    route();
    if(!host.available){toast(t('请通过 冒险者营地 启动器打开。','Open this page with the Adventurer\'s Camp launcher.'),true);return;}
    restoreChoices();
    try{restoreNamedLoadouts();}catch(error){toast(error.message,true);}
    try{
      subscribe();const snapshot=await call('app.snapshot');Object.assign(s,snapshot);if(s.version)document.title='冒险者营地v'+s.version;s.scan=null;s.catalog=null;if(snapshot.catalog?.schema)receiveCatalog(snapshot.catalog);else refreshCatalog();route();
      if(s.consent){void loadBuiltIn();return;}
      const disclaimerLanguage=s.config.Language||'zh',disclaimerRaw=window.DARKERLAB_MANUALS?.[disclaimerLanguage+':disclaimer']||'',text=disclaimerLanguage==='en'?disclaimerRaw:zhPlain(disclaimerRaw);if(!text.trim())fail('使用声明内容缺失。','The disclaimer is missing.');
      const consent=`<div class="consent"><input class="check-control" type="checkbox" id="disclaimer-consent"><label class="label" for="disclaimer-consent">${esc(t('我已阅读、理解并同意免责声明全部内容','I have read and agree to the disclaimer'))}</label></div>`;
      showDialog(tr(help.disclaimer),`<pre class="manual-view" tabindex="0">${esc(text)}</pre>`,consent+row(button(t('退出','Exit'),'decline')+button(t('同意并继续','Agree and continue'),'accept',{role:'primary',disabled:true})));
    }catch(error){toast(error.message,true);}
  }
  void start();
})();
