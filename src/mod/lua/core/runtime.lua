-- One path/loader owner for every authored Lua module.
local ROOT = assert(os.getenv('DARKERLAB_ROOT'), 'DARKERLAB_ROOT is not set')
local function resolveGameRoot()
  local explicit = os.getenv('DARKERLAB_GAME_PATH')
  assert(explicit and explicit ~= '', 'DARKERLAB_GAME_PATH is required')
  return (explicit:gsub('\\', '/'):gsub('/+$', ''))
end

local M = {
  root = ROOT,
  gameRoot = resolveGameRoot(),
  output = ROOT .. '/src/build/output/native/',
  runtime = ROOT .. '/runtime/',
}
local modName = os.getenv('DARKERLAB_MOD_NAME')
if not modName or modName == '' then modName = 'TrainingCamp' end
M.modName = modName
M.mod = M.gameRoot .. '/DungeonCrawler/Binaries/Win64/ue4ss/Mods/' .. modName .. '/'
local adapt = nil
for _, path in ipairs({M.mod .. 'scripts/adapt/profile.lua', ROOT .. '/src/mod/adapt/profile.lua'}) do
  local ok, value = pcall(dofile, path)
  if ok and type(value) == 'table' and type(value.gameVersion) == 'string'
    and type(value.classNames) == 'table' and type(value.classKeys) == 'table'
    and type(value.bossNames) == 'table' and type(value.paths) == 'table'
    and type(value.defaults) == 'table' and type(value.defaults.classId) == 'number'
    and type(value.defaults.map) == 'string' and type(value.defaults.difficulty) == 'string' then
    adapt = value
    break
  end
end
if adapt then
  M.adapt = adapt
  M.gameVersion = adapt.gameVersion
  _G.__DARKERLAB_ADAPT_PROFILE = adapt
end
_G.__DARKERLAB_RUNTIME = M
_G.__DARKERLAB_GAME_ROOT = M.gameRoot
_G.__DARKERLAB_MOD_DIR = M.mod .. 'scripts/'

local cache = _G.__DARKERLAB_DOMAIN_CACHE or {}
_G.__DARKERLAB_DOMAIN_CACHE = cache
function M.load(name)
  assert(type(name) == 'string' and name ~= '', 'Lua module name is required')
  if not cache[name] then
    cache[name] = dofile(M.mod .. 'scripts/' .. name .. '.lua')
  end
  return cache[name]
end
function M.valid(object)
  local ok, value = pcall(function() return object and object:IsValid() end)
  return ok and value == true
end

function M.field(object, name)
  if object == nil then return nil end
  local ok, value = pcall(function() return object[name] end)
  if ok then return value end
  return nil
end

function M.fullName(object)
  if object == nil then return '' end
  local ok, name = pcall(function() return object:GetFullName() end)
  if ok and type(name) == 'string' then return name end
  return ''
end

function M.address(object)
  if object == nil then return nil end
  local ok, value = pcall(function() return object:GetAddress() end)
  if ok and value ~= nil then return value end
  return nil
end

function M.unwrap(value)
  if value == nil then return nil end
  local ok, raw = pcall(function() return value:get() end)
  if ok and raw ~= nil then return raw end
  return value
end

function M.text(value)
  if value == nil then return '' end
  local ok, result = pcall(function() return value:ToString() end)
  if ok and result ~= nil then return tostring(result) end
  return tostring(value)
end

function M.number(value, fallback)
  if type(value) == 'number' then return value end
  local ok, result = pcall(function() return tonumber(value) end)
  if (not ok or result == nil) and value ~= nil then
    ok, result = pcall(function() return tonumber(value:get()) end)
  end
  if ok and result ~= nil then return result end
  return fallback
end

function M.className(object)
  local ok, name = pcall(function() return object:GetClass():GetFName():ToString() end)
  return ok and type(name) == 'string' and name or ''
end

function M.isA(object, base)
  if not M.valid(object) then return false end
  local ok, yes = pcall(function()
    local class = object:GetClass()
    for _ = 1, 32 do
      if not M.valid(class) then return false end
      if class:GetFName():ToString() == base then return true end
      class = class:GetSuperStruct()
    end
    return false
  end)
  return ok and yes == true
end

return M
