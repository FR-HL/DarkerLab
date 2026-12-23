-- Headless contract test for the 12 declarative external module templates.
-- Usage: lua-tool run temp/lua/mods_template_test.lua <repo-root>
-- Env: DARKERLAB_MODS_ROOT=<repo>/mods, DARKERLAB_TEST_ROOT=<scratch-root>
local root = assert(arg and arg[1], 'repo root argument required')
local modsRoot = assert(os.getenv('DARKERLAB_MODS_ROOT'), 'DARKERLAB_MODS_ROOT is required')
local testRoot = assert(os.getenv('DARKERLAB_TEST_ROOT'), 'DARKERLAB_TEST_ROOT is required')

local expectedMods = {
  'example-ammo', 'example-artifact', 'example-cooking', 'example-fishing',
  'example-gathering', 'example-goblin-camp', 'example-highroller-loot', 'example-item',
  'example-quest', 'example-religion', 'example-skin', 'example-summoner',
}

local allowedCtx = {
  log = true, mod = true, mode = true, onTick = true, onEvent = true,
  assets = true, registerItem = true, registerSystem = true,
  registry = true, data = true, game = true, onUnload = true,
}

local function readText(path)
  local file, err = io.open(path, 'rb')
  if not file then error('cannot read ' .. path .. ': ' .. tostring(err)) end
  local text = file:read('*a')
  file:close()
  return text
end

local function fileExists(path)
  local file = io.open(path, 'rb')
  if not file then return false end
  file:close()
  return true
end

local function must(condition, message)
  if not condition then error(message, 2) end
end

local function stripComments(text)
  local out = {}
  for line in (text .. '\n'):gmatch('(.-)\n') do out[#out + 1] = line:gsub('%-%-.*$', '') end
  return table.concat(out, '\n')
end

-- 1. Each template directory must have a uniform file layout and manifest contract.
for _, dir in ipairs(expectedMods) do
  local base = modsRoot .. '/' .. dir
  must(fileExists(base .. '/manifest.json'), dir .. ': manifest.json missing')
  must(fileExists(base .. '/main.lua'), dir .. ': main.lua missing')
  must(fileExists(base .. '/说明.md'), dir .. ': 说明.md missing')
  local manifestText = readText(base .. '/manifest.json')
  must(manifestText:match('"schema"%s*:%s*1'), dir .. ': schema must be number 1')
  must(manifestText:match('"apiVersion"%s*:%s*1'), dir .. ': apiVersion must be number 1')
  must(manifestText:match('"id"%s*:%s*"([^"]*)"') == dir, dir .. ': id must match folder name')
  must(manifestText:match('"entry"%s*:%s*"([^"]*)"') == 'main.lua', dir .. ': entry must be main.lua')
  must(manifestText:match('"assets"%s*:%s*"([^"]*)"') == 'assets', dir .. ': assets must be assets')

  local code = stripComments(readText(base .. '/main.lua'))
  must(not code:match('%f[%w]io%f[%W]'), dir .. ': sandbox-forbidden io reference')
  must(not code:match('%f[%w]os%f[%W]'), dir .. ': sandbox-forbidden os reference')
  must(not code:match('require%s*%('), dir .. ': sandbox-forbidden require')
  must(not code:match('dofile%s*%('), dir .. ': sandbox-forbidden dofile')
  must(not code:match('loadfile%s*%('), dir .. ': sandbox-forbidden loadfile')
  for ctxName in code:gmatch('ctx%.([%a_][%w_]*)') do
    must(allowedCtx[ctxName], dir .. ': unsupported ctx API ctx.' .. ctxName)
  end
  for literal in code:gmatch('"([^"]+)"') do
    if literal:match('^icons/[%w_%-%.]+%.%a%a%a$') then
      must(fileExists(base .. '/assets/' .. literal), dir .. ': missing asset ' .. literal)
    end
  end
  for literal in code:gmatch("'([^']+)'") do
    if literal:match('^icons/[%w_%-%.]+%.%a%a%a$') then
      must(fileExists(base .. '/assets/' .. literal), dir .. ': missing asset ' .. literal)
    end
  end
end

-- 2. Load all templates through the real loader in solo mode.
local scheduled = {}
local scheduler = {
  onTick = function(fn)
    assert(type(fn) == 'function', 'onTick expects a function')
    scheduled[#scheduled + 1] = fn
    return fn
  end,
}

local logs = {}
local Mods = assert(dofile(root .. '/src/mod/lua/core/mods.lua'))
Mods.install({
  root = testRoot,
  mode = 'solo',
  scheduler = scheduler,
  gameVersion = '0.18.162.11076',
  actions = {},
  log = function(message) logs[#logs + 1] = tostring(message) end,
})

local status = Mods.status()
must(status.installed == true, 'loader did not install')
must(status.mode == 'solo', 'loader mode mismatch')
must(status.count == #expectedMods, 'expected ' .. #expectedMods .. ' loaded modules, got ' .. tostring(status.count))
must(#status.skipped == 0, 'loader skipped ' .. tostring(#status.skipped) .. ' entries')
for _, dir in ipairs(expectedMods) do
  local record = status.mods[dir]
  must(record ~= nil, 'loader missing record for ' .. dir)
  must(record.state == 'loaded', dir .. ': state=' .. tostring(record.state) .. ' error=' .. tostring(record.error))
  must(record.error == nil, dir .. ': unexpected error ' .. tostring(record.error))
end

local registry = Mods.registry()
local itemCount, systemCount = 0, 0
local modIds = {}
for _, dir in ipairs(expectedMods) do modIds[dir] = true end
for id, def in pairs(registry.items) do
  itemCount = itemCount + 1
  must(type(id) == 'string' and id:find(':', 1, true), 'item id lacks namespace: ' .. tostring(id))
  local prefix = id:match('^([^:]+):')
  must(modIds[prefix], 'item id uses unknown namespace: ' .. tostring(id))
  must(type(def.name) == 'string' and def.name ~= '', 'item missing name: ' .. id)
end
for name, def in pairs(registry.systems) do
  systemCount = systemCount + 1
  must(type(name) == 'string' and name:find(':', 1, true), 'system name lacks namespace: ' .. tostring(name))
  local prefix = name:match('^([^:]+):')
  must(modIds[prefix], 'system name uses unknown namespace: ' .. tostring(name))
  must(type(def) == 'table', 'system definition must be a table: ' .. name)
end
must(itemCount == 10, 'expected 10 registered template items, got ' .. tostring(itemCount))
must(systemCount == 11, 'expected 11 registered template systems, got ' .. tostring(systemCount))
must(type(_G.__DARKERLAB_MOD_ITEM_ALIASES) == 'table', 'item aliases table missing')
must(Mods.resolveItemAlias('example-item:oathbreaker-longsword') ~= nil, 'item alias not resolvable')

-- Declarative templates register no tick callbacks and must not call host actions.
must(#scheduled == 0, 'declarative templates should not register tick callbacks')

-- 3. Registry snapshot and event/emit must stay safe with no handlers.
local modules = Mods.modules()
must(#modules == #expectedMods, 'module list size mismatch')
for _, entry in ipairs(modules) do
  must(type(entry.module) == 'table', entry.id .. ': entry did not return a table')
  must(type(entry.module.init) == 'function', entry.id .. ': init must be a function')
end
must(Mods.emit('phase', { from = 'lobby', to = 'dungeon' }) == 0, 'unexpected event handlers')
must(Mods.emit('run.ended', { from = 'dungeon', to = 'lobby' }) == 0, 'unexpected event handlers')
must(Mods.registry().items['example-fishing:salt-herring'] ~= nil, 'fishing item missing after registry copy')
local registryPath = testRoot .. '/runtime/mod-registry.json'
must(fileExists(registryPath), 'mod-registry.json not written')
local registryText = readText(registryPath)
must(registryText:match('"schema"%s*:%s*1'), 'registry snapshot schema missing')
must(registryText:match('example%-fishing'), 'registry snapshot missing mods entry')
for _, message in ipairs(logs) do
  must(not message:find('failed:', 1, true), 'unexpected failure log: ' .. message)
end

-- 4. Reload and unload must preserve registry consistency.
local reloadOk, reloadErr = Mods.reload('example-fishing')
must(reloadOk, 'reload failed: ' .. tostring(reloadErr))
must(Mods.status().mods['example-fishing'].state == 'loaded', 'reload did not reach loaded state')
must(Mods.registry().items['example-fishing:salt-herring'] ~= nil, 'reload lost registered item')
Mods.unload()
must(Mods.status().count == 0, 'unload did not clear module list')
must(next(Mods.registry().items) == nil, 'unload left registered items behind')
must(next(Mods.registry().systems) == nil, 'unload left registered systems behind')
for _, dir in ipairs(expectedMods) do
  must(Mods.status().mods[dir].state == 'unloaded', dir .. ': state not unloaded')
end

print(string.format('mods_template_test OK: %d templates, %d items, %d systems', #modules, itemCount, systemCount))
