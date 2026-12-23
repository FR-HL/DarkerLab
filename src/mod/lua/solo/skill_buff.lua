-- Finish native buff-wait skills (for example QuickFire) when the offline
-- server-end event never arrives. Only original ability-end and cooldown
-- effect entry points are used; the duration comes from the native status
-- effect asset when CurSkillDataList carries no runtime duration.
return function(env)
  local log = assert(env.log, 'log required')
  local handled = {}
  local pending = {}
  local lastFailure

  local function read(fn)
    local ok, value = pcall(fn)
    if ok then return value end
  end
  local function valid(object)
    return read(function() return object and object:IsValid() end) == true
  end
  local function fullName(object)
    return read(function() return object:GetFullName() end) or ''
  end
  local function address(object)
    return read(function() return object:GetAddress() end)
  end
  local function shortOf(name)
    if type(name) ~= 'string' then return nil end
    return name:match('GA_([%w_]+)_C$') or name:match('GA_([%w_]+)$')
  end
  local function arrayLen(value)
    if value == nil then return 0 end
    local ok, count = pcall(function() return #value end)
    if ok and type(count) == 'number' then return count end
    return 0
  end
  local function each(list, fn)
    local count = arrayLen(list)
    for i = 1, math.min(count, 512) do
      local raw = list[i]
      local ok, value = pcall(function() return raw:get() end)
      fn(ok and value or raw)
    end
  end
  local function tagName(value)
    local tag = read(function() return value.TagName end)
    return tag and read(function() return tag:ToString() end) or nil
  end
  local function fname(text)
    return require('UEHelpers').FindOrAddFName(text)
  end

  local function skillRow(pawn, short)
    local skill = read(function() return pawn.SkillComponent end)
    local list = skill and read(function() return skill.CurSkillDataList end)
    if list == nil then return nil end
    local count = arrayLen(list)
    for i = 1, math.min(count, 32) do
      local row = list[i]
      local skillTag = read(function() return row.SkillTag end)
      local cooldownTag = read(function() return row.CooldownTag end)
      local skillName = tagName(skillTag)
      local cooldownName = tagName(cooldownTag)
      if (skillName and skillName:find(short, 1, true))
        or (cooldownName and cooldownName:find(short, 1, true)) then
        return row, skillTag, cooldownTag
      end
    end
  end

  local function durationMs(pawn, short)
    local row = skillRow(pawn, short)
    if row then
      local max = tonumber(read(function() return row.MaxDuration end)) or 0
      local remain = tonumber(read(function() return row.RemainDuration end)) or 0
      local ms = max > 0 and max or remain
      if ms > 0 then
        if ms < 100 then ms = ms * 1000 end
        return ms, 'skill-row'
      end
    end
    local id = 'Id_ActorStatusEffect_' .. short
    local path = '/Game/DungeonCrawler/Data/Generated/V2/ActorStatus/StatusEffect/' .. id .. '.' .. id
    local asset = read(function() return StaticFindObject(path) end)
    if not valid(asset) then
      local ok, loaded = pcall(function() return LoadAsset(path) end)
      if ok then asset = loaded end
    end
    local ms = asset and tonumber(read(function() return asset.duration end)) or nil
    if ms and ms > 0 then
      if ms < 100 then ms = ms * 1000 end
      return ms, 'status-asset'
    end
    return nil
  end

  local function applyCooldown(pawn, abilityName)
    local short = shortOf(abilityName)
    if not short or not valid(pawn) then return false end
    local lib = StaticFindObject('/Script/DungeonCrawler.Default__DCAbilitySystemBlueprintLibrary')
    local apply = StaticFindObject('/Script/DungeonCrawler.DCAbilitySystemBlueprintLibrary:ApplyGameplayEffectByIds')
    if not valid(lib) or not valid(apply) then return false end
    local nameOf = fname
    for _, suffix in ipairs({ '_Cooldown', '_StackCooldown' }) do
      local effectName = 'Id_SkillEffect_' .. short .. suffix
      local ok, result = pcall(function()
        return apply(lib, pawn, {
          {
            PrimaryAssetType = { Name = nameOf('DesignDataGameplayEffect') },
            PrimaryAssetName = nameOf(effectName),
          },
        }, pawn)
      end)
      if ok and type(result) == 'table' and #result > 0 then
        for i = 1, #result do
          local raw = result[i]
          local unwrapped, handle = pcall(function() return raw:get() end)
          if unwrapped then raw = handle end
          if type(raw.Handle) == 'number' and raw.Handle > 0 then
            log('RELEASE cooldown ' .. effectName .. ' handle=' .. tostring(raw.Handle))
            return true
          end
        end
      end
    end
    log('cooldown unavailable ' .. tostring(abilityName))
    return false
  end

  local function stripCastEffects(pawn, short)
    local asc = read(function() return pawn.AbilitySystemComponent end)
    if not valid(asc) then return 0 end
    local lib = StaticFindObject('/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary')
    local getEffect = StaticFindObject('/Script/GameplayAbilities.AbilitySystemBlueprintLibrary:GetGameplayEffectFromActiveEffectHandle')
    local getGranted = StaticFindObject('/Script/GameplayAbilities.AbilitySystemBlueprintLibrary:GetGameplayEffectGrantedTags')
    local getOwned = StaticFindObject('/Script/DungeonCrawler.DCAbilitySystemBlueprintLibrary:GetOwnedGameplayTags')
    local removed = 0
    local function matches(name)
      if type(name) ~= 'string' then return false end
      return name == 'State.Character.Act.Skill.Activate'
        or name == 'State.Character.Act.Skill.Animating'
        or name:find('LocalState.Character.Act.Attack.Disabled.', 1, true) == 1
        or name == 'State.Character.Skill.Cooldown.' .. short
    end
    if valid(lib) and valid(getEffect) and valid(getGranted) then
      local ok, handles = pcall(function() return asc:GetActiveEffects({}) end)
      if ok and handles then
        for i = 1, arrayLen(handles) do
          local raw = handles[i]
          local unwrapped, handle = pcall(function() return raw:get() end)
          if unwrapped then raw = handle end
          local effect = getEffect(lib, raw)
          if effect then
            local okTags, tags = pcall(function() return getGranted(lib, effect:GetClass()) end)
            if okTags and tags then
              local found = false
              each(tags.GameplayTags, function(tag)
                if matches(tagName(tag)) then found = true end
              end)
              if found and raw.Handle then
                if pcall(function() asc:RemoveActiveGameplayEffect({ Handle = raw.Handle }, -1) end) then
                  removed = removed + 1
                end
              end
            end
          end
        end
      end
    end
    if valid(lib) and valid(getOwned) then
      local ok, out = pcall(function()
        local result = {}
        getOwned(lib, pawn, result)
        return result
      end)
      if ok and out and out.GameplayTags then
        each(out.GameplayTags, function(tag)
          local name = tagName(tag)
          if name == 'State.Character.Act.Skill.Activate'
            or name == 'State.Character.Act.Skill.Animating'
            or (type(name) == 'string' and name:find('LocalState.Character.Act.Attack.Disabled.', 1, true) == 1) then
            pcall(function() asc:RemoveLooseGameplayTag(tag) end)
          end
        end)
      end
    end
    return removed
  end

  local function processPending()
    local now = os.clock()
    for index = #pending, 1, -1 do
      local entry = pending[index]
      if now >= entry.due then
        table.remove(pending, index)
        if valid(entry.pawn) then
          applyCooldown(entry.pawn, entry.name)
        end
        handled[entry.id] = nil
      end
    end
  end

  local function processAbility(pawn, ability, short)
    local row, skillTag, cooldownTag = skillRow(pawn, short)
    local buffTag = read(function() return ability.SkillBuffTag end)
    if not row or not skillTag or not cooldownTag or buffTag == nil then return false end
    local ms, source = durationMs(pawn, short)
    if not ms or ms <= 0 then
      if lastFailure ~= short then
        lastFailure = short
        log('duration missing ' .. tostring(short))
      end
      return true
    end
    local asc = read(function() return pawn.AbilitySystemComponent end)
    if not valid(asc) then return true end
    local specs = read(function() return asc.ActivatableAbilities and asc.ActivatableAbilities.Items end)
    if not specs then return true end
    local endAbility = StaticFindObject('/Script/GameplayAbilities.GameplayAbility:K2_EndAbility')
    local endLocally = StaticFindObject('/Script/GameplayAbilities.GameplayAbility:K2_EndAbilityLocally')
    local did = false
    local count = arrayLen(specs)
    for i = 1, math.min(count, 512) do
      local spec = specs[i]
      local active = tonumber(read(function() return spec.ActiveCount end)) or 0
      if active > 0 then
        local specAbility = read(function() return spec.Ability end)
        if valid(specAbility) and fullName(specAbility) == fullName(ability) then
          for _, field in ipairs({ 'NonReplicatedInstances', 'ReplicatedInstances' }) do
            local instances = read(function() return spec[field] end)
            each(instances, function(instance)
              if valid(instance) then
                local id = tostring(address(instance) or fullName(instance))
                if not handled[id] then
                  handled[id] = true
                  did = true
                  local okAct, resultAct = pcall(function()
                    return instance:ServerOnSkillActivate(skillTag, cooldownTag)
                  end)
                  log('ServerOnSkillActivate ' .. short .. ' skill=' .. tostring(tagName(skillTag))
                    .. ' cooldown=' .. tostring(tagName(cooldownTag))
                    .. ' ok=' .. tostring(okAct) .. ' result=' .. tostring(resultAct))
                  if valid(endLocally) then pcall(function() endLocally(instance) end) end
                  if valid(endAbility) then pcall(function() endAbility(instance) end) end
                  local stripped = stripCastEffects(pawn, short)
                  local abilityName = fullName(ability)
                  log('end ' .. short .. ' duration=' .. tostring(ms) .. ' source=' .. source
                    .. ' stripped=' .. tostring(stripped) .. ' instance=' .. id)
                  pending[#pending + 1] = {
                    due = os.clock() + ms / 1000,
                    pawn = pawn,
                    name = abilityName,
                    id = id,
                  }
                end
              end
            end)
          end
        end
      end
    end
    return did
  end

  local function tick(pawn)
    processPending()
    if not valid(pawn) then return false end
    local asc = read(function() return pawn.AbilitySystemComponent end)
    if not valid(asc) then return false end
    if read(function() return asc.bGASInitilized end) ~= true then return false end
    local specs = read(function() return asc.ActivatableAbilities and asc.ActivatableAbilities.Items end)
    if not specs then return false end
    local found = false
    local count = arrayLen(specs)
    for i = 1, math.min(count, 512) do
      local spec = specs[i]
      local active = tonumber(read(function() return spec.ActiveCount end)) or 0
      if active > 0 then
        local ability = read(function() return spec.Ability end)
        if valid(ability) then
          local name = fullName(ability)
          local lower = name:lower()
          if lower:find('/skill/', 1, true)
            and not lower:find('passive', 1, true)
            and not lower:find('/perk/', 1, true) then
            local short = shortOf(name)
            if short and processAbility(pawn, ability, short) then found = true end
          end
        end
      end
    end
    return found
  end

  return { tick = tick }
end
