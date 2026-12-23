# 原生桥接、GameInfo 与崩溃链

> 归档口径：本文是最后一击死亡通知崩溃与进程内 GameInfo fallback 的技术结论，不是逐次运行叙事。崩溃链的指令、栈、哈希和寄存器值来自 0.18.155.10192 的固定离线副本，换 EXE 即失效；0.18.158、159、160、161 的偏移是历史适配值；0.18.162.11076 是应用 0.6.0 对应的游戏基线，只完成静态适配、启动、TrainingCamp 桥、GameInfo fallback 安装和一次精英军阀生成，死亡、成就与掉落链没有重验。本文是归档，文中的运行结论只对固定 build 的已记录运行成立。

## 一、两类机制与版本边界

本文把 bridge 和 fallback 严格分开。bridge 是桥：Lua 通过 UE4SS 反射读取活对象，或通过 package.loadlib 调用训练 DLL 的导出函数；它只操作已经存在的对象，不创建引擎原版没有的会话状态。fallback 是固定 build 的兼容补丁：在进程内改写一个原生 getter 的入口，只在原查询输入为空时改指向 GameState 上真实存在的 DCGameInfo；它不是服务器，不是首次填充修复，不是跨版本补丁，进程退出即消失。

旧 build 0.18.155.10192 的固定输入是 NoAC EXE 2bd1fab631368e80d15721eb66485f901c1a44fba9fb926ae3d4898c8f52e271，原始只读 EXE 是 6058e27c173c885d3e514e535bd1e33867d3de0566ba9f47f69abbae63bcab7b。文中所有 0x146 开头地址、0x51041da、0x61393d1、0x1ac 都只对该训练 EXE 成立。0.18.162.11076 的最终训练 EXE 是 b9201c19f188794880ec4b6e7b36ab7570ab36109c321b3f0e04deb38837544d，GameInfo getter 已迁到 RVA 0x693fd20，字节仍是 48 8d 81 90 01 00 00 c3；运行时 fallback 报告 field=0x190。162 的 DCGameStateBase.GameInfo 字段 0x700 是从 160 和 161 沿用，没有在 162 独立验证，不能把 155 的 0x6f8 或 160 的 0x700 直接当成 162 的结论。

版本边界不是形式要求。0x51041da 在 162 没有对应指令，0x61393d1 也没有对应死亡通知 wrapper；162 的死亡链必须重新定位。反过来，162 启动链通过也不能证明 155 的崩溃已修复。每一条结论都必须带 build、EXE 哈希和进程条件，否则只能写 UNKNOWN。

## 二、GameInfo 的两份副本与布局

GameInfo 在两个不同对象上各有一份，语义和偏移都不同。

DCGameStateBase 的 GameInfo 在 155 偏移 0x6f8，162 记录为 0x700，但 162 未独立复核。它表示地图或对局状态中的 DCGameInfo，属性记录 0x14bd9f020 名为 GameInfo，偏移 0x6f8，通知为 OnRep_GameInfo，flags 原值 0x20080100000020，引用位于属性表 0x14bd9f4f0；DCGameStateBase 描述 0x14bd9f780 的属性表指针为 0x14bd9f420，串联到这条记录。原生 getter 0x146679850 返回 GameState+0x6f8。ServerAccountSubsystem 的记录 0x14c105a20 同样引用结构工厂 0x146320450，但偏移是 0x190，通知指针为 0，setter 和 getter 槽都是 0。两条记录都不是“只读”证明，直接内存写入、反射赋值和复制系统仍然可能存在。

ServerAccountSubsystem 的 GameInfo 在 155 偏移 0x190，162 运行时记录也是 field=0x190。子系统注册大小是 0x548，生成属性表 0x14c105aa0 的三个字段依次是 HttpWrapper@0x90、GameInfo@0x190、TcpWrapper@0x350。GameInfo 的属性描述 0x14c105a20 指向结构工厂 0x146320450；该工厂引用类型描述 0x14df930b0，名称是 DCGameInfo，属性表是 0x14c04dd10。DungeonIdTag 的记录位于 0x14c04d620，偏移 0x1c，结构工厂 0x1450fd130 对应 GameplayTag。本地 usmap 同样把 ServerAccountSubsystem.GameInfo 声明为 DCGameInfo，把 DungeonIdTag 声明为 GameplayTag。

getter 0x1468c9b50 的实际 8 字节是 48 8d 81 90 01 00 00 c3，即 LEA RAX,[RCX+0x190]; RET。这个短函数没有 pdata 记录，共 8 字节，不能把 8 字节边界本身当成异常；它是编译器生成的字段访问函数，不是完整 C++ 方法。调用者在 0x1464697d7 调用它之前设置 RDX=RAX+0x1c，于是空输入也产生 0x190+0x1c=0x1ac。

关键区别必须说清楚：所谓“GameInfo 缺失”，不是 DCGameStateBase 上没有 GameInfo，而是 ServerAccountSubsystem 实例没有建立，类型查询返回 null。死亡或成就检查在 null 结果上继续计算字段地址，才读到低地址。把它写成“GameState 没有 GameInfo”会导向错误修复，例如往 GameState 上重复写字段或伪造子系统。

## 三、崩溃值流的逐指令还原

死亡通知进入成就条件检查后，调用路径先用 ServerAccountSubsystem 类型查询会话对象。155 的调用点是 0x146469640，它先对参数对象调用虚函数槽 +0x170；返回对象本身或其 +0x228 字段为空时，跳过 subsystem lookup；非空时取得 ServerAccountSubsystem 的注册类描述符，并对 returned_object+0x228+0x100 调用 0x1437f5b30。之后代码不检查返回对象是否为空，直接计算 +0x190，再在 0x1464697d7 把 RDX 设为 RAX+0x1c，调用 0x1451041d0。

崩溃 RIP 是 RVA 0x51041da，映射到 VA 0x1451041da 后指令为 CMP qword ptr [RDX],0。异常中 RDX=0x1ac，所以访问冲突是对小地址 0x1ac 的直接读取，异常码 0xc0000005，exception_info[1] 也是 0x1ac。值流可以写成：

```text
0x146469640
  → 虚槽 +0x170 / 字段 +0x228 守卫
  → 0x1437f5b30(returned_object + 0x228 + 0x100)
  → 返回空
  → 0x1468c9b50(空) = 0 + 0x190
  → LEA RDX, [RAX + 0x1c] = 0x1ac
  → 0x1451041d0
  → CMP qword ptr [RDX], 0   ; RVA 0x51041da
```

这组证据说明故障地址来自“空子系统结果加 GameInfo 偏移加 DungeonIdTag 偏移”，不是“已经取得地牢标识但值为空”。它也不能被解释成“world context 为空”：RSI、RDI、RBX 都落在已提交内存区域，RDX 才是 0x1ac；输入对象存在，只是 subsystem 查询结果为空。

0x1437f5b30 的完整语义仍未命名。已有反编译把它显示为集合/动态依赖查找路径：优先查询集合及派生类缓存，仅在初始化候选表含该类时尾调用登记函数，不存在候选时返回 0。+0x100 容器的精确拥有者类型没有独立确认。0x1464696c2 是另一条相关路径，它在可见伪代码中要求 FUN_1463e1990() 及其 +0x228 字段非空，再调用类型注册函数，注册结果缺失时继续走失败分支。0x14664cb05/2c 和 0x1463df787/7ae 也都在分支继续前检查 0x146395cd0(0) 返回非空。这些证据证明调用者的守卫和失败行为，不证明 Tutorial 运行时该对象为什么为空。

## 四、对象身份：成就组件、控制器与死亡通知

故障上下文 RSI 首指针是 0x14bd884f0，该函数表属于 DCGameAchievementComponent。注册工厂 0x146184280(0) 传入 UTF-16 名称 DCGameAchievementComponent（VA 0x14bd88aa0）、大小 0x100 和构造包装器 0x14618a2d0；构造包装器把 0x14bd884f0 写入对象首字段，与 RSI 内存吻合，因此类型结论不只来自相邻字符串。outer 的首指针是 0x14bef3b80，属于 DCPlayerController：注册工厂 0x14623afa0(0) 传入名称 DCPlayerController（VA 0x14bef5410）、大小 0xda8 和包装器 0x14623eed0，后者写入 0x14bef3b80。

成就组件的接口函数表 0x14bd88a78 的 +0x10 项是 0x14646e1a0；该函数把接口参数减 0xc0 回到组件本体。0x14618f338 也明确返回 param-0xc0。这个范围与栈 RVA 0x646e2bf 的方法范围吻合。栈 RVA 0x61393d1 落在 OnFMsgGASActorDieNotifyBlueprint 的 native wrapper：PE 范围 0x6139300 到 0x613944c，绝对函数 0x146139300，名字/函数成对表位于 0x14bcdbc58，前一项 0x14bcdbc50 指向 ASCII OnFMsgGASActorDieNotifyBlueprint（VA 0x14bcc4498）。wrapper 内部调用对象虚函数 +0xaa0，完整死亡广播实现没有恢复。

运行态名称快照进一步确认：RSI 对应 BP_DCPlayerController_C.GameAchievement，类 DCGameAchievementComponent；RBX 对应 Class /Script/DungeonCrawler.ServerAccountSubsystem；outer 为 BP_DCPlayerController_C；同一控制器还有 LootV2 指向 DCLootComponent。较早的崩溃没有保存精确对象全名，不能与后来的快照混为同一对象；只能确认类型与 outer 链一致。

死亡方法的静态顺序也在 155 上闭合。Lich 函数表 RVA 0xbe8c388 的 +0xaa0 指向原版死亡方法 0x14678f890；该方法在 0x14678fae7 调用 0x146674ed0，异常栈中的返回地址是 0x14678faec，说明异常发生时这次调用尚未返回。后续 0x14678fb1c 才调用 0x146770a90 获取 ItemGenerateInterface，接口注册函数 0x14635b2f0 使用 UTF-16 名称 ItemGenerateInterface（VA 0x14c0d4528）；随后引用 ASCII Luck（VA 0x14bbb37c0），读取浮点返回值，在 0x14678fbef 放入 XMM1，于 0x14678fbf5 调用接口虚方法 +0x10。最短调用顺序是：Lich 死亡通知 → 玩家/成就条件检查（此处读取 0x1ac 崩溃）→ 返回后才获取 ItemGenerateInterface → Luck 输入 → 接口调用。这个顺序只覆盖已定位的 native 调用，不是完整死亡系统的全局顺序。

## 五、崩溃的稳定复现条件

崩溃不是每次击杀都出现，也不是只在自动脚本下出现。固定 155 副本上，多组独立运行都在 Lich 濒死、由游戏内原版 PrimaryAttack 输入完成最后一击时命中同一 RVA 0x51041da、同一访问地址 0x1ac。

触发条件可以归纳为一组共同前提：Lich 仍在濒死区间；最后一击由游戏内原版 PrimaryAttack 输入完成；免伤开启且原版 GAS 已初始化；玩家与 Boss 的距离进入近战有效范围。满足条件时，Boss 剩余 22.108299、27.60349、9.54713、4.23 HP 的多次独立运行都在 0x51041da 读取 0x1ac。距离 399 的一次攻击未造成伤害，不能计入复现；移到 150.33 并确认 weapon hold=1 后才进入有效最后一击。窗口消息方式需要命中已验证的 UnrealWindow，否则焦点限制会让攻击不成立。1HP 诊断把 Health.BaseValue/CurrentValue 从 1375.1276855469 写为 1、MaxHealth 保持 2100，随后同样由原版攻击触发该异常；它只缩短濒死阶段，不改变崩溃链。

另一组真实战斗运行把 Boss 从 2100 打到 14.961242675781，同样在最后一击附近捕获 c0000005、RVA 0x51041da、RDX=0x1ac、异常读取地址 0x1ac；直到最后一条攻击前 Boss 仍 14.96 HP，因此不能说 HP 归零或死亡完成。该运行没有下一轮，没有新的 victory-round END，也没有掉落成功证据。

这些运行的共同结论是：同一死亡通知/成就链崩溃可在固定 155 输入上重复；崩溃点总在“查询结果为空仍计算字段地址”的分支；原版攻击输入、免伤开启、Lich 濒死是稳定触发条件。缺失 ServerAccountSubsystem 的空查询是完整因果仍是 HYPOTHESIS；原版服务器 World 的正确创建入口和依赖初始化仍是 UNKNOWN。

原生栈在多次复现中一致：0x51041da → 0x64697dc → 0x6469d47 → 0x645f799 → 0x647a61f → 0x646e2bf → 0x6675098 → 0x678faec → 0x61393d1，随后出现 UE4SS.dll RVA 0x467127 的 ProcessEvent 包装帧并重复嵌套。内存窗口显示 RDX=0x1ac，RDI、RSI、RBX 都落在已提交内存区域，因此不能把 RDI 直接标成空世界上下文。0x64696c2 到 0x6469852 的 unwind flags=4，CHAININFO 父段是 0x6469640 到 0x64696c2；0x6469d3c 到 0x6469d86 链到 0x6469bb0 到 0x6469c5e。这些是异常展开区段，不能逐段当成独立 C++ 函数；旧 Ghidra 伪签名中的 unaff 寄存器很可能由错误切段产生，不能当真实签名。

## 六、ServerAccountSubsystem 的注册、布局与生命周期

注册函数 0x146395cd0(0) 引用 UTF-16 名称 ServerAccountSubsystem（VA 0x14c120ad0，文件偏移 0xc11f6d0）和包 /Script/DungeonCrawler。它把名称、大小 0x548、默认对象回调 0x1463ac930、构造/拷贝回调 0x1463a33b0 和默认值回调 0x1463a4960 传给注册工厂 0x14191c6c0。0x1463ac930 调用 0x146395cd0(0)，把返回值和位于 0x14c120a90 的静态数据交给通用注册函数 0x14191f560；这证明该调用点注册类型信息，不证明创建了实例。0x1463a33b0 调用父初始化候选 0x1437d98c0 后，明确把对象首字段设为 0x14c120748，再对 0x548 对象字段执行初始化；因此 0x14c120748 可确认是此注册类构造路径设置的 vtable 地址，父类名称仍未知。0x1463a4960 返回 0，表示此回调未提供非零默认对象值，不据此推断实例化条件。

生命周期候选有 0x1468cf2f0、0x1468cb1a0、0x1468c7b00、0x1468c9400。已恢复的引用均来自静态数据地址，不是已恢复直接调用点；这与函数指针表或虚调用目标相容，但不能单凭引用类型认定它们属于 ServerAccountSubsystem 的 vtable。HYPOTHESIS：0x1468cb1a0 注册回调、写入对象字段并绑定两个委托，像初始化路径；0x1468c7b00 释放多个共享引用并检查对象字段，像清理路径。尚无已确认调用者或类继承关系，不能据此命名构造/析构函数。Ghidra 直接引用扫描在注册函数地址发现若干调用点，但候选字符串 0x14c120ad0、候选 vtable 0x14c120748 及候选 vtable 项 0x14c1209e8/9f0/9f8 没有得到已分析引用；数据库覆盖和引用恢复不完整，所以这不是“无其他引用/未创建”的证明。构造回调通过元数据函数指针引用，本就不要求有直接 CALL 交叉引用。

Tutorial 运行态探针给出更硬的边界。固定 NoAC build 0.18.155.10192 经本地服务进入 Lobby，再用 TrainingCamp 既有 command 第 1 项切到 Arena_Crypt_Vault_P，GameMode 为 BP_GameModeTutorial_C；运行记录确认新地牢 pawn 和 14 条保存配装恢复。World 的 OwningGameInstance 为 BP_GameInstance_C /Engine/Transient.GameEngine_2147482566:BP_GameInstance_C_2147482506。FindAllOf("GameInstanceSubsystem") 返回 21 个实例，包括同一 outer 下的 ClientAccountSubsystem；ServerAccountSubsystem 及 ServerAccountSubsystem_C 返回 nil。ServerAccountSubsystem 类和 CDO 存在，反射父链为 ServerAccountSubsystem → GameInstanceSubsystem → Subsystem → Object。因此缺的是此 GameInstance 的实例，不是整个子系统框架或类型注册。反射范围只枚举到 4 个函数：UnbindMsgAll、UnbindMsg、TerminateBase、BroadcastMsgBlueprint；GameInstanceSubsystem 基类没有 UE4SS 枚举到的蓝图函数，这不覆盖未反射的 C++ 虚函数。

创建谓词是 0x1468cf2f0。它检查候选对象类链后调用 0x143077660；0x143077660 读取 param+0x30 关联对象的 +0x23c 字节，空指针时返回 0。进程内只读 DLL 在 GameInstance 上读到 +0x30=0x7feea2e6b9e0，+0x23c 字节为 0x00；同时 +0x38 是反射的 LocalPlayers，+0x48 是 OnlineSession；输出声明 writes_to_game_memory=0 hooks_installed=0。公开 UE 的 UGameInstance 有 FWorldContext* WorldContext、TArray<ULocalPlayer*> LocalPlayers 和 UOnlineSession* OnlineSession；FWorldContext 在 ActiveNetDrivers 后依次有 PIEInstance、PIEPrefix、PIEWorldFeatureLevel、RunAsDedicated、bWaitingOnOnlineSubsystem、AudioDeviceHandle。本 build 反射字段到 ActiveNetDrivers=0x210，所以 +0x23c 与 RunAsDedicated 布局一致；这是结构/运行值交叉证据，不是该 EXE 符号证明。0x1468cf2f0 的 0x1468cf328 调用接收 FUN_1463dced0() 返回的上下文对象；FUN_1463dced0 从全局上下文表取对象的 +0x228 并检查后返回。谓词随后读取 param+0x30 指针的 +0x23c 字节。因此 Tutorial 客户端的 RunAsDedicated=false 直接使 ServerAccountSubsystem 创建条件为 false；不应在客户端强行改该字段。公开 UE 的 USubsystem::ShouldCreateSubsystem 默认返回 true，项目类覆盖逻辑额外加入服务器上下文门控；这只作语义对照，不能当作厂商该 build 源码。

## 七、首填候选的逐项排除

首次 GameInfo 写入没有闭合，但已经排除多条看似可行的路径。

OnGameInfoSet 和 OnRep_GameInfo 的分派槽是 DCGameStateBase+0x7d8，指向 0x14667ead0。该函数直接读取 GameState 已有 GameInfo，更新全局 GameId，向监听者传递 GameState+0x6f8，并处理后续对象关联；可见直接行为不是向 ServerAccountSubsystem.GameInfo 写入首次对局数据。监听者的全部间接作用、蓝图派生类覆盖、首次 GameState 写入者和运行效果仍 UNKNOWN。

0x1468ceeb0 会复制完整 GameInfo 到子系统并处理通知，但唯一定位到的原始直接调用候选位于 0x1466a35e0，调用点 0x1466a37e5；该调用者先取得已有 GameInfo、复制到临时值、更新 CurrentDungeonData 后再调用，属于既有对局数据的更新消费者，不能当成首次建局入口。

两个 +0x6f8 写入候选 0x14663e2f4、0x14664549e 所在展开片段包含对象 +0x6f8 写入，但都通过 0x14621dd00(0) 检查类型；注册工厂传入名称地址 0x14bed1a00，只读 UTF-16 解码为 DCPlayerCharacterAnimInstanceBase，大小 0x790。因此不能把这些写入归属到 DCGameStateBase.GameInfo；片段反编译含 unaff，不把伪签名当真实 ABI，也不外推其他首填路径不存在。

位移扫描只得到候选。对 .pdata 指令片段扫描 0x714（已知 GameState 字段候选 0x6f8+0x1c）得到 79 处命中，不等于 79 处 GameInfo 访问。指令 0x146609362 的展开链为 0x1466092b4 → 0x1466092a9 → 0x146609170；重新反编译最后入口后，+0x714 赋值来自另一份数据的 +0x44，与 DungeonIdTag 相对偏移 0x1c 不一致，对象类型未闭合。全 EXE 的 0x6f8 位移扫描 785 处命中，没有全部归属对象类型；类工厂 0x146198150 的原始引用扫描达到脚本 128 条上限，属于截断候选集，不是完整调用者集合。

名称和指针扫描也没有找到可执行的首填 wrapper。精确 ASCII 名字/绝对指针对扫描没有找到 SetGameInfo、SetGameStateData 的相邻名字/代码指针对；检出的 OnGameInfoSet/GetGameInfo 记录中，0x146197b40、0x146197b10 只是元数据获取工厂，不能称新的执行 wrapper。精确 64 位指针扫描没有找到 0x1468ceeb0、0x146609170 的文件内绝对指针；这不排除直接调用、相对表、间接分派、蓝图或网络反序列化路径。

getter 0x146679850 的直接 CALL/JMP 候选 31 处。两个 GameInstance 附近的候选 0x14651bfe7、0x14651c057 把返回地址传给 0x14669ece0、0x14669ee80；前者读取 GameInfo+0x40 对象并测试其 +0xf1 字节，后者检查同一对象后调用另一谓词。可见行为是读取条件，不是首填。0x14619fcd0 先恢复 DCGameStateBase 函数表，调用 0x1461a0220(this+0x6f8) 并清理多个容器/指针；不能因出现 GameInfo 地址就把它当初始化入口。

原始 EXE 对照排除了“本项目把入口改空”。原始只读 EXE 6058e27c 开头与 NoAC 2bd1fab6 开头在六个入口 0x1468cbec0、0x1468cc550、0x1468cc560、0x1468c7d50、0x1468cf5c0、0x1463aa870 的 16 字节完全相同，均以 c2 00 00（RET 0）开始。ServerAccountSubsystem.Initialize 绑定的 0x1468cbec0 对应结构工厂 0x14631f730，类型描述 0x14df91048 为 MsgGameStateNotify，usmap 字段为 GameStateData；该通知回调在原始 EXE 中已经为空。只能得出“这些具体入口没有函数体”，不能外推整个 EXE 没有服务器能力，也不能据此断定首填不存在。

因此首次 GameInfo 写入、复制数据源、蓝图派生覆盖，以及它们与 ServerAccountSubsystem 首次建局的关系，仍然是 UNKNOWN。

## 八、fallback：null-only getter 改写

fallback 解决的是“查询结果为 null 仍计算字段地址”这一条具体路径，不是整个死亡系统。它把 ServerAccountSubsystem 的 GameInfo getter 改成：输入非空时执行原始 +0x190 计算；输入为空时返回 Vault GameState 的真实 DCGameInfo 地址。它不合成 GameplayTag，不写死亡标志，不创建成就结果，不生成掉落，不改变正常会话路径。

独立 DLL 版本 SHA256 是 8e18d22f8b7e4d1145c7793a26cc108bd9fdd26bbe6397cee925e9afdbd6d6a6；后来逻辑合并进训练核心 DLL。运行绑定记录 SHA256 0e0d93c2c1a2a36d80863ff7bc171cbce35c370eb37664e4efedec12d3c5a96d，状态记录 SHA256 92baee9e7af0e2df799fef78143c6505435fb7219dcb8bbf93058ba1b26d2d64。自动接入 DLL 的 SHA256 是 294a61e56341f9bdf9f4993808a1f8ae1b9d654ee8ab6712ad4c51ee5672f71c；TrainingCamp 源码与部署副本在同步后均为 7eaf72da3afe3b8678d806469200c87ef3ef4362f9a8b65bc189075715041c01。这些哈希只证明固定 155 输入和对应组件，不证明 162 行为。

安装前检查逐项执行，任一失败就写状态文件并返回 0：进程 EXE 命中固定 build 哈希；GameState 范围可读（仅 offset 路径）；GameInfo 对象 0x140 字节与 getter 入口可读；getter 形状为 48 8d 81 <field> c3；能在 getter 附近分配 rel32 thunk；能改 getter 页保护；已安装时目标与入口一致。失败状态分别是 REJECTED fixed-build、REJECTED state-range、REJECTED unreadable-range、REJECTED getter-shape、REJECTED no-near-thunk、REJECTED rel32-range、REJECTED protect、REJECTED installed-target-mismatch。这些状态是拒绝记录，不是“已安装”的别名；Lua 侧每 3 秒重试，不静默假装成功。

安装时从 getter 字节中读出字段偏移；配置里的 0x700 只用于未传 GameInfo 地址时的 offset 路径。旧 build 实测原始 bytes 为 48 8d 81 90 01 00 00 c3，安装报告会记录 original=488d8190010000c3。GameState 地址变化时用 InterlockedExchangePointer 更新 liveGameInfo，不重复改写机器码，状态记为 REBOUND；只有 GameState 地址与 fallback 状态一致时，训练遭遇入口才允许刷怪，避免在新世界上继续用旧指针。

fallback 保证的边界：非 null 路径仍执行原始 +0x190 getter；null 路径返回 GameState 中真实存在的 DCGameInfo 地址；只影响所在进程和固定 build，不改 EXE 文件，退出即消失；C++ 拒绝会写状态文件，Lua 侧可观察。它不保证：不创建 ServerAccountSubsystem，不建立服务器 World，不补 MsgGameStateNotify 首次填充，不恢复成就或会话完整语义，不保证首次 GameInfo 字段本身已初始化，不保证 162 上死亡/成就/Boss 循环/掉落可用，不是跨 build 通用补丁。162 的 0x700 未独立验证；如果 Lua 传入的 GameInfo 地址为空而走 offset 路径，必须重新核对。

固定 155 的正面回归是：先以只读身份快照确认 Vault GameState，再加载 fallback；两轮各以满血 Lich 2100 开始，用窗口消息触发玩家原版主攻击。两轮都观察到 Boss HP=0、GenerateItemDatas 非空、新 Lich GAS/BT 初始化、HP=2100/2100、14 条配装匹配、END 正常，进程继续运行，测试期间没有新的 0x51041da 异常。第一轮生成 12 条记录，第二轮生成 9 条具体 ItemData：BoneHelm、OccultistRobe、RadiantCloak、ArcaneEssence×3、GoldCoins×3。这是固定 build 的本地兼容补丁证据，不是官方服务器或通用多 build 修复。

## 九、27 字节 thunk 与安装状态机

thunk 是安装在 getter 附近、用 rel32 跳转进入的 27 字节代码块。它充分利用 x64 的短跳转和寄存器约定，避免远地址分配：

```asm
test rcx, rcx                 ; 48 85 c9
jz   null_path                ; 74 xx
lea  rax, [rcx + <field>]     ; 48 8d 81 <disp32>
ret                           ; c3
null_path:
mov  rax, <slot>              ; 48 b8 <imm64>
mov  rax, [rax]               ; 48 8b 00
ret                           ; c3
```

合计 3 + 2 + 7 + 1 + 10 + 3 + 1 = 27 字节；具体 disp32 和 imm64 在安装时填充。入口前 5 字节改成 E9 rel32，跳到 thunk；原始 8 字节保存在 DLL 内。字段偏移来自 getter 自身字节，不是配置猜测。非空输入走原始 LEA，返回值与未安装时一致；空输入走 slot 读取，slot 指向 liveGameInfo，再由 InterlockedExchangePointer 更新。

安装状态机可以概括为：校验固定 EXE 哈希 → 读 getter 形状 → 读 GameState 和 GameInfo 范围 → 分配近地址 thunk → 改页保护 → 写 5 字节 E9 → 记录 INSTALLED 和 original bytes。失败路径一律 REJECTED 并写明原因，不写半安装状态；GameState 切换只更新 slot，状态变 REBOUND，不改第二次机器码。安装成功后，面板生成怪物前要求 fallback 状态对应所在 GameState；不匹配就拒绝，避免把旧世界指针用到新世界。

为什么选择 null-only 而不是在崩溃指令处跳过：崩溃发生在“查询结果为 null 仍计算字段地址”这一具体路径。fallback 让成就条件读取世界真实存在的 GameInfo，而不是返回假值或跳过检查；这比修改 0x51041da 的 CMP 更小、更容易验证。但它仍只覆盖固定 build 的 null 路径，不能替代原版服务器会话。把 fallback 称为“服务器修复”是错误的；它没有创建 ServerAccountSubsystem，也没有让 IsServer 变为 true。

## 十、ProcessEvent 与 TrivialObject 陷阱

反射不是 ABI。DCGameStateBase.GameInfo 在 155 是 0x6f8；158、160、161 的适配记录为 0x700；162 profile 沿用 0x700 但没有独立验证。字段偏移会随 build 变化，运行时必须读活对象，或按 EXE 哈希选择 profile，不能把偏移写死在所有版本。生成属性表里 setter 或 getter 槽为 0，不代表没有反射写入或复制系统写入，不能据此断言字段只读。FindAllOf('Object') 同时含 CDO、资产模板和实例，必须用类名、IsValid、可见性和层级路径四重筛选；Tutorial 探针得到 21 个 GameInstanceSubsystem，其中 ClientAccountSubsystem 与目标同 outer，ServerAccountSubsystem 却是 nil，这就是“类型存在但实例不存在”的典型。

TrivialObject 有二义性。UE4SS 对“不存在的函数或属性”和“存在但读不出的结构体成员”都可能返回 TrivialObject，因此不能把它当成 nil，也不能当成对象存在。判断 UFunction 或属性是否存在只能靠调用、RegisterHook 或类型元数据，不能靠取返回值。BP 变量经常读不出（TrivialObject），写会报 UObject instance is nullptr；CDO 上的静态函数不绑定 UFunction，直接调用会得到 TrivialObject。结构体成员、FVector_NetQuantize、部分 GAS 数据读不出；FGameplayTag.TagName 可读可写，但不代表整个结构可整体赋值。UE4SS 数组下标从 1 开始；pcall 只挡 Lua 错误，挡不住原生访问违例。准备探针第一次遍历属性时触发 TArray index out of range，改成受保护读取后才继续，这属于工具健壮性修复，不是游戏行为修复。世界拆卸时读已销毁对象的 0x70 崩溃，也说明 pcall 无法保护原生 AV。

ProcessEvent 的边界同样明确。栈中的 UE4SS.dll RVA 0x467127 反编译为 ProcessEvent callback iteration wrapper：构造迭代数据、调用内部处理、按标志调用原函数、再做后处理。栈中多次出现只证明 ProcessEvent 嵌套存在，没有证据证明 UE4SS 就是根因；故障指令在游戏 EXE 内，旧 Registry::get_function_ref 错误与本次 AV 也没有建立因果。挂钩 ProcessEvent 可以观察蓝图函数调用名，但不能据此推断参数布局、返回语义和调用顺序；用它提前返回或跳过死亡通知属于掩盖症状。注册 hook 成功不代表能改返回值，部分 Lua 预钩子只观察，不覆盖原生返回值；ProcessEvent 和反射只能调用已存在的 UFunction，不能创建 ServerAccountSubsystem，也不能凭空补齐服务器 World 的依赖。

对这些问题的直接含义是：可以用反射读取 world.GameState、gs.GameInfo，但读不到“应该存在但未创建”的子系统；不能用反射把 GameInfo 写进一个不存在的子系统，目标对象必须存在；不能用 ProcessEvent 调用“初始化”wrapper 来伪造建局，因为原版建局依赖 GameInstance 上下文、集合候选和 owner 初始化；不能用 pcall 包住死亡通知来“修复”崩溃，原生 AV 不会被 Lua 捕获。

## 十一、真实服务器上下文的失败链

专用启动失败。对固定 NoAC EXE 执行 -server -log -unattended -nullrhi -nosound -Port=30010 仅初始化到引擎加载；运行记录出现 EOSSDK IsServer=false，未进入 World/GameInstance，也没有 ServerAccountSubsystem 实例可探测。它不是可验收专用服务端。NoAC 工作树递归 .exe 清单只有 Tavern 启动器、DungeonCrawler.exe、EpicWebHelper、CrashReportClient 和 Sentry 崩溃处理器，没有单独名为 DediServer/GameServer 的可执行文件；该清单只限定 NoAC 工作副本路径，不排除主 EXE 内嵌服务器逻辑或树外构建物。

Lobby handoff 失败。在本地 Lobby 的显式测试开关 DARKERLAB_TEST_HANDOFF=1 下，客户端发送 cmd 63；Lobby 返回 64 后约 500ms 向同一客户端连接发送 753，字段指向 127.0.0.1:29123，这是独立于 Lobby TCP 29122 的 UDP 端点。被动 UDP listener 在 753 后收到该客户端源端口 51601 发来的 60 个 UDP 数据报，间隔约 1 秒，长度 48 到 56 字节；首包记录含原始包头/负载十六进制，数据 44937 字节，SHA256 691c6fc42b88c987b4a02505bc18914a20c2da7d69c59c46e6b3376651c77354。服务端没有发送任何 UDP 响应。该回合没有后续 DediServer TCP 连接、命令 30001 session hello 或 /GameStartServer、/GameEnterUser、/GameCharacterInfo REST 请求；没有成功建立 Unreal NetDriver/World/GameInstance 的证据。

数据报本身有可重复的字段分布。byte0 到 2 恒为 a4 01 02；byte3 为 00 或 80 各 30 次；byte4 从 80 递增到 9d，每个值恰有两包；byte5 到 8 恒为 59 26 80 2e；byte9 到 38 在所有包均为 0；包长 48 到 56 字节，所以 byte39 起才出现变化数据。全部 60 包在 LSB-first 绝对 bit offset 69 处呈现 1,0,0，其后 192 位均为 0；零区恰为 byte9 到 32，候选 terminator 为 byte33 bit0 且值为 0。MSB-first offset 70 可产生等价候选。公开 UE 的 StatelessConnectHandlerComponent 参考布局是 196-bit 握手包（195 bits 组件内容加 termination）、3 个控制 bit、24-byte filler、challenge timestamp/cookie、HMAC-SHA1(secret[64], serialized timestamp+address)，并要求 termination bit=1；该候选对应 bit 为 0，所以不能把通用基类源码直接解释或生成该 DCIp 报文。byte33 之后的变化尾部、byte0 到 7 外层头、byte8 前 5 bit 与 net.MagicHeader/自定义 DCIpConnection 的关系仍 UNKNOWN。

客户端确实选到了 DCIpNetDriver 和 Stateless handler。显式 753 handoff 后，游戏运行记录按序出现 InitBase PendingNetDriver (NetDriverDefinition GameNetDriver)、加载 Engine.EngineHandlerComponentFactory (StatelessConnectHandlerComponent)、Stateless Handshake: NetDriverDefinition 'GameNetDriver' CachedClientID: 1、解析本地 127.0.0.1:29123 并显示 Game client on port 29123。约 60 秒后记录 ConnectionTimeout，driver 为 PendingNetDriver Def:GameNetDriver DCIpNetDriver_* IsServer:NO。这证明客户端 handoff→NetDriver selection→handler initialization→UDP 发送链，不证明 server-side listener/world 或 ServerAccountSubsystem 存在。NoAC 文件夹内的 Engine/Config/StagedBuild_DungeonCrawler.ini 仅 3 字节；没有 DungeonCrawler/Config 文件夹；用户配置 %LOCALAPPDATA%/DungeonCrawler/Saved/Config/Windows/Engine.ini 仅有 SystemSettings，无 NetDriverDefinitions；pak IoStore TOC 路径扫描对 BaseEngine.ini、DefaultEngine.ini 和 NetDriverDefinitions 均 0 命中；对 NoAC .ucas/.utoc 全量明文串扫描共读 16,709,435,714 bytes，在 global.ucas（SHA256 30a4f31fa949d699e3844571ebb76ad2d6ef878de34f3fc53c1ea109573a4095）发现 DCIpNetDriver name/type token 及 NetDriverDefinition token，但未发现 NetDriverDefinitions token。该扫描只覆盖未解密的可见原始字节/字符串，不能替代完整 IoStore 解包检查。

Listen Server 尝试也没有成功。固定 NoAC 客户端经 darklab_noac.ps1 启动，本地 Lobby 服务登录/心跳正常；UE4SS 成功消费一次性 exec.lua 并记录 [LISTEN-TEST] enabled。随后把 Crypt_Vault 写入 TrainingCamp command；UE4SS 记录 cmd: Crypt_Vault 及 openlevel listen ctx=UWorld，证明 _G.__LISTEN=true 分支进入并执行到 GameplayStatics:OpenLevel(...?listen...)。之后共享 UE 运行记录没有新增 Browse、目标 Vault LoadMap、GameNetDriver/InitListen、World authority 或 IsServer 记录；UE4SS 记录在 openlevel listen 行后截断，DungeonCrawler/Tavern/TavernDart 进程随后均不在运行。这些记录不能区分 OpenLevel 期间崩溃、进程被其他机制结束或未刷盘退出，所以退出原因 UNKNOWN。没有新增 CrashContext 文件夹或本机 Application Error/WER 事件可与此回合关联；不能据“没有崩溃报告”证明没有崩溃。

FWorldContext 门控也不是改一字节能解决的。Tutorial GameInstance +0x30 指向 FWorldContext 候选，+0x23c=0；创建谓词 0x143077660 读取 param+0x30 对象的 +0x23c，为 0 时返回 false；0x1468cf2f0 的调用链在 ServerAccountSubsystem 注册记录检查后调用该谓词。这不是合法初始化入口。另一个陷阱是位移相同不等于语义相同：`0x143a90521` 同样写入 `+0x23c`，但其完整函数表现为另一缓存结构、未与 FWorldContext 绑定，不能因为位移相同就把它当成服务器标志（RunAsDedicated）的写入点或初始化入口。改这里不会建立 server context，也不会创建 `ServerAccountSubsystem`。原版登记链还要求 owner 和集合：0x1430746b0 在 GameInstance 初始化路径调用 0x1437f7520(GameInstance+0x100, GameInstance)；集合初始化保存 owner 到集合 +0xb0 并枚举类型；0x1437e2920 用类默认对象虚方法 +0x2a0 和该 owner 决定候选集合；0x1437e31b0 使用该 owner 构造实例，将类型/实例写入集合，将集合地址写入实例 +0x28，再调用实例虚方法 +0x2a8 完成初始化。死亡查询 0x1437f5b30 优先查询集合及派生类缓存，仅在初始化候选表含该类时尾调用登记函数，不存在候选时返回 0。ServerAccountSubsystem 的对应虚表槽分别指向 0x1468cf2f0 和 0x1468cb1a0；0x1468cf2f0 先检查 owner 的 GameInstance 类型，再读取其上下文谓词，不应把此 owner 类型检查称为 ServerAccountSubsystem 类型检查。

裸调用集合工厂失败。尝试调用原始 0x1437e31b0，进程在 PE RVA 0x188c66b 触发 SEH 0xc0000005，异常被探针捕获，客户端仍运行。尚未确认对象是否被部分登记；未执行第二次创建。这证明该调用上下文和 ABI 不对，不能从未知上下文直接构造。手动填 DungeonIdTag 或伪造 GameInfo 会改变成就条件语义，而且没有原版会话对象；禁用成就组件或跳过死亡通知只掩盖症状，不恢复原版死亡和掉落。

隔离边界还影响这些实验的解释。ActiveStore 规则声明阻断非项目回环端口，但连接快照存在 127.0.0.1:7897；规则存在检查不能证明回环实际被过滤。共享游戏运行记录记录 api.epicgames.dev 的 EOS SDK 配置、TokenGrant 和 metrics 请求成功状态 200；崩溃复现进程的 TCP 快照只看到 127.0.0.1 的 29122 和 7897 连接，没有观察到官方游戏服连接，但记录没有证明这些 EOS 请求由哪个进程/链路完成。因此不能据该回合宣称完全无外部网络活动。后续 WFP 与 IAT 守卫能验证测试进程的 connect 分派，但仍不覆盖代理代发、UDP、后加载模块和子进程，不能把“策略安装成功”写成“服务器上下文已建立”。

## 十二、可复现路径

旧 build 0.18.155.10192 的复现需要固定 NoAC 副本，校验 EXE SHA256 2bd1fab631368e80d15721eb66485f901c1a44fba9fb926ae3d4898c8f52e271，原始文件夹只读；启动本地 Lobby（TCP 29122、HTTP 30000、UDP 29123），进入 Arena_Crypt_Vault_P；确认 Fighter 原版 Pawn、14 条配装、Lich GAS 13 abilities、BT_Lich 已就绪；用原版攻击把 Lich 打到濒死，最后一击阶段应捕获 c0000005、RVA 0x51041da、RDX=0x1ac；或按 1HP 诊断把 Health.BaseValue/CurrentValue 从 1375.1276855469 写成 1（MaxHealth 保持 2100），之后只注入原版攻击。两者都只用于复现，不是修复。

诊断器 v5/v6/v7 只记录异常、始终继续搜索，不修改战斗或系统安全。v6 有效加载并捕获 class/outer 内存；v7 预载对象地址/名称对照，异常时打印寄存器和栈候选的对应名称，导出 native 方法 RVA；仅固定 NoAC 路径和 SHA256 可加载，返回 EXCEPTION_CONTINUE_SEARCH，不吞异常、不改返回值、不调用死亡函数。v7 DLL SHA256 是 31a21887ec574d2185ed83a1ea0ac0d773cfb59da4901961090eabe7795283b1，成功加载并记录该异常。

准备探针 prepare_native_death_probe.lua 只在稳定 Vault 和原版怪物初始化完成后做一次对象名称快照，优先保存相关对象/class/outer，再保存类、函数和 Vault 对象，上限 300000；两次崩溃复现分别记录 46124 项和 46138 项；可选类属性遍历遇到 TArray 异常后用 pcall 保护并记录错误，不影响核心对象映射。1HP 脚本 verify_native_one_hp_death.lua 一次性写测试怪 Health=1，MaxHealth 保持 2100；之后只注入原版攻击输入、观察血量/死亡状态，不写死亡标志、不造掉落。两个 Lua 脚本通过 luaparse 语法检查，Fengari 模拟接口检查 6 项通过（缺快照、过期、距离过远、武器未拔的拒绝；一次写血/最大血量不变/超时释放；归零观察与取消）；这些只验证工具控制逻辑，不证明游戏效果或 ABI 正确。

fallback 回归路径是：只读快照 Vault GameState，加载 null-only fallback，确认 INSTALLED original=488d8190010000c3 和 field=0x190；两轮 Lich 从 2100 打到 0，新 Lich 2100/2100，14 条配装，GenerateItemDatas 分别 12 和 9 条，正常 END，且没有新的 0x51041da。崩溃复现与正面回归是不同进程，不能混用。

162 基线的静态输入是最终训练 EXE b9201c19f188794880ec4b6e7b36ab7570ab36109c321b3f0e04deb38837544d；getter profile RVA 0x693fd20，字节仍为 48 8d 81 90 01 00 00 c3。162 运行时，UE4SS 加载 err=0，TrainingCamp bridge ready，GameInfo fallback field=0x190，原生职业绑定 slot 294，精英督军 4344/4344；没有触发 loadout-smoke。162 的死亡、成就、掉落链没有重新跑过，0x51041da、0x61393d1、0x1ac 不能当作 162 的地址。若要复现，必须先从 162 EXE 重新定位死亡通知、成就查询和 getter 调用点，再验证 fallback 是否仍只影响 null 路径。上述运行条件只对固定 build 的已记录运行成立，不能把旧 build 结果重放成 162 结果。

训练流程在检测到原版死亡失败时置 S.deathFailure，阻止自动 reset 或下一轮，并要求重启隔离进程。这是为了避免把死亡崩溃误判成“下一轮成功”，不是修复。后续又增加同一进程的 fallback 状态检查：面板进入 Vault 后自动安装，GameState 变化时原子重绑定，发起刷怪前要求 fallback 有效；这只覆盖进程内 getter，不覆盖服务器上下文。

## 十三、禁止修复路线

在 0x51041da 强行跳过 null 检查或提前返回，会掩盖成就与会话条件，死亡语义仍不完整。直接写 DungeonIdTag 或伪造 DCGameInfo，会改变成就判定，而且没有原版会话对象。裸调用 0x1437e31b0 或手造 ServerAccountSubsystem，已有 SEH 0xc0000005、RVA 0x188c66b 证据；依赖 owner、集合和初始化，不是单对象构造。改客户端 RunAsDedicated 字节、强开 -server，没有建立合法 World 或上下文，IsServer 仍为 false。禁用成就组件、hook 死亡通知返回，只掩盖症状，不恢复原版死亡和掉落。用 ProcessEvent hook 改返回值或跳过调用，参数、顺序和返回语义未明，而且原生 AV 不受 Lua 保护。把 fallback 称为“服务器修复”或通用修复，只对固定 build、所在进程和 null 路径生效。把 GenerateItemDatas 非空当成世界掉落或拾取成功，数据生成、容器记录、World Actor 和拾取是不同层。用 TrivialObject 判断存在或不存在，二义性会导致误判和空调用。直接修改或分发打过补丁的 EXE，破坏原始输入校验，而且不可跨 build。

还有几条容易被误当成修复的做法。用 -server 加本地 Lobby 端口只证明 EOS 入口失败，不证明 dedicated server 可运行。向 29123 发猜测的 handshake response，会违反“没有合法包格式不发包”的边界；196-bit termination bit 都对不上，cookie、secret、timestamp 和 HMAC 都没有验证。把 7897 连接当作“代理已隔离”或“服务器已连通”都没有证据；它只是回环连接，转发目标和规则为何未阻断仍 UNKNOWN。把 27 字节 thunk 说成“补齐子系统”也是错的：它只改 getter 的 null 分支，不写对象字段，不登记集合，不初始化 +0x2a8。

## 十四、未决问题与固定输入

ServerAccountSubsystem.GameInfo 的首次写入、复制数据源和蓝图派生覆盖仍未闭合。合法建立服务器上下文或 GameState 首次会话的入口仍未找到；MsgGameStateNotify 空回调的正确实现不在客户端。162 上的死亡通知、成就条件、Boss 循环、掉落与拾取是否与旧 build 一致，仍未验证。DropAllItems 的 owner、mode 和 authority 语义，以及 GenerateItemDatas 之后的世界 Actor 实例化、下发和拾取，仍未闭合。用户报告过的小怪击杀闪退没有匹配到本机进程或异常记录，不能归因，也不能用其他成功轮次否认。

关键哈希包括：旧 NoAC EXE 2bd1fab631368e80d15721eb66485f901c1a44fba9fb926ae3d4898c8f52e271；原始只读 EXE 6058e27c173c885d3e514e535bd1e33867d3de0566ba9f47f69abbae63bcab7b；v7 诊断 DLL 31a21887ec574d2185ed83a1ea0ac0d773cfb59da4901961090eabe7795283b1；独立 fallback DLL 8e18d22f8b7e4d1145c7793a26cc108bd9fdd26bbe6397cee925e9afdbd6d6a6；自动接入 DLL 294a61e56341f9bdf9f4993808a1f8ae1b9d654ee8ab6712ad4c51ee5672f71c；162 最终训练 EXE b9201c19f188794880ec4b6e7b36ab7570ab36109c321b3f0e04deb38837544d。以上哈希与 RVA 只证明对应 build 和进程条件的结果，不能直接作为 162 的输入。

162 未完成的验证顺序是：先用 getter 0x693fd20 与反射确认 DCGameStateBase.GameInfo 是否为 0x700，对不上就修正 profile；再从 162 EXE 重新定位死亡通知、成就查询和 ServerAccountSubsystem getter 的调用点；然后跑一次满血 Boss 到最后一击、死亡通知、新轮，确认 fallback 只影响 null 路径；最后才讨论掉落和服务器上下文。任何一步没有运行证据，都只能写 UNKNOWN。

固定输入的有效性由机器码定义，而不是由“看起来像”定义。getter 的 8 字节形状、补丁前的 5 字节、GameInfo 对象范围、GameState 地址与 EXE 哈希必须同时成立；任一不成立，安装器拒绝，训练链停在准备态。这个门禁不是为了绕过崩溃，而是为了确保实验只在已知输入上运行，避免把不同 build 的偏移、不同世界的指针和不同版本的状态混在一起。
