-- Native dungeon layout initialization for solo entry. Layout data lives in
-- adapter maps: module prefixes and fixed seed rooms come from adapt/maps.lua.
local Runtime = assert(_G.__DARKERLAB_RUNTIME, 'runtime.lua is not initialized')
local Bridge = assert(_G.__SOLO_BRIDGE, 'solo bridge is not initialized')
local Maps = assert(_G.__DARKERLAB_SOLO_MAPS, 'adapt/maps.lua is not initialized')

assert(type(Maps.layout) == 'table', 'adapt/maps.lua layout table missing')
local LAYOUT = Maps.layout
assert(type(Maps.protocol) == 'table', 'adapt/maps.lua protocol table missing')
local PROTOCOL = Maps.protocol
local modulePrefixes = assert(LAYOUT.modulePrefixes, 'adapt/maps.lua layout.modulePrefixes missing')
local seedRooms = assert(LAYOUT.seedRooms, 'adapt/maps.lua layout.seedRooms missing')
local families = assert(LAYOUT.families, 'adapt/maps.lua layout.families missing')
local startPathPrefixes = assert(LAYOUT.startPathPrefixes, 'adapt/maps.lua layout.startPathPrefixes missing')
local startPathFallbacks = assert(LAYOUT.startPathFallbacks, 'adapt/maps.lua layout.startPathFallbacks missing')
local defaultModulePrefix = assert(LAYOUT.defaultModulePrefix, 'adapt/maps.lua layout.defaultModulePrefix missing')
local moduleAssetRoot = assert(LAYOUT.moduleAssetRoot, 'adapt/maps.lua layout.moduleAssetRoot missing')
local dungeonAssetRoot = assert(LAYOUT.dungeonAssetRoot, 'adapt/maps.lua layout.dungeonAssetRoot missing')
local dungeonIdPrefix = assert(PROTOCOL.dungeonIdPrefix, 'adapt/maps.lua protocol.dungeonIdPrefix missing')
local soloSuffix = assert(PROTOCOL.soloSuffix, 'adapt/maps.lua protocol.soloSuffix missing')
local limits = assert(LAYOUT.limits, 'adapt/maps.lua layout.limits missing')
local fixedSeedMarkers = assert(LAYOUT.fixedSeedMarkers, 'adapt/maps.lua layout.fixedSeedMarkers missing')

local valid = Runtime.valid
local M = {}
local gameInfoFallbackState, gameInfoFallbackAt = nil, 0

local function log(message)
  Bridge.log('[LAYOUT] ' .. tostring(message))
end

local function installGameInfoFallback(world)
  local state = world and world.GameState
  if not valid(state) then return false end
  if gameInfoFallbackState == state:GetAddress() then return true end
  local now = os.time()
  if now - gameInfoFallbackAt < 3 then return false end
  gameInfoFallbackAt = now
  local dir = tostring(Runtime.output or (Runtime.root .. '/src/build/output/native/'))
  local install, err = package.loadlib(dir .. 'training_core.dll', 'native_training_gameinfo_fallback_install_direct')
  if not install then
    log('GameInfo fallback unavailable: ' .. tostring(err))
    return false
  end
  local info = state.GameInfo
  local infoAddress = valid(info) and tonumber(info:GetAddress()) or 0
  local ok, result = pcall(install, state:GetAddress(), infoAddress)
  if ok and result == 1 then
    gameInfoFallbackState = state:GetAddress()
    log(string.format('GameInfo fallback installed state=%x gameinfo=%x', gameInfoFallbackState, infoAddress))
    return true
  end
  log('GameInfo fallback pending: ' .. tostring(result))
  return false
end

local function shuffled(list)
  for i = #list, 2, -1 do
    local j = math.random(i)
    list[i], list[j] = list[j], list[i]
  end
  return list
end

local function profile(mapId, difficulty, floor)
  local Enter = rawget(_G, '__SOLO_ENTER')
  local entry = Enter and type(Enter.floorEntry) == 'function' and Enter.floorEntry(mapId, difficulty, floor or 1) or nil
  local id = entry and entry.id
  if not id then
    local family = assert(families[mapId], 'unknown dungeon map: ' .. tostring(mapId))
    local suffix = assert(soloSuffix[difficulty], 'unknown dungeon difficulty: ' .. tostring(difficulty))
    id = dungeonIdPrefix .. family .. suffix
  end
  local asset = LoadAsset(dungeonAssetRoot .. id .. '.' .. id)
  assert(valid(asset), 'dungeon profile missing: ' .. id)
  local level
  pcall(function()
    level = asset.LevelAsset:GetObjectID():GetAssetPathName():ToString():match('^(.-)%.')
  end)
  return asset, level, entry
end

function M.reset()
  gameInfoFallbackState = nil
  gameInfoFallbackAt = 0
end

local function modulePrefixFor(mapId, floor)
  local list = modulePrefixes[mapId]
  if type(list) ~= 'table' or #list == 0 then return defaultModulePrefix end
  return list[math.max(1, math.min(#list, math.floor(tonumber(floor) or 1)))]
end

local function fixedSlots(rooms, label)
  local slots = {}
  local rootPath = moduleAssetRoot
  for _, room in ipairs(rooms) do
    local path = rootPath .. room.id .. '.' .. room.id
    local asset = LoadAsset(path)
    if not valid(asset) then asset = StaticFindObject(path) end
    assert(valid(asset), label .. ' fixed module unavailable: ' .. room.id)
    slots[#slots + 1] = {
      Module = asset,
      position = { X = room.y, Y = 4 - room.x },
      Rotation = math.floor(((-room.yaw) % 360) / 90),
      bExitDisabled = false,
    }
  end
  return slots
end

local function makeSlots(data, modulePrefix)
  local size = data.LayoutSize
  assert(type(size) == 'number' and size > 0 and size <= 8, 'invalid dungeon layout size')
  local pool = {}
  for _, module in ipairs(FindAllOf('DCDungeonModuleDataAsset') or {}) do
    if valid(module) and module.ModuleType == data.ModuleType
      and module.Size and module.Size.X > 0 and module.Size.Y > 0 then
      local flags = {}
      for index, rule in ipairs(limits) do flags[index] = module[rule[1]] and 1 or 0 end
      pool[#pool + 1] = {
        asset = module, w = module.Size.X, h = module.Size.Y,
        corner = module.bCornerOnly, edge = module.bEdgeOnly,
        rare = module.bIsRare, boss = module.bHasBoss, flags = flags,
      }
    end
  end
  assert(#pool > 0, 'no dungeon modules available for layout')
  local bossModules = 0
  for _, module in ipairs(pool) do if module.boss then bossModules = bossModules + 1 end end
  log(('layout pool modules=%d bossModules=%d NumBosses=%s ModuleType=%s prefix=%s'):format(
    #pool, bossModules, tostring(data.NumBosses), tostring(data.ModuleType), tostring(modulePrefix)))
  local mins, maxs = {}, {}
  for index, rule in ipairs(limits) do
    mins[index] = data[rule[2]] or 0
    maxs[index] = rule[3] and data[rule[3]] or -1
  end
  for _ = 1, 45 do
    local used, occupied, slots = {}, {}, {}
    local counts, rare, boss = { 0, 0, 0, 0, 0 }, 0, 0
    for y = 0, size - 1 do
      for x = 0, size - 1 do
        if not occupied[y * size + x] then
          local best, value
          shuffled(pool)
          for _, module in ipairs(pool) do
            local rotation = math.random(0, 3)
            local w, h = module.w, module.h
            if rotation % 2 == 1 then w, h = h, w end
            local xe, ye = x + w, y + h
            local edgeX = x == 0 or xe == size
            local edgeY = y == 0 or ye == size
            local fits = xe <= size and ye <= size
              and (not module.edge or edgeX or edgeY)
              and (not module.corner or (edgeX and edgeY))
              and (not module.rare or (rare < (data.NumMaxRares or 0) and math.random(100) <= (data.RareChance or 0)))
            local score = math.random() + ((not used[module]) and 30 or 0)
            if module.boss and boss < (data.NumBosses or 0) then score = score + 45 end
            for index, flag in ipairs(module.flags) do
              if maxs[index] >= 0 and counts[index] + flag > maxs[index] then fits = false end
              if counts[index] < mins[index] then score = score + flag * 35 end
            end
            if fits and (not value or score > value) then
              for yy = y, ye - 1 do
                for xx = x, xe - 1 do
                  if occupied[yy * size + xx] then fits = false end
                end
              end
              if fits then best = { m = module, r = rotation, w = w, h = h }; value = score end
            end
          end
          if not best then break end
          local module = best.m
          used[module] = true
          for yy = y, y + best.h - 1 do
            for xx = x, x + best.w - 1 do occupied[yy * size + xx] = true end
          end
          for index, flag in ipairs(module.flags) do counts[index] = counts[index] + flag end
          rare = rare + (module.rare and 1 or 0)
          boss = boss + (module.boss and 1 or 0)
          slots[#slots + 1] = { Module = module.asset, position = { X = x, Y = y }, Rotation = best.r, bExitDisabled = false }
        end
      end
    end
    local full = boss >= (data.NumBosses or 0) and counts[1] + counts[2] >= (data.NumMinAnyEscapes or 0)
    for index = 1, #mins do full = full and counts[index] >= mins[index] end
    for index = 0, size * size - 1 do full = full and occupied[index] end
    if full then
      local bossSlots, bossNames = 0, {}
      for _, slot in ipairs(slots) do
        if valid(slot.Module) and slot.Module.bHasBoss then
          bossSlots = bossSlots + 1
          bossNames[#bossNames + 1] = slot.Module:GetFName():ToString()
        end
      end
      log(('layout selected slots=%d bossSlots=%d bossModules=%s'):format(#slots, bossSlots, table.concat(bossNames, ',')))
      return slots
    end
  end
  error('could not generate a complete dungeon layout')
end

local function prepareLayout(world, state, run, mapId, difficulty, destination)
  local data, profileLevel, profileEntry = profile(mapId, difficulty, run.floor or 1)
  run.floorModulePrefix = modulePrefixFor(mapId, run.floor or 1)
  local rule, rulePath = nil, ''
  pcall(function()
    if data.FloorRule ~= nil then
      rulePath = data.FloorRule:GetObjectID():GetAssetPathName():ToString()
      rule = StaticFindObject(rulePath)
      if not valid(rule) then
        local ok, loaded = pcall(LoadAsset, rulePath)
        if ok then rule = loaded end
      end
    end
  end)
  local phases = 0
  if valid(rule) then pcall(function() phases = #rule.FloorRuleItemArray end) end
  run.floorRuleAsset, run.floorRulePath = rule, rulePath
  run.floorRule = { startedAt = os.time(), phases = phases, index = 0 }
  log(string.format('floor=%s profile=%s level=%s rulePhases=%d rule=%s',
    tostring(run.floor or 1), tostring(profileEntry and profileEntry.id or '?'),
    tostring(profileLevel or '?'), phases, tostring(rulePath)))
  local settingsFound = false
  for _, settings in ipairs(FindAllOf('DCWorldSettings') or {}) do
    if valid(settings) and (settings:GetFullName() or ''):find(destination .. '.', 1, true) then
      settings.OverrideDungeonData = data
      settings.OverrideDungeonGrade = data.DefaultDungeonGrade
      settingsFound = true
    end
  end
  local info = state.GameInfo
  if info ~= nil then
    local okTag, tag = pcall(function() return data.IdTag end)
    local okGrade, grade = pcall(function() return data.DefaultDungeonGrade end)
    if okTag and tag ~= nil then pcall(function() info.DungeonIdTag = tag end) end
    if okGrade and grade ~= nil then pcall(function() info.DungeonGrade = grade end) end
    local tagText = ''
    pcall(function() tagText = info.DungeonIdTag.TagName:ToString() end)
    log(string.format('GameInfo profile tag=%s grade=%s', tostring(tagText), tostring(grade)))
  end
  installGameInfoFallback(world)
  if data.ModuleType ~= 0 and #(state.LayoutSlots or {}) == 0 then
    local id = profileEntry and tostring(profileEntry.id) or ''
    local slots
    for _, rule in ipairs(fixedSeedMarkers) do
      if id:find(rule.marker, 1, true) then
        slots = fixedSlots(assert(seedRooms[rule.rooms], 'adapt/maps.lua seedRooms missing: ' .. tostring(rule.rooms)), rule.label)
        log('layout ' .. tostring(rule.label):lower() .. ' fixed seed slots=' .. tostring(#slots))
        break
      end
    end
    if not slots then
      slots = makeSlots(data, run.floorModulePrefix)
    end
    state.LayoutSlots = slots
    state.LayoutGeneration = (state.LayoutGeneration or 0) + 1
    state:OnRep_LayoutGeneration()
    state:OnRep_LayoutSlots({})
    log(string.format('initialized map=%s difficulty=%s size=%s slots=%d settings=%s',
      tostring(mapId), tostring(difficulty), tostring(data.LayoutSize), #slots, tostring(settingsFound)))
  end
  run.layoutPrepared = true
end

local function holdLoadingPlayer(pc, run)
  local pawn = pc.Pawn
  if not run.layoutStreamingComplete then
    if valid(pawn) then
      local okCm, cm = pcall(function() return pawn.CharacterMovement end)
      if okCm and valid(cm) then
        local address = pawn:GetAddress()
        if run.layoutHeldPawn ~= address then
          if run.layoutHeldPawn then
            log('previous held pawn replaced before streaming completed')
          end
          run.layoutHeldPawn = address
          local okGravity, gravity = pcall(function() return tonumber(cm.GravityScale) end)
          run.layoutHeldGravity = okGravity and gravity or 1.0
          pcall(function() cm.GravityScale = 0 end)
          pcall(function() cm:StopMovementImmediately() end)
          log(string.format('holding player gravity during layout streaming gravity=%s pawn=%s',
            tostring(run.layoutHeldGravity), tostring(pawn:GetFullName())))
        else
          local okScale, scale = pcall(function() return tonumber(cm.GravityScale) end)
          if okScale and scale ~= 0 then
            pcall(function() cm.GravityScale = 0 end)
          end
        end
      end
    end
  elseif run.layoutHeldPawn then
    if valid(pawn) and pawn:GetAddress() == run.layoutHeldPawn then
      local okCm, cm = pcall(function() return pawn.CharacterMovement end)
      if okCm and valid(cm) then
        local gravity = run.layoutHeldGravity
        if type(gravity) ~= 'number' then gravity = 1.0 end
        pcall(function() cm.GravityScale = gravity end)
        log(string.format('released player gravity gravity=%s pawn=%s',
          tostring(gravity), tostring(pawn:GetFullName())))
      end
    end
    run.layoutHeldPawn = nil
    run.layoutHeldGravity = nil
  end
end

local function streamLayout(world, state, run, pc)
  local expected = #(state.LayoutSlots or {}) * 3
  if expected == 0 then
    run.layoutVisibilityFlushed = true
    run.layoutStreamingComplete = true
    run.layoutReleasedAt = os.time()
    log('layout fixed profile; no dynamic layers')
    return
  end
  if not run.layoutVisibilityFlushed then
    if not run.layoutCollected then
      local streams, seen = {}, {}
      local function add(raw)
        local stream = raw
        pcall(function() stream = raw:get() or raw end)
        if not valid(stream) then return end
        local address
        pcall(function() address = stream:GetAddress() end)
        if address == nil or seen[address] then return end
        local outer
        pcall(function() outer = stream:GetOuter() end)
        if not valid(outer) or outer:GetAddress() ~= world:GetAddress() then return end
        local path = ''
        pcall(function() path = stream:GetWorldAssetPackageFName():ToString() end)
        if not path:find('/DCLayout_', 1, true) then return end
        seen[address] = true
        streams[#streams + 1] = stream
      end
      local levels = state.LayoutLevels
      if levels ~= nil then pcall(function() levels:ForEach(function(_, raw) add(raw) end) end) end
      if #streams < expected then
        for _, stream in ipairs(FindAllOf('LevelStreamingDynamic') or {}) do add(stream) end
      end
      if #streams >= expected then
        local geometry, auxiliary = {}, {}
        for _, stream in ipairs(streams) do
          local path = ''
          pcall(function() path = stream:GetWorldAssetPackageFName():ToString() end)
          if path:find('_D_', 1, true) then geometry[#geometry + 1] = stream
          else auxiliary[#auxiliary + 1] = stream end
        end
        if #geometry == 0 then geometry, auxiliary = streams, {} end
        run.layoutCollected = true
        run.layoutStreamActors = streams
        run.layoutGeometryStreams = geometry
        run.layoutAuxStreams = auxiliary
        for _, stream in ipairs(geometry) do
          if valid(stream) then pcall(function() stream:SetShouldBeLoaded(true); stream:SetShouldBeVisible(true) end) end
        end
        local gameplay = StaticFindObject('/Script/Engine.Default__GameplayStatics')
        if valid(gameplay) then pcall(function() gameplay:FlushLevelStreaming(pc) end) end
        run.layoutGeometryReleasedAt = os.time()
        log(string.format('released geometry layers=%d expected=%d auxiliary=%d', #geometry, expected, #auxiliary))
      elseif not run.layoutStreamWaitLogged or os.time() - run.layoutStreamWaitLogged >= 5 then
        run.layoutStreamWaitLogged = os.time()
        log(string.format('waiting for layout streams found=%d expected=%d', #streams, expected))
      end
      return
    end
    if not run.layoutAuxReleased then
      local now = os.time()
      if valid(pc.Pawn) or (run.layoutGeometryReleasedAt and now - run.layoutGeometryReleasedAt >= 6) then
        for _, stream in ipairs(run.layoutAuxStreams or {}) do
          if valid(stream) then pcall(function() stream:SetShouldBeLoaded(true); stream:SetShouldBeVisible(true) end) end
        end
        run.layoutAuxReleased = true
        run.layoutVisibilityFlushed = true
        run.layoutReleasedAt = now
        log(string.format('released layers=%d expected=%d auxiliary=%d', #(run.layoutStreamActors or {}), expected, #(run.layoutAuxStreams or {})))
      end
      return
    end
  end
  local now = os.time()
  if run.layoutPollAt and now < run.layoutPollAt then return end
  run.layoutPollAt = now + 1
  local list = run.layoutStreamActors or {}
  local loaded, visible = 0, 0
  for _, stream in ipairs(list) do
    if valid(stream) then
      pcall(function() if stream:IsLevelLoaded() then loaded = loaded + 1 end end)
      pcall(function() if stream:IsLevelVisible() then visible = visible + 1 end end)
    end
  end
  if #list > 0 and visible >= #list then
    if not run.layoutVisibleAt then
      run.layoutVisibleAt = now
      log(string.format('all layers visible loaded=%d/%d visible=%d/%d', loaded, #list, visible, #list))
    elseif now - run.layoutVisibleAt >= 2 then
      run.layoutStreamingComplete = true
      log(string.format('layout streaming complete layers=%d visible=%d', #list, visible))
    end
  else
    run.layoutVisibleAt = nil
  end
  if not run.layoutLoadDiagAt or now - run.layoutLoadDiagAt >= 2 then
    run.layoutLoadDiagAt = now
    log(string.format('layout streaming waiting loaded=%d/%d visible=%d/%d', loaded, #list, visible, #list))
  end
end

local function collectPlayerStarts(mapId)
  local starts = {}
  for _, start in ipairs(FindAllOf('DCPlayerStart') or {}) do
    if valid(start) then
      local path = start:GetFullName() or ''
      local className = ''
      pcall(function() className = start:GetClass():GetFName():ToString() end)
      local pathMatch = false
      for _, prefix in ipairs(startPathPrefixes) do
        if path:find(prefix, 1, true) then pathMatch = true; break end
      end
      if not pathMatch then
        local fallback = startPathFallbacks[mapId]
        if type(fallback) == 'table' then
          for _, prefix in ipairs(fallback) do
            if path:find(prefix, 1, true) then pathMatch = true; break end
          end
        elseif type(fallback) == 'string' and path:find(fallback, 1, true) then
          pathMatch = true
        end
      end
      if className == 'DCPlayerStart' and pathMatch then
        starts[#starts + 1] = start
      end
    end
  end
  return starts
end

local function visibleStarts(run, starts)
  local visible = {}
  local anyStream = false
  for _, stream in ipairs(run.layoutStreamActors or {}) do
    local okVisible, isVisible = pcall(function() return stream:IsLevelVisible() end)
    if okVisible then
      anyStream = true
      if isVisible then
        local level = nil
        pcall(function() level = stream:GetLoadedLevel() end)
        if valid(level) then visible[level:GetAddress()] = true end
      end
    end
  end
  if not anyStream or next(visible) == nil then return starts end
  local filtered = {}
  for _, start in ipairs(starts) do
    local outer = nil
    pcall(function() outer = start:GetOuter() end)
    if valid(outer) and visible[outer:GetAddress()] then
      filtered[#filtered + 1] = start
    end
  end
  return #filtered > 0 and filtered or starts
end

local function nearestStart(pawn, starts)
  local ploc = nil
  if valid(pawn) then pcall(function() ploc = pawn:K2_GetActorLocation() end) end
  local best, bestHoriz, bestDz = starts[1], math.huge, nil
  for _, start in ipairs(starts) do
    local sloc = nil
    pcall(function() sloc = start:K2_GetActorLocation() end)
    if sloc then
      local horiz = 0
      local dz = nil
      if ploc then
        local dx, dy = ploc.X - sloc.X, ploc.Y - sloc.Y
        horiz = math.sqrt(dx * dx + dy * dy)
        dz = ploc.Z - sloc.Z
      end
      if horiz < bestHoriz then
        best, bestHoriz, bestDz = start, horiz, dz
      end
    end
  end
  return best, bestHoriz, bestDz, ploc
end

function M.tick(pc, destination, mapId, difficulty, run)
  local ok, why = pcall(function()
    if not valid(pc) then return end
    local world = pc:GetWorld()
    if not valid(world) then return end
    if type(destination) ~= 'string' or destination == '' then return end
    if not (world:GetFullName() or ''):find(destination .. '.', 1, true) then return end
    local state = world.GameState
    if not valid(state) then return end
    if not run.layoutPrepared then
      prepareLayout(world, state, run, mapId, difficulty, destination)
    end
    local trace = os.getenv('DARKERLAB_SOLO_TRACE') == '1'
    local function tlog(message) if trace then log('[TRACE] layout ' .. tostring(message)) end end
    if not run.layoutStreamingComplete then
      tlog('before streamLayout')
      streamLayout(world, state, run, pc)
      tlog('after streamLayout')
    end
    tlog('before hold')
    holdLoadingPlayer(pc, run)
    tlog('after hold')
    local now = os.time()
    local graceDone = not run.layoutReleasedAt or (now - run.layoutReleasedAt >= 7)
    local spawnCheckDue = run.layoutRespawnPending == true
      or (run.layoutStreamingComplete == true and graceDone)
    if not run.dungeonReadyAt and spawnCheckDue then
      local needsCheck = not run.layoutStartVerified or not valid(pc.Pawn) or run.layoutRespawnPending == true
      if needsCheck then
        local starts = collectPlayerStarts(mapId)
        if #starts > 0 then
          local start, horiz, dz, ploc = nearestStart(pc.Pawn, starts)
          local needRespawn = false
          local detail
          if not valid(pc.Pawn) then
            needRespawn = true
            detail = 'pawn=invalid'
          elseif ploc and dz ~= nil then
            detail = string.format('pawn=%s loc=%.0f,%.0f,%.0f start=%s horiz=%.0f dz=%.0f',
              tostring(pc.Pawn:GetFullName()), ploc.X, ploc.Y, ploc.Z,
              tostring(start and start:GetFullName() or '?'), horiz, dz)
            if horiz > 1200 or math.abs(dz) > 800 then needRespawn = true end
          end
          if needRespawn and (not run.layoutRespawnNext or now >= run.layoutRespawnNext)
            and (run.layoutRespawnAttempts or 0) < 3 then
            local mode = world.AuthorityGameMode
            local target = start
            if not valid(pc.Pawn) or (ploc and dz ~= nil and dz < -800) then
              local visible = visibleStarts(run, starts)
              if #visible > 0 then target = visible[1] end
            end
            if valid(mode) and target then
              local okSpawn, spawnErr = pcall(function() mode:RestartPlayerAtPlayerStart(pc, target) end)
              run.layoutRespawnAttempts = (run.layoutRespawnAttempts or 0) + 1
              run.layoutRespawnNext = now + 3
              if okSpawn then run.layoutRespawnPending = true end
              log(string.format('respawn after streaming start=%s ok=%s err=%s attempt=%d %s',
                tostring(target:GetFullName()), tostring(okSpawn), tostring(spawnErr),
                run.layoutRespawnAttempts, detail or ''))
            elseif not run.layoutRespawnNoModeLogged then
              run.layoutRespawnNoModeLogged = true
              log('respawn skipped: AuthorityGameMode unavailable')
            end
          elseif not needRespawn and not run.layoutStartVerified then
            run.layoutStartVerified = true
            run.layoutRespawnPending = false
            log('player start verified ' .. (detail or ''))
          elseif needRespawn and (run.layoutRespawnAttempts or 0) >= 3 and not run.layoutRespawnFailedLogged then
            run.layoutRespawnFailedLogged = true
            log('respawn failed after attempts ' .. (detail or ''))
          end
        elseif not run.layoutNoStartLogged or now - run.layoutNoStartLogged >= 5 then
          run.layoutNoStartLogged = now
          log('waiting for DCLayout DCPlayerStart actors')
        end
      end
    elseif not valid(pc.Pawn) then
      if not run.layoutNoStartLogged or now - run.layoutNoStartLogged >= 5 then
        run.layoutNoStartLogged = now
        log('waiting for layout streams before player spawn check')
      end
    end
  end)
  if not ok then log('tick failed: ' .. tostring(why)) end
end

return M
