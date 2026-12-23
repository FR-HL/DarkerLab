-- Generic file-bridge I/O for the solo module.
-- Saves live under DARKERLAB_ROOT/saves/hall; runtime signals live under
-- DARKERLAB_SOLO_RUNTIME. All contract-specific fields are in persistence.lua.
local Runtime = assert(_G.__DARKERLAB_RUNTIME, 'runtime.lua is not initialized')

local function normalizeDir(path)
  path = tostring(path):gsub('\\', '/')
  if path:sub(-1) ~= '/' then path = path .. '/' end
  return path
end

local M = {
  runtimeDir = normalizeDir(os.getenv('DARKERLAB_SOLO_RUNTIME') or (Runtime.root .. '/solomod/runtime/')),
  hallDir = normalizeDir(Runtime.root .. '/saves/hall/'),
}

local function ensureDir(dir)
  local native = dir:gsub('/+$', ''):gsub('/', '\\')
  os.execute('if not exist "' .. native .. '" mkdir "' .. native .. '" >nul 2>nul')
end

ensureDir(M.runtimeDir)
ensureDir(M.hallDir)

function M.log(message)
  print('[SOLO] ' .. tostring(message))
end

function M.readText(path)
  local file = io.open(path, 'rb')
  if not file then return nil end
  local text = file:read('*a')
  file:close()
  return text
end

function M.writeText(path, text)
  local temporary, backup = path .. '.tmp', path .. '.bak'
  local file, err = io.open(temporary, 'wb')
  if not file then return false, err end
  local written, writeError = file:write(text)
  file:close()
  if not written then return false, writeError end
  if M.readText(path) ~= nil then
    os.remove(backup)
    os.rename(path, backup)
  end
  local ok, renameError = os.rename(temporary, path)
  if not ok then
    if M.readText(backup) ~= nil then os.rename(backup, path) end
    return false, renameError
  end
  return true
end

function M.remove(path)
  return os.remove(path)
end

function M.parseFields(text)
  local fields = {}
  if type(text) ~= 'string' then return fields end
  for line in text:gmatch('[^\r\n]+') do
    local key, value = line:match('^([%w_]+)=(.*)$')
    if key then fields[key] = value end
  end
  return fields
end

function M.serializeFields(fields)
  local keys = {}
  for key in pairs(fields) do keys[#keys + 1] = key end
  table.sort(keys)
  local lines = {}
  for _, key in ipairs(keys) do
    lines[#lines + 1] = key .. '=' .. tostring(fields[key]):gsub('[\r\n]', ' ')
  end
  return table.concat(lines, '\n') .. '\n'
end

return M
