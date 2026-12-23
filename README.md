# DarkerLab

在《Dark and Darker》原版客户端上做本地离线启动器与功能宿主：启动器负责安装、修复、扫描、启动和网络隔离；训练营是训练模块，单机模式是可选模块，外置模组通过独立接口挂载。训练战斗逻辑复用原版 AI、技能、命中、伤害、死亡和装备。

DarkerLab 不是私服，也不是独立游戏。它把原版客户端复制成一份独立的 `-NoAC` 训练副本，在副本里进入原版 Tutorial 场景，通过启动器面板选择职业、装备、怪物、首领和场地；游戏内战斗、掉落和死亡仍由原版逻辑执行。单机模式使用本地 C++ `SoloService`（回环 TCP 29122 / HTTP 30000）和统一 SQLite，不是独立地牢服务器。

> 使用前请阅读 **[DISCLAIMER.md](DISCLAIMER.md)**：本项目为非官方本地离线工具，不提供游戏本体或密钥，不提供在线服务/反作弊绕过功能，使用修改副本和适配 profile 的风险由用户自行承担。

## 你能做什么

- 在独立训练副本中进入默认训练房，不影响原版目录。
- 选择 10 个可玩职业，配置天赋、技能、法术、音乐和德鲁伊变形。
- 穿装备、编辑背包、保存和读取配装，死亡后按物品 UID 恢复装备与背包。
- 可选单机模式：本地登录/大厅、角色与背包、选图进图、撤离/死亡回大厅，数据写入统一 SQLite（本地 C++ `SoloService`，回环 TCP 29122 / HTTP 30000）。
- 选择怪物、难度、生成位置和训练房间，进行普通怪、首领、召唤物和场地训练。
- 切换场地、重置位置、清理怪物与尸体、同会话重开，不重刷玩家或改装备。
- 通过 WebView2 面板查看训练状态、命令结果、运行日志和内置手册。
- 安装/修复、启动/停止、WFP 网络隔离和版本识别由启动器统一处理。
- 外置模组：按 `manifest.json` 独立挂载在 `mods/` 目录，不影响训练营和单机核心；接口规范位于 `docs/模组开发/`，v1 支持沙箱加载、注册表与 SQLite `mod_data` 持久化。
- 固定测试模块：`temp/tests/run.ps1`，覆盖静态检查、启动器接口、训练营、单机模式和示例模组。

## 当前发布

| 项 | 值 |
|---|---|
| 应用版本 | `0.6.8`（`src/build/config/software.json`） |
| 游戏 build | `0.18.163.11282`（Steam buildid `27467178`，update `2026121711`，2026-12-17；`src/mod/adapt/game.json` 的 `active`） |
| 正式包 | 由 `src/build/build.ps1` 构建生成 `release/冒险者营地v0.6.8.exe`，以 `release/manifest.json` 为准；干净仓库自动准备工具链后的验证产物为 121,452,540 字节、SHA256 `6d8f32133fe35dae9fc3f659c8c594726a4a6cbf05f0b681086cf9def8995d4b`（不随仓库提交） |
| 训练副本 | 安装/修复从原版游戏目录复制生成（默认取原版路径加 `-NoAC`，也可指定目标目录） |
| 顶层目录 | `src/`（生产代码与构建）、`mods/`（外置模组目录）、`docs/`、`release/` |
| 训练方式 | 训练营：原版 Tutorial authority，无本地服务与独立地牢服务器；单机模式（可选）：本地 C++ `SoloService`（127.0.0.1 TCP 29122 / HTTP 30000）+ SQLite，仍无独立地牢服务器 |

发布包不携带游戏本体，用户自备原版。`0.6.8` 由唯一构建入口 `src/build/build.ps1` 使用 `src/build/cache/scanner`（usmap、parser/dotnet 缓存）和 `src/build/cache/catalog` 的预生成 catalog 打包（`release/manifest.json` 记录 `mode=from-scratch`），未重新扫描游戏包生成 catalog。构建入口支持 `-Doctor`、工具链自动准备、`-RepackFrom` 受控重打包、`-Version` 与发布前包检查。

## 系统要求

- Windows 10/11 x64（不支持 Windows 7/8/8.1 和 32 位）。
- Microsoft Visual C++ 2015-2022 x64 运行库（`msvcp140`、`msvcp140_atomic_wait`、`vcruntime140` 等）。
- DirectX 11/12、`D3DCOMPILER_47.dll`、`XAudio2_9.dll` 与支持 D3D11/D3D12 的显卡驱动。
- 原版《Dark and Darker》完整安装；训练副本约 20GB 额外空间。
- 安装/修复 WFP 需要管理员权限；游戏路径请使用纯 ASCII（当前启动器未强制校验，遇到路径相关失败时优先换 ASCII 目录）。
- 用户不需要安装 .NET、Node.js 或 Qt SDK；扫描器与 .NET 只在构建期使用。

## 从源码构建

公开仓库已经包含当前 `0.18.163.11282` 的构建输入：version profile、scanner 依赖、usmap、预生成 catalog、图标缓存、UE4SS 第三方文件和界面资源。**克隆后不需要本机原版游戏或 AES key 就能构建发布包**，但首次构建会下载并校验 Qt、WebView2 SDK 和 .NET SDK。

构建环境：

- Windows 10/11 x64
- Visual Studio 2022 Build Tools，包含 x64 MSVC、Windows SDK 和 CMake 组件
- 能访问网络（首次下载 Qt/WebView2/.NET；之后走 `src/build/cache/toolchain` 缓存）

在仓库根目录执行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File src/build/build.ps1 -Doctor
powershell -NoProfile -ExecutionPolicy Bypass -File src/build/build.ps1
```

构建成功后在 `release/` 生成 `冒险者营地v<版本>.exe`。只检查源码配置或只编启动器时，可用 `-TestOnly` / `-LauncherTestsOnly`。运行训练营和单机模式仍需要用户自己拥有并安装正版游戏；扫描游戏包生成新版本 catalog 时，由用户在本机设置 `DARKERLAB_AES_KEY` 环境变量。

干净仓库验证记录（2026-12-23）：未设置 `DARKERLAB_GAME_PATH`、`QT_ROOT`、`DOTNET_ROOT` 直接执行完整构建通过，自动下载并校验 .NET SDK 10.0.400 与 Qt 6.8.3，生成 `121,452,540` 字节、SHA256 `6d8f32133fe35dae9fc3f659c8c594726a4a6cbf05f0b681086cf9def8995d4b` 的发布包；真实界面完成免责声明、安装检查、启动训练营、连接、停止和关闭验证；固定测试 `temp/tests/run.ps1 -Suite all -RunId clean-open-all2` 为 81/81 通过。`windeployqt` 的 Qt 翻译目录警告不影响当前 WebView2 中文界面；`temp/verify.ps1 -SkipRuntime` 静态检查通过。

## 安装与首次启动

1. 关闭游戏本体、Steam、Tavern、铁锤端以及会占用游戏文件或本地端口的代理、VPN、加速器（单机模式需占用本地 29122/30000 端口）。
2. 双击 `release/冒险者营地v0.6.8.exe`。训练营页会自动查找原版游戏，也可以手动选择完整的原版目录。原版目录里应有 `Tavern.exe` 和 `DungeonCrawler.exe`。
3. 选择训练副本位置。默认建在原版旁边，以 `-NoAC` 结尾；已有副本默认不覆盖，可以手动改位置。
4. 等待训练营检查完成。检查表会显示游戏版本、磁盘空间、训练连接、训练副本、游戏组件、系统权限和文件夹写入权限。
5. 点击安装/修复。启动器会复制缺失的训练副本、写入 profile/UE4SS/TrainingCamp/VC++ 运行库、安装 WFP 规则并校验哈希；需要权限时会提权。单机模块脚本随安装部署到 `Mods/SoloMode`。
6. 点击启动。训练营会拉起 TavernWorker、Tavern 和训练副本，进入训练房后连接训练面板；单机模式页点击启动则改走本地 C++ `SoloService`（TCP 29122 / HTTP 30000），跳过训练管道。

全量重建会清除 `runtime/offline` 与旧运行目录、把 SQLite 中的 `launcher.config`（含训练预设）重置为默认值、清除 DarkerLab 网络规则并重新复制训练副本；不会删除 `darkerlab.db` 中的角色/物品记录、`user/` 配装、`backup/` 或原版目录。只有明确需要重建时才用；普通修复优先保留用户配装和运行数据。

## 启动器页面怎么用

启动器是独立的 WebView2 窗口，不注入游戏窗口，也不注册游戏内热键。所有操作都在启动器页面里；游戏和启动器是两个窗口。顶部导航提供**训练营**、**单机模式**、**外置模块**三个入口，训练营内部页包括怪物训练、职业与装备、设置、使用必读和运行日志。

- **训练营**：选择原版目录和训练副本，执行检查、安装/修复、启动/停止，查看当前阶段和主按钮进度。
- **单机模式**：可选模块；可用时显示启动/停止按钮，启动本地 C++ `SoloService`（TCP 29122 / HTTP 30000），复用统一 `darkerlab.db` 中的角色、背包、物品与地牢记录，启动时跳过训练管道。
- **外置模块**：扫描 `mods/` 下的模组目录，显示安装状态、启用/停用与注册的物品/系统；开发规范和示例见 `docs/模组开发/`。
- **怪物训练**：按原始目录选择怪物、难度、生成位置和训练房间；执行开始、重开、重置、清理。怪物名称和分类来自当前 build 的扫描目录，不是手写白名单。
- **职业与装备**：选择职业、天赋、技能、法术、音乐和变形；配置装备槽、背包、物品词条和已保存配装。职业切换会走原版整图重载，已保存配装按 build+职业隔离。
- **设置**：训练辅助开关、玩家/怪物速度、界面语言和外观、启动器更新。训练辅助包括免伤、自动回血、自动恢复攻击、无限训练、无限消耗品和怪物血条。
- **运行日志**：查看启动器、UE4SS 和游戏的运行日志；可以刷新、打开目录、清空。启动失败会生成诊断快照，追加到数据根 `runtime/DarkerLab.txt`，不生成 ZIP。
- **使用必读**：内置使用教程、训练说明、工作原理和免责声明。

训练命令通过命名管道进入游戏内 `gui.dll` 和 Lua。界面上的 `OK` 只表示命令入队；真正完成要看游戏内命令结果或状态。场景切换、职业切换和刷怪都有各自的前置条件，不能只看一个返回。

## 运行数据与备份

项目/发布所在目录是**工作区**（`--workspace`、`DARKERLAB_WORKSPACE`；从 `release/` 启动时为项目根），包含源码、`release/`、`mods/` 和构建输入。运行数据根是**数据根** `%LOCALAPPDATA%\DarkerLab`（启动器以 `DARKERLAB_DATA_ROOT`/`DARKERLAB_ROOT` 指向它），主要运行状态都在数据根下：

- `darkerlab.db`（SQLite）：启动器设置与训练预设（`settings.launcher.config`，含原版目录、训练副本、主题、语言和 `TrainingPreset`）、单机角色/背包/物品/地牢记录（`characters`、`containers`、`items`、`runs`）、游戏目录表（`catalog_*`）和外置模组数据（`mod_data`）；当前 schema v2。
- `config.json`：旧版遗留文件；仅在数据库还没有 `launcher.config` 时读取并一次性迁移到 SQLite，之后不再读写。启动器配置以 `darkerlab.db` 为准。
- `manifest.json`、`payload-feed.json`、`payload-feed.pending`、`backup/`：当前运行包清单、已应用 payload 状态和安装/更新事务备份；`payload-<hash>/` 与 `app-<hash>-v2/` 默认也缓存在数据根（`DARKERLAB_PAYLOAD_CACHE_ROOT` 可改 payload 缓存根）。
- 训练营仍保留部分文件输出：`user/loadouts.lua`（自动与命名配装）、`user/selected-class.txt`（上次职业）、`runtime/offline/startup-loadout.lua`（由 SQLite 中的 `TrainingPreset` 校验后生成的开局预设）、`runtime/offline/data.zip` 与 `runtime/offline/item-icons/<fingerprint>/`（离线目录与图标缓存）。
- 单机模式：角色、容器、物品、地牢结果与地图/难度设置写入 `darkerlab.db`；C++ `SoloService` 监听 `127.0.0.1` TCP 29122 和 HTTP 30000（测试 handoff 可用 UDP 29123），仅为兼容 Lua 保留 `saves/hall/`、`saves/characters/`、`runtime/solo/` 下的键值桥文件，不写永久 JSON 存档。
- `runtime/`：启动器/UE4SS/游戏日志、诊断快照 `runtime/DarkerLab.txt`、模组注册表 `runtime/mod-registry.json`、模组数据桥 `runtime/mod-data-snapshot.json`/`mod-data-changes.json`、单机日志 `runtime/logs/offline-lobby.log` 等；`backup/` 保存安装/更新事务备份。

备份时优先保留 `darkerlab.db`、`user/`、`runtime/offline/`（以及需要保留的 `saves/` 桥接状态）；日志、缓存和 `%LOCALAPPDATA%\DarkerLab` 下的 `payload-*`/`app-*` 缓存可以重新生成。安装/修复不会主动删除用户配装和数据库中的角色/物品记录；只有全量重建会把 `launcher.config` 重置为默认值、清理 `runtime/offline` 与旧 `runtime/config.json` 并清除 WFP 规则，不改原版目录、`backup/`、`user/` 或数据库中的角色数据。原版目录始终只读，训练补丁只作用于训练副本。

## 当前边界

- 不提供独立地牢服务器、官方账号、在线服务、PVP 或经济系统；训练营由原版 Tutorial authority 承载，单机模式是可选的本地最小登录/大厅/选图模块（C++ `SoloService` + 共享 SQLite），两者都不是独立地牢服务器。
- 不携带游戏 EXE、PAK、地图或模型等运行资产；面板展示所需的图片和离线目录随数据包分发。用户自备原版。
- 训练营和单机模式的固定测试覆盖安装/检查/启动、十职业进入地牢与撤离、仓库、死亡结算、SQLite 重启恢复、示例模组、部分首领与职业能力链。完整战斗连打、世界掉落拾取、全部首领阶段和多分辨率视觉验收仍以 `docs/问题需求记录.md` 的真实状态为准，不把未验证项算作已完成。
- 旧 build 的实机结论只在其固定 EXE 哈希下成立，不能直接套到当前游戏版本。
- 游戏更新后需要等待对应 build 适配；不要用旧 profile、旧 catalog 或旧 RVA 强行启动。
- `0.6.8` 的 `release/manifest.json` 记录为 `from-scratch` 打包，使用预生成 catalog，未重新扫描游戏包生成 catalog；干净副本安装与实机回归仍按 `docs/问题需求记录.md` 跟踪。

## 常见问题

**找不到原版游戏。** 选择包含 `Tavern.exe` 和 `DungeonCrawler.exe` 的完整原版目录；不要选择 `-NoAC` 训练副本作为原版来源。Steam 安装不完整或被移动过时，先用 Steam 校验文件。

**安装/修复失败。** 先关闭游戏、Steam、Tavern、铁锤端、代理和加速器；确认路径尽量使用纯 ASCII、磁盘空间足够、当前用户有写权限。需要 WFP 时以管理员身份运行。安装失败后先看运行日志和数据根 `runtime/DarkerLab.txt` 里的诊断快照，不要直接删训练副本。

**启动后没有训练面板。** 训练营必须从启动器启动，不要直接双击训练副本的 `DungeonCrawler.exe`。检查 TavernWorker 是否启动、UE4SS 是否加载、命名管道是否就绪；失败时点安装/修复，再看运行日志。单机模式不走训练面板，启动后由本地 `SoloService` 承接登录/大厅并进入选图。

**游戏闪退或 UE4SS 没加载。** 检查杀毒软件是否拦截 `dwmapi.dll`/`UE4SS.dll`，确认训练副本里有 `dwmapi_orig.dll`；不要手工删除或替换这些文件。修复后仍失败，保留数据根 `runtime/DarkerLab.txt` 里的诊断快照。

**训练副本版本不对。** 训练副本必须对应当前 `game.json.active` 的 build。换游戏 build 后旧副本不能继续用；执行安装/修复，必要时全量重建。旧 build 的 RVA、catalog 和 profile 不能平移到新 build。

**配装或职业不对。** 训练营配装按 build+职业隔离并写入 `user/loadouts.lua`；换职业或换 build 后旧配装不会自动套用。单机角色、背包与物品在 `darkerlab.db`；先确认职业和 build，再读取对应配装。

**想从源码构建或运行测试。** 依赖、构建参数、验证矩阵和发布流程在 `docs/工程文档.md`；测试入口和用例目录在 `docs/测试模块规范.md` 与 `temp/tests/run.ps1`。普通用户不需要构建，直接使用 `release/` 里的正式包。当前 `src/build/cache/scanner` 与 `src/build/cache/catalog` 已具备当前游戏版本的 usmap、parser/dotnet 与中英文 catalog 输入，但 `build.ps1` 使用预生成 catalog，`DarkerLabScanner` 从游戏包重新扫描 catalog 是独立步骤。

## 文档

- `项目说明.md`：面向使用者的项目入口、安装使用、运行数据、边界和排错（详细版）。
- `docs/工程文档.md`：实时工程规范，写架构、目录、版本/profile、构建、验证、发布和编码约定；项目路线与关键决策见第十二节。
- `docs/测试模块规范.md`：固定测试模块 `temp/tests/` 的目录、运行方式和编写规则。
- `docs/技术归档/`：模块文档，覆盖启动器核心与界面、启动链、命令桥、训练操作、职业、怪物生成、战斗掉落、场地首领、原生桥接、UMG、数据链、构建发布、网络隔离和协议边界。
- `docs/问题需求记录.md`：需求、问题、下一步、阻塞和交接。
- `docs/统一架构与适配规范.md`：统一架构与版本适配的唯一路线基准。
- `docs/模组开发/`、`mods/`：外置模组开发规范、示例/占位目录；默认挂载目录在数据根 `mods/`，也可用 `DARKERLAB_MODS_ROOT` 指定。

原工作区的本地参考目录和旧工作区文件已于 2026-12-17 移出仓库，不参与构建或运行。

## 许可

项目自身代码采用 **GNU Affero General Public License v3.0（AGPL-3.0）**，全文见 `LICENSE`。  
第三方组件、Qt（LGPL-3.0）、Lua（MIT）、miniz（Unlicense）及其他依赖的许可与声明见 `THIRD_PARTY_NOTICES.md`。  
原版游戏 EXE、PAK、地图和模型不由本仓库分发；面板展示图片和离线目录的来源说明见 `THIRD_PARTY_NOTICES.md`。AGPL-3.0 不阻止独立实现或洁净室重写，但覆盖本项目的复制、修改、分发以及通过网络提供修改版时的源码提供义务。
