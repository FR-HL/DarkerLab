-- Lich curse context ported from the 162 offline_lich_encounter.
-- Keeps the original curse mark ability gate, locks overlapping curse casts,
-- tunes the original curse damage assets to 40% and renders the native foot
-- circle effects; it never writes boss HP or phase tags.
local M = {}

local Scheduler = assert(_G.__DARKERLAB_SCHEDULER, 'scheduler unavailable')

local effectFolder = '/Game/DungeonCrawler/Data/Generated/V2/Monster/MonsterEffect/'
local abilityFolder = '/Game/DungeonCrawler/Data/Generated/V2/Monster/MonsterAbility/'
local fxFolder = '/Game/DungeonCrawler/FX/Monster/Lich/Curse/Mark/'
local curses = {
  { name = 'Gathering', particle = 'FXS_Lich_CurseOfGathering_Mark_001', damage = { -950, -500, -150, -50, -25 } },
  { name = 'Isolation', particle = 'FXS_Lich_CurseOfIsolation_Mark', damage = { -500, -700, -900, -1500, -2500 } },
}
local damageFields = {
  'ExecAddHealthByMaxHealthRatio', 'ExecAddHealthByCurHealthRatio', 'ExecHealthCostByMaxHealthRatio',
  'ExecMagicalDamageBase', 'ExecPhysicalDamageBase', 'ExecPrimitiveCalcAdd',
}
local markEvents = {
  GA_Lich_CurseOfGathering_Mark_C = 'Ability.Monster.Skill.Eight.On',
  GA_Lich_CurseOfIsolation_Mark_C = 'Ability.Monster.Skill.Nine.On',
}

local function log(message)
  local bridge = rawget(_G, '__SOLO_BRIDGE')
  if type(bridge) == 'table' and type(bridge.log) == 'function' then
    bridge.log('[LICH] ' .. tostring(message))
  else
    print('[LICH] ' .. tostring(message))
  end
end

local function valid(object)
  local runtime = rawget(_G, '__DARKERLAB_RUNTIME')
  return runtime and runtime.valid(object) or false
end

local function unwrap(object)
  local ok, value = pcall(function() return object:get() end)
  if ok and value ~= nil then return value end
  return object
end

local function className(actor)
  local ok, name = pcall(function() return actor:GetClass():GetFName():ToString() end)
  return ok and name or ''
end

local function tag(name)
  return { TagName = require('UEHelpers').FindOrAddFName(name) }
end

local function asset(path)
  local tries = { path }
  local name = path:match('([^/]+)$')
  if name and not path:find('%.') then tries[#tries + 1] = path .. '.' .. name end
  local package = path:match('^([^%.]+)')
  if package and package ~= path and name then tries[#tries + 1] = package .. '.' .. name end
  for _, candidate in ipairs(tries) do
    local value = StaticFindObject(candidate)
    if valid(value) then return value end
    local ok, loaded = pcall(LoadAsset, candidate)
    if ok and valid(loaded) then return loaded end
  end
  return nil
end

function M.curseGate()
  local owner, opensAt, icon, detonated
  return function(ability, event, mark, now, alreadyMarked)
    if event == mark then
      if alreadyMarked or opensAt and now < opensAt then return false end
      owner, opensAt, icon, detonated = ability, now + 5, false, false
    elseif event == 'Event.Spell.Fire' then
      if owner ~= ability or icon or now >= opensAt then return false end
      icon = true
    elseif event:match('^Event%.Attack%.Hit%.0[1-5]$') then
      if owner ~= ability or detonated then return false end
      detonated = true
    end
    return true
  end
end

function M.attach(boss)
  if not valid(boss) then return nil end
  if rawget(_G, '__SOLO_LICH_ACTIVE') then return rawget(_G, '__SOLO_LICH_ACTIVE') end
  local okUE, UE = pcall(require, 'UEHelpers')
  local pc = okUE and UE.GetPlayerController and UE.GetPlayerController() or nil
  local pawn = pc and pc.Pawn or nil
  if not valid(pawn) then log('player unavailable'); return nil end
  local lib = StaticFindObject('/Script/DungeonCrawler.Default__DCAbilitySystemBlueprintLibrary')
  if not valid(lib) then log('GAS library unavailable'); return nil end
  local game = StaticFindObject('/Script/Engine.Default__GameplayStatics')
  local owner = boss:GetAddress()
  local hooks, changes, curseLocks, marks = {}, {}, {}, {}
  local closed, timer = false, nil

  local function living()
    return not closed and valid(boss) and not boss.bIsDead and valid(pawn) and not pawn.bIsDead
  end

  local function restoreLocks()
    for i = #curseLocks, 1, -1 do
      local change = curseLocks[i]
      if valid(change.cdo) then change.cdo[change.field].GameplayTags = change.original end
    end
    curseLocks = {}
  end

  local function restoreDamage()
    for i = #changes, 1, -1 do
      local row = changes[i]
      if valid(row.asset) then
        if row.item then
          row.asset.Item[row.field] = row.before
        else
          row.asset[row.field] = row.before
          if valid(row.asset.CachedDataMap) then pcall(function() row.asset.CachedDataMap:Empty() end) end
        end
      end
    end
    changes = {}
  end

  local function lockCurses()
    local lockName = 'State.Monster.Debuff.Lich.CurseOfGathering'
    local markAsset = asset(effectFolder .. 'Id_MonsterEffect_LichCurseOfGathering_Mark.Id_MonsterEffect_LichCurseOfGathering_Mark')
    if not valid(markAsset) then error('Lich curse mark asset unavailable') end
    local grant = markAsset.GrantedTags and unwrap(markAsset.GrantedTags[1])
    if not (grant and grant.TagName and grant.TagName:ToString() == lockName) then
      error('Native Lich curse tag unavailable')
    end
    local lock = tag(lockName)
    local function add(cdo, field)
      local values = cdo[field].GameplayTags
      local original = {}
      for i = 1, #values do
        local value = unwrap(values[i])
        original[i] = { TagName = value.TagName }
        if value.TagName and value.TagName:ToString() == lockName then return end
      end
      local updated = { table.unpack(original) }
      updated[#updated + 1] = lock
      changes[#changes + 1] = { cdo = cdo, field = field, original = original }
      cdo[field].GameplayTags = updated
      if #cdo[field].GameplayTags ~= #updated then error('Could not set Lich curse activation tags') end
    end
    for _, curse in ipairs(curses) do
      for _, suffix in ipairs({ '', '_Mark' }) do
        local id = 'Id_MonsterAbility_LichCurseOf' .. curse.name .. suffix
        local value = asset(abilityFolder .. id .. '.' .. id)
        local cdo = valid(value) and valid(value.Class) and value.Class:GetCDO() or nil
        if not valid(cdo) then error('Lich curse ability CDO unavailable: ' .. id) end
        add(cdo, 'ActivationBlockedTags')
        if suffix == '_Mark' then add(cdo, 'ActivationOwnedTags') end
      end
    end
  end

  local function tuneDamage()
    for _, curse in ipairs(curses) do
      for i, stock in ipairs(curse.damage) do
        local id = 'Id_MonsterEffect_LichCurseOf' .. curse.name .. '_Damage' .. i
        local design = asset(effectFolder .. id .. '.' .. id)
        if not valid(design) then error('Lich curse damage asset unavailable: ' .. id) end
        local field
        for _, name in ipairs(damageFields) do
          if tonumber(design[name]) == stock then field = name; break end
        end
        if not field then error('Unexpected native Lich curse damage ' .. id) end
        local value = math.ceil(stock * 0.4)
        changes[#changes + 1] = { asset = design, field = field, before = stock }
        design[field] = value
        if design[field] ~= value then error('Lich curse damage write failed ' .. id) end
        local rawV1 = design.V1Data
        local v1 = rawV1
        local okUnwrap, unwrapped = pcall(function() return rawV1:get() end)
        if okUnwrap and valid(unwrapped) then v1 = unwrapped end
        local legacyPath
        local pathOk, pathError = pcall(function()
          legacyPath = v1:GetObjectID():GetAssetPathName():ToString()
        end)
        local legacy = legacyPath and asset(legacyPath) or nil
        if not valid(legacy) and valid(v1) then legacy = v1 end
        if valid(legacy) and legacy.Item and legacy.Item[field] == stock then
          changes[#changes + 1] = { asset = legacy, field = field, before = stock, item = true }
          legacy.Item[field] = value
          if legacy.Item[field] ~= value then error('Lich curse legacy damage write failed ' .. id) end
        end
        if valid(design.CachedDataMap) then pcall(function() design.CachedDataMap:Empty() end) end
      end
    end
  end

  local locksReady, lockError = pcall(lockCurses)
  if not locksReady then restoreLocks(); log('curse lock failed ' .. tostring(lockError)) end

  local damageReady, damageError = pcall(tuneDamage)
  if not damageReady then restoreDamage(); log('curse damage tune failed ' .. tostring(damageError)) end

  local passCurse = M.curseGate()
  local prefix = 'State.Monster.Debuff.Lich.CurseOf'
  local gathering = tag(prefix .. 'Gathering')
  local isolation = tag(prefix .. 'Isolation')
  local gatePath = '/Script/DungeonCrawler.DCGameplayAbilityBase:ApplyEffectContainer'
  local gateOk, gatePre, gatePost = pcall(function()
    return RegisterHook(gatePath, function(ctx, rawTag)
      local ok, why = pcall(function()
        local ability = unwrap(ctx)
        if not valid(ability) or not living() then return end
        local mark = markEvents[className(ability)]
        if not mark then return end
        local caster = ability:GetAvatarActorFromActorInfo()
        if not valid(caster) or caster:GetAddress() ~= owner then return end
        local container = unwrap(rawTag)
        if not valid(container) or not container.TagName then return end
        local event = container.TagName:ToString()
        local already = event == mark
          and (lib:HasMatchingGameplayTag(pawn, gathering) or lib:HasMatchingGameplayTag(pawn, isolation))
        local now = 0
        if valid(game) then pcall(function() now = game:GetTimeSeconds(boss) end) end
        if not passCurse(ability:GetAddress(), event, mark, now, already) then
          container.TagName = gathering.TagName
          if event == mark then log('overlapping curse blocked ' .. className(ability)) end
        elseif event == mark then
          log('curse window opened ' .. className(ability))
        end
      end)
      if not ok then log('curse gate failed ' .. tostring(why)) end
    end)
  end)
  if gateOk then
    hooks[#hooks + 1] = { gatePath, gatePre, gatePost }
  else
    log('curse gate unavailable ' .. tostring(gatePre))
  end

  for _, curse in ipairs(curses) do
    marks[#marks + 1] = {
      name = curse.name,
      particle = curse.particle,
      tag = tag('State.Monster.Debuff.Lich.CurseOf' .. curse.name),
    }
  end

  local particles = StaticFindObject('/Script/Niagara.Default__NiagaraFunctionLibrary')
  local spawnParticle = StaticFindObject('/Script/Niagara.NiagaraFunctionLibrary:SpawnSystemAttached')
  local noneName = UE and UE.FindOrAddFName and UE.FindOrAddFName('None') or nil

  local function renderMarks()
    if not valid(particles) or not valid(spawnParticle) or not noneName then return end
    for _, mark in ipairs(marks) do
      local active = lib:HasMatchingGameplayTag(pawn, mark.tag) and not pawn.bIsDead
      if active and not valid(mark.fx) then
        local effect = asset(fxFolder .. mark.particle .. '.' .. mark.particle)
        if valid(effect) then
          local offset = -pawn.CapsuleComponent:GetScaledCapsuleHalfHeight() + 3
          local fx = spawnParticle(particles, effect, pawn.RootComponent, noneName,
            { X = 0, Y = 0, Z = offset }, { Pitch = 0, Yaw = 0, Roll = 0 }, 0, false, false, 0, false)
          if valid(fx) then
            mark.fx = fx
            local radius = boss['Curse Explosion Radius']
            if type(radius) == 'number' then
              pcall(function() fx:SetVariableFloat(UE.FindOrAddFName('OuterRadius'), radius) end)
            end
            pcall(function() fx:Activate(true) end)
            log('foot circle ' .. mark.name)
          end
        end
      elseif not active and valid(mark.fx) then
        pcall(function() mark.fx:K2_DestroyComponent(pawn) end)
        mark.fx = nil
      end
    end
  end

  local active = {
    detach = function()
      if closed then return end
      closed = true
      if timer then pcall(Scheduler.cancel, timer); timer = nil end
      for _, hook in ipairs(hooks) do pcall(UnregisterHook, table.unpack(hook)) end
      hooks = {}
      for _, mark in ipairs(marks) do
        if valid(mark.fx) then pcall(function() mark.fx:K2_DestroyComponent(pawn) end) end
        mark.fx = nil
      end
      restoreLocks()
      restoreDamage()
      if rawget(_G, '__SOLO_LICH_ACTIVE') == active then rawset(_G, '__SOLO_LICH_ACTIVE', nil) end
      log('context detached owner=' .. tostring(owner))
    end,
  }
  rawset(_G, '__SOLO_LICH_ACTIVE', active)
  timer = Scheduler.loop(100, function()
    if not living() then active.detach(); return true end
    local ok, why = pcall(renderMarks)
    if not ok then log('runtime ' .. tostring(why)) end
  end)
  log(('context attached hooks=%d owner=%s locks=%s damage=%s'):format(#hooks, tostring(owner),
    tostring(locksReady), tostring(damageReady)))
  return active
end

return M
