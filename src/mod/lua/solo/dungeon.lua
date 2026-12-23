-- Exploration exit, extraction and death settlement back to Lobby_P.
-- State is committed by C++ SoloService via the file bridge (run.txt,
-- death-request.txt/death-done.txt, dungeon-return-inventory.txt).
local Runtime = assert(_G.__DARKERLAB_RUNTIME, 'runtime.lua is not initialized')
local PATHS = assert(Runtime.adapt and Runtime.adapt.paths, 'adapt/profile.lua paths missing')
local Scheduler = assert(_G.__DARKERLAB_SCHEDULER, 'scheduler.lua is not initialized')
local Bridge = assert(_G.__SOLO_BRIDGE, 'solo bridge is not initialized')
local Persistence = assert(_G.__SOLO_PERSISTENCE, 'persistence is not initialized')
local Session = assert(_G.__SOLO_SESSION, 'session is not initialized')
local Maps = assert(_G.__DARKERLAB_SOLO_MAPS, 'adapt/maps.lua is not initialized')
local Inventory = _G.__SOLO_INVENTORY
if not Inventory then
  Inventory = assert(dofile(assert(_G.__DARKERLAB_SOLO_DIR, 'solo directory is not initialized') .. 'inventory.lua'))
  _G.__SOLO_INVENTORY = Inventory
end

local D = {}

local unwrap, className, fullName, safeField = Runtime.unwrap, Runtime.className, Runtime.fullName, Runtime.field

local function actorName(actor)
  local ok, name = pcall(function() return actor:GetFName():ToString() end)
  return ok and tostring(name) or ''
end

local function conditionText(actor)
  return (className(actor) .. ' ' .. actorName(actor)):lower()
end

local pendingExit = nil
local exitHookInstalled = false

local function installExitHook()
  if exitHookInstalled then return end
  exitHookInstalled = true
  if type(RegisterHook) ~= 'function' then
    Bridge.log('floor exit hook unavailable: RegisterHook missing')
    return
  end
  local path = PATHS.dungeonExit
  local ok, err = pcall(RegisterHook, path, function(context, character)
    if not Session.run then return end
    local actor = unwrap(context)
    local who = unwrap(character)
    if not Runtime.valid(actor) or not Runtime.valid(who) then return end
    pendingExit = { actor = actor, character = who }
  end)
  if not ok then Bridge.log('floor exit hook failed: ' .. tostring(err)) end
end

local function isLobby(pc)
  return Session.phaseOf(Session.worldName(pc)) == 'lobby'
end

local function lobbyDestination()
  return Maps.lobby .. '?Name=Player?AccountId=1?game=' .. Maps.lobbyGameMode
end

local function finishReturn(H, pc, run, message, includeRun)
  local state = H.state()
  if run then
    local identity = Persistence.activeIdentity()
    local id = run.characterId
    if not id or id == '' then id = identity and identity.id or '' end
    state.pendingReturn = { id = id, class = run.class, run = includeRun and run.run or '' }
    Session.finishRun()
  end
  state.phase = 'returning'
  state.message = message
  state.travelAt = os.time()
  H.publish()
  Session.switchLevel(lobbyDestination())
  return true
end

function D.backWithoutSave(H)
  local pc = Session.controller()
  if not pc then return false end
  if isLobby(pc) then return true end
  local run = Session.run
  if run and run.death then return D.processDeath(H, pc, pc.Pawn) end
  return finishReturn(H, pc, run, '保留原存档，返回大厅', false)
end

function D.forceLobby(H)
  local pc = Session.controller()
  if not pc then return false end
  if isLobby(pc) then return true end
  local run = Session.run
  return finishReturn(H, pc, run, '返回大厅', false)
end

function D.extract(H, result)
  local pc = Session.controller()
  assert(pc, '游戏控制器尚未就绪')
  assert(not isLobby(pc), '已经位于大厅')
  local p = pc.Pawn
  if (Session.run and Session.run.death) or (Runtime.valid(p) and p.bIsDead) then
    return D.processDeath(H, pc, p)
  end
  local run = assert(Session.run, '当前没有进行中的地牢')
  if run.mode == 'training' then return D.backWithoutSave(H) end
  local rewards = result
  if rewards == nil then
    rewards = {}
    local monsters = rawget(_G, '__SOLO_MONSTERS')
    if monsters and type(monsters.rewardSummary) == 'function' then
      local okSummary, summary = pcall(monsters.rewardSummary)
      if okSummary and type(summary) == 'table' then
        local kills = tonumber(summary.kills) or 0
        rewards.value = kills * 10
        rewards.xp = kills * 25
      end
    end
  end
  local identity = Persistence.activeIdentity()
  local id = run.characterId
  if not id or id == '' then id = identity and identity.id or '' end
  local fields = {
    run = run.run,
    phase = 'extracted',
    class = run.class,
    map = run.map,
    extracted = os.time(),
    itemValue = tonumber(rewards.value) or 0,
    adventurePoints = tonumber(rewards.ap) or 0,
    experience = tonumber(rewards.xp) or 0,
  }
  if id ~= '' then fields.character_id = id end
  Persistence.writeRun(fields)
  local saveOk, saveError = pcall(Inventory.requestSave, pc, run.run, id, run.class)
  if not saveOk then Bridge.log('inventory save hook failed: ' .. tostring(saveError)) end
  Bridge.log('extract ' .. run.run .. ' map=' .. tostring(run.map))
  return finishReturn(H, pc, run, '已撤离，正在返回大厅', true)
end

function D.processDeath(H, pc, p)
  local state = H.state()
  if state.phase == 'returning' then return true end
  local run = Session.run
  if not run then return false end
  if run.mode == 'training' then return D.backWithoutSave(H) end
  local death = run.death
  if not death then
    if not Runtime.valid(p) then return false end
    local dead = false
    pcall(function() dead = p.bIsDead == true end)
    if not dead then return false end
    if state.phase == 'loading' then return D.backWithoutSave(H) end
    local identity = Persistence.activeIdentity()
    local id = run.characterId
    if not id or id == '' then id = identity and identity.id or '' end
    if id == '' then
      Bridge.log('death settlement missing character id; returning without save')
      return D.backWithoutSave(H)
    end
    death = {
      id = id,
      class = run.class,
      run = run.run,
      entry = run.entry or Persistence.departureEntry(run.class, run.run),
      seq = run.run .. '-death',
    }
    run.death = death
    state.phase = 'death'
    state.message = '角色已死亡，正在结算'
    H.publish()
  end
  if not death.requested then
    local ok, err = Persistence.writeDeathRequest({
      id = death.id,
      class = death.class,
      run = death.run,
      entry = death.entry,
      seq = death.seq,
      session = Session.sessionId(),
    })
    if ok then
      death.requested = os.time()
      Bridge.log('death request written seq=' .. death.seq)
    else
      Bridge.log('death request write failed: ' .. tostring(err))
    end
  end
  local done = Persistence.readDeathDone()
  if done and done.session == Session.sessionId() and done.id == death.id and done.seq == death.seq then
    Bridge.log('death settlement confirmed seq=' .. death.seq)
    return finishReturn(H, pc, run, '死亡结算完成，正在返回大厅', true)
  end
  if not death.waitLogged or os.time() - death.waitLogged >= 10 then
    death.waitLogged = os.time()
    Bridge.log('waiting for death-done seq=' .. death.seq)
  end
  return true
end

function D.leave(H)
  local pc = Session.controller()
  if not pc then return false end
  local p = pc.Pawn
  local run = Session.run
  if run and (run.death or (Runtime.valid(p) and p.bIsDead)) then
    return D.processDeath(H, pc, p)
  end
  if run then return D.extract(H) end
  return D.backWithoutSave(H)
end

function D.requestExtraction(H)
  Scheduler.dispatch(function()
    local ok, err = pcall(D.leave, H)
    if not ok then
      local state = H.state()
      state.message = tostring(err):gsub('^.-:%d+:%s*', '')
      Bridge.log('return failed: ' .. tostring(err))
      H.publish()
    end
  end)
end

local Layout = nil
local function ensureLayout()
  if Layout then return Layout end
  local dir = rawget(_G, '__DARKERLAB_SOLO_DIR')
  if type(dir) ~= 'string' then return nil end
  local ok, value = pcall(dofile, dir .. 'layout.lua')
  if ok and type(value) == 'table' then Layout = value end
  return Layout
end

local function tickFloorRule(run)
  local rule, tracker = run.floorRuleAsset, run.floorRule
  if not Runtime.valid(rule) or type(tracker) ~= 'table' then return end
  local phases = tonumber(tracker.phases) or 0
  if phases <= 0 then return end
  local elapsed = math.max(0, (os.time() - (tonumber(tracker.startedAt) or os.time())) * 1000)
  local index, cursor = 1, 0
  for i = 1, phases do
    local phase = unwrap(rule.FloorRuleItemArray[i])
    local display = tonumber(safeField(phase, 'DisplayPhaseDuration')) or 0
    local shrink = tonumber(safeField(phase, 'ShrinkPhaseDuration')) or 0
    local total = display + shrink
    if elapsed < cursor + total or i == phases then
      index = i
      break
    end
    cursor = cursor + total
  end
  if tonumber(tracker.index) ~= index then
    tracker.index = index
    local phase = unwrap(rule.FloorRuleItemArray[index])
    local displayPortals, shrinkPortals = 0, 0
    pcall(function() displayPortals = #phase.DisplayPhaseFloorPortalArray end)
    pcall(function() shrinkPortals = #phase.ShrinkPhaseFloorPortalArray end)
    local display = tonumber(safeField(phase, 'DisplayPhaseDuration')) or 0
    local shrink = tonumber(safeField(phase, 'ShrinkPhaseDuration')) or 0
    Bridge.log(string.format('floor rule phase run=%s floor=%s phase=%d/%d displayMs=%.0f shrinkMs=%.0f portals=%d/%d',
      tostring(run.run), tostring(run.floor or 1), index, phases, display, shrink, displayPortals, shrinkPortals))
  end
end

local function restoreFloorInventory(run, p)
  local pending = run.floorPendingRestore
  if pending == nil then return true end
  if type(pending) ~= 'table' then
    run.floorPendingRestore = nil
    return true
  end
  local now = os.time()
  if run.floorRestoreNext and now < run.floorRestoreNext then return false end
  run.floorRestoreNext = now + 1
  local ok, restored, err = pcall(Inventory.restoreCaptured, p, pending)
  if ok and restored then
    run.floorPendingRestore = nil
    run.floorRestoreNext = nil
    run.floorRestoreErrorLogged = nil
    Bridge.log(string.format('floor inventory restored run=%s floor=%s items=%d',
      tostring(run.run), tostring(run.floor or 1), #pending))
    return true
  end
  local message = tostring(ok and err or restored)
  if run.floorRestoreErrorLogged ~= message then
    run.floorRestoreErrorLogged = message
    Bridge.log('floor inventory restore pending: ' .. message)
  end
  return false
end

local function armFloorExits(run, pc, state)
  local p = pc and pc.Pawn
  if not Runtime.valid(p) or not Runtime.valid(pc) then return end
  local world
  pcall(function() world = pc:GetWorld() end)
  if not Runtime.valid(world) then return end
  local worldName = fullName(world)
  local modulePrefix = run.floorModulePrefix or '/Maps/Dungeon/'
  local key = worldName .. ':' .. tostring(run.floor or 1)
  if run.exitsArmedFor == key then return end
  local now = os.time()
  if run.exitArmNext and now < run.exitArmNext then return end
  if run.dungeonReadyAt and now < run.dungeonReadyAt + 2 then
    run.exitArmNext = now + 1
    return
  end
  run.exitArmNext = now + 2
  run.exitArmAttempts = (run.exitArmAttempts or 0) + 1
  local found, portals = 0, 0
  local details = {}
  local exits = {}
  local seen = {}
  local stale = run.staleExitAddresses or {}
  local staleCount = 0
  for _ in pairs(stale) do staleCount = staleCount + 1 end
  Bridge.log(string.format('floor exits scan run=%s floor=%s prefix=%s stale=%d',
    tostring(run.run), tostring(run.floor or 1), tostring(modulePrefix), staleCount))
  for _, baseClass in ipairs({ 'BP_EscapeStair_C', 'BP_DownStair_C' }) do
    local okList, list = pcall(FindAllOf, baseClass)
    if okList and type(list) == 'table' then
      for _, actor in ipairs(list) do
        local address = nil
        pcall(function() address = actor:GetAddress() end)
        if address ~= nil and not stale[address] and not seen[address] then
          seen[address] = true
          if Runtime.valid(actor) then
            local path = fullName(actor)
            if path:find('/Maps/Dungeon/', 1, true) and path:find(modulePrefix, 1, true) then
              local kind = baseClass == 'BP_DownStair_C' and 'down' or 'escape'
              found = found + 1
              exits[#exits + 1] = { actor = actor, kind = kind, path = path }
              if #details < 16 then
                details[#details + 1] = string.format('%s:%s', actorName(actor), kind)
              end
            end
          end
        end
      end
    end
  end
  run.floorScannedExitAddresses = seen
  if found > 0 then
    run.floorExits = exits
    run.exitsArmedFor = key
    run.exitArmNext = nil
  elseif run.exitArmAttempts >= 15 then
    run.exitsArmedFor = key
    run.exitArmNext = nil
  end
  Bridge.log(string.format('floor exits armed run=%s floor=%s attempt=%d found=%d portals=%d done=%s %s',
    tostring(run.run), tostring(run.floor or 1), run.exitArmAttempts, found, portals,
    tostring(run.exitsArmedFor == key), table.concat(details, '|')))
end

local function checkFloorExits(H, run, pc, state)
  local exits = run.floorExits
  local p = pc and pc.Pawn
  if type(exits) ~= 'table' or #exits == 0 or not Runtime.valid(p) then return false end
  local ploc
  pcall(function() ploc = p:K2_GetActorLocation() end)
  if not ploc then return false end
  for _, exit in ipairs(exits) do
    local actor = exit.actor
    if Runtime.valid(actor) then
      local best = math.huge
      local aloc
      pcall(function() aloc = actor:K2_GetActorLocation() end)
      if aloc then
        local dx, dy, dz = ploc.X - aloc.X, ploc.Y - aloc.Y, ploc.Z - aloc.Z
        best = dx * dx + dy * dy + dz * dz
      end
      local box = safeField(actor, 'Box')
      if Runtime.valid(box) then
        local bloc
        pcall(function() bloc = box:K2_GetComponentLocation() end)
        if bloc then
          local dx, dy, dz = ploc.X - bloc.X, ploc.Y - bloc.Y, ploc.Z - bloc.Z
          local distance = dx * dx + dy * dy + dz * dz
          if distance < best then best = distance end
        end
      end
      if best <= 220 * 220 then
        local distance = math.sqrt(best)
        if exit.kind == 'down' then
          Bridge.log(string.format('floor exit proximity kind=down actor=%s path=%s dist=%.0f',
            actorName(actor), tostring(exit.path), distance))
          return D.advanceFloor(H, run, 'proximity')
        else
          Bridge.log(string.format('floor exit proximity kind=escape actor=%s path=%s dist=%.0f',
            actorName(actor), tostring(exit.path), distance))
          return D.extract(H)
        end
      end
    end
  end
  return false
end

function D.advanceFloor(H, run, reason)
  local state = H.state()
  local pc = Session.controller()
  local p = pc and pc.Pawn
  if not run then return false end
  local chain = Maps.floors and Maps.floors[run.map]
  local list = chain and chain[run.difficulty]
  local current = tonumber(run.floor) or 1
  local nextEntry = type(list) == 'table' and list[current + 1] or nil
  if not nextEntry then
    Bridge.log(string.format('floor advance skipped map=%s difficulty=%s floor=%d reason=%s no-next',
      tostring(run.map), tostring(run.difficulty), current, tostring(reason)))
    return false
  end
  local records = nil
  if Runtime.valid(p) and Inventory and type(Inventory.capture) == 'function' then
    local ok, captured = pcall(Inventory.capture, p)
    if ok and type(captured) == 'table' then
      records = captured
    else
      Bridge.log('floor inventory capture failed: ' .. tostring(captured))
    end
  end
  run.floor = nextEntry.floor
  run.floorEntry = nextEntry
  run.floorPendingRestore = records
  run.floorRestoreNext = nil
  run.floorRestoreErrorLogged = nil
  run.floorRule = nil
  run.floorRuleAsset = nil
  run.layoutPrepared = false
  run.layoutVisibilityFlushed = false
  run.layoutCollected = nil
  run.layoutGeometryStreams = nil
  run.layoutAuxStreams = nil
  run.layoutGeometryReleasedAt = nil
  run.layoutAuxReleased = nil
  run.layoutSpawned = false
  run.layoutStreamWaitLogged = nil
  run.layoutNoStartLogged = nil
  run.layoutStreamActors = nil
  run.layoutStreamingComplete = nil
  run.layoutVisibleAt = nil
  run.layoutReleasedAt = nil
  run.layoutLoadDiagAt = nil
  run.layoutStartVerified = nil
  run.layoutRespawnPending = nil
  run.layoutRespawnAttempts = nil
  run.layoutRespawnNext = nil
  run.layoutRespawnNoModeLogged = nil
  run.layoutRespawnFailedLogged = nil
  if run.floorScannedExitAddresses then
    run.staleExitAddresses = run.staleExitAddresses or {}
    for address in pairs(run.floorScannedExitAddresses) do
      run.staleExitAddresses[address] = true
    end
  end
  run.floorScannedExitAddresses = nil
  run.exitsArmedFor = nil
  run.exitArmNext = nil
  run.exitArmAttempts = nil
  run.floorExits = nil
  pendingExit = nil
  local layout = ensureLayout()
  if layout and type(layout.reset) == 'function' then pcall(layout.reset) end
  state.phase = 'loading'
  state.message = string.format('正在进入第 %d 层', tonumber(nextEntry.floor) or (current + 1))
  state.destination = nextEntry.path
  state.travelAt = os.time()
  state.floor = nextEntry.floor
  H.publish()
  Bridge.log(string.format('floor advance run=%s map=%s difficulty=%s from=%d to=%d path=%s items=%s reason=%s',
    tostring(run.run), tostring(run.map), tostring(run.difficulty), current, tonumber(nextEntry.floor) or 0,
    tostring(nextEntry.path), tostring(records and #records or 0), tostring(reason)))
  local switched = Session.switchLevel(nextEntry.path .. '?Name=Player?AccountId=1?game=' .. Maps.gameMode)
  if not switched then
    Bridge.log('floor advance switch failed to=' .. tostring(nextEntry.path))
    return false
  end
  return true
end

local function readPawnGas(p)
  local ascValid, gas, handles = false, false, nil
  pcall(function()
    local asc = p.AbilitySystemComponent
    ascValid = asc ~= nil and Runtime.valid(asc)
    gas = asc ~= nil and asc.bGASInitilized == true
    if asc ~= nil then
      local okHandles, count = pcall(function() return #asc.AbilityHandleDataArray.Items end)
      if okHandles and type(count) == 'number' then handles = count end
    end
  end)
  return ascValid, gas, handles
end

local function readPawnKey(p)
  local classId, gender
  pcall(function()
    local key = p.CharacterKey
    if key ~= nil then
      classId = tonumber(key.CharacterClass)
      gender = tonumber(key.Gender)
    end
  end)
  return classId, gender
end

local function loadingDiagnostic(p, phase)
  local name = ''
  pcall(function() name = p:GetFullName() or '' end)
  local ascValid, gas, handles = readPawnGas(p)
  local classId, gender = readPawnKey(p)
  local hasInventory = false
  pcall(function() hasInventory = Runtime.valid(p.InventoryComponentV2) end)
  return string.format('phase=%s pawn=%s asc_valid=%s gas=%s key=%s/%s handles=%s inventory=%s',
    tostring(phase), name, tostring(ascValid), tostring(gas),
    tostring(classId), tostring(gender), tostring(handles), tostring(hasInventory))
end

-- Called by hall tick while the player is outside login/character-select/lobby.
function D.check(H, pc)
  local state = H.state()
  local run = Session.run
  installExitHook()
  if pendingExit then
    local pending = pendingExit
    pendingExit = nil
    if run and Runtime.valid(pc) then
      local p = pc.Pawn
      local actor, who = pending.actor, pending.character
      if Runtime.valid(actor) and Runtime.valid(who) and Runtime.valid(p) and who:GetAddress() == p:GetAddress() then
        local open = true
        local exitState = tonumber(safeField(actor, 'ExitState'))
        if exitState ~= nil and exitState ~= 1 then open = false end
        local bOpen = safeField(actor, 'bOpen')
        if bOpen ~= nil and bOpen ~= true then open = false end
        if open then
          local text = conditionText(actor)
          local name = actorName(actor)
          if text:find('down', 1, true) then
            Bridge.log('floor exit native result kind=down actor=' .. name)
            return D.advanceFloor(H, run, 'native-exit')
          elseif text:find('escape', 1, true) or text:find('exit', 1, true) then
            Bridge.log('floor exit native result kind=escape actor=' .. name)
            return D.extract(H)
          else
            Bridge.log('floor exit native result unclassified actor=' .. name .. ' text=' .. text)
          end
        else
          Bridge.log('floor exit ignored closed actor=' .. actorName(actor)
            .. ' state=' .. tostring(exitState) .. ' open=' .. tostring(bOpen))
        end
      end
    end
  end
  local trace = os.getenv('DARKERLAB_SOLO_TRACE') == '1'
  local function tlog(message) if trace then Bridge.log('[TRACE] dungeon ' .. tostring(message)) end end
  if run then
    tlog('before inventory')
    local tickOk, tickError = pcall(Inventory.tick, H, pc, run)
    tlog('after inventory ok=' .. tostring(tickOk))
    if not tickOk then Bridge.log('inventory tick failed: ' .. tostring(tickError)) end
  end
  if run and run.death then return D.processDeath(H, pc, pc.Pawn) end
  if run then
    local layout = ensureLayout()
    if layout and type(layout.tick) == 'function' then
      tlog('before layout')
      pcall(layout.tick, pc, state.destination, run.map, run.difficulty, run)
      tlog('after layout')
    end
    tlog('before floor rule')
    tickFloorRule(run)
    tlog('after floor rule')
    if state.phase == 'dungeon' then
      tlog('before arm exits')
      armFloorExits(run, pc, state)
      tlog('after arm exits')
      if checkFloorExits(H, run, pc, state) then return end
    end
  end
  local p = pc.Pawn
  if Runtime.valid(p) then
    local dead = false
    pcall(function() dead = p.bIsDead == true end)
    if dead then
      if state.phase == 'loading' or not run then return D.backWithoutSave(H) end
      return D.processDeath(H, pc, p)
    end
  end
  if state.phase == 'loading' then
    if Runtime.valid(p) then
      local name = ''
      pcall(function() name = p:GetFullName() or '' end)
      if name:find(PATHS.dungeonPawnClass, 1, true) then
        local ascValid, gas, handles = readPawnGas(p)
        local classId, gender = readPawnKey(p)
        local hasInventory = false
        pcall(function() hasInventory = Runtime.valid(p.InventoryComponentV2) end)
        local expectedClass = run and tonumber(run.class) or nil
        if not gas and expectedClass and classId ~= expectedClass then
          local now = os.time()
          if not state.keyReapplyAt or now - state.keyReapplyAt >= 2 then
            state.keyReapplyAt = now
            local ClassPve = rawget(_G, '__SOLO_CLASS_PVE')
            if type(ClassPve) == 'table' and type(ClassPve.applyTo) == 'function' then
              local okReorder, report = pcall(ClassPve.applyTo, p, expectedClass, { gender = state.gender })
              Bridge.log(string.format('dungeon reassert CharacterKey expected=%s ok=%s key=%s',
                tostring(expectedClass), tostring(okReorder),
                tostring(type(report) == 'table' and report.keyClass or report)))
            end
          end
        end
        if gas then
          local restored = true
          if run then
            state.floor = run.floor or 1
            restored = restoreFloorInventory(run, p)
          end
          local now = os.time()
          local streamingDone = not run or run.layoutStreamingComplete == true
            or (run.layoutReleasedAt and now - run.layoutReleasedAt >= 45)
          if restored and streamingDone then
            local className = expectedClass and (Session.classNames[expectedClass] or tostring(expectedClass)) or '?'
            Bridge.log(string.format('dungeon ready GAS=true class=%s(%s) key=%s/%s handles=%s inventory=%s floor=%s pawn=%s',
              tostring(className), tostring(expectedClass), tostring(classId), tostring(gender), tostring(handles),
              tostring(hasInventory), tostring(run and run.floor or 1), name))
            state.phase = 'dungeon'
            if run then run.dungeonReadyAt = now end
            state.message = run and run.floor and run.floor > 1
              and ('地牢第 ' .. tostring(run.floor) .. ' 层 · 从撤离点离开以保存战利品')
              or '地牢中 · 从撤离点离开以保存战利品'
            H.publish()
            if run then armFloorExits(run, pc, state) end
          elseif restored then
            local loc = nil
            pcall(function()
              local a = p:K2_GetActorLocation()
              if a then loc = string.format('%.0f,%.0f,%.0f', a.X, a.Y, a.Z) end
            end)
            local dead = false
            pcall(function() dead = p.bIsDead == true end)
            if not state.layoutWaitLogAt or now - state.layoutWaitLogAt >= 2 then
              state.layoutWaitLogAt = now
              Bridge.log(string.format('dungeon waiting layout streaming=%s released=%s dead=%s loc=%s',
                tostring(run and run.layoutStreamingComplete), tostring(run and run.layoutReleasedAt),
                tostring(dead), tostring(loc or '?')))
            end
          end
        else
          local now = os.time()
          local signature = string.format('%s/%s/%s/%s', tostring(ascValid), tostring(classId), tostring(gender), tostring(hasInventory))
          if state.gasDiagPawn ~= name or state.gasDiagSignature ~= signature
            or not state.gasDiagAt or now - state.gasDiagAt >= 3 then
            state.gasDiagPawn, state.gasDiagSignature, state.gasDiagAt = name, signature, now
            Bridge.log('dungeon waiting GAS ' .. loadingDiagnostic(p, 'loading'))
          end
        end
      end
    end
    if state.travelAt and os.time() - state.travelAt > 90 then
      local detail = Runtime.valid(p) and (' ' .. loadingDiagnostic(p, 'timeout')) or ' pawn=invalid'
      Bridge.log('dungeon entry timed out' .. detail)
      return D.backWithoutSave(H)
    end
  elseif run and state.phase ~= 'dungeon' and state.phase ~= 'death' and state.phase ~= 'returning' and state.phase ~= 'loading' then
    state.phase = 'dungeon'
    state.message = '地牢中 · 从撤离点离开以保存战利品'
    H.publish()
    armFloorExits(run, pc, state)
  end
end

return D
