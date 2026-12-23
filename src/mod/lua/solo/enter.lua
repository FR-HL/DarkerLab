-- Departure from the lobby into a real dungeon layout.
local Bridge = assert(_G.__SOLO_BRIDGE, 'solo bridge is not initialized')
local Persistence = assert(_G.__SOLO_PERSISTENCE, 'persistence is not initialized')
local Session = assert(_G.__SOLO_SESSION, 'session is not initialized')
local Maps = assert(_G.__DARKERLAB_SOLO_MAPS, 'adapt/maps.lua is not initialized')
local Inventory = _G.__SOLO_INVENTORY
if not Inventory then
  Inventory = assert(dofile(assert(_G.__DARKERLAB_SOLO_DIR, 'solo directory is not initialized') .. 'inventory.lua'))
  _G.__SOLO_INVENTORY = Inventory
end

local E = {}

local function defaultMap()
  local preferred = Session.defaults.map
  if Maps.maps[preferred] then return preferred end
  return Maps.order[1]
end

function E.floorEntry(mapId, difficulty, floor)
  difficulty = difficulty or Session.defaults.difficulty
  local chain = Maps.floors and Maps.floors[mapId]
  local list = chain and chain[difficulty]
  if type(list) ~= 'table' then return nil end
  local index = math.max(1, math.floor(tonumber(floor) or 1))
  return list[index]
end

function E.destinationFor(mapId, difficulty, floor)
  local entry = E.floorEntry(mapId, difficulty or Session.defaults.difficulty, floor or 1)
  if entry and type(entry.path) == 'string' and entry.path ~= '' then return entry.path end
  local map = assert(Maps.maps[mapId], '未知单机地图: ' .. tostring(mapId))
  if difficulty == 'highroller' then
    assert(map.highRollerPath, '该地图暂无豪客配置')
    return map.highRollerPath
  end
  return map.path
end

function E.enter(H, mapId, classId, mode, difficulty)
  local state = H.state()
  local pc = Session.controller()
  assert(pc and Session.phaseOf(Session.worldName(pc)) == 'lobby', '请在大厅中进入地牢')
  assert(state.phase == 'hall', '请等待大厅加载完成')
  assert(not Session.run, '请先结束当前地牢')

  mapId = mapId or state.selectedMap or defaultMap()
  local map = assert(Maps.maps[mapId], '未知单机地图: ' .. tostring(mapId))
  classId = tonumber(classId or state.selectedClass or Session.defaults.classId)
  assert(classId and Session.classNames[classId], '无效职业')

  local identity = Persistence.activeIdentity()
  if identity and identity.class and Session.classNames[identity.class] then
    if identity.class ~= classId then
      Bridge.log('using active character class ' .. tostring(Session.classNames[identity.class]))
    end
    classId = identity.class
  end

  mode = mode or 'exploration'
  assert(mode == 'exploration', '单机核心仅支持探索模式')
  difficulty = difficulty or state.difficulty or Session.defaults.difficulty
  assert(difficulty == 'normal' or difficulty == 'highroller', '无效地牢难度')
  if difficulty == 'highroller' then
    assert(map.highRollerPath, '该地图暂无豪客配置')
  end

  local destination = E.destinationFor(mapId, difficulty, 1)
  local runId = os.date('!%Y%m%dT%H%M%S') .. '-' .. math.random(100000, 999999)
  local characterId = identity and identity.id or ''
  local run = Session.beginRun({
    run = runId,
    mode = mode,
    class = classId,
    map = mapId,
    difficulty = difficulty,
    floor = 1,
    characterId = characterId,
    entry = Persistence.departureEntry(classId, runId),
    started = os.time(),
  })

  state.run = runId
  state.mode = mode
  state.selectedMap = mapId
  state.selectedClass = classId
  state.difficulty = difficulty
  state.destination = destination
  state.floor = 1
  state.travelAt = os.time()
  state.phase = 'loading'
  state.message = '正在进入' .. map.name .. (difficulty == 'highroller' and ' · 豪客赛' or '')
  Persistence.writeRun({
    run = runId,
    phase = 'departing',
    mode = mode,
    class = classId,
    map = mapId,
    difficulty = difficulty,
  })
  if H.saveSelection then
    H.saveSelection()
  else
    H.publish()
  end

  local loadOk, loadError = pcall(Inventory.requestLoad, characterId, classId, runId)
  if not loadOk then Bridge.log('inventory load hook failed: ' .. tostring(loadError)) end
  local ClassPve = _G.__SOLO_CLASS_PVE
  if ClassPve and ClassPve.prepare then
    local classOptions = {
      gender = state.gender,
      level = state.level,
    }
    local classOk, classReport = pcall(ClassPve.prepare, classId, classOptions)
    if not classOk then
      Bridge.log('class prepare failed: ' .. tostring(classReport))
    elseif type(classReport) == 'table' then
      state.appearance = classReport.appearance
    end
  end

  local switched = Session.switchLevel(destination .. '?Name=Player?AccountId=1?game=' .. Maps.gameMode)
  if not switched then
    Session.finishRun()
    state.run = ''
    state.phase = 'hall'
    state.message = '切换关卡失败'
    H.publish()
    error('SwitchLevel failed')
  end
  Bridge.log('depart ' .. runId .. ' map=' .. mapId .. ' difficulty=' .. difficulty .. ' class=' .. classId .. ' floor=1')
  return runId, run
end

return E
