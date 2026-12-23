-- External mod loader shared by TrainingCamp and SoloMode.
-- Mods live under <root>/mods/<dir> (or DARKERLAB_MODS_ROOT) with manifest.json.
-- Mods are declarative data extensions; they reach the host only through ctx.
local existing = rawget(_G, '__DARKERLAB_MODS')
if type(existing) == 'table' and type(existing.install) == 'function' then return existing end

local M = {}
local JSON_NULL = {}

-- JSON codec ---------------------------------------------------------------
local function utf8Encode(cp)
  if cp < 0x80 then return string.char(cp) end
  if cp < 0x800 then return string.char(0xC0 + math.floor(cp / 0x40), 0x80 + cp % 0x40) end
  if cp < 0x10000 then return string.char(0xE0 + math.floor(cp / 0x1000), 0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40) end
  if cp <= 0x10FFFF then return string.char(0xF0 + math.floor(cp / 0x40000), 0x80 + math.floor(cp / 0x1000) % 0x40, 0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40) end
  error('invalid unicode scalar', 0)
end

local function decodeJSON(text)
  if type(text) ~= 'string' then error('json: expected string', 0) end
  text = text:gsub('^\239\187\191', '')
  local pos, len = 1, #text
  local function fail(message) error(('json:%d: %s'):format(pos, message), 0) end
  local function ws()
    while pos <= len and (text:byte(pos) == 32 or text:byte(pos) == 9 or text:byte(pos) == 10 or text:byte(pos) == 13) do pos = pos + 1 end
  end
  local function hex4()
    local hex = text:sub(pos, pos + 3)
    if #hex ~= 4 or not hex:match('^%x%x%x%x$') then fail('invalid unicode escape') end
    pos = pos + 4
    return tonumber(hex, 16)
  end
  local escapes = { ['"'] = '"', ['\\'] = '\\', ['/'] = '/', b = '\b', f = '\f', n = '\n', r = '\r', t = '\t' }
  local function str()
    if text:sub(pos, pos) ~= '"' then fail('expected string') end
    pos = pos + 1
    local parts, start = {}, pos
    while pos <= len do
      local b = text:byte(pos)
      if b == 34 then parts[#parts + 1] = text:sub(start, pos - 1); pos = pos + 1; return table.concat(parts)
      elseif b == 92 then
        parts[#parts + 1] = text:sub(start, pos - 1)
        pos = pos + 1
        local esc = text:sub(pos, pos)
        if escapes[esc] then parts[#parts + 1] = escapes[esc]; pos = pos + 1
        elseif esc == 'u' then
          pos = pos + 1
          local cp = hex4()
          if cp >= 0xD800 and cp <= 0xDBFF then
            if text:sub(pos, pos + 1) ~= '\\u' then fail('unpaired high surrogate') end
            pos = pos + 2
            local low = hex4()
            if low < 0xDC00 or low > 0xDFFF then fail('invalid low surrogate') end
            cp = 0x10000 + (cp - 0xD800) * 0x400 + (low - 0xDC00)
          elseif cp >= 0xDC00 and cp <= 0xDFFF then fail('unpaired low surrogate') end
          parts[#parts + 1] = utf8Encode(cp)
        else fail('invalid escape sequence') end
        start = pos
      elseif b < 0x20 then fail('control character in string')
      else pos = pos + 1 end
    end
    fail('unterminated string')
  end
  local function num()
    local start = pos
    if text:sub(pos, pos) == '-' then pos = pos + 1 end
    local c = text:sub(pos, pos)
    if c == '0' then pos = pos + 1
    elseif c:match('[1-9]') then repeat pos = pos + 1; c = text:sub(pos, pos) until not c:match('%d')
    else fail('invalid number') end
    if text:sub(pos, pos) == '.' then
      pos = pos + 1
      local digits = 0
      while text:sub(pos, pos):match('%d') do pos = pos + 1; digits = digits + 1 end
      if digits == 0 then fail('invalid number fraction') end
    end
    local e = text:sub(pos, pos)
    if e == 'e' or e == 'E' then
      pos = pos + 1
      local sign = text:sub(pos, pos)
      if sign == '+' or sign == '-' then pos = pos + 1 end
      local digits = 0
      while text:sub(pos, pos):match('%d') do pos = pos + 1; digits = digits + 1 end
      if digits == 0 then fail('invalid number exponent') end
    end
    local value = tonumber(text:sub(start, pos - 1))
    if not value then fail('invalid number') end
    return value
  end
  local parseValue
  local function arr(depth)
    pos = pos + 1
    local out = {}
    ws()
    if text:sub(pos, pos) == ']' then pos = pos + 1; return out end
    while true do
      ws()
      out[#out + 1] = parseValue(depth + 1)
      ws()
      local c = text:sub(pos, pos)
      if c == ',' then pos = pos + 1
      elseif c == ']' then pos = pos + 1; return out
      else fail("expected ',' or ']'") end
    end
  end
  local function obj(depth)
    pos = pos + 1
    local out = {}
    ws()
    if text:sub(pos, pos) == '}' then pos = pos + 1; return out end
    while true do
      ws()
      local key = str()
      ws()
      if text:sub(pos, pos) ~= ':' then fail("expected ':'") end
      pos = pos + 1
      ws()
      out[key] = parseValue(depth + 1)
      ws()
      local c = text:sub(pos, pos)
      if c == ',' then pos = pos + 1
      elseif c == '}' then pos = pos + 1; return out
      else fail("expected ',' or '}'") end
    end
  end
  parseValue = function(depth)
    if depth > 64 then fail('nesting too deep') end
    ws()
    local c = text:sub(pos, pos)
    if c == '"' then return str() end
    if c == '{' then return obj(depth) end
    if c == '[' then return arr(depth) end
    if c == '-' or c:match('%d') then return num() end
    if text:sub(pos, pos + 3) == 'true' then pos = pos + 4; return true end
    if text:sub(pos, pos + 4) == 'false' then pos = pos + 5; return false end
    if text:sub(pos, pos + 3) == 'null' then pos = pos + 4; return JSON_NULL end
    fail('unexpected token')
  end
  local value = parseValue(0)
  ws()
  if pos <= len then fail('trailing data') end
  return value
end

local function isArray(value)
  if type(value) ~= 'table' or value == JSON_NULL then return false end
  local count, max = 0, 0
  for key in pairs(value) do
    if type(key) ~= 'number' or key < 1 or key ~= math.floor(key) then return false end
    count, max = count + 1, math.max(max, key)
  end
  return max == count
end

local ESCAPES = { [34] = '\\"', [92] = '\\\\', [8] = '\\b', [12] = '\\f', [10] = '\\n', [13] = '\\r', [9] = '\\t' }

local function encodeJSON(value)
  local function quote(text)
    local out = { '"' }
    for index = 1, #text do
      local byte = text:byte(index)
      out[#out + 1] = ESCAPES[byte] or (byte < 32 or byte == 127) and string.format('\\u%04x', byte) or text:sub(index, index)
    end
    out[#out + 1] = '"'
    return table.concat(out)
  end
  local seen = {}
  local function encode(current, depth)
    if depth > 64 then error('json: nesting too deep', 0) end
    if current == nil or current == JSON_NULL then return 'null' end
    local kind = type(current)
    if kind == 'boolean' then return current and 'true' or 'false' end
    if kind == 'number' then
      if current ~= current or current == math.huge or current == -math.huge then error('json: non-finite number', 0) end
      return tostring(current)
    end
    if kind == 'string' then return quote(current) end
    if kind ~= 'table' then error('json: unsupported value type ' .. kind, 0) end
    if seen[current] then error('json: cyclic table', 0) end
    seen[current] = true
    local parts = {}
    if next(current) == nil then seen[current] = nil; return '{}' end
    if isArray(current) then
      for index = 1, #current do parts[#parts + 1] = encode(current[index], depth + 1) end
      seen[current] = nil
      return '[' .. table.concat(parts, ',') .. ']'
    end
    local keys = {}
    for key in pairs(current) do
      if type(key) ~= 'string' then seen[current] = nil; error('json: object keys must be strings', 0) end
      keys[#keys + 1] = key
    end
    table.sort(keys)
    for _, key in ipairs(keys) do parts[#parts + 1] = quote(key) .. ':' .. encode(current[key], depth + 1) end
    seen[current] = nil
    return '{' .. table.concat(parts, ',') .. '}'
  end
  return encode(value, 0)
end

local function copyJSON(value, seen, depth)
  if value == JSON_NULL then return nil end
  local kind = type(value)
  if kind == 'boolean' or kind == 'string' then return value end
  if kind == 'number' then
    if value ~= value or value == math.huge or value == -math.huge then return nil end
    return value
  end
  if kind ~= 'table' then return nil end
  depth = depth or 0
  if depth > 64 or (seen and seen[value]) then return nil end
  seen = seen or {}
  seen[value] = true
  local out = {}
  if isArray(value) then
    for index = 1, #value do
      local copy = copyJSON(value[index], seen, depth + 1)
      if copy == nil then seen[value] = nil; return nil end
      out[index] = copy
    end
  else
    for key, item in pairs(value) do
      if type(key) ~= 'string' then seen[value] = nil; return nil end
      local copy = copyJSON(item, seen, depth + 1)
      if copy == nil then seen[value] = nil; return nil end
      out[key] = copy
    end
  end
  seen[value] = nil
  return out
end

local function cloneJSON(value)
  local copy = copyJSON(value)
  return copy == nil and value or copy
end

local function normalizeDecoded(value, depth)
  if value == nil or value == JSON_NULL then return nil end
  if type(value) ~= 'table' then return value end
  depth = depth or 0
  if depth > 64 then return nil end
  local out = {}
  if isArray(value) then
    for index = 1, #value do
      local item = normalizeDecoded(value[index], depth + 1)
      if item ~= nil then out[#out + 1] = item end
    end
    return out
  end
  for key, item in pairs(value) do
    if type(key) == 'string' then
      local copy = normalizeDecoded(item, depth + 1)
      if copy ~= nil then out[key] = copy end
    end
  end
  return out
end

-- Host file/path helpers ----------------------------------------------------
local function normalizePath(path)
  local p = tostring(path):gsub('\\', '/'):gsub('/+$', '')
  return p == '' and '/' or p
end

local function joinPath(base, rel)
  base = tostring(base):gsub('/+$', '')
  if rel == nil or rel == '' then return base end
  return base .. '/' .. rel
end

local function safeRelative(rel, allowEmpty)
  if type(rel) ~= 'string' then return nil end
  if rel == '' then return allowEmpty and '' or nil end
  if rel:find('%z', 1, true) then return nil end
  local normalized = rel:gsub('\\', '/')
  if normalized:sub(1, 1) == '/' or normalized:find('^%a:') or normalized:find(':', 1, true) then return nil end
  for segment in normalized:gmatch('[^/]+') do if segment == '..' then return nil end end
  return normalized
end

local function readFile(path, limit)
  local file = io.open(path, 'rb')
  if not file then return nil, 'cannot open file' end
  local data = file:read('*a')
  file:close()
  if type(data) ~= 'string' then return nil, 'cannot read file' end
  if limit and #data > limit then return nil, 'file too large' end
  return data
end

local function shellQuote(value) return "'" .. tostring(value):gsub("'", "'\\''") .. "'" end

local function listSubdirs(path)
  local names, available = {}, false
  local ok = pcall(function()
    local cmd
    if package.config:sub(1, 1) == '\\' then
      if path:find('"', 1, true) then return end
      cmd = 'dir /b /ad "' .. path:gsub('/', '\\') .. '" 2>nul'
    else
      cmd = 'find ' .. shellQuote(path) .. " -mindepth 1 -maxdepth 1 -type d -printf '%f\\n' 2>/dev/null"
    end
    local pipe = io.popen(cmd, 'r')
    if not pipe then return end
    available = true
    for line in pipe:lines() do
      line = line:gsub('\r$', '')
      if line ~= '' and line ~= '.' and line ~= '..' then names[#names + 1] = line end
    end
    pipe:close()
  end)
  if not ok then available, names = false, {} end
  table.sort(names)
  return names, available
end

local function ensureDirectory(dir)
  local normalized = normalizePath(dir)
  if package.config:sub(1, 1) == '\\' then
    local win = normalized:gsub('/', '\\')
    os.execute('if not exist "' .. win .. '" mkdir "' .. win .. '" >nul 2>nul')
  else
    os.execute('mkdir -p ' .. shellQuote(normalized) .. ' >/dev/null 2>&1')
  end
end

local function fileExists(path)
  local file = io.open(path, 'rb')
  if not file then return false end
  file:close()
  return true
end

local function writeTextAtomic(path, text)
  local temporary, backup = path .. '.tmp', path .. '.bak'
  local file, openError = io.open(temporary, 'wb')
  if not file then return nil, openError or 'cannot open temporary file' end
  local written, writeError = file:write(text)
  file:close()
  if not written then os.remove(temporary); return nil, writeError or 'write failed' end
  os.remove(backup)
  if fileExists(path) and not os.rename(path, backup) then os.remove(temporary); return nil, 'cannot replace existing file' end
  if not os.rename(temporary, path) then
    if fileExists(backup) then os.rename(backup, path) end
    os.remove(temporary)
    return nil, 'rename failed'
  end
  os.remove(backup)
  return true
end

-- Loader state --------------------------------------------------------------
local installed, activeMode, modsRoot, runtimeDir, currentGameVersion
local installRuntimeRef, installSchedulerRef
local modsDisabledPath, modDataSnapshotPath, modDataChangesPath, modRegistryPath
local modRecords, moduleList, skippedRecords = {}, {}, {}
local registryData = { items = {}, systems = {}, mods = {} }
local itemOwner, systemOwner, itemAliases, statesById = {}, {}, {}, {}
local modDataCache, modDataPending, modDataRevision, modDataDirReady = {}, {}, 0, false
local disabledIds, disabledRaw = {}, nil
local logSink = print
local hostActions = {}
local ALLOWED_ACTION_NAMES = { 'grantItem', 'itemCount', 'takeItem', 'warehouseStore', 'warehouseTake' }

local function emit(message)
  if not pcall(logSink, '[MODS] ' .. tostring(message)) then pcall(print, '[MODS] ' .. tostring(message)) end
end

local function sortedIds(map)
  local ids = {}
  for key in pairs(map) do ids[#ids + 1] = key end
  table.sort(ids)
  return ids
end

local function copyMap(source)
  local out = {}
  for key, value in pairs(source) do out[key] = value end
  return out
end

-- Disabled list (runtime/mods-disabled.json, shared with launcher) ----------
local function validDisabledId(id)
  return type(id) == 'string' and #id > 0 and #id <= 64 and not id:find('[%z/\\]')
end

local function parseDisabledList(text)
  if type(text) ~= 'string' or #text > 65536 then return nil, 'file too large' end
  local ok, decoded = pcall(decodeJSON, text)
  if not ok or type(decoded) ~= 'table' or decoded == JSON_NULL then return nil, ok and 'not an object' or tostring(decoded) end
  if decoded.schema ~= 1 then return nil, 'schema must be 1' end
  local list = decoded.disabled
  if list == nil or list == JSON_NULL then return {} end
  if type(list) ~= 'table' or not isArray(list) then return nil, 'disabled must be an array' end
  local map = {}
  for _, id in ipairs(list) do if validDisabledId(id) then map[id] = true end end
  return map
end

local function refreshDisabledIds()
  local map, raw = {}, nil
  if modsDisabledPath then
    local file = io.open(modsDisabledPath, 'rb')
    if file then
      raw = file:read('*a')
      file:close()
      local parsed, err = parseDisabledList(raw)
      if parsed then map = parsed
      elseif raw ~= disabledRaw then emit('ignored invalid mods-disabled list: ' .. tostring(err)) end
    end
  end
  disabledRaw, disabledIds = raw, map
end

local function isModDisabled(id) return disabledIds[id] == true end

-- mod_data bridge (Lua cache -> runtime/mod-data-changes.json -> C++ SQLite) --
local function isValidDataKey(key)
  if type(key) ~= 'string' or key == '' or #key > 256 or key:match('^%s*$') then return false end
  for index = 1, #key do
    local byte = key:byte(index)
    if byte < 32 or byte == 127 then return false end
  end
  return true
end

local function ensureDataDirectory()
  if modDataDirReady or not runtimeDir then return end
  modDataDirReady = true
  ensureDirectory(runtimeDir)
end

local function writeModDataChanges()
  if not modDataChangesPath then return nil, 'runtime path unavailable' end
  ensureDataDirectory()
  local changes = {}
  for _, namespace in ipairs(sortedIds(modDataPending)) do
    local pending = modDataPending[namespace]
    for _, key in ipairs(sortedIds(pending)) do
      local entry = pending[key]
      local row = { namespace = namespace, key = key, op = entry.op }
      if entry.op == 'set' then row.value = cloneJSON(entry.value) end
      changes[#changes + 1] = row
    end
  end
  local ok, text = pcall(encodeJSON, { schema = 1, revision = modDataRevision, changes = changes })
  if not ok then return nil, tostring(text) end
  return writeTextAtomic(modDataChangesPath, text)
end

local function dataGet(namespace, key, fallback)
  if not isValidDataKey(key) then return nil, 'invalid data key' end
  local bucket = modDataCache[namespace]
  if type(bucket) == 'table' and bucket[key] ~= nil then return cloneJSON(bucket[key]) end
  return fallback
end

local function queueDataChange(namespace, key, change, logFn)
  local previousRevision = modDataRevision
  local pending = modDataPending[namespace]
  local previous = pending and pending[key] or nil
  if not pending then pending = {}; modDataPending[namespace] = pending end
  pending[key] = change
  modDataRevision = previousRevision + 1
  local written, writeErr = writeModDataChanges()
  if written then return true end
  if previous then pending[key] = previous else
    pending[key] = nil
    if next(pending) == nil then modDataPending[namespace] = nil end
  end
  modDataRevision = previousRevision
  logFn('mod data write failed: ' .. tostring(writeErr))
  return nil, tostring(writeErr)
end

local function dataSet(namespace, key, value, logFn)
  if not isValidDataKey(key) then logFn('rejected data set: invalid key'); return nil, 'invalid data key' end
  if value == nil or value == JSON_NULL then logFn('rejected data set for ' .. key .. ': value is required'); return nil, 'data value is required' end
  local ok, err = pcall(encodeJSON, value)
  if not ok then logFn('rejected data set for ' .. key .. ': ' .. tostring(err)); return nil, 'invalid data value' end
  local written, writeErr = queueDataChange(namespace, key, { op = 'set', value = cloneJSON(value) }, logFn)
  if not written then return nil, writeErr end
  local bucket = modDataCache[namespace]
  if not bucket then bucket = {}; modDataCache[namespace] = bucket end
  bucket[key] = cloneJSON(value)
  return true
end

local function dataRemove(namespace, key, logFn)
  if not isValidDataKey(key) then logFn('rejected data remove: invalid key'); return nil, 'invalid data key' end
  local written, writeErr = queueDataChange(namespace, key, { op = 'remove' }, logFn)
  if not written then return nil, writeErr end
  local bucket = modDataCache[namespace]
  if bucket then bucket[key] = nil end
  return true
end

local function dataKeys(namespace)
  local bucket = modDataCache[namespace]
  return type(bucket) == 'table' and sortedIds(bucket) or {}
end

local function loadModDataSnapshot()
  modDataCache, modDataRevision = {}, 0
  if not modDataSnapshotPath then return end
  local text = readFile(modDataSnapshotPath, 16777216)
  if not text then return end
  local ok, decoded = pcall(decodeJSON, text)
  if not ok or type(decoded) ~= 'table' or decoded == JSON_NULL then
    emit('ignored invalid mod-data snapshot: ' .. tostring(ok and 'not an object' or decoded))
    return
  end
  if type(decoded.revision) == 'number' and decoded.revision >= 0 and decoded.revision == math.floor(decoded.revision) then
    modDataRevision = decoded.revision
  end
  local data = decoded.data
  if type(data) ~= 'table' or data == JSON_NULL then return end
  for namespace, entries in pairs(data) do
    if type(namespace) == 'string' and type(entries) == 'table' and entries ~= JSON_NULL then
      local bucket = {}
      for key, value in pairs(entries) do
        if isValidDataKey(key) then
          local normalized = normalizeDecoded(value)
          if normalized ~= nil then bucket[key] = normalized end
        end
      end
      modDataCache[namespace] = bucket
    end
  end
end

-- Registry / aliases / snapshot ---------------------------------------------
local function resolveItemAlias(itemId)
  if type(itemId) ~= 'string' then return nil end
  local def, owner = registryData.items[itemId], itemOwner[itemId]
  if type(def) ~= 'table' or type(owner) ~= 'string' then return nil end
  local baseItemId = type(def.baseItemId) == 'string' and def.baseItemId ~= '' and def.baseItemId or nil
  local gameItemId = type(def.gameItemId) == 'string' and def.gameItemId ~= '' and def.gameItemId or nil
  if not baseItemId and not gameItemId then return nil end
  return { itemId = itemId, modId = owner, baseItemId = baseItemId, gameItemId = gameItemId }
end

local function rebuildItemAliases()
  local aliases = {}
  for itemId, owner in pairs(itemOwner) do
    local alias = resolveItemAlias(itemId)
    if alias then
      aliases[owner] = aliases[owner] or {}
      aliases[owner][itemId] = { baseItemId = alias.baseItemId, gameItemId = alias.gameItemId }
    end
  end
  itemAliases = aliases
  _G.__DARKERLAB_MOD_ITEM_ALIASES = aliases
end

local function removeRegistrations(id, state)
  for _, itemId in ipairs(state.items) do
    if itemOwner[itemId] == id then registryData.items[itemId], itemOwner[itemId] = nil, nil end
  end
  for _, name in ipairs(state.systems) do
    if systemOwner[name] == id then registryData.systems[name], systemOwner[name] = nil, nil end
  end
  registryData.mods[id] = nil
  rebuildItemAliases()
end

local ASSET_PATH_FIELDS = { 'icon', 'iconPath', 'runtimeIcon', 'image', 'texture', 'model', 'audio', 'sound' }

local function modAssetsDir(modId)
  local info = registryData.mods[modId]
  return type(info) == 'table' and type(info.assetsDir) == 'string' and info.assetsDir or nil
end

local function attachResolvedAssets(def, out, owner)
  local assetsDir = modAssetsDir(owner)
  if not assetsDir then return end
  local resolved = {}
  for _, name in ipairs(ASSET_PATH_FIELDS) do
    local relative = def[name]
    if type(relative) == 'string' and relative ~= '' then
      local normalized = safeRelative(relative, false)
      if normalized then resolved[name] = joinPath(assetsDir, normalized) end
    end
  end
  if next(resolved) ~= nil then out.resolvedAssets = resolved end
end

local function writeRegistrySnapshot()
  if not modRegistryPath then return nil, 'runtime path unavailable' end
  ensureDataDirectory()
  local mods = {}
  for id, record in pairs(modRecords) do
    local manifest = type(record.manifest) == 'table' and record.manifest or {}
    local entry = {
      id = id, name = record.name or id, version = record.version or '',
      state = record.state or '', enabled = manifest.enabled ~= false and not isModDisabled(id),
      manifestEnabled = manifest.enabled ~= false, runtimeDisabled = isModDisabled(id),
      root = record.dir, assetsDir = record.assetsDir,
      stagedAssetsDir = runtimeDir and joinPath(runtimeDir, 'mod-assets/' .. id) or nil,
      entry = record.entry, schema = manifest.schema or 1, apiVersion = manifest.apiVersion or 1,
      dependencies = manifest.dependencies or {}, gameVersion = manifest.gameVersion or '*',
    }
    if type(manifest.description) == 'string' then entry.description = manifest.description end
    if type(manifest.author) == 'string' then entry.author = manifest.author end
    if type(manifest.dataVersion) == 'number' and manifest.dataVersion > 1 then entry.dataVersion = manifest.dataVersion end
    if type(record.error) == 'string' then entry.error = record.error end
    local itemIds, systemNames = {}, {}
    for itemId, owner in pairs(itemOwner) do if owner == id then itemIds[#itemIds + 1] = itemId end end
    for name, owner in pairs(systemOwner) do if owner == id then systemNames[#systemNames + 1] = name end end
    table.sort(itemIds); table.sort(systemNames)
    entry.items, entry.systems = itemIds, systemNames
    mods[id] = entry
  end
  local items, systems = {}, {}
  for itemId, def in pairs(registryData.items) do
    local owner = itemOwner[itemId] or ''
    local encoded = type(def) == 'table' and copyJSON(def) or {}
    if type(encoded) ~= 'table' then encoded = {} end
    encoded.id, encoded.mod = itemId, owner
    attachResolvedAssets(def, encoded, owner)
    items[itemId] = encoded
  end
  for name, def in pairs(registryData.systems) do
    local owner = systemOwner[name] or ''
    local encoded = type(def) == 'table' and copyJSON(def) or {}
    if type(encoded) ~= 'table' then encoded = {} end
    encoded.name, encoded.mod = name, owner
    attachResolvedAssets(def, encoded, owner)
    systems[name] = encoded
  end
  local ok, text = pcall(encodeJSON, { schema = 1, apiVersion = 1, mode = activeMode, mods = mods, items = items, systems = systems })
  if not ok then emit('registry snapshot encode failed: ' .. tostring(text)); return nil, tostring(text) end
  local written, err = writeTextAtomic(modRegistryPath, text)
  if not written then emit('registry snapshot write failed: ' .. tostring(err)); return nil, tostring(err) end
  return true
end

-- Manifest validation -------------------------------------------------------
local function validateManifest(raw)
  if type(raw) ~= 'table' or raw == JSON_NULL then return nil, 'manifest must be an object' end
  if raw.schema ~= 1 then return nil, 'schema must be 1' end
  if type(raw.id) ~= 'string' or #raw.id < 2 or #raw.id > 48 or not raw.id:match('^[a-z0-9][a-z0-9%._%-]*$') then return nil, 'invalid id' end
  if type(raw.name) ~= 'string' or raw.name == '' then return nil, 'name must be a non-empty string' end
  if type(raw.version) ~= 'string' or raw.version == '' then return nil, 'version must be a non-empty string' end
  if raw.apiVersion ~= 1 then return nil, 'apiVersion must be 1' end
  local entry = safeRelative(raw.entry, false)
  if not entry then return nil, 'invalid entry path' end
  local enabled = true
  if raw.enabled ~= nil then
    if type(raw.enabled) ~= 'boolean' then return nil, 'enabled must be a boolean' end
    enabled = raw.enabled
  end
  local gameVersion = '*'
  if raw.gameVersion ~= nil then
    if type(raw.gameVersion) == 'string' then
      if raw.gameVersion == '' then return nil, 'gameVersion must not be empty' end
      gameVersion = raw.gameVersion
    elseif isArray(raw.gameVersion) then
      if #raw.gameVersion == 0 then return nil, 'gameVersion list must not be empty' end
      for _, value in ipairs(raw.gameVersion) do
        if type(value) ~= 'string' or value == '' then return nil, 'gameVersion entries must be non-empty strings' end
      end
      gameVersion = raw.gameVersion
    else return nil, 'gameVersion must be a string or array' end
  end
  local dependencies = {}
  if raw.dependencies ~= nil then
    if not isArray(raw.dependencies) then return nil, 'dependencies must be an array' end
    for _, dep in ipairs(raw.dependencies) do
      if type(dep) ~= 'string' or dep == '' then return nil, 'dependencies entries must be non-empty strings' end
      dependencies[#dependencies + 1] = dep
    end
  end
  local assets = 'assets'
  if raw.assets ~= nil then
    if type(raw.assets) ~= 'string' then return nil, 'assets must be a string' end
    local normalized = safeRelative(raw.assets, false)
    if not normalized then return nil, 'invalid assets path' end
    assets = normalized
  end
  if raw.description ~= nil and type(raw.description) ~= 'string' then return nil, 'description must be a string' end
  if raw.author ~= nil and type(raw.author) ~= 'string' then return nil, 'author must be a string' end
  local dataVersion = 1
  if raw.dataVersion ~= nil then
    if type(raw.dataVersion) ~= 'number' or raw.dataVersion < 1 or raw.dataVersion ~= math.floor(raw.dataVersion) then
      return nil, 'dataVersion must be a positive integer'
    end
    dataVersion = raw.dataVersion
  end
  return {
    schema = 1, id = raw.id, name = raw.name, version = raw.version, apiVersion = 1,
    entry = entry, enabled = enabled, gameVersion = gameVersion, dependencies = dependencies,
    assets = assets, description = raw.description, author = raw.author, dataVersion = dataVersion,
  }
end

local function gameVersionMatches(constraint, current)
  if constraint == nil or constraint == '*' or current == nil or current == '' then return true end
  if type(constraint) == 'string' then return constraint == '*' or constraint == current end
  for _, value in ipairs(constraint) do if value == '*' or value == current then return true end end
  return false
end

local function makeSandboxEnv(logFn, modId)
  local env = {}
  local function copyLib(lib)
    local out = {}
    for key, value in pairs(lib) do out[key] = value end
    return out
  end
  for key, value in pairs({
    assert = assert, error = error, ipairs = ipairs, pairs = pairs, next = next, pcall = pcall, xpcall = xpcall,
    select = select, tonumber = tonumber, tostring = tostring, type = type, rawequal = rawequal,
    rawget = rawget, rawlen = rawlen, rawset = rawset, setmetatable = setmetatable, _VERSION = _VERSION,
  }) do env[key] = value end
  env.getmetatable = function(value)
    local kind = type(value)
    if kind ~= 'table' and kind ~= 'function' and kind ~= 'userdata' then return nil end
    return getmetatable(value)
  end
  env.string, env.table, env.math = copyLib(string), copyLib(table), copyLib(math)
  if utf8 then env.utf8 = copyLib(utf8) end
  if coroutine then env.coroutine = copyLib(coroutine) end
  env.print = function(...)
    local parts = {}
    for i = 1, select('#', ...) do parts[i] = tostring(select(i, ...)) end
    logFn('[' .. modId .. '] ' .. table.concat(parts, '\t'))
  end
  env._G, env._ENV = env, env
  return env
end

local function integerInRange(value, minimum, maximum)
  return type(value) == 'number' and value == value and value ~= math.huge and value ~= -math.huge
    and value == math.floor(value) and value >= minimum and value <= maximum
end

local function nonEmptyString(value, limit)
  return type(value) == 'string' and value ~= '' and #value <= limit
end

local ACTION_SPECS = {}
local function quantityArgs(maximum)
  local function spec(...)
    if select('#', ...) > 2 then return nil, 'too many arguments' end
    local itemId, quantity = ...
    if not nonEmptyString(itemId, 256) then return nil, 'itemId must be a non-empty string' end
    if quantity == nil then quantity = 1 end
    if not integerInRange(quantity, 1, maximum) then
      return nil, 'quantity must be an integer between 1 and ' .. maximum
    end
    return { itemId, quantity }
  end
  return spec
end
ACTION_SPECS.grantItem = quantityArgs(999)
ACTION_SPECS.takeItem = ACTION_SPECS.grantItem
ACTION_SPECS.warehouseStore = quantityArgs(999999)
ACTION_SPECS.warehouseTake = ACTION_SPECS.warehouseStore
ACTION_SPECS.itemCount = function(...)
  if select('#', ...) > 1 then return nil, 'too many arguments' end
  local itemId = ...
  if not nonEmptyString(itemId, 256) then return nil, 'itemId must be a non-empty string' end
  return { itemId }
end

local function invokeHostAction(logFn, actionName, ...)
  local spec = ACTION_SPECS[actionName]
  if not spec then return nil, 'unknown action: ' .. tostring(actionName) end
  local args, argErr = spec(...)
  if not args then
    local message = tostring(argErr)
    logFn('rejected game action ' .. actionName .. ': ' .. message)
    return nil, message
  end
  local action = hostActions[actionName]
  if type(action) ~= 'function' then
    logFn('action unavailable: ' .. actionName)
    return nil, 'action unavailable: ' .. actionName
  end
  local results = table.pack(pcall(action, table.unpack(args, 1, #args)))
  local first, second = results[2], results[3]
  if not results[1] then
    local message = tostring(first)
    logFn('action ' .. actionName .. ' failed: ' .. message)
    return nil, message
  end
  if first == nil then
    if second == nil then return true, nil end
    local message = tostring(second)
    logFn('action ' .. actionName .. ' failed: ' .. message)
    return nil, message
  end
  if first == false then
    local message = second ~= nil and tostring(second) or 'action failed'
    logFn('action ' .. actionName .. ' failed: ' .. message)
    return nil, message
  end
  if first == true then return true, second == nil and true or second end
  return true, first
end

-- Mod instance loading ------------------------------------------------------
local function newRecord(manifest, dirPath, dirName, stateName, errorText)
  return {
    id = manifest.id, name = manifest.name, version = manifest.version,
    dir = dirPath, dirName = dirName, state = stateName, error = errorText,
    entry = manifest.entry, assetsDir = joinPath(dirPath, manifest.assets), manifest = manifest,
  }
end

local function readDirManifest(dirPath)
  local text, err = readFile(joinPath(dirPath, 'manifest.json'), 1048576)
  if not text then return nil, nil, 'invalid manifest (' .. tostring(err) .. ')' end
  local ok, decoded = pcall(decodeJSON, text)
  if not ok then return nil, text, 'invalid manifest (' .. tostring(decoded) .. ')' end
  local manifest, validateErr = validateManifest(decoded)
  if not manifest then return nil, text, 'invalid manifest (' .. tostring(validateErr) .. ')' end
  return manifest, text, nil
end

local function loadOne(candidate)
  local manifest, modDir = candidate.manifest, candidate.dir
  local id, record = manifest.id, modRecords[manifest.id]
  record.state = 'failed'
  local entryPath = joinPath(modDir, manifest.entry)
  if not fileExists(entryPath) then
    record.error = 'entry file not found: ' .. manifest.entry
    emit('skip ' .. id .. ': ' .. record.error)
    return false
  end
  local assetsDir = joinPath(modDir, manifest.assets)
  local modPublic = {
    id = id, name = manifest.name, version = manifest.version, root = modDir,
    assetsDir = assetsDir, entry = manifest.entry, dataVersion = manifest.dataVersion or 1,
  }
  local state = { modId = id, active = false, items = {}, systems = {}, unloaders = {}, events = {} }
  local function modLog(message) emit('[' .. id .. '] ' .. tostring(message)) end
  local function rejectAsset(rel) modLog('rejected asset path: ' .. tostring(rel)); return nil, 'asset path escapes assets directory' end
  local game = {}
  for _, name in ipairs(ALLOWED_ACTION_NAMES) do
    game[name] = function(...) return invokeHostAction(modLog, name, ...) end
  end
  local ctx = {
    log = function(message) modLog(message) end,
    mod = modPublic,
    mode = function(requested)
      if requested == nil then return activeMode end
      return activeMode == requested
    end,
    onTick = function(fn)
      if type(fn) ~= 'function' then return nil, 'onTick expects a function' end
      local scheduler = candidate.scheduler
      if type(scheduler) ~= 'table' or type(scheduler.onTick) ~= 'function' then
        modLog('tick unavailable: scheduler missing')
        return nil, 'scheduler unavailable'
      end
      local ok, result = pcall(scheduler.onTick, function()
        if not state.active then return end
        local callOk, err = pcall(fn)
        if not callOk then modLog('tick failed: ' .. tostring(err)) end
      end)
      if not ok then modLog('tick registration failed: ' .. tostring(result)); return nil, tostring(result) end
      return result
    end,
    assets = function(rel)
      if type(rel) ~= 'string' then return rejectAsset(rel) end
      local normalized = safeRelative(rel, true)
      if not normalized then return rejectAsset(rel) end
      return normalized == '' and assetsDir or joinPath(assetsDir, normalized)
    end,
    onUnload = function(fn)
      if type(fn) ~= 'function' then return nil, 'onUnload expects a function' end
      state.unloaders[#state.unloaders + 1] = fn
      return true
    end,
    onEvent = function(eventName, fn)
      if type(eventName) ~= 'string' or eventName == '' then return nil, 'onEvent expects a non-empty event name' end
      if type(fn) ~= 'function' then return nil, 'onEvent expects a function' end
      state.events[eventName] = state.events[eventName] or {}
      local handlers = state.events[eventName]
      handlers[#handlers + 1] = fn
      return true
    end,
    game = game,
    data = {
      get = function(key, fallback) return dataGet(id, key, fallback) end,
      set = function(key, value) return dataSet(id, key, value, modLog) end,
      remove = function(key) return dataRemove(id, key, modLog) end,
      keys = function() return dataKeys(id) end,
    },
    registerItem = function(def)
      if type(def) ~= 'table' then modLog('rejected item: definition must be a table'); return nil, 'item definition must be a table' end
      if type(def.id) ~= 'string' or def.id == '' then modLog('rejected item: missing id'); return nil, 'item id is required' end
      if type(def.name) ~= 'string' or def.name == '' then modLog('rejected item ' .. def.id .. ': missing name'); return nil, 'item name is required' end
      if def.baseItemId ~= nil and (type(def.baseItemId) ~= 'string' or def.baseItemId == '') then
        modLog('rejected item ' .. def.id .. ': baseItemId must be a non-empty string')
        return nil, 'item baseItemId must be a non-empty string'
      end
      if def.gameItemId ~= nil and (type(def.gameItemId) ~= 'string' or def.gameItemId == '') then
        modLog('rejected item ' .. def.id .. ': gameItemId must be a non-empty string')
        return nil, 'item gameItemId must be a non-empty string'
      end
      if registryData.items[def.id] ~= nil then
        emit('[' .. id .. '] rejected item ' .. def.id .. ': duplicate id')
        return nil, 'duplicate item id: ' .. def.id
      end
      registryData.items[def.id], itemOwner[def.id] = def, id
      state.items[#state.items + 1] = def.id
      rebuildItemAliases()
      return def
    end,
    registerSystem = function(name, def)
      if type(name) ~= 'string' or name == '' then modLog('rejected system: missing name'); return nil, 'system name is required' end
      if type(def) ~= 'table' then modLog('rejected system ' .. name .. ': definition must be a table'); return nil, 'system definition must be a table' end
      if registryData.systems[name] ~= nil then
        emit('[' .. id .. '] rejected system ' .. name .. ': duplicate name')
        return nil, 'duplicate system name: ' .. name
      end
      registryData.systems[name], systemOwner[name] = def, id
      state.systems[#state.systems + 1] = name
      return def
    end,
  }
  local function rollback()
    state.active = false
    state.events = {}
    removeRegistrations(id, state)
  end
  local function fail(message)
    record.error = message
    rollback()
    emit('skip ' .. id .. ': ' .. message)
    return false
  end
  local loadOk, chunk, loadErr = pcall(loadfile, entryPath, 't', makeSandboxEnv(modLog, id))
  if not loadOk or type(chunk) ~= 'function' then
    record.error = 'entry load failed: ' .. tostring(loadErr or chunk)
    emit('skip ' .. id .. ': ' .. record.error)
    return false
  end
  registryData.mods[id] = { id = id, name = manifest.name, version = manifest.version, root = modDir, assetsDir = assetsDir, entry = manifest.entry }
  local runOk, module = pcall(chunk)
  if not runOk then return fail('entry error: ' .. tostring(module)) end
  if type(module) ~= 'table' then return fail('entry must return a table') end
  local targetVersion = manifest.dataVersion or 1
  local versionKey = '__dataVersion'
  local storedVersion = tonumber(dataGet(id, versionKey, nil))
  if storedVersion == nil then
    local hasData = false
    for _, key in ipairs(dataKeys(id)) do if key ~= versionKey then hasData = true; break end end
    storedVersion = hasData and 1 or targetVersion
  end
  if storedVersion ~= targetVersion then
    if type(module.migrate) ~= 'function' then
      return fail('data migration required from ' .. tostring(storedVersion) .. ' to ' .. tostring(targetVersion) .. ' but module.migrate is missing')
    end
    local migrateOk, migrateResult, migrateError = pcall(module.migrate, ctx, storedVersion, targetVersion)
    if not migrateOk then return fail('data migration failed: ' .. tostring(migrateResult)) end
    if migrateResult == false then return fail('data migration failed: ' .. tostring(migrateError or 'migrate returned false')) end
    local versionOk, versionErr = dataSet(id, versionKey, targetVersion, modLog)
    if not versionOk then return fail('data migration version save failed: ' .. tostring(versionErr)) end
    modLog('data migrated ' .. tostring(storedVersion) .. ' -> ' .. tostring(targetVersion))
  elseif targetVersion > 1 and dataGet(id, versionKey, nil) == nil then
    local versionOk, versionErr = dataSet(id, versionKey, targetVersion, modLog)
    if not versionOk then return fail('data version save failed: ' .. tostring(versionErr)) end
  end
  if module.init ~= nil then
    if type(module.init) ~= 'function' then return fail('init must be a function') end
    local initOk, initErr = pcall(module.init, ctx)
    if not initOk then return fail('init failed: ' .. tostring(initErr)) end
  end
  state.active = true
  statesById[id] = state
  record.state, record.error = 'loaded', nil
  moduleList[#moduleList + 1] = {
    id = id, name = manifest.name, version = manifest.version, root = modDir, assetsDir = assetsDir,
    entry = manifest.entry, manifest = manifest, module = module,
  }
  return true
end

local function unloadState(targetId)
  local state = statesById[targetId]
  if not state then return false end
  state.active = false
  state.events = {}
  for index = #state.unloaders, 1, -1 do
    local ok, err = pcall(state.unloaders[index])
    if not ok then emit('[' .. targetId .. '] unload failed: ' .. tostring(err)) end
  end
  removeRegistrations(targetId, state)
  statesById[targetId] = nil
  for index = #moduleList, 1, -1 do
    if moduleList[index].id == targetId then table.remove(moduleList, index) end
  end
  return true
end

local function loadCandidate(manifest, dirPath, scheduler, runtime)
  local id, record = manifest.id, modRecords[manifest.id]
  if statesById[id] then unloadState(id) end
  for _, dep in ipairs(manifest.dependencies or {}) do
    if dep == id then
      record.state, record.error = 'failed', 'self dependency'
      emit('skip ' .. id .. ': self dependency')
      return false
    end
    if not statesById[dep] then
      record.state, record.error = 'failed', 'missing dependency: ' .. dep
      emit('skip ' .. id .. ': missing dependency ' .. dep)
      return false
    end
  end
  local okLoad, loaded = pcall(loadOne, { manifest = manifest, dir = dirPath, scheduler = scheduler, runtime = runtime })
  if not okLoad then
    record.state, record.error = 'failed', tostring(loaded)
    emit('skip ' .. id .. ': loader error ' .. tostring(loaded))
    return false
  end
  return loaded == true
end

-- Public API ----------------------------------------------------------------
function M.install(opts)
  if installed then return M end
  opts = type(opts) == 'table' and opts or {}
  installed = true
  activeMode = opts.mode
  installRuntimeRef, installSchedulerRef = opts.runtime, opts.scheduler
  logSink = type(opts.log) == 'function' and opts.log or print
  hostActions = {}
  if type(opts.actions) == 'table' then
    for _, name in ipairs(ALLOWED_ACTION_NAMES) do
      if type(opts.actions[name]) == 'function' then hostActions[name] = opts.actions[name] end
    end
  end
  local okInstall, err = pcall(function()
    local runtime = opts.runtime
    local baseRoot = opts.root or (type(runtime) == 'table' and runtime.root) or os.getenv('DARKERLAB_ROOT') or '.'
    runtimeDir = joinPath(normalizePath(baseRoot), 'runtime')
    modDataSnapshotPath = joinPath(runtimeDir, 'mod-data-snapshot.json')
    modDataChangesPath = joinPath(runtimeDir, 'mod-data-changes.json')
    modRegistryPath = joinPath(runtimeDir, 'mod-registry.json')
    modsDisabledPath = joinPath(runtimeDir, 'mods-disabled.json')
    currentGameVersion = opts.gameVersion
    if currentGameVersion == nil and type(runtime) == 'table' then currentGameVersion = runtime.gameVersion end
    if currentGameVersion == nil then
      local envVersion = os.getenv('DARKERLAB_GAME_VERSION')
      if envVersion and envVersion ~= '' then currentGameVersion = envVersion end
    end
    modRecords, moduleList, skippedRecords = {}, {}, {}
    modDataCache, modDataPending, modDataRevision, modDataDirReady = {}, {}, 0, false
    itemAliases = {}
    refreshDisabledIds()
    ensureDirectory(runtimeDir)
    loadModDataSnapshot()
    local envRoot = os.getenv('DARKERLAB_MODS_ROOT')
    modsRoot = joinPath(normalizePath((type(envRoot) == 'string' and envRoot ~= '') and envRoot or joinPath(baseRoot, 'mods')), '')
    local dirNames, listingOk = listSubdirs(modsRoot)
    if not listingOk then emit('mods directory listing unavailable; mod scan skipped') end
    local seenIds, candidates, candidateById = {}, {}, {}
    for _, dirName in ipairs(dirNames) do
      if dirName ~= '.' and dirName ~= '..' and not dirName:find('[/\\]') then
        local dirPath = joinPath(modsRoot, dirName)
        local manifest, _, manifestErr = readDirManifest(dirPath)
        if not manifest then
          emit('skip ' .. dirName .. ': ' .. manifestErr)
          skippedRecords[#skippedRecords + 1] = { dir = dirName, reason = manifestErr }
        elseif seenIds[manifest.id] then
          emit('skip ' .. dirName .. ': duplicate id ' .. manifest.id)
          skippedRecords[#skippedRecords + 1] = { id = manifest.id, dir = dirName, reason = 'duplicate id' }
        else
          seenIds[manifest.id] = true
          local id = manifest.id
          if not manifest.enabled or isModDisabled(id) then
            modRecords[id] = newRecord(manifest, dirPath, dirName, 'disabled', 'disabled')
            emit('skip ' .. id .. ': disabled')
          elseif not gameVersionMatches(manifest.gameVersion, currentGameVersion) then
            modRecords[id] = newRecord(manifest, dirPath, dirName, 'failed', 'game version mismatch')
            emit('skip ' .. id .. ': game version mismatch (host ' .. tostring(currentGameVersion) .. ')')
          else
            local candidate = { manifest = manifest, dir = dirPath, scheduler = opts.scheduler, runtime = runtime }
            candidates[#candidates + 1] = candidate
            candidateById[id] = candidate
            modRecords[id] = newRecord(manifest, dirPath, dirName, 'pending', nil)
          end
        end
      end
    end
    local loading = {}
    local function loadWithDependencies(id)
      if loading[id] == 'loaded' then return true end
      if loading[id] == 'failed' then return false end
      local record, candidate = modRecords[id], candidateById[id]
      if loading[id] == 'visiting' then
        record.state, record.error = 'failed', 'dependency cycle'
        emit('skip ' .. id .. ': dependency cycle')
        loading[id] = 'failed'
        return false
      end
      loading[id] = 'visiting'
      for _, dep in ipairs(candidate.manifest.dependencies) do
        local reason
        if dep == id then reason = 'self dependency'
        elseif not candidateById[dep] then reason = 'missing dependency: ' .. dep
        elseif not loadWithDependencies(dep) then reason = 'missing dependency: ' .. dep end
        if reason then
          record.state, record.error = 'failed', reason
          emit('skip ' .. id .. ': ' .. reason)
          loading[id] = 'failed'
          return false
        end
      end
      local okLoad, loaded = pcall(loadOne, candidate)
      if not okLoad then
        record.state, record.error = 'failed', tostring(loaded)
        emit('skip ' .. id .. ': loader error ' .. tostring(loaded))
        loading[id] = 'failed'
        return false
      end
      loading[id] = loaded and 'loaded' or 'failed'
      return loaded == true
    end
    for _, candidate in ipairs(candidates) do loadWithDependencies(candidate.manifest.id) end
  end)
  if not okInstall then emit('install aborted: ' .. tostring(err)) end
  if runtimeDir then
    local okRegistry, registryErr = pcall(writeRegistrySnapshot)
    if not okRegistry then emit('registry snapshot write failed: ' .. tostring(registryErr)) end
  end
  return M
end

function M.unload(id)
  local function unloadOne(targetId)
    if not statesById[targetId] then return nil, 'mod not loaded: ' .. tostring(targetId) end
    unloadState(targetId)
    local record = modRecords[targetId]
    if record then record.state, record.error = 'unloaded', nil end
    return true
  end
  if id == nil then
    for index = #moduleList, 1, -1 do pcall(unloadOne, moduleList[index].id) end
    if modRegistryPath then writeRegistrySnapshot() end
    return true
  end
  if type(id) ~= 'string' or id == '' then return nil, 'mod id is required' end
  local unloaded, unloadErr = unloadOne(id)
  if not unloaded then return nil, unloadErr end
  if modRegistryPath then writeRegistrySnapshot() end
  return true
end

function M.emit(eventName, payload)
  if type(eventName) ~= 'string' or eventName == '' then
    emit('emit rejected: eventName must be a non-empty string')
    return 0
  end
  local snapshot = {}
  for _, id in ipairs(sortedIds(statesById)) do
    local state = statesById[id]
    if type(state) == 'table' and state.active and type(state.events) == 'table' then
      local handlers = state.events[eventName]
      if type(handlers) == 'table' then
        for index = 1, #handlers do snapshot[#snapshot + 1] = { state = state, modId = state.modId or id, fn = handlers[index] } end
      end
    end
  end
  local dispatched = 0
  for _, entry in ipairs(snapshot) do
    if entry.state.active then
      dispatched = dispatched + 1
      local ok, err = pcall(entry.fn, payload)
      if not ok then emit('[' .. tostring(entry.modId) .. '] event ' .. eventName .. ' failed: ' .. tostring(err)) end
    end
  end
  return dispatched
end

function M.reload(id)
  if not installed then return nil, 'mods not installed' end
  if type(id) ~= 'string' or id == '' then return nil, 'mod id is required' end
  refreshDisabledIds()
  local record = modRecords[id]
  local dirPath, dirName = record and record.dir, record and record.dirName
  if not dirPath and modsRoot then
    for _, name in ipairs((listSubdirs(modsRoot))) do
      local candidateDir = joinPath(modsRoot, name)
      local manifest = readDirManifest(candidateDir)
      if manifest and manifest.id == id then dirPath, dirName = candidateDir, name; break end
    end
  end
  if not dirPath then return nil, 'mod not found: ' .. tostring(id) end
  local ok, result = pcall(function()
    if statesById[id] then unloadState(id); emit('reload ' .. id .. ': unloaded') end
    local manifest, _, manifestErr = readDirManifest(dirPath)
    if not manifest then
      emit('reload ' .. id .. ': failed (' .. tostring(manifestErr) .. ')')
      return false
    end
    if manifest.id ~= id then
      emit('reload ' .. id .. ': removed (manifest id changed to ' .. manifest.id .. ')')
      return false
    end
    if not manifest.enabled or isModDisabled(id) then
      modRecords[id] = newRecord(manifest, dirPath, dirName, 'disabled', 'disabled')
      emit('reload ' .. id .. ': disabled')
      return true
    end
    if not gameVersionMatches(manifest.gameVersion, currentGameVersion) then
      modRecords[id] = newRecord(manifest, dirPath, dirName, 'failed', 'game version mismatch')
      emit('reload ' .. id .. ': failed (game version mismatch)')
      return true
    end
    modRecords[id] = newRecord(manifest, dirPath, dirName, 'pending', nil)
    local loaded = loadCandidate(manifest, dirPath, installSchedulerRef, installRuntimeRef)
    emit('reload ' .. id .. (loaded and ': loaded' or ': failed'))
    return loaded
  end)
  if modRegistryPath then pcall(writeRegistrySnapshot) end
  if not ok then
    emit('reload ' .. id .. ': error ' .. tostring(result))
    return nil, tostring(result)
  end
  if result ~= true then return nil, 'reload failed' end
  return true
end

function M.resolveItemAlias(itemId) return resolveItemAlias(itemId) end

function M.itemAssetBindings()
  local out = {}
  for itemId, def in pairs(registryData.items) do
    local owner = itemOwner[itemId]
    if type(owner) == 'string' and type(def) == 'table' and not isModDisabled(owner) then
      local assetsDir = modAssetsDir(owner)
      local relative = def.runtimeIcon
      if type(relative) ~= 'string' or relative == '' then
        if type(def.icon) == 'string' and def.icon:lower():match('%.png$') then relative = def.icon end
      end
      local normalized = assetsDir and type(relative) == 'string' and safeRelative(relative, false) or nil
      local target = type(def.baseItemId) == 'string' and def.baseItemId ~= '' and def.baseItemId
        or (type(def.gameItemId) == 'string' and def.gameItemId ~= '' and def.gameItemId or nil)
      if normalized and target then
        out[#out + 1] = { itemId = itemId, modId = owner, item = target, texture = joinPath(assetsDir, normalized) }
      end
    end
  end
  table.sort(out, function(a, b) return a.itemId < b.itemId end)
  return out
end

function M.status()
  local loaded, records, skipped = {}, {}, {}
  for id, record in pairs(modRecords) do
    records[id] = {
      id = record.id, name = record.name, version = record.version, state = record.state,
      dir = record.dir, error = record.error, entry = record.entry, assetsDir = record.assetsDir,
    }
    if record.state == 'loaded' then loaded[#loaded + 1] = id end
  end
  table.sort(loaded)
  for i, entry in ipairs(skippedRecords) do skipped[i] = copyMap(entry) end
  return { installed = installed, mode = activeMode, root = modsRoot, count = #moduleList, loaded = loaded, mods = records, skipped = skipped }
end

function M.modules()
  local out = {}
  for i, entry in ipairs(moduleList) do
    out[i] = {
      id = entry.id, name = entry.name, version = entry.version, root = entry.root,
      assetsDir = entry.assetsDir, entry = entry.entry, manifest = entry.manifest, module = entry.module,
    }
  end
  return out
end

function M.registry()
  return { items = copyMap(registryData.items), systems = copyMap(registryData.systems), mods = copyMap(registryData.mods) }
end

rebuildItemAliases()
_G.__DARKERLAB_MOD_REGISTRY = registryData
_G.__DARKERLAB_MOD_ITEM_ALIASES = itemAliases
_G.__DARKERLAB_MODS = M
return M
