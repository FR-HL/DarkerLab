-- Banshee phase context ported from the 162 offline_banshee_encounter.
-- Only installs observation hooks and corrects the native hide-charge landing
-- and scream timer from the same ability assets; it never writes boss HP,
-- phase tags or death state.
local M = {}

local function log(message)
  local bridge = rawget(_G, '__SOLO_BRIDGE')
  if type(bridge) == 'table' and type(bridge.log) == 'function' then
    bridge.log('[BANSHEE] ' .. tostring(message))
  else
    print('[BANSHEE] ' .. tostring(message))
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

local function isA(object, baseName)
  if not valid(object) then return false end
  local ok, matched = pcall(function()
    local class = object:GetClass()
    for _ = 1, 32 do
      if not valid(class) then return false end
      if class:GetFName():ToString() == baseName then return true end
      class = class:GetSuperStruct()
    end
    return false
  end)
  return ok and matched == true
end

local function point(x, y, z)
  return { X = x, Y = y, Z = z }
end

local function support(pawn, skipOwner, complex)
  local trace = StaticFindObject('/Script/Engine.Default__KismetSystemLibrary')
  local color = { R = 0, G = 0, B = 0, A = 0 }
  return function(from, to, ignore, minNormal)
    local ignored = {}
    for _, actor in ipairs(ignore or {}) do ignored[#ignored + 1] = actor end
    for _ = 1, 4 do
      local hit = {}
      if not trace:LineTraceSingle(pawn, from, to, 0, complex == true, ignored, 0, hit, true, color, color, 0)
        or not hit.bBlockingHit then return nil end
      local component = hit.Component:Get()
      local owner = component and component:IsValid() and component:GetOwner()
      if owner and owner:IsValid() and (owner:IsA('/Script/Engine.PhysicsVolume') or skipOwner and skipOwner(owner)) then
        ignored[#ignored + 1] = owner
      elseif hit.ImpactNormal.Z >= minNormal then
        return hit
      else
        return nil
      end
    end
  end
end

local abilityFolder = '/Game/DungeonCrawler/Characters/Monster/Banshee/GameplayAbility/Banshee/'
local actorLocation = '/Script/Engine.Actor:K2_SetActorLocation'
local hideEnd = abilityFolder .. 'GA_Banshee_HideAttack.GA_Banshee_HideAttack_C:K2_OnEndAbility'
local screamEvent = abilityFolder .. 'GA_Banshee_Scream_Parent.GA_Banshee_Scream_Parent_C:EventReceived_8A46769A4702E4B2EF1A1A9FB6AC6AF1'
local screamInterval = 0.5
local hideMontage = 'AM_Banshee_Weak_Hide'

function M.attach(boss)
  if not valid(boss) then return nil end
  if rawget(_G, '__SOLO_BANSHEE_ACTIVE') then return rawget(_G, '__SOLO_BANSHEE_ACTIVE') end

  local owner = boss:GetAddress()
  local home = boss:K2_GetActorLocation()
  local capsule = boss.CapsuleComponent
  local radius, half = capsule:GetScaledCapsuleRadius(), capsule:GetScaledCapsuleHalfHeight()
  local profile = capsule:GetCollisionProfileName()
  local system = StaticFindObject('/Script/Engine.Default__KismetSystemLibrary')
  local trace = support(boss, function(actor) return isA(actor, 'DCCharacterBase') end)
  local hooks = {}
  local closed = false
  local paced = {}
  local lastScreamError

  local homeZ = home.Z
  local homeFloor = trace(point(home.X, home.Y, homeZ + 55), point(home.X, home.Y, homeZ - 240), { boss }, 0.65)
  local height = homeFloor and homeZ - homeFloor.ImpactPoint.Z or half + 4
  height = math.max(half + 3, math.min(half + 100, height))

  local function living()
    return not closed and valid(boss) and not boss.bIsDead
  end

  local function bind(path, callback)
    local ok, pre, post = pcall(function()
      if path:sub(1, 6) == '/Game/' and not valid(StaticFindObject(path)) then
        LoadAsset(path:match('^([^:]+)'))
      end
      return RegisterHook(path, callback)
    end)
    if ok then
      hooks[#hooks + 1] = { path, pre, post }
    else
      log('hook unavailable ' .. path .. ' ' .. tostring(pre))
    end
  end

  local function ownsAbility(ability)
    if not valid(ability) or not living() then return false end
    local actor = ability:GetAvatarActorFromActorInfo()
    return valid(actor) and actor:GetAddress() == owner
  end

  local function findLanding(x, y, ignore)
    local hit = trace(point(x, y, homeZ + 210), point(x, y, homeZ - 450), ignore, 0.65)
    if not hit then return nil end
    local at = point(x, y, hit.ImpactPoint.Z + height)
    if not system:CapsuleTraceSingleByProfile(boss, at, at, radius, half, profile, false, ignore, 0, {}, true,
      { R = 0, G = 0, B = 0, A = 0 }, { R = 0, G = 0, B = 0, A = 0 }, 0) then return at end
  end

  bind(actorLocation, function(ctx, location)
    local actor = unwrap(ctx)
    if not actor or actor:GetAddress() ~= owner or not living() then return end
    local montage = boss:GetCurrentMontage()
    if not valid(montage) or montage:GetFName():ToString() ~= hideMontage then return end
    local ok, why = pcall(function()
      local target = unwrap(location)
      local pawn = require('UEHelpers').GetPlayerController().Pawn
      local ignore = { boss }
      if valid(pawn) then ignore[#ignore + 1] = pawn end
      local at = findLanding(target.X, target.Y, ignore)
      if not at then
        local previous = boss:K2_GetActorLocation()
        for _, fraction in ipairs({ 0.75, 0.5, 0.25 }) do
          local x = previous.X + (target.X - previous.X) * fraction
          local y = previous.Y + (target.Y - previous.Y) * fraction
          at = findLanding(x, y, ignore)
          if at then break end
        end
        at = at or previous
      end
      if math.abs(at.Z - target.Z) > 12 or at.X ~= target.X or at.Y ~= target.Y then
        target.X, target.Y, target.Z = at.X, at.Y, at.Z
        log('native hide charge landing corrected')
      end
    end)
    if not ok then log('hide landing check ' .. tostring(why)) end
  end)

  bind(hideEnd, function(ctx)
    local ability = unwrap(ctx)
    if not ownsAbility(ability) then return end
    local montage = boss:GetCurrentMontage()
    if valid(montage) and montage:GetFName():ToString() ~= hideMontage then return end
    local mesh = boss.Mesh
    local hidden = boss.bHidden or valid(mesh) and (mesh.bHiddenInGame or not mesh:IsVisible())
    local handles = ability['Hide Effect Handle']
    local asc = boss.AbilitySystemComponent
    local removed = false
    for i = #handles, 1, -1 do
      local handle = unwrap(handles[i])
      if type(handle.Handle) == 'number' and handle.Handle >= 0 then
        removed = asc:RemoveActiveGameplayEffect({ Handle = handle.Handle }, -1) or removed
      end
    end
    if hidden then
      boss:SetActorHiddenInGame(false)
      if valid(mesh) then mesh:SetHiddenInGame(false, false); mesh:SetVisibility(true, false) end
    end
    if hidden or removed then log('native hide appearance restored at ability end') end
  end)

  bind(screamEvent, function(ctx)
    local ability = unwrap(ctx)
    if not ownsAbility(ability) then return end
    local ok, why = pcall(function()
      local old = unwrap(ability['Apply Effect TimerHandle'])
      local oldId = old.Handle
      if type(oldId) ~= 'number' or oldId <= 0 or paced[ability:GetAddress()] == oldId
        or not system:K2_IsTimerActiveHandle(ability, old) then return end
      -- Keep the original handler and let OnEndAbility clear the replacement handle.
      local timer = system:K2_SetTimer(ability, 'Apply Effect', screamInterval, true, true, screamInterval, 0)
      if not system:K2_IsTimerActiveHandle(ability, timer) then return end
      local newId = timer.Handle
      if oldId ~= newId then system:K2_ClearTimerHandle(ability, { Handle = oldId }) end
      ability['Apply Effect TimerHandle'] = { Handle = newId }
      paced[ability:GetAddress()] = newId
      log(('scream effect checks every %.2fs class=%s'):format(screamInterval, ability:GetClass():GetFName():ToString()))
    end)
    if not ok and why ~= lastScreamError then
      lastScreamError = why
      log('scream timer check ' .. tostring(why))
    end
  end)

  local active = {
    detach = function()
      if closed then return end
      closed = true
      for _, hook in ipairs(hooks) do pcall(UnregisterHook, table.unpack(hook)) end
      if rawget(_G, '__SOLO_BANSHEE_ACTIVE') == active then rawset(_G, '__SOLO_BANSHEE_ACTIVE', nil) end
      log('context detached owner=' .. tostring(owner))
    end,
  }
  rawset(_G, '__SOLO_BANSHEE_ACTIVE', active)
  log('context attached hooks=' .. tostring(#hooks) .. ' owner=' .. tostring(owner))
  return active
end

return M
