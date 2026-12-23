-- Solo bridge contract with the C++ SoloService/data layer.
-- Lua never opens SQLite; persistent state is committed by C++ in one
-- transaction. The key=value files below are transient request/response IPC.
local Runtime = assert(_G.__DARKERLAB_RUNTIME, 'runtime.lua is not initialized')
local Bridge = assert(_G.__SOLO_BRIDGE, 'solo bridge is not initialized')
local Maps = assert(_G.__DARKERLAB_SOLO_MAPS, 'adapt/maps.lua is not initialized')

local P = {}
local function hall(name) return Bridge.hallDir .. name end
local function runtime(name) return Bridge.runtimeDir .. name end

local function readFields(path)
  local text = Bridge.readText(path)
  if not text then return nil end
  return Bridge.parseFields(text), text
end

local function takeText(path)
  local text = Bridge.readText(path)
  if text == nil then return nil end
  Bridge.remove(path)
  return text
end

local function trimmed(text)
  return text and text:match('^%s*(.-)%s*$') or ''
end

-- Login signals: C++ writes saves/hall/native-login.txt (and runtime/login-ready.txt).
function P.readLoginSignal()
  for _, candidate in ipairs({
    { path = hall('native-login.txt'), source = 'hall/native-login.txt' },
    { path = runtime('native-login.txt'), source = 'runtime/native-login.txt' },
  }) do
    local fields = readFields(candidate.path)
    if fields and fields.ready == '1' then
      return { ready = true, session = fields.session, source = candidate.source, path = candidate.path }
    end
  end
  for _, candidate in ipairs({
    { path = runtime('login-ready.txt'), source = 'runtime/login-ready.txt' },
    { path = hall('login-ready.txt'), source = 'hall/login-ready.txt' },
  }) do
    if Bridge.readText(candidate.path) ~= nil then
      return { ready = true, session = nil, source = candidate.source, path = candidate.path }
    end
  end
  return nil
end

function P.readRuntimeCommand()
  local text = takeText(runtime('command.txt'))
  return text and trimmed(text:match('^%s*([^\r\n]*)')) or nil
end

function P.readHallCommand()
  local text = takeText(hall('command.txt'))
  return text and trimmed(text) or nil
end

function P.readNativeAction()
  local text = takeText(hall('native-action.txt'))
  return text and trimmed(text) or nil
end

-- Runtime status published to C++ and the launcher log.
function P.writeState(fields)
  return Bridge.writeText(hall('state.txt'), Bridge.serializeFields(fields))
end

-- Lobby selection bridge read by C++ SoloService (class/map/difficulty only).
function P.readPreferences()
  return readFields(hall('preferences.txt')) or {}
end

function P.writePreferences(fields)
  return Bridge.writeText(hall('preferences.txt'), Bridge.serializeFields(fields))
end

function P.writeRun(fields)
  return Bridge.writeText(hall('run.txt'), Bridge.serializeFields(fields))
end

function P.readRun()
  return readFields(hall('run.txt'))
end

function P.writeDeathRequest(fields)
  return Bridge.writeText(hall('death-request.txt'), Bridge.serializeFields(fields))
end

function P.readDeathDone()
  return readFields(hall('death-done.txt'))
end

function P.writeWarehouseRequest(fields)
  return Bridge.writeText(hall('warehouse-request.txt'), Bridge.serializeFields(fields))
end

function P.readWarehouseDone()
  return readFields(hall('warehouse-done.txt'))
end

function P.removeWarehouseDone()
  return Bridge.remove(hall('warehouse-done.txt'))
end

function P.writeReturnInventory(fields)
  return Bridge.writeText(hall('dungeon-return-inventory.txt'), Bridge.serializeFields(fields))
end

function P.readNativeSelection()
  return readFields(hall('native-selection.txt'))
end

function P.readNativeMap()
  local text = takeText(hall('native-map.txt'))
  if not text then return nil end
  return Bridge.parseFields(text)
end

function P.readActiveCharacter()
  local fields = readFields(Runtime.root .. '/saves/characters/active-character.txt')
  if not fields or not fields.id or fields.id == '' then return nil end
  local gender = tonumber(fields.gender)
  if gender ~= 1 and gender ~= 2 then gender = 1 end
  return {
    id = fields.id,
    class = tonumber(fields.class),
    level = tonumber(fields.level) or 1,
    maxLevel = tonumber(fields.maxLevel) or 100,
    name = fields.name,
    gender = gender,
    experience = tonumber(fields.exp) or 0,
    expBegin = tonumber(fields.expBegin) or 0,
    expLimit = tonumber(fields.expLimit) or 0,
  }
end

function P.activeIdentity()
  local selection = P.readNativeSelection()
  if selection then
    local id = selection.character_id or selection.characterId or selection.id
    local class = tonumber(selection['class'])
    if id and id ~= '' and class then return { id = id, class = class } end
    if class and not id then
      local character = P.readActiveCharacter()
      if character then return { id = character.id, class = class } end
    end
  end
  local character = P.readActiveCharacter()
  if character then return { id = character.id, class = character.class } end
  return nil
end

-- Naming expected by C++ death-request validation (profile-*.txt).
function P.departureEntry(classId, runId)
  return 'profile-' .. Maps.build .. '-c' .. tostring(classId) .. '-' .. tostring(runId) .. '.txt'
end

return P
