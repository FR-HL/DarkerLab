-- SoloMode entry: vanilla login/lobby/dungeon flow with SQLite persistence.
local ROOT = assert(os.getenv('DARKERLAB_ROOT'), 'DARKERLAB_ROOT is not set')

local function normalize(path) return (tostring(path):gsub('\\', '/')) end

local function resolveScriptsDir()
  local explicit = _G.__DARKERLAB_MOD_DIR
  if type(explicit) == 'string' and explicit ~= '' then
    explicit = normalize(explicit)
    return explicit:sub(-1) == '/' and explicit or (explicit .. '/')
  end
  local gameRoot
  local game = os.getenv('DARKERLAB_GAME_PATH')
  if not game or game == '' then error('DARKERLAB_GAME_PATH is required', 0) end
  gameRoot = normalize(game):gsub('/+$', '')
  local modName = os.getenv('DARKERLAB_MOD_NAME')
  if not modName or modName == '' then modName = 'SoloMode' end
  return gameRoot .. '/DungeonCrawler/Binaries/Win64/ue4ss/Mods/' .. modName .. '/scripts/'
end

local MOD_DIR = resolveScriptsDir()
local Runtime = assert(loadfile(MOD_DIR .. 'runtime.lua'))()
if not os.getenv('DARKERLAB_MOD_NAME') or os.getenv('DARKERLAB_MOD_NAME') == '' then
  Runtime.mod = Runtime.gameRoot .. '/DungeonCrawler/Binaries/Win64/ue4ss/Mods/SoloMode/'
  _G.__DARKERLAB_MOD_DIR = Runtime.mod .. 'scripts/'
end
local Scheduler = assert(loadfile(MOD_DIR .. 'scheduler.lua'))()
local SOLO_DIR = MOD_DIR .. 'solo/'
_G.__DARKERLAB_SOLO_DIR = SOLO_DIR

local function soloHall()
  local Hall = rawget(_G, '__DARKERLAB_SOLO_HALL')
  if type(Hall) ~= 'table' then return nil, 'hall unavailable' end
  return Hall
end

local function currentSoloPawn()
  local SessionModule = rawget(_G, '__SOLO_SESSION')
  if type(SessionModule) ~= 'table' or type(SessionModule.controller) ~= 'function' then
    return nil, 'session unavailable'
  end
  local controllerOk, pc = pcall(SessionModule.controller)
  if not controllerOk or not pc then return nil, 'player controller unavailable' end
  local pawnOk, pawn = pcall(function() return pc.Pawn end)
  if not pawnOk or not pawn then return nil, 'pawn unavailable' end
  if not Runtime.valid(pawn) then return nil, 'pawn unavailable' end
  return pawn
end

local function ensureSoloInventory()
  local Inventory = rawget(_G, '__SOLO_INVENTORY')
  if type(Inventory) == 'table' and type(Inventory.grantItem) == 'function' then return Inventory end
  local dir = rawget(_G, '__DARKERLAB_SOLO_DIR')
  if type(dir) ~= 'string' or dir == '' then return nil, 'inventory unavailable' end
  local ok, value = pcall(dofile, dir .. 'inventory.lua')
  if not ok or type(value) ~= 'table' then
    return nil, 'inventory unavailable' .. (ok and '' or (': ' .. tostring(value)))
  end
  _G.__SOLO_INVENTORY = value
  return value
end

local function validQuantity(quantity, minimum, maximum)
  return type(quantity) == 'number' and quantity == quantity
    and quantity ~= math.huge and quantity ~= -math.huge
    and quantity == math.floor(quantity) and quantity >= minimum and quantity <= maximum
end

local function validItemId(itemId)
  return type(itemId) == 'string' and itemId ~= '' and #itemId <= 256
end

local soloActions = {}

local function pawnAction(actionName, itemId, quantity, fn)
  if not validItemId(itemId) then return nil, 'itemId must be a non-empty string' end
  if quantity == nil then quantity = 1 end
  if not validQuantity(quantity, 1, 999) then return nil, 'quantity must be an integer between 1 and 999' end
  local pawn, pawnErr = currentSoloPawn()
  if not pawn then return nil, pawnErr end
  local Inventory, invErr = ensureSoloInventory()
  if not Inventory then return nil, invErr end
  local ok, result, err = pcall(Inventory[fn], pawn, itemId, quantity)
  if not ok then return nil, tostring(result) end
  if result ~= true then return nil, tostring(err or (actionName .. ' failed')) end
  return true, { itemId = itemId, quantity = quantity }
end

soloActions.grantItem = function(itemId, quantity)
  return pawnAction('grantItem', itemId, quantity, 'grantItem')
end

soloActions.takeItem = function(itemId, quantity)
  return pawnAction('takeItem', itemId, quantity, 'takeItem')
end

soloActions.itemCount = function(itemId)
  if not validItemId(itemId) then return nil, 'itemId must be a non-empty string' end
  local pawn, pawnErr = currentSoloPawn()
  if not pawn then return nil, pawnErr end
  local Inventory, invErr = ensureSoloInventory()
  if not Inventory then return nil, invErr end
  if type(Inventory.countItem) ~= 'function' then return nil, 'inventory count unavailable' end
  local ok, count, err = pcall(Inventory.countItem, pawn, itemId)
  if not ok then return nil, tostring(count) end
  if count == nil then return nil, tostring(err or 'count failed') end
  return true, count
end

local function warehouseAction(op, itemId, quantity)
  if not validItemId(itemId) then return nil, 'itemId must be a non-empty string' end
  if quantity == nil then quantity = 1 end
  if not validQuantity(quantity, 1, 999999) then return nil, 'quantity must be an integer between 1 and 999999' end
  local Hall, hallErr = soloHall()
  if not Hall then return nil, hallErr end
  local warehouse = Hall.warehouse
  if type(warehouse) ~= 'table' or type(warehouse[op]) ~= 'function' then return nil, 'warehouse unavailable' end
  local ok, result = pcall(warehouse[op], itemId, quantity, 'mod')
  if not ok then return nil, tostring(result) end
  if type(result) ~= 'table' or result.ok == false then return nil, 'warehouse ' .. tostring(op) .. ' failed' end
  return true, result
end

soloActions.warehouseStore = function(itemId, quantity) return warehouseAction('deposit', itemId, quantity) end
soloActions.warehouseTake = function(itemId, quantity) return warehouseAction('take', itemId, quantity) end

do
  local ok, err = pcall(function()
    local Mods = assert(loadfile(MOD_DIR .. 'mods.lua'))()
    Mods.install({
      mode = 'solo', root = Runtime.root, modDir = MOD_DIR, scheduler = Scheduler,
      runtime = Runtime, gameVersion = Runtime.gameVersion, log = print, actions = soloActions,
    })
  end)
  if not ok then print('[MODS] loader unavailable: ' .. tostring(err)) end
end

local Maps
for _, path in ipairs({ MOD_DIR .. 'adapt/maps.lua', Runtime.root .. '/src/mod/adapt/maps.lua' }) do
  local ok, value = pcall(dofile, path)
  if ok and type(value) == 'table' then Maps = value; break end
end
assert(type(Maps) == 'table', 'adapt/maps.lua load failed')
_G.__DARKERLAB_SOLO_MAPS = Maps

local Protocol
for _, path in ipairs({ MOD_DIR .. 'adapt/protocol.lua', Runtime.root .. '/src/mod/adapt/protocol.lua' }) do
  local ok, value = pcall(dofile, path)
  if ok and type(value) == 'table' then Protocol = value; break end
end
assert(type(Protocol) == 'table', 'adapt/protocol.lua load failed')
_G.__DARKERLAB_SOLO_PROTOCOL = Protocol
print('[SOLO] adapt protocol=' .. tostring(Protocol.protocolVersion) .. ' build=' .. tostring(Protocol.build))

local Bridge = assert(dofile(SOLO_DIR .. 'bridge.lua'))
_G.__SOLO_BRIDGE = Bridge
local Persistence = assert(dofile(SOLO_DIR .. 'persistence.lua'))
_G.__SOLO_PERSISTENCE = Persistence
local Session = assert(dofile(SOLO_DIR .. 'session.lua'))
_G.__SOLO_SESSION = Session
local ClassPve = assert(dofile(SOLO_DIR .. 'class_pve.lua'))
_G.__SOLO_CLASS_PVE = ClassPve
do
  local corePath = Runtime.root .. '/src/build/output/native/training_core.dll'
  local okBind, bind = pcall(function()
    local run = assert(package.loadlib(corePath, 'native_training_select_class_direct'))
    return function(mode, classId) return run(mode:GetAddress(), classId) == 1 end
  end)
  if okBind then
    local setOk, setErr = pcall(ClassPve.setBinder, bind)
    if not setOk then print('[SOLO] class binder install failed: ' .. tostring(setErr)) end
  else
    print('[SOLO] class binder unavailable: ' .. tostring(bind))
  end
  local okGuard, guard = pcall(function()
    local install = assert(package.loadlib(corePath, 'native_solo_spatial_guard_install_direct'))
    return tonumber(install()) or 0
  end)
  if okGuard and guard == 1 then
    print('[SOLO] spatial audio guard installed')
  else
    print('[SOLO] spatial audio guard unavailable: ' .. tostring(guard))
  end
end
ClassPve.install()
local Enter = assert(dofile(SOLO_DIR .. 'enter.lua'))
_G.__SOLO_ENTER = Enter
local Dungeon = assert(dofile(SOLO_DIR .. 'dungeon.lua'))
_G.__SOLO_DUNGEON = Dungeon
local MapPicker = assert(dofile(SOLO_DIR .. 'map_picker.lua'))
_G.__SOLO_MAP_PICKER = MapPicker
local LobbyUI = assert(dofile(SOLO_DIR .. 'lobby_ui.lua'))
_G.__SOLO_LOBBY_UI = LobbyUI
local Hall = assert(dofile(SOLO_DIR .. 'hall.lua'))
_G.__DARKERLAB_SOLO_HALL = Hall
local ModAssets = assert(dofile(SOLO_DIR .. 'mod_assets.lua'))
local Monsters = assert(dofile(SOLO_DIR .. 'monsters.lua'))
_G.__SOLO_MONSTERS = Monsters
local ShapeMemory = assert(dofile(MOD_DIR .. 'native_shape_memory.lua'))
_G.__SOLO_SHAPE_MEMORY = ShapeMemory
local DruidLifecycle = assert(dofile(MOD_DIR .. 'native_druid_lifecycle.lua'))
local druidLifecycle
do
  local okInstall, value = pcall(DruidLifecycle.install, {
    enabled = true,
    getContext = function()
      local pc = Session.controller()
      local pawn = pc and pc.Pawn
      if not pawn then return nil end
      local world = pawn:GetWorld()
      if not world then return nil end
      return { pawn = pawn, world = world, world_id = world:GetAddress() }
    end,
  })
  if okInstall then
    druidLifecycle = value
    _G.__SOLO_DRUID_LIFECYCLE = value
  else
    Bridge.log('druid lifecycle install failed: ' .. tostring(value))
  end
end
local SkillBuffFactory = assert(dofile(SOLO_DIR .. 'skill_buff.lua'))
local SkillBuff = SkillBuffFactory({
  log = function(message)
    Bridge.log('[SKILL-BUFF] ' .. tostring(message))
  end,
})
_G.__SOLO_SKILL_BUFF = SkillBuff
if type(RegisterHook) == 'function' then
  local okHook, pre, post = pcall(RegisterHook,
    '/Script/DungeonCrawler.GameGroupWidgetBase:OnGroupWidgetVisibilityChanged',
    function() end,
    function()
      local pc = Session.controller()
      local pawn = pc and pc.Pawn
      if not pawn then return end
      Scheduler.dispatch(function()
        local status = ShapeMemory.tick(pawn)
        if status ~= 'not_druid' then Bridge.log('shape visibility status=' .. tostring(status)) end
        if druidLifecycle then pcall(druidLifecycle.tick, druidLifecycle) end
      end)
    end)
  if okHook then _G.__SOLO_SHAPE_VISIBILITY_HOOK = { pre, post }
  else Bridge.log('shape visibility hook failed: ' .. tostring(pre)) end
end

Bridge.writeText(Bridge.runtimeDir .. 'status.txt', 'phase=starting\nworld=\npawn=\n')
Hall.install()

local lastStatus
local function worldSnapshot()
  local pc = Session.controller()
  local world = Session.worldName(pc)
  local phase = pc and Session.phaseOf(world) or 'other'
  return pc, world, phase
end

local function updateStatus()
  local pc, world, phase = worldSnapshot()
  local pawn = ''
  if pc then
    pcall(function()
      local p = pc.Pawn
      if Runtime.valid(p) then pawn = p:GetFullName() or '' end
    end)
  end
  local text = string.format('phase=%s\nworld=%s\npawn=%s\n', phase, world, pawn)
  if text ~= lastStatus then
    lastStatus = text
    Bridge.writeText(Bridge.runtimeDir .. 'status.txt', text)
  end
end

local lastPhase
local pendingPhase
local function dungeonPhaseReady(pc)
  if not Runtime.valid(pc) then return false end
  local okPawn, pawn = pcall(function() return pc.Pawn end)
  if not okPawn or not Runtime.valid(pawn) then return false end
  local okInventory, component = pcall(function() return pawn.InventoryComponentV2 end)
  return okInventory and Runtime.valid(component)
end

local function emitPhaseEvents()
  local pc, world, phase = worldSnapshot()
  if not pc then return end
  if lastPhase == nil then lastPhase = phase; return end
  if pendingPhase == nil and phase ~= lastPhase then
    pendingPhase = { from = lastPhase, to = phase, world = world }
  elseif pendingPhase ~= nil and phase == lastPhase then
    pendingPhase = nil
  elseif pendingPhase ~= nil and phase ~= pendingPhase.to then
    pendingPhase = { from = lastPhase, to = phase, world = world }
  end
  if pendingPhase == nil then return end
  if pendingPhase.to == 'dungeon' and not dungeonPhaseReady(pc) then return end
  local from, to = pendingPhase.from, pendingPhase.to
  local eventWorld = world
  pendingPhase = nil
  lastPhase = to
  local mods = rawget(_G, '__DARKERLAB_MODS')
  if type(mods) ~= 'table' or type(mods.emit) ~= 'function' then return end
  local emitted, err = pcall(mods.emit, 'phase', { from = from, to = to, world = eventWorld })
  if not emitted then Bridge.log('phase event failed: ' .. tostring(err)) end
  if from == 'dungeon' and to == 'lobby' then
    local ended, endedErr = pcall(mods.emit, 'run.ended', { from = from, to = to, phase = to, world = eventWorld })
    if not ended then Bridge.log('run.ended event failed: ' .. tostring(endedErr)) end
  end
end

local traceEnabled = os.getenv('DARKERLAB_SOLO_TRACE') == '1'
local function trace(message)
  if traceEnabled then Bridge.log('[TRACE] ' .. tostring(message)) end
end
local function tick()
  trace('begin')
  trace('before hall')
  local ok, err = xpcall(Hall.tick, function(reason)
    return tostring(reason) .. '\n' .. debug.traceback(tostring(reason), 2)
  end)
  trace('after hall ok=' .. tostring(ok))
  if not ok then Bridge.log('tick failed: ' .. tostring(err)) end
  local statusOk, statusError = pcall(updateStatus)
  trace('after status ok=' .. tostring(statusOk))
  if not statusOk then Bridge.log('status update failed: ' .. tostring(statusError)) end
  local eventOk, eventError = pcall(emitPhaseEvents)
  trace('after phase ok=' .. tostring(eventOk))
  if not eventOk then Bridge.log('phase event dispatch failed: ' .. tostring(eventError)) end
  local assetOk, assetError = pcall(ModAssets.tick)
  trace('after assets ok=' .. tostring(assetOk))
  if not assetOk then Bridge.log('mod asset tick failed: ' .. tostring(assetError)) end
  local monsterOk, monsterError = pcall(Monsters.tick, Hall, Session.controller())
  trace('after monsters ok=' .. tostring(monsterOk))
  if not monsterOk then Bridge.log('monsters tick failed: ' .. tostring(monsterError)) end
  local shapeOk, shapeError = pcall(function()
    local pc = Session.controller()
    local pawn = pc and pc.Pawn
    if pawn then ShapeMemory.tick(pawn) end
  end)
  if not shapeOk then Bridge.log('shape memory tick failed: ' .. tostring(shapeError)) end
  if druidLifecycle then pcall(druidLifecycle.tick, druidLifecycle) end
  local buffOk, buffError = pcall(function()
    local pc = Session.controller()
    local pawn = pc and pc.Pawn
    if pawn then SkillBuff.tick(pawn) end
  end)
  if not buffOk then Bridge.log('skill buff tick failed: ' .. tostring(buffError)) end
end

Scheduler.loop(250, function()
  tick()
  return false
end)

Bridge.log('SoloMode loaded; commands: setcrypt | setmap | startgame | back | extract | die | lobby | status')
