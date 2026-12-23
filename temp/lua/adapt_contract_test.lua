-- Adaptation contract test for src/mod/adapt/*.lua + game.json.
-- Usage: lua-tool run temp/lua/adapt_contract_test.lua <repo-root>
local root = assert(arg and arg[1], 'repo root argument required')
local function read(path)
  local file = assert(io.open(path, 'rb'))
  local text = file:read('*a')
  file:close()
  return text
end
local gameText = read(root .. '/src/mod/adapt/game.json')
local build = assert(gameText:match('"active"%s*:%s*{[^}]-"gameVersion"%s*:%s*"([^"]+)"'), 'game.json active.gameVersion missing')
local profile = assert(dofile(root .. '/src/mod/adapt/profile.lua'))
local maps = assert(dofile(root .. '/src/mod/adapt/maps.lua'))
assert(profile.gameVersion == build, 'profile.lua build mismatch: ' .. tostring(profile.gameVersion) .. ' != ' .. build)
assert(maps.build == build, 'maps.lua build mismatch: ' .. tostring(maps.build) .. ' != ' .. build)
assert(profile.trainingHost and profile.trainingHost ~= '', 'profile.trainingHost missing')
assert(profile.trainingDefaultRoom and profile.trainingDefaultRoom ~= '', 'profile.trainingDefaultRoom missing')
assert(type(profile.paths) == 'table' and next(profile.paths), 'profile.paths missing')
for key, value in pairs(profile.paths) do
  assert(type(key) == 'string' and type(value) == 'string' and value ~= '', 'invalid profile.paths entry: ' .. tostring(key))
end
assert(type(profile.bossNames) == 'table' and #profile.bossNames > 0, 'profile.bossNames missing')
for _, name in ipairs(profile.bossNames) do
  assert(type(name) == 'string' and name ~= '', 'invalid profile.bossNames entry')
end
assert(type(profile.classNames) == 'table' and #profile.classNames > 0, 'profile.classNames missing')
assert(type(profile.classKeys) == 'table' and #profile.classKeys == #profile.classNames, 'profile.classKeys size mismatch')
local classKeys = {}
for index, key in ipairs(profile.classKeys) do
  assert(profile.classNames[index] and profile.classNames[index] ~= '', 'class name missing at ' .. index)
  assert(not classKeys[key], 'duplicate class key: ' .. key)
  classKeys[key] = true
end
local defaults = assert(profile.defaults, 'profile.defaults missing')
assert(profile.classKeys[defaults.classId], 'default class id invalid: ' .. tostring(defaults.classId))
assert(profile.classKeys[defaults.classId]:find(profile.classNames[defaults.classId], 1, true), 'default class key/name mismatch')
assert(maps.maps[defaults.map], 'default map missing from maps.lua: ' .. tostring(defaults.map))
assert(defaults.difficulty == 'normal' or defaults.difficulty == 'highroller', 'default difficulty invalid')
assert(maps.maps[defaults.map].highRollerPath ~= nil and maps.maps[defaults.map].highRollerPath ~= '', 'default map has no highRollerPath')
assert(type(maps.protocol) == 'table', 'maps.protocol missing')
for _, key in ipairs({ 'rotationEntries', 'highRollerTokens' }) do
  assert(type(maps.protocol[key]) == 'table' and #maps.protocol[key] > 0, 'maps.protocol.' .. key .. ' missing')
end
for _, key in ipairs({ 'dungeonIdPrefix', 'contentIdPrefix' }) do
  assert(type(maps.protocol[key]) == 'string' and maps.protocol[key] ~= '', 'maps.protocol.' .. key .. ' missing')
end
for key, value in pairs(maps.protocol.soloSuffix or {}) do
  assert(type(key) == 'string' and type(value) == 'string' and value ~= '', 'maps.protocol.soloSuffix invalid')
end
for key, value in pairs(maps.protocol.tierSuffix or {}) do
  assert(type(key) == 'string' and type(value) == 'string' and value ~= '', 'maps.protocol.tierSuffix invalid')
end
assert(maps.protocol.soloSuffix.normal and maps.protocol.soloSuffix.highroller, 'maps.protocol.soloSuffix incomplete')
assert(maps.protocol.tierSuffix.normal and maps.protocol.tierSuffix.highroller, 'maps.protocol.tierSuffix incomplete')
local ordered = {}
for _, id in ipairs(maps.order or {}) do
  assert(maps.maps[id], 'maps.order references unknown map: ' .. tostring(id))
  assert(not ordered[id], 'duplicate map in maps.order: ' .. tostring(id))
  ordered[id] = true
end
for id, map in pairs(maps.maps) do
  assert(type(map.path) == 'string' and map.path ~= '', 'map path missing: ' .. tostring(id))
  assert(type(map.tag) == 'string' and map.tag ~= '', 'map tag missing: ' .. tostring(id))
end
assert(type(maps.layout) == 'table', 'maps.layout missing')
for _, key in ipairs({ 'defaultModulePrefix', 'moduleAssetRoot', 'dungeonAssetRoot' }) do
  assert(type(maps.layout[key]) == 'string' and maps.layout[key] ~= '', 'maps.layout.' .. key .. ' missing')
end
for _, key in ipairs({ 'limits', 'fixedSeedMarkers', 'startPathPrefixes', 'modulePrefixes', 'seedRooms', 'families' }) do
  assert(type(maps.layout[key]) == 'table' and next(maps.layout[key]), 'maps.layout.' .. key .. ' missing')
end
assert(maps.layout.startPathPrefixes[1] == '/DCLayout_', 'maps.layout.startPathPrefixes invalid')
assert(maps.layout.startPathFallbacks and maps.layout.startPathFallbacks['ship-graveyard'], 'maps.layout.startPathFallbacks missing')
local loadoutsText = read(root .. '/src/mod/adapt/loadouts.json')
for _, key in ipairs(profile.classKeys) do
  assert(loadoutsText:find(key, 1, true), 'loadouts.json missing class: ' .. key)
end
assert(select(2, loadoutsText:gsub('"gear"%s*:%s*%[', '')) == #profile.classKeys, 'loadouts.json gear count mismatch')
print('adapt_contract_test OK: build=' .. build .. ' maps=' .. tostring(#maps.order) .. ' classes=' .. tostring(#profile.classKeys))
