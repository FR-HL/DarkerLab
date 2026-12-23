-- Solo lobby lifecycle: selection state, session/run sync, warehouse bridge.
-- Only vanilla flow lives here; economy/quests/wardrobe/merchant are mod domain.
local Runtime = assert(_G.__DARKERLAB_RUNTIME, 'runtime.lua is not initialized')
local Bridge = assert(_G.__SOLO_BRIDGE, 'solo bridge is not initialized')
local Persistence = assert(_G.__SOLO_PERSISTENCE, 'persistence is not initialized')
local Session = assert(_G.__SOLO_SESSION, 'session is not initialized')
local Enter = assert(_G.__SOLO_ENTER, 'enter is not initialized')
local Dungeon = assert(_G.__SOLO_DUNGEON, 'dungeon is not initialized')
local MapPicker = assert(_G.__SOLO_MAP_PICKER, 'map picker is not initialized')
local LobbyUI = assert(_G.__SOLO_LOBBY_UI, 'lobby ui is not initialized')
local Maps = assert(_G.__DARKERLAB_SOLO_MAPS, 'adapt/maps.lua is not initialized')

local WAREHOUSE_CAPACITY = 30
local WAREHOUSE_STACK_CAP = 999999

local H = {}
local classRestored = false
local R = {
  schema = 1,
  mode = 'exploration',
  difficulty = Session.defaults.difficulty,
  phase = 'waiting',
  selectedClass = Session.defaults.classId,
  selectedMap = Session.defaults.map,
  floor = 0,
  message = '等待游戏初始化',
  world = '',
  lastSeq = '',
  lastOk = '1',
  run = '',
  characterId = '',
  gender = 1,
  level = 1,
  className = Session.classNames[Session.defaults.classId] or '',
  mapName = '',
  difficultyName = '',
  storedItems = {},
  inventoryItems = {},
}

local function difficultyName(difficulty)
  return difficulty == 'highroller' and '豪客赛' or '普通模式'
end

local function fallbackDifficulty(mapId)
  local preferred = Session.defaults.difficulty
  local map = Maps.maps[mapId]
  if preferred == 'highroller' and not (map and map.highRollerPath) then return 'normal' end
  return preferred
end

local function refreshDerived()
  R.className = Session.classNames[R.selectedClass] or tostring(R.selectedClass)
  local map = Maps.maps[R.selectedMap]
  R.mapName = map and (map.name or R.selectedMap) or tostring(R.selectedMap)
  R.difficultyName = difficultyName(R.difficulty)
end

local function setPhase(phase, message)
  if R.phase ~= phase then Bridge.log(phase .. ' ' .. message) end
  R.phase = phase
  R.message = message
end

local function toCount(value, fallback)
  local n = tonumber(value)
  if not n or n ~= n or n == math.huge or n == -math.huge then return fallback or 0 end
  n = math.floor(n)
  return n < 0 and 0 or n
end

local function writeSelection()
  return Persistence.writePreferences({
    ['class'] = R.selectedClass,
    map = R.selectedMap,
    difficulty = R.difficulty,
  })
end

local function loadPreferences()
  local prefs = Persistence.readPreferences()
  local class = tonumber(prefs['class'])
  if class and Session.classNames[class] then R.selectedClass = class end
  if prefs.map and Maps.maps[prefs.map] then R.selectedMap = prefs.map end
  local map = Maps.maps[R.selectedMap]
  if prefs.difficulty == 'normal' or (prefs.difficulty == 'highroller' and map and map.highRollerPath) then
    R.difficulty = prefs.difficulty
  else
    R.difficulty = fallbackDifficulty(R.selectedMap)
  end
  local identity = Persistence.activeIdentity()
  local character = Persistence.readActiveCharacter()
  local id = (identity and identity.id) or (character and character.id) or R.characterId
  if id and id ~= '' then R.characterId = id end
  if character then
    R.level = math.max(1, toCount(character.level, 1))
    R.gender = character.gender or 1
    if not class and character.class and Session.classNames[character.class] then
      R.selectedClass = character.class
    end
  end
  refreshDerived()
end

local publish
local function persistAndPublish()
  writeSelection()
  publish()
end

publish = function()
  refreshDerived()
  local fields = {
    schema = 1,
    mode = R.mode,
    difficulty = R.difficulty,
    difficultyName = R.difficultyName,
    phase = R.phase,
    ['class'] = R.selectedClass,
    className = R.className,
    map = R.selectedMap,
    mapName = R.mapName,
    floor = R.floor or 0,
    message = R.message,
    world = R.world or '',
    seq = R.lastSeq or '',
    ok = R.lastOk or '1',
    session = Session.sessionId(),
    run = R.run or '',
    character = R.characterId or '',
    gender = R.gender,
    level = R.level or 1,
  }
  local text = Bridge.serializeFields(fields)
  if text == R.published then return true end
  local ok, err = Persistence.writeState(fields)
  if ok then
    R.published, R.publishError = text, nil
    return true
  end
  if R.publishError ~= tostring(err) then
    R.publishError = tostring(err)
    Bridge.log('state publish failed: ' .. tostring(err))
  end
  return false
end

local function adoptCharacter(id, level, gender)
  local changed = false
  if type(id) == 'string' and id ~= '' and id ~= R.characterId then
    R.characterId = id
    R.storedItems, R.inventoryItems = {}, {}
    R.warehouseSyncedFor = nil
    changed = true
  end
  local nextLevel = math.max(1, toCount(level, R.level or 1))
  if nextLevel ~= R.level then R.level = nextLevel; changed = true end
  if gender == 1 or gender == 2 then
    if R.gender ~= gender then R.gender = gender; changed = true end
  end
  return changed
end

local function selectClass(choice)
  choice = tonumber(choice)
  assert(choice and Session.classNames[choice], '无效职业')
  local pc = Session.controller()
  assert(pc and Session.phaseOf(Session.worldName(pc)) == 'lobby' and R.phase == 'hall', '请在大厅选择角色')
  R.selectedClass = choice
  persistAndPublish()
  Bridge.log('selected class ' .. tostring(choice))
end

local function setMap(id, difficulty)
  local map = assert(Maps.maps[id], '未知单机地图')
  assert(R.phase == 'hall', '只能在大厅选择地图')
  difficulty = difficulty or R.difficulty or Session.defaults.difficulty
  assert(difficulty == 'normal' or difficulty == 'highroller', '无效地牢难度')
  assert(difficulty ~= 'highroller' or map.highRollerPath, '该地图暂无豪客配置')
  R.selectedMap, R.difficulty = id, difficulty
  refreshDerived()
  persistAndPublish()
  Bridge.log('selected map ' .. tostring(id) .. ' difficulty=' .. tostring(difficulty))
end

local function setDifficulty(difficulty)
  assert(difficulty == 'normal' or difficulty == 'highroller', '无效地牢难度')
  return setMap(R.selectedMap, difficulty)
end

-- ---------------------------------------------------------------------------
-- Warehouse (SQLite containers inventory <-> warehouse via C++ bridge).
-- ---------------------------------------------------------------------------
local warehouse = {}
local warehouseRequestCounter = 0

local function sanitizeSource(source)
  local text = tostring(source or ''):gsub('[^%w_%-%.:]', '_')
  if #text > 40 then text = text:sub(1, 40) end
  return text == '' and 'stored' or text
end

local function warehouseTotals()
  local slots, total = 0, 0
  for _, entry in pairs(R.storedItems) do
    slots = slots + 1
    total = total + entry.quantity
  end
  return slots, total
end

local function warehouseItemList()
  local list = {}
  for _, entry in pairs(R.storedItems) do
    list[#list + 1] = { itemId = entry.itemId, quantity = entry.quantity, slot = entry.slot, source = entry.source }
  end
  table.sort(list, function(a, b)
    if a.slot ~= b.slot then return a.slot < b.slot end
    return a.itemId < b.itemId
  end)
  return list
end

local function warehouseCharacterId()
  local identity = Persistence.activeIdentity()
  if identity and type(identity.id) == 'string' and identity.id ~= '' then return identity.id end
  local character = Persistence.readActiveCharacter()
  if character and character.id then return character.id end
  return R.characterId or ''
end

local function warehouseCharacterClass()
  local identity = Persistence.activeIdentity()
  if identity and tonumber(identity['class']) then return tonumber(identity['class']) end
  local character = Persistence.readActiveCharacter()
  if character and tonumber(character['class']) then return tonumber(character['class']) end
  return tonumber(R.selectedClass) or 0
end

local function warehouseSyncKey()
  return tostring(Session.sessionId()) .. '|' .. tostring(warehouseCharacterId())
end

local function nextWarehouseNonce()
  warehouseRequestCounter = warehouseRequestCounter + 1
  return string.format('%d-%d-%d', os.time(), warehouseRequestCounter, math.random(100000, 999999))
end

local function writeWarehouseRequest(action, itemId, quantity, source)
  local id = warehouseCharacterId()
  if id == '' then
    R.warehouseError = 'missing character id'
    return nil, R.warehouseError
  end
  local nonce = nextWarehouseNonce()
  Persistence.removeWarehouseDone()
  local ok, err = Persistence.writeWarehouseRequest({
    session = Session.sessionId(),
    id = id,
    ['class'] = tostring(warehouseCharacterClass()),
    nonce = nonce,
    action = action,
    itemId = itemId or '',
    quantity = quantity and tostring(quantity) or '',
    source = sanitizeSource(source or action),
  })
  if not ok then
    R.warehouseError = tostring(err)
    return nil, R.warehouseError
  end
  R.warehousePending = { nonce = nonce, id = id, action = action, itemId = itemId or '', quantity = quantity }
  R.warehouseError = nil
  return nonce
end

local function requestWarehouseList(source)
  local nonce = writeWarehouseRequest('list', '', nil, source or 'list')
  if nonce then Bridge.log('warehouse list requested source=' .. tostring(source or 'list')) end
  return nonce
end

local function parseWarehouseRows(fields, action)
  local count = tonumber(fields.count) or 0
  if count < 0 or count > 1024 then count = 0 end
  local rows = {}
  for index = 0, count - 1 do
    local prefix = 'item_' .. tostring(index) .. '_'
    local itemId = fields[prefix .. 'id']
    local quantity = tonumber(fields[prefix .. 'quantity'] or fields[prefix .. 'qty'])
    if type(itemId) == 'string' and itemId ~= '' and quantity and quantity >= 1 then
      local inventory = tonumber(fields[prefix .. 'inventory']) or 0
      local slot = tonumber(fields[prefix .. 'slot']) or -1
      local kind = fields[prefix .. 'kind']
      if kind ~= 'warehouse' and kind ~= 'inventory' then
        kind = (action == 'list' and inventory ~= 4) and 'inventory' or 'warehouse'
      end
      rows[#rows + 1] = {
        itemId = itemId, quantity = math.min(WAREHOUSE_STACK_CAP, math.floor(quantity)),
        inventory = inventory, slot = slot, data = fields[prefix .. 'data'] or '', kind = kind,
      }
    end
  end
  return rows
end

local function applyWarehouseResponse(fields, action)
  local items, inventoryRows, warehouseRows = {}, {}, 0
  for _, row in ipairs(parseWarehouseRows(fields, action)) do
    local isWarehouse = action ~= 'list' or row.kind == 'warehouse'
    if isWarehouse then
      warehouseRows = warehouseRows + 1
      local entry = items[row.itemId]
      if entry then
        entry.quantity = math.min(WAREHOUSE_STACK_CAP, entry.quantity + row.quantity)
        if row.slot >= 0 and row.slot < entry.slot then entry.slot = row.slot end
        if entry.data == '' and row.data ~= '' then entry.data = row.data end
      else
        items[row.itemId] = {
          itemId = row.itemId, quantity = row.quantity,
          slot = row.slot >= 0 and row.slot or warehouseRows, source = 'sqlite', data = row.data,
        }
      end
    else
      inventoryRows[#inventoryRows + 1] = row
    end
  end
  R.storedItems = items
  if action == 'list' then R.inventoryItems = inventoryRows end
  return warehouseRows, warehouseTotals()
end

local function pollWarehouseDone()
  local fields = Persistence.readWarehouseDone()
  if not fields then return end
  Persistence.removeWarehouseDone()
  if fields.session ~= Session.sessionId() then return end
  local pending = R.warehousePending
  if not pending or fields.nonce ~= pending.nonce or fields.id ~= pending.id then return end
  R.warehousePending = nil
  local action = pending.action or fields.action or 'list'
  if fields.ok ~= '1' then
    R.warehouseError = fields.error or 'unknown error'
    R.warehouseRetryAt = os.time() + 1
    Bridge.log(string.format('warehouse %s failed error=%s', action, tostring(R.warehouseError)))
    return
  end
  local rows, slots, total = applyWarehouseResponse(fields, action)
  R.warehouseSynced = true
  R.warehouseError = nil
  R.warehouseSyncedFor = warehouseSyncKey()
  R.warehouseRetryAt = nil
  publish()
  Bridge.log(string.format('warehouse synced action=%s rows=%d slots=%d/%d total=%d',
    action, rows, slots, WAREHOUSE_CAPACITY, total))
end

function warehouse.status()
  local slots, total = warehouseTotals()
  return {
    available = true, container = 'sqlite-warehouse', capacity = WAREHOUSE_CAPACITY,
    usedSlots = slots, freeSlots = math.max(0, WAREHOUSE_CAPACITY - slots), totalQuantity = total,
    items = warehouseItemList(), synced = R.warehouseSynced == true and R.warehouseSyncedFor == warehouseSyncKey(),
    pending = R.warehousePending ~= nil, lastError = R.warehouseError,
  }
end

function warehouse.list()
  requestWarehouseList('list')
  return warehouse.status()
end

local function validateWarehouseArgs(itemId, quantity)
  assert(type(itemId) == 'string' and itemId:match('^Id_[%w_]+$'), '无效物品')
  if quantity == nil or quantity == '' then quantity = 1 end
  local value = tonumber(quantity)
  assert(value and value == math.floor(value) and value > 0 and value <= WAREHOUSE_STACK_CAP, '无效仓库数量')
  return itemId, value
end

local function warehouseRequest(action, opName, itemId, quantity, source)
  itemId, quantity = validateWarehouseArgs(itemId, quantity)
  local nonce, err = writeWarehouseRequest(action, itemId, quantity, sanitizeSource(source or opName))
  if nonce then
    Bridge.log(string.format('warehouse %s requested item=%s qty=%d source=%s',
      opName, itemId, quantity, sanitizeSource(source or opName)))
  end
  local slots, total = warehouseTotals()
  return {
    ok = nonce ~= nil, pending = nonce ~= nil, error = err, op = opName, action = action,
    itemId = itemId, quantity = quantity, nonce = R.warehousePending and R.warehousePending.nonce or nil,
    usedSlots = slots, totalQuantity = total, capacity = WAREHOUSE_CAPACITY,
  }
end

function warehouse.deposit(itemId, quantity, source)
  return warehouseRequest('store', 'deposit', itemId, quantity, source)
end

function warehouse.take(itemId, quantity, source)
  return warehouseRequest('take', 'take', itemId, quantity, source)
end

-- ---------------------------------------------------------------------------
-- Session sync, structured/runtime commands, tick.
-- ---------------------------------------------------------------------------
local function syncCharacter()
  local character = Persistence.readActiveCharacter()
  if character and adoptCharacter(character.id, character.level, character.gender) then publish() end
end

local function syncNativeSelection()
  local selection = Persistence.readNativeSelection()
  if not selection then return end
  local id = selection.character_id or selection.characterId or selection.id
  local character = Persistence.readActiveCharacter()
  if (not id or id == '') and character then id = character.id end
  if id and id ~= '' then
    if adoptCharacter(id, character and character.level, character and character.gender) then publish() end
  end
  if selection.session and selection.session ~= '' then
    if Session.sessionKey == nil or Session.sessionKey == '' then Session.adoptSession(selection.session) end
    if selection.session ~= Session.sessionId() then return end
  end
  local choice = tonumber(selection['class'])
  if choice and Session.classNames[choice] and choice ~= R.selectedClass then
    R.selectedClass = choice
    writeSelection()
    Bridge.log('native selection class=' .. tostring(choice))
  end
end

local function syncNativeMap()
  local selection = Persistence.readNativeMap()
  if not selection then return end
  if selection.session and selection.session ~= '' then
    if Session.sessionKey == nil or Session.sessionKey == '' then Session.adoptSession(selection.session) end
    if selection.session ~= Session.sessionId() then return end
  end
  local id = selection.map
  if not (id and Maps.maps[id]) then return end
  local difficulty = selection.difficulty
  if difficulty ~= 'normal' and difficulty ~= 'highroller' then difficulty = R.difficulty end
  if difficulty == 'highroller' and not Maps.maps[id].highRollerPath then difficulty = fallbackDifficulty(id) end
  if id == R.selectedMap and difficulty == R.difficulty then return end
  R.selectedMap, R.difficulty = id, difficulty
  persistAndPublish()
  Bridge.log('native map ' .. id .. ' difficulty=' .. difficulty)
end

local function handleStructured(text, source)
  local fields = Bridge.parseFields(text)
  if not fields.action then return false end
  local seq = fields.seq
  if not seq or not seq:match('^[%w%-]+$') then
    Bridge.log(source .. ' command missing seq')
    return false
  end
  if fields.session and fields.session ~= '' and (Session.sessionKey == nil or Session.sessionKey == '') then
    Session.adoptSession(fields.session)
  end
  if fields.session ~= Session.sessionId() then
    Bridge.log(source .. ' command session mismatch')
    return false
  end
  if R.lastSeq == seq then return true end
  local ok, err = pcall(function()
    if fields.action == 'select' then
      selectClass(fields['class'])
    elseif fields.action == 'map' or fields.action == 'setmap' then
      setMap(fields.map or R.selectedMap, fields.difficulty or R.difficulty)
    elseif fields.action == 'difficulty' then
      setDifficulty(fields.difficulty)
    elseif fields.action == 'warehouse' then
      local op = fields.op or fields.operation
      local itemId, quantity = fields.item or fields.itemId, fields.quantity or fields.qty
      local result
      if op == 'store' or op == 'deposit' or op == 'in' then
        result = warehouse.deposit(itemId, quantity, fields.source or 'command')
      elseif op == 'take' or op == 'withdraw' or op == 'out' then
        result = warehouse.take(itemId, quantity, fields.source or 'command')
      elseif op == 'list' or op == 'status' or op == nil then
        result = warehouse.list()
      else
        error('不支持的仓库操作: ' .. tostring(op))
      end
      if type(result) == 'table' and result.ok == false then error(result.error or '仓库请求失败', 0) end
    elseif fields.action == 'enter' then
      if R.phase == 'loading' or R.phase == 'dungeon' or R.phase == 'death' or R.phase == 'returning' then
        if fields.map == R.selectedMap and tonumber(fields['class']) == R.selectedClass then return end
        error('请等待大厅加载完成')
      end
      assert(R.phase == 'hall', '请等待大厅加载完成')
      if fields.map or fields.difficulty then
        setMap(fields.map or R.selectedMap, fields.difficulty or R.difficulty)
      end
      local mode = fields.mode or 'exploration'
      assert(mode == 'exploration', '单机核心仅支持探索模式')
      Enter.enter(H, fields.map or R.selectedMap, fields['class'] or R.selectedClass, mode, R.difficulty)
    elseif fields.action == 'extract' then
      H.extract()
    elseif fields.action == 'return-safe' then
      Dungeon.leave(H)
    else
      error('不支持的大厅操作: ' .. tostring(fields.action))
    end
  end)
  R.lastSeq, R.lastOk = seq, ok and '1' or '0'
  if not ok then
    R.message = tostring(err)
    Bridge.log(source .. ' command failed: ' .. tostring(err))
  end
  publish()
  return true
end

local function handleRuntimeLine(text)
  text = (text or ''):match('^%s*(.-)%s*$')
  if text == '' then return end
  if text:find('=', 1, true) then return handleStructured(text, 'runtime command') end
  local cmd, rest = text:match('^(%S+)%s*(.*)$')
  local ok, err = pcall(function()
    if cmd == 'setcrypt' then
      setMap(Session.defaults.map, fallbackDifficulty(Session.defaults.map))
    elseif cmd == 'setmap' then
      local id, difficulty = rest:match('^(%S+)%s*(%S*)')
      if not id or id == '' then id = Session.defaults.map end
      if not Maps.maps[id] then error('未知单机地图: ' .. tostring(id), 0) end
      if not difficulty or difficulty == '' then difficulty = fallbackDifficulty(id) end
      setMap(id, difficulty)
    elseif cmd == 'difficulty' then
      setDifficulty(rest)
    elseif cmd == 'warehouse' then
      local sub, args = rest:match('^(%S*)%s*(.*)$')
      sub = sub or ''
      if sub == '' or sub == 'status' then
        requestWarehouseList('status')
        local slots, total = warehouseTotals()
        Bridge.log(string.format('warehouse status usedSlots=%d/%d total=%d synced=%s',
          slots, WAREHOUSE_CAPACITY, total, tostring(R.warehouseSynced == true)))
      elseif sub == 'list' then
        warehouse.list()
        local parts = {}
        for _, entry in ipairs(warehouseItemList()) do
          parts[#parts + 1] = string.format('%s x%d slot=%d', entry.itemId, entry.quantity, entry.slot)
        end
        Bridge.log('warehouse list items=' .. (#parts > 0 and table.concat(parts, ',') or 'empty'))
      elseif sub == 'store' or sub == 'deposit' then
        local itemId, qty = args:match('^(%S+)%s*(%S*)')
        local result = warehouse.deposit(itemId, qty ~= '' and qty or nil, 'command')
        if result.ok == false then error(result.error or '仓库请求失败', 0) end
      elseif sub == 'take' or sub == 'withdraw' then
        local itemId, qty = args:match('^(%S+)%s*(%S*)')
        local result = warehouse.take(itemId, qty ~= '' and qty or nil, 'command')
        if result.ok == false then error(result.error or '仓库请求失败', 0) end
      else
        error('usage: warehouse [status|list|store <itemId> [qty]|take <itemId> [qty]]', 0)
      end
    elseif cmd == 'startgame' or cmd == 'startnorm' or cmd == 'enter' then
      Enter.enter(H, R.selectedMap or Session.defaults.map, R.selectedClass or Session.defaults.classId, 'exploration', R.difficulty or Session.defaults.difficulty)
    elseif cmd == 'back' then
      Dungeon.backWithoutSave(H)
    elseif cmd == 'extract' then
      local value, ap, xp = rest:match('^(%d+)%s+(%d+)%s+(%d+)')
      H.extract({ value = tonumber(value) or 0, ap = tonumber(ap) or 0, xp = tonumber(xp) or 0 })
    elseif cmd == 'die' then
      local pc = Session.controller()
      assert(pc, 'PlayerController not ready')
      local p = pc.Pawn
      assert(Runtime.valid(p), 'Player pawn unavailable')
      assert(Session.run, 'no active dungeon run')
      p.bIsDead = true
      Bridge.log('die handled=' .. tostring(H.processDeath(pc, p)))
    elseif cmd == 'lobby' then
      Dungeon.forceLobby(H)
    elseif cmd == 'charselect' then
      Session.switchLevel(Maps.characterSelect .. '?Name=Player?AccountId=1')
    elseif cmd == 'status' then
      Bridge.log(string.format('status phase=%s world=%s class=%s map=%s difficulty=%s floor=%d level=%d',
        tostring(R.phase), tostring(R.world), tostring(R.selectedClass), tostring(R.selectedMap),
        tostring(R.difficulty), tonumber(R.floor) or 0, tonumber(R.level) or 1))
    else
      error('unknown command: ' .. tostring(cmd))
    end
  end)
  if ok then Bridge.log('command ' .. text) else Bridge.log('command failed (' .. text .. '): ' .. tostring(err)) end
end

local function processCommandText(text, source)
  if not text or text == '' then return end
  if text:find('=', 1, true) then
    if not handleStructured(text, source) then handleRuntimeLine(text) end
  else
    handleRuntimeLine(text)
  end
end

local function processCommands()
  processCommandText(Persistence.readRuntimeCommand(), 'runtime command')
  processCommandText(Persistence.readHallCommand(), 'hall command')
end

local function processNativeAction()
  local text = Persistence.readNativeAction()
  if text and text ~= '' then processCommandText(text, 'native-action') end
end

function H.state() return R end
function H.publish() return publish() end
function H.setMap(id, difficulty) return setMap(id, difficulty) end
function H.saveSelection() writeSelection(); return publish() end

H.warehouse = warehouse

function H.enter(mapId, classId, mode, difficulty) return Enter.enter(H, mapId, classId, mode, difficulty) end

function H.extract(result)
  local ok, value = pcall(Dungeon.extract, H, result)
  if not ok then error(value, 0) end
  return value
end

function H.backWithoutSave() return Dungeon.backWithoutSave(H) end

function H.processDeath(pc, p)
  local ok, handled = pcall(Dungeon.processDeath, H, pc, p)
  if not ok then error(handled, 0) end
  return handled
end

function H.tick()
  pollWarehouseDone()
  local pc = Session.controller()
  if not pc then
    setPhase('waiting', '正在切换场景')
    R.world = ''
    LobbyUI.reset()
    MapPicker.leaveLobby()
    processCommands()
    publish()
    return
  end
  local world = Session.worldName(pc)
  R.world = world
  local phase = Session.phaseOf(world)
  -- Native lobby/UMG objects belong to one world instance. Never retain
  -- their addresses across a dungeon trip; allocator address reuse can make
  -- stale wrappers pass IsValid and hit the wrong native object.
  if phase ~= 'lobby' then
    if R.lobbyUiAttached then
      LobbyUI.reset()
      MapPicker.leaveLobby()
      R.lobbyUiAttached = nil
    end
  elseif not R.lobbyUiAttached then
    LobbyUI.reset()
    MapPicker.leaveLobby()
    R.lobbyUiAttached = true
  end
  if phase ~= 'lobby' then classRestored = false end

  if phase == 'login' then
    Session.dismissAccountPopup()
    local loginPhase, message = Session.tickLogin(pc)
    setPhase(loginPhase, message)
    LobbyUI.reset()
    MapPicker.leaveLobby()
    processCommands()
    publish()
    return
  end

  if phase == 'charselect' then
    syncNativeSelection()
    Session.restoreCharacterSelection()
    setPhase('character-select', '请在原版界面选择角色')
    LobbyUI.reset()
    MapPicker.leaveLobby()
    processCommands()
    publish()
    return
  end

  if phase == 'lobby' then
    if Session.repairLobbyAccount(pc) then
      setPhase('waiting', '正在校正大厅账号')
      LobbyUI.reset()
      MapPicker.leaveLobby()
      processCommands()
      publish()
      return
    end
    if Session.run then
      local run = Session.run
      if not R.pendingReturn then
        local identity = Persistence.activeIdentity()
        R.pendingReturn = {
          id = (run.characterId and run.characterId ~= '') and run.characterId or (identity and identity.id or ''),
          ['class'] = run['class'],
          run = '',
        }
      end
      Session.finishRun()
      R.floor = 0
    end
    local returnRequest = R.pendingReturn
    R.pendingReturn = nil
    syncNativeSelection()
    syncNativeMap()
    syncCharacter()
    if not classRestored then
      classRestored = true
      local ClassPve = _G.__SOLO_CLASS_PVE
      if ClassPve and ClassPve.restore then pcall(ClassPve.restore) end
    end
    setPhase('hall', '选择地图后进入地牢')
    LobbyUI.tick(H)
    MapPicker.tick(H)
    publish()
    if returnRequest then
      Persistence.writeReturnInventory({
        session = Session.sessionId(),
        id = returnRequest.id or '',
        ['class'] = returnRequest['class'] or 0,
        run = returnRequest.run or '',
      })
      Bridge.log('return inventory requested id=' .. tostring(returnRequest.id) .. ' run=' .. tostring(returnRequest.run))
      R.warehouseSyncedFor = nil
    end
    if not R.warehousePending then
      local key = warehouseSyncKey()
      local now = os.time()
      if R.warehouseSyncedFor ~= key and (not R.warehouseRetryAt or now >= R.warehouseRetryAt) then
        requestWarehouseList(returnRequest and 'return' or 'hall')
      end
    end
    processNativeAction()
    processCommands()
    publish()
    return
  end

  LobbyUI.reset()
  MapPicker.leaveLobby()
  if Session.run then
    local ok, err = pcall(Dungeon.check, H, pc)
    if not ok then Bridge.log('dungeon tick failed: ' .. tostring(err)) end
  elseif R.phase ~= 'returning' and R.phase ~= 'loading' and R.phase ~= 'death' then
    setPhase('waiting', '等待场景就绪')
  end
  processCommands()
  publish()
end

function H.install()
  loadPreferences()
  writeSelection()
  LobbyUI.install(H)
  MapPicker.install(H)
  publish()
  requestWarehouseList('install')
  Bridge.log('installed local lobby lifecycle')
end

return H
