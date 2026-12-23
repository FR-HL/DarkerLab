-- Original dungeon monsters for solo mode: spawn from the map's own
-- BP_GameSpawner_C data through DCGameSpawner:SpawnMonster, then drive the
-- shipped GAS/BT/AIStart callbacks without replacing the game's AI or combat.
local Runtime = assert(_G.__DARKERLAB_RUNTIME, 'runtime.lua is not initialized')
local Scheduler = assert(_G.__DARKERLAB_SCHEDULER, 'scheduler.lua is not initialized')
local Bridge = assert(_G.__SOLO_BRIDGE, 'solo bridge is not initialized')
local Session = assert(_G.__SOLO_SESSION, 'session is not initialized')

local M = {
  active = {},
  candidates = nil,
  spawned = {},
  runKey = nil,
  nextScan = 0,
  nativeReady = false,
  initialize = nil,
  aiStart = nil,
}

local SPAWN_RADIUS = 2500
local ACTIVE_LIMIT = 10
local PATHS = assert(Runtime.adapt and Runtime.adapt.paths, 'adapt/profile.lua paths missing')
local BOSS_NAMES = assert(Runtime.adapt and Runtime.adapt.bossNames, 'adapt/profile.lua bossNames missing')
local function isBossId(id)
  for _, name in ipairs(BOSS_NAMES) do
    if id:find(name, 1, true) then return true end
  end
  return false
end

local function log(message)
  Bridge.log('[MONSTERS] ' .. tostring(message))
end

local valid, isA, className, unwrap = Runtime.valid, Runtime.isA, Runtime.className, Runtime.unwrap

local function countArray(value)
  local ok, n = pcall(function() return #value end)
  return ok and type(n) == 'number' and n or 0
end

local health

-- Ported from the previously adapted 162 script offline_goblin_corpse.lua:
-- restore the original InteractableTargetComponent loot state on a dead
-- spawned monster so the client opens the native corpse inventory.
local function restoreCorpseLoot(entry)
  local actor = entry.actor
  if not valid(actor) then return true end
  local scheduler = _G.__DARKERLAB_SCHEDULER
  local okReq, helpers = pcall(require, 'UEHelpers')
  if not okReq or not helpers or not helpers.FindOrAddFName then return false end
  local name = helpers.FindOrAddFName
  local lib = StaticFindObject('/Script/DungeonCrawler.Default__DCAbilitySystemBlueprintLibrary')
  local targetClass = StaticFindObject('/Script/DungeonCrawler.InteractableTargetComponent')
  local generatorClass = StaticFindObject('/Script/DungeonCrawler.ItemRandomGenerateComponent')
  if not valid(lib) or targetClass == nil or generatorClass == nil then return false end
  local trigger = { TagName = name('Event.Interact.Trigger.Primary') }
  local loot = { TagName = name('State.Interactable.Lootable') }
  if not actor.bIsDead and (health(actor) or 1) > 0 then return true end
  local targets = actor:K2_GetComponentsByClass(targetClass)
  if targets == nil then return false end
  local count = countArray(targets)
  for i = 1, count do
    local target = unwrap(targets[i])
    if valid(target) and target:GetFName():ToString() == 'InteractableTarget' then
      local tagged = false
      pcall(function() tagged = target:GetStateTag(trigger).TagName:ToString() == 'State.Interactable.Lootable' end)
      if tagged then
        pcall(function() if not target:IsActive() then target:Activate(false) end end)
        entry.lootReady = true
        return true
      end
      local mesh = actor.Mesh
      local anim
      if valid(mesh) then pcall(function() anim = mesh:GetAnimInstance() end) end
      if not valid(anim) or valid(anim:GetCurrentActiveMontage()) then return false end
      local delayed = false
      pcall(function() delayed = actor:GetDelayDeathStatus() == true end)
      if delayed then
        entry.corpseTicks = (entry.corpseTicks or 0) + 1
        if entry.corpseTicks >= 4 then
          pcall(function() actor:OnDeathMontageEnded() end)
          entry.corpseTicks = 0
        end
        return false
      end
      local inventory
      pcall(function() inventory = actor.InventoryComponentV2 end)
      if not valid(inventory) then return false end
      local box
      local invList = inventory.InventoryList
      local invCount = countArray(invList)
      for j = 1, invCount do
        local candidate = unwrap(invList[j])
        if valid(candidate) and isA(candidate, 'DCBoxInventory') then
          box = candidate
          local values = candidate.Values
          if countArray(values) > 0 then break end
        end
      end
      local hasLoot = box ~= nil and countArray(box.Values) > 0
      if not hasLoot then
        local generators = actor:K2_GetComponentsByClass(generatorClass)
        local gens = countArray(generators)
        for j = 1, gens do
          local generator = unwrap(generators[j])
          if valid(generator) and (countArray(generator.ItemRandomGenerateDataArray) > 0 or countArray(generator.GenerateItemDatas) > 0) then
            hasLoot = true
            break
          end
        end
      end
      if not hasLoot then return false end
      local matching = false
      pcall(function() matching = lib:HasMatchingGameplayTag(actor, loot) end)
      if matching then return false end
      pcall(function() if not target:IsActive() then target:Activate(false) end end)
      pcall(function() lib:AddLooseGameplayTag(actor, loot) end)
      local accepted = false
      pcall(function() accepted = target:GetStateTag(trigger).TagName:ToString() == 'State.Interactable.Lootable' end)
      if not accepted then
        pcall(function() lib:RemoveLooseGameplayTagAll(actor, loot) end)
        entry.lootRejected = true
        log('corpse loot target rejected id=' .. tostring(entry.id) .. ' class=' .. className(actor))
        return true
      end
      entry.lootReady = true
      log('corpse lootable id=' .. tostring(entry.id) .. ' class=' .. className(actor))
      return true
    end
  end
  return false
end

function health(o)
  local hp
  pcall(function()
    local asc = o.AbilitySystemComponent
    if not valid(asc) then return end
    local attrs = asc.SpawnedAttributes
    if attrs == nil then return end
    for i = 1, #attrs do
      local a = attrs[i]
      if valid(a) and a:GetClass():GetFName():ToString() == 'DCAttributeSet' then
        hp = a.Health.CurrentValue
        return
      end
    end
  end)
  return hp
end

local function loadNative()
  if M.nativeReady then return M.initialize, M.aiStart end
  M.nativeReady = true
  local dir = tostring(Runtime.output or (Runtime.root .. '/src/build/output/native/'))
  if dir:sub(-1) ~= '/' then dir = dir .. '/' end
  local okInit, init = pcall(package.loadlib, dir .. 'training_core.dll', 'native_training_initialize_direct')
  local okStart, start = pcall(package.loadlib, dir .. 'training_core.dll', 'native_training_ai_start_direct')
  M.initialize = okInit and init or nil
  M.aiStart = okStart and start or nil
  log('native initialize=' .. tostring(M.initialize ~= nil) .. ' aiStart=' .. tostring(M.aiStart ~= nil))
  return M.initialize, M.aiStart
end

local function designData(m, monsterId)
  local d
  pcall(function() d = m.DesignDataAssetMonster end)
  if valid(d) then return d end
  local okGet, value = pcall(function() return m:GetMonsterDataAsset() end)
  if okGet and valid(value) then return value end
  pcall(function() d = m.MonsterDataAsset end)
  if valid(d) then return d end
  if type(monsterId) == 'string' and monsterId:match('^[Ii]d_Monster_') then
    local path = PATHS.monsterRoot .. monsterId
    local okLoad, asset = pcall(LoadAsset, path .. '.' .. monsterId)
    if okLoad and valid(asset) then
      pcall(function() m.DesignDataAssetMonster = asset end)
      return asset
    end
  end
  return nil
end

local function initializeMonster(m, entry)
  local init = loadNative()
  if not init then return false, 'native initialize unavailable' end
  local data = designData(m, entry.id)
  if not valid(data) then return false, 'monster design data unavailable' end
  if not m:HasAuthority() then return false, 'no authority' end
  local asc = m.AbilitySystemComponent
  if not valid(asc) then
    local ok, value = pcall(function() return m:GetAbilitySystemComponent() end)
    if ok and valid(value) then asc = value end
  end
  if not valid(asc) then return false, 'ASC unavailable' end
  local okObj, obj = pcall(function() return m:GetAddress() end)
  local okAsc, ascAddr = pcall(function() return asc:GetAddress() end)
  obj, ascAddr = tonumber(obj), tonumber(ascAddr)
  if not okObj or not okAsc or not obj or not ascAddr then return false, 'address unavailable' end
  local graph = 0
  if className(m) == 'BP_SkeletonWarlord_Crystal_C' then
    pcall(function()
      local fn = m.ExecuteUbergraph_BP_SkeletonWarlord_Crystal
      if valid(fn) then graph = fn:GetAddress() end
    end)
  end
  local ok, result = pcall(init, obj, ascAddr, 0, graph)
  if not ok then return false, tostring(result) end
  if result ~= 1 then return false, 'initialize returned ' .. tostring(result) end
  pcall(function() asc = m.AbilitySystemComponent end)
  if not valid(asc) or asc.bGASInitilized ~= true then return false, 'GAS not ready' end
  entry.handles = 0
  pcall(function() entry.handles = #asc.AbilityHandleDataArray.Items end)
  return true
end

local function enableUpdates(m)
  pcall(function()
    local optimize = m.OptimizeComponent
    if valid(optimize) then
      optimize:SetNeverOptimize(true)
      optimize:SetFreezeIdle(false)
      optimize:SetForceRefreshBones(true)
      optimize:Activate(false)
      optimize:SetComponentTickEnabled(true)
    end
  end)
  pcall(function()
    m.Mesh.bNoSkeletonUpdate = false
    m.Mesh:SetComponentTickEnabled(true)
  end)
  pcall(function()
    m.CharacterMovement:Activate(false)
    m.CharacterMovement:SetComponentTickEnabled(true)
  end)
end

local function startMonster(m, entry)
  local _, startNative = loadNative()
  if not startNative then return false, 'native aiStart unavailable' end
  if not isA(m, 'DCMonsterBase') then return false, 'not DCMonsterBase' end
  if m.AbilitySystemComponent == nil or m.AbilitySystemComponent.bGASInitilized ~= true then
    return false, 'GAS not ready'
  end
  local c = m.Controller
  if not isA(c, 'DCMonsterAIController') then return false, 'controller pending' end
  if not valid(c.Pawn) or c.Pawn:GetAddress() ~= m:GetAddress() then return false, 'controller possession pending' end
  local tree
  pcall(function()
    if m['Use Custom Behavior Tree'] and valid(m['Custom Behavior Tree']) then
      tree = m['Custom Behavior Tree']
    elseif valid(m.BehaviorAsset) then
      tree = m.BehaviorAsset
    elseif valid(m.MonsterBehaviorData) then
      tree = m.MonsterBehaviorData.MainBehaviorTree
    end
  end)
  if not isA(tree, 'BehaviorTree') then return false, 'behavior tree pending' end
  local running = false
  pcall(function() running = valid(c.BrainComponent) and c.BrainComponent:IsRunning() == true end)
  if not running then
    enableUpdates(m)
    local okRun, runResult = pcall(function() return c:RunBehaviorTree(tree) end)
    if not okRun or not runResult then return false, 'RunBehaviorTree failed: ' .. tostring(runResult) end
    pcall(function()
      m:SetActorTickEnabled(true)
      c.BrainComponent:SetComponentTickEnabled(true)
      c.PerceptionComponent:Activate(false)
      c.PerceptionComponent:SetComponentTickEnabled(true)
      m:OnSetAI()
    end)
  end
  running = false
  pcall(function() running = valid(c.BrainComponent) and c.BrainComponent:IsRunning() == true end)
  if not running then return false, 'brain not running' end
  local perception = c.PerceptionComponent
  if not valid(perception) then return false, 'perception pending' end
  local ok, result = pcall(startNative, c:GetAddress(), perception:GetAddress())
  if not ok then return false, tostring(result) end
  if result == 1 or result == 2 then
    entry.tree = tree:GetFullName()
    return true, result == 1 and 'ai_started' or 'ai_already_started'
  elseif result == 3 then
    return true, 'ai_partial_not_replayed'
  elseif result == 4 then
    return false, 'perception pending'
  end
  return false, 'aiStart returned ' .. tostring(result)
end

local function setupNavigation(pc)
  if M.navRequestedAt or not valid(pc) then return end
  local world = pc:GetWorld()
  if not valid(world) then return end
  local volume, system, recast
  for _, item in ipairs(FindAllOf('NavMeshBoundsVolume') or {}) do
    local ok, itemWorld = pcall(function() return item:GetWorld() end)
    if valid(item) and ok and valid(itemWorld) and itemWorld:GetAddress() == world:GetAddress() then volume = item break end
  end
  for _, item in ipairs(FindAllOf('NavigationSystemV1') or {}) do
    local ok, itemWorld = pcall(function() return item:GetWorld() end)
    if valid(item) and ok and valid(itemWorld) and itemWorld:GetAddress() == world:GetAddress() then system = item break end
  end
  for _, item in ipairs(FindAllOf('RecastNavMesh') or {}) do
    local ok, itemWorld = pcall(function() return item:GetWorld() end)
    if valid(item) and ok and valid(itemWorld) and itemWorld:GetAddress() == world:GetAddress() then recast = item break end
  end
  if not valid(volume) or not valid(system) then return end
  M.navRequestedAt = os.time()
  local player = pc.Pawn
  local at = valid(player) and player:K2_GetActorLocation() or { X = 0, Y = 0, Z = 0 }
  local component = volume.RootComponent
  if not valid(component) then return end
  local ok, err = pcall(function()
    local origin, extent = {}, {}
    volume:GetActorBounds(false, origin, extent, false)
    local oldPosition = volume:K2_GetActorLocation()
    local oldScale = volume:GetActorScale3D()
    M.navState = { volume = volume, component = component, oldPosition = oldPosition, oldScale = oldScale, oldMobility = component.Mobility }
    component:SetMobility(2)
    volume:K2_SetActorTransform({ Translation = { X = at.X, Y = at.Y, Z = at.Z }, Rotation = { Pitch = 0, Yaw = 0, Roll = 0 }, Scale3D = { X = 1, Y = 1, Z = 1 } }, false, {}, true)
    volume:SetActorScale3D({
      X = oldScale.X * math.max(1, 10000 / math.max(extent.X or 1, 1)),
      Y = oldScale.Y * math.max(1, 10000 / math.max(extent.Y or 1, 1)),
      Z = oldScale.Z * math.max(1, 5000 / math.max(extent.Z or 1, 1)),
    })
    system:OnNavigationBoundsUpdated(volume)
  end)
  M.navReadyAt = os.time() + 3
  log('navigation bounds moved=' .. tostring(ok) .. ' recast=' .. tostring(valid(recast)) .. (ok and '' or (' error=' .. tostring(err))))
end

local function currentWorldAddress()
  local pc = Session.controller()
  if not valid(pc) then return nil end
  local world = nil
  pcall(function() world = pc:GetWorld() end)
  return valid(world) and world:GetAddress() or nil
end

local function actorInWorld(actor, worldAddress)
  if not valid(actor) then return false end
  if not worldAddress then return true end
  local world = nil
  pcall(function() world = actor:GetWorld() end)
  return valid(world) and world:GetAddress() == worldAddress
end

local function actorOnCurrentFloor(actor)
  if not valid(actor) then return false end
  local run = Session.run
  local prefix = run and run.floorModulePrefix
  if type(prefix) ~= 'string' or prefix == '' or prefix == '/Maps/Dungeon/' then return false end
  local ok, path = pcall(function() return actor:GetFullName() or '' end)
  return ok and type(path) == 'string' and path:find(prefix, 1, true) ~= nil
end

local detachContext

local function cleanup()
  local worldAddress = currentWorldAddress()
  for _, entry in ipairs(M.active) do
    detachContext(entry)
    local m = entry.actor
    if valid(m) and actorInWorld(m, worldAddress) then
      local c
      pcall(function() c = m.Controller end)
      if valid(c) then
        pcall(function() if valid(c.BrainComponent) then c.BrainComponent:StopLogic('solo monster cleanup') end end)
      end
      pcall(function() m:K2_DestroyActor() end)
      if valid(c) and actorInWorld(c, worldAddress) then pcall(function() c:K2_DestroyActor() end) end
    end
  end
  if #M.active > 0 then log('cleanup spawned=' .. tostring(#M.active)) end
  M.active = {}
  M.spawned = {}
  if M.navState then
    local nav = M.navState
    if actorInWorld(nav.volume, worldAddress) then
      pcall(function()
        nav.component:SetMobility(2)
        nav.volume:K2_SetActorLocation(nav.oldPosition, false, {}, true)
        nav.volume:SetActorScale3D(nav.oldScale)
        nav.component:SetMobility(nav.oldMobility)
        local world = nav.volume:GetWorld()
        if valid(world) then
          for _, system in ipairs(FindAllOf('NavigationSystemV1') or {}) do
            if valid(system) then
              local ok, sw = pcall(function() return system:GetWorld() end)
              if ok and valid(sw) and sw:GetAddress() == world:GetAddress() then system:OnNavigationBoundsUpdated(nav.volume) break end
            end
          end
        end
      end)
    end
    M.navState = nil
  end
  M.navRequestedAt = nil
  M.navReadyAt = nil
  M.candidates = nil
  M.runKey = nil
  M.nextScan = 0
  M.bossSpawned = false
  M.nextExternalScan = nil
end

local function candidateKey(spawner, row, id)
  local ok, addr = pcall(function() return spawner:GetAddress() end)
  return tostring(ok and addr or 0) .. ':' .. tostring(id)
end

local function scanCandidates(pc, run)
  local ksl = StaticFindObject('/Script/Engine.Default__KismetSystemLibrary')
  local identify = StaticFindObject('/Script/Engine.KismetSystemLibrary:GetPrimaryAssetIdFromSoftObjectReference')
  local list = {}
  if not valid(ksl) or not identify then return list end
  local modulePrefix = run and run.floorModulePrefix or nil
  local function collect(ignoreFloor)
    local out, seen, skipped = {}, 0, 0
    for _, spawner in ipairs(FindAllOf('BP_GameSpawner_C') or {}) do
      if valid(spawner) then
        seen = seen + 1
        local path = ''
        pcall(function() path = spawner:GetFullName() or '' end)
        local inFloor = ignoreFloor or not modulePrefix or modulePrefix == '/Maps/Dungeon/'
          or path:find(modulePrefix, 1, true) ~= nil
        if inFloor then
          local data
          pcall(function() data = spawner.SpawnerDataAsset end)
          if valid(data) then
            local name = data:GetFullName() or ''
            if name:find('Monster', 1, true) then
              local okArr, arr = pcall(function() return data.SpawnerItemArray end)
              if okArr and arr ~= nil then
                local n = 0
                pcall(function() n = #arr end)
                for i = 1, n do
                  local row = arr[i]
                  local id
                  pcall(function()
                    local pid = identify(ksl, row.MonsterId)
                    id = pid and pid.PrimaryAssetName and pid.PrimaryAssetName:ToString() or nil
                  end)
                  if id and id:match('^[Ii]d_Monster_') then
                    local pos
                    pcall(function() pos = spawner:K2_GetActorLocation() end)
                    if pos then
                      out[#out + 1] = {
                        spawner = spawner,
                        row = row,
                        id = id,
                        loot = row.LootDropGroupId,
                        pos = pos,
                        boss = isBossId(id),
                        key = candidateKey(spawner, row, id),
                      }
                      break
                    end
                  end
                end
              end
            end
          end
        else
          skipped = skipped + 1
        end
      end
    end
    return out, seen, skipped
  end
  local total, seen, skipped = collect(false)
  if #total == 0 then
    local retry, retrySeen = collect(true)
    if #retry > 0 then
      log('candidate floor fallback prefix=' .. tostring(modulePrefix) .. ' seen=' .. tostring(retrySeen)
        .. ' recovered=' .. tostring(#retry))
      total = retry
    end
  end
  local bossCount = 0
  for _, c in ipairs(total) do if c.boss then bossCount = bossCount + 1 end end
  log('candidates=' .. tostring(#total) .. ' bossCandidates=' .. tostring(bossCount)
    .. ' spawners=' .. tostring(seen) .. ' skippedPrefix=' .. tostring(skipped))
  return total
end

local contextModules = {}
local function attachContext(entry, m, id)
  local cls = className(m)
  local dir = rawget(_G, '__DARKERLAB_SOLO_DIR')
  if type(dir) ~= 'string' then return end
  local function module(name)
    if contextModules[name] then return contextModules[name] end
    local ok, mod = pcall(dofile, dir .. name)
    if ok and type(mod) == 'table' then
      contextModules[name] = mod
      return mod
    end
    log('context unavailable ' .. name .. ': ' .. tostring(mod))
    return nil
  end
  if id:find('Banshee', 1, true) or cls:find('Banshee', 1, true) then
    local mod = module('banshee_encounter.lua')
    if mod and type(mod.attach) == 'function' then
      local ok, handle = pcall(mod.attach, m)
      if ok and handle then
        entry.banshee = handle
        log('banshee context attached id=' .. tostring(id))
      else
        log('banshee context failed ' .. tostring(handle))
      end
    end
  elseif cls == 'BP_Lich_Common_C' or cls == 'BP_Lich_Elite_C' or id:find('Lich', 1, true) then
    local mod = module('lich_encounter.lua')
    if mod and type(mod.attach) == 'function' then
      local ok, handle = pcall(mod.attach, m)
      if ok and handle then
        entry.lich = handle
        log('lich context attached id=' .. tostring(id))
      else
        log('lich context failed ' .. tostring(handle))
      end
    end
  end
  if id == 'Id_Monster_SkeletonWarlord_Crystal' or cls == 'BP_SkeletonWarlord_Crystal_C' then
    local mod = module('warlord_crystals.lua')
    if mod and type(mod.adopt) == 'function' then
      local ok, handle, why = pcall(mod.adopt, m)
      if ok and handle then
        entry.crystal = true
        log('warlord crystal attached id=' .. tostring(id))
      else
        log('warlord crystal pending ' .. tostring(handle or why))
      end
    end
  end
end

detachContext = function(entry)
  if entry.banshee and type(entry.banshee.detach) == 'function' then pcall(entry.banshee.detach) end
  if entry.lich and type(entry.lich.detach) == 'function' then pcall(entry.lich.detach) end
  entry.banshee, entry.lich = nil, nil
end

local function spawnCandidate(entry)
  local fn = StaticFindObject('/Script/DungeonCrawler.DCGameSpawner:SpawnMonster')
  if not fn then return false, 'SpawnMonster unavailable' end
  local ok, monster = pcall(fn, entry.spawner, entry.row.MonsterId, entry.row.LootDropGroupId, nil, false)
  if not ok or not valid(monster) then return false, tostring(monster) end
  local startPos
  pcall(function() startPos = monster:K2_GetActorLocation() end)
  local actorEntry = { actor = monster, id = entry.id, boss = entry.boss, initialized = false, started = false, nextTry = 0, created = os.time(), startPos = startPos }
  M.active[#M.active + 1] = actorEntry
  M.spawned[entry.key] = true
  log('spawn id=' .. tostring(entry.id) .. ' boss=' .. tostring(entry.boss) .. ' class=' .. className(monster))
  attachContext(actorEntry, monster, entry.id)
  return true
end

local function tickMonster(entry)
  local m = entry.actor
  if not valid(m) then
    entry.gone = true
    return
  end
  local hp = health(m)
  entry.hp = hp
  if entry.initialized and hp and hp <= 0 then
    if entry.dead ~= true then
      entry.dead = true
      entry.corpseTicks = 0
      M.kills = (M.kills or 0) + 1
      log('corpse id=' .. tostring(entry.id) .. ' class=' .. className(m))
      detachContext(entry)
    end
    if not entry.lootReady and not entry.lootRejected then
      entry.corpseTicks = (entry.corpseTicks or 0) + 1
      pcall(restoreCorpseLoot, entry)
    end
    return
  end
  local now = os.time()
  if not entry.initialized and now >= (entry.nextTry or 0) then
    entry.nextTry = now + 2
    local ok, why = initializeMonster(m, entry)
    if ok then
      entry.initialized = true
      entry.nextTry = 0
      log('initialized id=' .. tostring(entry.id) .. ' handles=' .. tostring(entry.handles) .. ' hp=' .. tostring(health(m)))
      if entry.external and (entry.id == 'Id_Monster_SkeletonWarlord_Crystal' or className(m) == 'BP_SkeletonWarlord_Crystal_C')
        and not entry.crystal and os.time() >= (entry.nextCrystalTry or 0) then
        entry.nextCrystalTry = os.time() + 2
        attachContext(entry, m, entry.id)
      end
    elseif why ~= entry.lastInitWhy then
      entry.lastInitWhy = why
      log('init pending id=' .. tostring(entry.id) .. ' why=' .. tostring(why))
    end
  end
  if entry.initialized and not entry.started and now >= (entry.nextTry or 0) and now >= (M.navReadyAt or 0) then
    entry.nextTry = now + 1
    local ok, why = startMonster(m, entry)
    if ok then
      entry.started = true
      entry.nextTry = 0
      log('started id=' .. tostring(entry.id) .. ' tree=' .. tostring(entry.tree) .. ' why=' .. tostring(why))
    elseif why ~= entry.lastStartWhy then
      entry.lastStartWhy = why
      log('start pending id=' .. tostring(entry.id) .. ' why=' .. tostring(why))
    end
  end
end

local EXTERNAL_IDS = {
  Id_Monster_SkeletonWarlord_Crystal = true,
  Id_Monster_SkeletonWarlord_BonePrison = true,
  Id_Monster_SkeletonRoyalGuard = true,
  Id_Monster_SkeletonArcher_Summoned = true,
  Id_Monster_SkeletonGuardman_Summoned = true,
  Id_Monster_DeathSkull_Elite_Summoned = true,
  Id_Monster_DeathSkull_Summoned = true,
}

local function isExternalMonster(id)
  if EXTERNAL_IDS[id] then return true end
  for _, name in ipairs(BOSS_NAMES) do
    if id:find(name, 1, true) then return true end
  end
  return false
end

local function resolveWeak(value)
  local actor = unwrap(value)
  if not valid(actor) and actor then
    local ok, resolved = pcall(function() return actor:Get() end)
    if ok then actor = resolved end
  end
  return actor
end

local function adoptExternal(m, id, tracked, worldAddress, dynamicOnly)
  if not valid(m) then return end
  if not actorInWorld(m, worldAddress) and not actorOnCurrentFloor(m) then return end
  local okAddr, address = pcall(function() return m:GetAddress() end)
  if not okAddr or not address or tracked[address] then return end
  pcall(function()
    local mid = m.MonsterId
    if valid(mid) and mid.PrimaryAssetName then id = mid.PrimaryAssetName:ToString() end
  end)
  if type(id) ~= 'string' or not id:match('^[Ii]d_Monster_') or not isExternalMonster(id) then return end
  if dynamicOnly and not EXTERNAL_IDS[id] then return end
  local pos
  pcall(function() pos = m:K2_GetActorLocation() end)
  local entry = {
    actor = m, id = id, boss = isBossId(id), initialized = false, started = false,
    nextTry = 0, created = os.time(), startPos = pos, external = true,
  }
  M.active[#M.active + 1] = entry
  tracked[address] = true
  log('external spawn id=' .. id .. ' class=' .. className(m) .. ' boss=' .. tostring(entry.boss))
  attachContext(entry, m, id)
end

local function scanExternal(pc)
  local player = pc and pc.Pawn or nil
  if not valid(player) then return end
  local worldAddress = currentWorldAddress()
  local tracked = {}
  for _, entry in ipairs(M.active) do
    local m = entry.actor
    if valid(m) then
      local okAddr, addr = pcall(function() return m:GetAddress() end)
      if okAddr and addr then tracked[addr] = true end
    end
  end
  for _, spawner in ipairs(FindAllOf('BP_GameSpawner_C') or {}) do
    if valid(spawner) then
      local actors = spawner.SpawnedActors
      if actors then
        for i = 1, #actors do
          local actor = resolveWeak(actors[i])
          if valid(actor) then adoptExternal(actor, nil, tracked, worldAddress) end
        end
      end
    end
  end
  for _, actor in ipairs(FindAllOf('DCMonsterBase') or {}) do
    if valid(actor) then adoptExternal(actor, nil, tracked, worldAddress, true) end
  end
end

local function bossNeedsExternalScan()
  for _, entry in ipairs(M.active) do
    local id = tostring(entry.id or '')
    if valid(entry.actor) and (id:find('SkeletonWarlord', 1, true) or id:find('Lich', 1, true)) then return true end
  end
  return false
end

function M.tick(H, pc)
  local run = Session.run
  local worldPhase = Session.phaseOf(Session.worldName(pc))
  if not run or worldPhase ~= 'dungeon' then
    if M.runKey ~= nil or #M.active > 0 then cleanup() end
    return
  end
  local state = H and H.state and H.state() or nil
  if state and state.phase == 'loading' then return end
  if state and (state.phase == 'returning' or state.phase == 'death') then
    cleanup()
    return
  end
  local floorKey = tostring(run.run) .. ':' .. tostring(run.floor or 1)
  if M.runKey ~= floorKey then
    if #M.active > 0 then cleanup() end
    M.runKey = floorKey
    M.candidates = nil
    M.spawned = {}
    M.nextScan = 0
    M.bossSpawned = false
    M.navRequestedAt = nil
    M.navReadyAt = nil
    M.nextExternalScan = nil
  end
  if not M.candidates then
    M.candidates = scanCandidates(pc, run)
    M.nextScan = 0
  end
  local now = os.time()
  if M.nextScan <= now then
    M.nextScan = now + 1
    local player = pc and pc.Pawn or nil
    if valid(player) then
      setupNavigation(pc)
      local at = player:K2_GetActorLocation()
      local closest = {}
      for _, entry in ipairs(M.candidates) do
        if not M.spawned[entry.key] then
          local dx, dy, dz = entry.pos.X - at.X, entry.pos.Y - at.Y, entry.pos.Z - at.Z
          local distance = math.sqrt(dx * dx + dy * dy + dz * dz)
          local limit = entry.boss and 12000 or SPAWN_RADIUS
          if distance <= limit then
            closest[#closest + 1] = { entry = entry, distance = distance }
          end
        end
      end
      table.sort(closest, function(a, b) return a.distance < b.distance end)
      local spawnedNow = 0
      if not M.bossSpawned then
        local bestBoss, bestBossDistance = nil, math.huge
        for _, candidate in ipairs(M.candidates) do
          if candidate.boss and not M.spawned[candidate.key] then
            local dx, dy, dz = candidate.pos.X - at.X, candidate.pos.Y - at.Y, candidate.pos.Z - at.Z
            local distance = math.sqrt(dx * dx + dy * dy + dz * dz)
            if distance < bestBossDistance then
              bestBoss, bestBossDistance = candidate, distance
            end
          end
        end
        if bestBoss and #M.active < ACTIVE_LIMIT then
          M.bossSpawned = true
          local ok, err = spawnCandidate(bestBoss)
          if ok then
            spawnedNow = spawnedNow + 1
            log('boss selected id=' .. tostring(bestBoss.id) .. ' distance=' .. tostring(math.floor(bestBossDistance)))
          else
            M.spawned[bestBoss.key] = true
            log('boss spawn failed id=' .. tostring(bestBoss.id) .. ' error=' .. tostring(err))
          end
        end
      end
      for _, item in ipairs(closest) do
        if #M.active >= ACTIVE_LIMIT then break end
        if spawnedNow >= 3 then break end
        if not M.spawned[item.entry.key] then
          local ok, err = spawnCandidate(item.entry)
          if ok then spawnedNow = spawnedNow + 1 else
            M.spawned[item.entry.key] = true
            log('spawn failed id=' .. tostring(item.entry.id) .. ' error=' .. tostring(err))
          end
        end
      end
    end
  end
  if now >= (M.nextExternalScan or 0) and bossNeedsExternalScan() then
    M.nextExternalScan = now + 1
    scanExternal(pc)
  end
  local remaining = {}
  for _, entry in ipairs(M.active) do
    if not entry.gone then
      tickMonster(entry)
      if not entry.gone then remaining[#remaining + 1] = entry end
    end
  end
  M.active = remaining
end

function M.rewardSummary()
  return { kills = tonumber(M.kills) or 0 }
end

function M.status()
  local alive, corpses = 0, 0
  for _, entry in ipairs(M.active) do
    if entry.dead then corpses = corpses + 1 else alive = alive + 1 end
  end
  return { alive = alive, corpses = corpses, total = #M.active, candidates = M.candidates and #M.candidates or 0 }
end

return M
