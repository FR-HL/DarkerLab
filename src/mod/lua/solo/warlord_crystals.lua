-- Warlord crystal context ported from the 162 offline_warlord_crystals.
-- Uses the original summoner relation, crystal beam ability and player
-- triangle target updates; it never writes boss HP or phase state.
local M = {}

local Scheduler = assert(_G.__DARKERLAB_SCHEDULER, 'scheduler unavailable')

local function log(message)
  local bridge = rawget(_G, '__SOLO_BRIDGE')
  if type(bridge) == 'table' and type(bridge.log) == 'function' then
    bridge.log('[WARLORD] ' .. tostring(message))
  else
    print('[WARLORD] ' .. tostring(message))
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

local function point(x, y, z)
  return { X = x, Y = y, Z = z }
end

local beam = '/Game/DungeonCrawler/Characters/Monster/Skeleton/SkeletonWarlord/GameplayAbility/'
  .. 'GA_SkeletonWarlord_Crystal_BeamAttack.GA_SkeletonWarlord_Crystal_BeamAttack_C'

local records, groups, hooks = {}, {}, {}
local timer
local beamClass

local function same(a, b)
  return valid(a) and valid(b) and a:GetAddress() == b:GetAddress()
end

local function ensureBeam()
  if valid(beamClass) then return true end
  beamClass = StaticFindObject(beam)
  if not valid(beamClass) then
    pcall(LoadAsset, beam:match('^(.+)%.'))
    beamClass = StaticFindObject(beam)
  end
  return valid(beamClass)
end

local function onAbility(ended)
  return function(ctx)
    local ability = unwrap(ctx)
    if not valid(ability) then return end
    local actor = ability:GetAvatarActorFromActorInfo()
    local record = valid(actor) and records[actor:GetAddress()] or nil
    if not record then return end
    if ended then
      record.ability = nil
      record.triangleTarget = nil
    else
      record.beamStarted = true
      record.ability = ability
    end
  end
end

local function bind(path, callback)
  if path:sub(1, 6) == '/Game/' and not valid(StaticFindObject(path)) then
    pcall(LoadAsset, path:match('^([^:]+)'))
  end
  local ok, pre, post = pcall(RegisterHook, path, callback)
  if not ok then
    log('hook unavailable ' .. path .. ' ' .. tostring(pre))
    return false
  end
  hooks[#hooks + 1] = { path, pre, post }
  return true
end

local function removeTriangleTarget(record)
  local pawn = record.triangleTarget
  if not pawn then return end
  record.triangleTarget = nil
  if not valid(record.actor) then return end
  local ability = record.ability
  local box = valid(ability) and ability['Beam Box'] or nil
  if valid(box) and valid(pawn) and box:IsOverlappingActor(pawn) then return end
  local values = record.actor['BeamBox Overlapped Enemies']
  if not values then return end
  local retained = {}
  for i = 1, #values do
    local actor = unwrap(values[i])
    if valid(actor) and not same(actor, pawn) then retained[#retained + 1] = actor end
  end
  record.actor['BeamBox Overlapped Enemies'] = retained
end

local function matching(record, pawn)
  local values = record.actor['BeamBox Overlapped Enemies']
  if not values then return false end
  for i = 1, #values do
    if same(unwrap(values[i]), pawn) then return true end
  end
  return false
end

local function anchor(record)
  local actor, at = record.actor, record.actor:K2_GetActorLocation()
  local movement = actor.CharacterMovement
  if valid(movement) then
    movement.GravityScale = 0
    if movement.MovementMode == 3 then movement:SetMovementMode(5, 0) end
  end
  if at.Z < record.anchor.Z - 4 then
    if valid(movement) then movement:StopMovementImmediately() end
    actor:K2_SetActorLocation(point(record.anchor.X, record.anchor.Y, record.anchor.Z), false, {}, true)
  end
end

local function inTriangle(p, a, b, c)
  local function side(x, y, q)
    return (y.X - x.X) * (q.Y - x.Y) - (y.Y - x.Y) * (q.X - x.X)
  end
  if math.abs(side(a, b, c)) < 1 then return false end
  if p.Z < math.min(a.Z, b.Z, c.Z) - 100 or p.Z > math.max(a.Z, b.Z, c.Z) + 180 then return false end
  local ab, bc, ca = side(a, b, p), side(b, c, p), side(c, a, p)
  return (ab >= 0 and bc >= 0 and ca >= 0) or (ab <= 0 and bc <= 0 and ca <= 0)
end

local function updateTriangle(group, pawn)
  local three = group.crystals
  local inside = #three == 3 and valid(pawn) and not pawn.bIsDead
    and inTriangle(pawn:K2_GetActorLocation(), three[1].anchor, three[2].anchor, three[3].anchor)
  if inside then
    for _, record in ipairs(three) do
      if record ~= group.selected and valid(record.ability) and matching(record, pawn) then
        if group.selected then removeTriangleTarget(group.selected); group.selected = nil end
        return
      end
    end
    if group.selected and valid(group.selected.ability) and same(group.selected.triangleTarget, pawn)
      and matching(group.selected, pawn) then return end
  end
  if group.selected then removeTriangleTarget(group.selected); group.selected = nil end
  if not inside then return end
  for _, record in ipairs(three) do
    if valid(record.ability) then
      local values = record.actor['BeamBox Overlapped Enemies'] or {}
      local enemies = {}
      for i = 1, #values do enemies[i] = unwrap(values[i]) end
      enemies[#enemies + 1] = pawn
      record.actor['BeamBox Overlapped Enemies'] = enemies
      record.triangleTarget = pawn
      group.selected = record
      return
    end
  end
end

local function update()
  local okUE, UE = pcall(require, 'UEHelpers')
  local pc = okUE and UE.GetPlayerController and UE.GetPlayerController() or nil
  local pawn = pc and pc.Pawn or nil
  for key, group in pairs(groups) do
    local ownerAlive = valid(group.owner) and not group.owner.bIsDead
    for i = #group.crystals, 1, -1 do
      local record = group.crystals[i]
      if not ownerAlive or not valid(record.actor) or record.actor.bIsDead then
        removeTriangleTarget(record)
        records[record.address] = nil
        table.remove(group.crystals, i)
      else
        anchor(record)
      end
    end
    if #group.crystals == 3 then
      for _, record in ipairs(group.crystals) do
        local asc = record.actor.AbilitySystemComponent
        if not record.beamStarted and valid(asc) and asc.bGASInitilized and valid(beamClass) then
          local now = 0
          pcall(function() now = record.actor:GetTimeSeconds() end)
          if now >= record.nextActivation then
            record.nextActivation = now + 0.8
            local started = false
            pcall(function() started = asc:TryActivateAbilityByClass(beamClass, false) == true end)
            record.beamStarted = record.beamStarted or started
          end
        end
      end
    end
    updateTriangle(group, pawn)
    if #group.crystals == 0 then groups[key] = nil end
  end
  if not next(groups) then
    if timer then pcall(Scheduler.cancel, timer); timer = nil end
    return true
  end
end

local function ensureHooks()
  if #hooks > 0 then return true end
  if not ensureBeam() then log('crystal beam ability unavailable'); return false end
  bind(beam .. ':AbilityActivated', onAbility(false))
  bind(beam .. ':K2_OnEndAbility', onAbility(true))
  return #hooks > 0
end

local function findFloor(actor, at, ignore)
  local trace = StaticFindObject('/Script/Engine.Default__KismetSystemLibrary')
  if not valid(trace) then return nil end
  local hit = {}
  local color = { R = 0, G = 0, B = 0, A = 0 }
  local ok = pcall(function()
    return trace:LineTraceSingle(actor, point(at.X, at.Y, at.Z + 330), point(at.X, at.Y, at.Z - 550),
      0, false, ignore, 0, hit, true, color, color, 0)
  end)
  if ok and hit.bBlockingHit and hit.ImpactNormal.Z >= 0.65 then return hit end
  return nil
end

function M.adopt(actor)
  if not valid(actor) then return nil, 'crystal invalid' end
  local address = actor:GetAddress()
  if records[address] then return records[address] end
  local owner
  local okOwn, value = pcall(function() return actor:GetSummoner() end)
  if okOwn then owner = value end
  if not valid(owner) then
    log('crystal summoner unavailable')
    return nil, 'summoner unavailable'
  end
  local at = actor:K2_GetActorLocation()
  local hit = findFloor(actor, at, { actor, owner })
  if not hit then
    log('crystal floor probe unavailable')
    return nil, 'floor unavailable'
  end
  local capsule = actor.CapsuleComponent
  local half = valid(capsule) and capsule:GetScaledCapsuleHalfHeight() or 50
  local base = point(at.X, at.Y, hit.ImpactPoint.Z + half + 2)
  local key = owner:GetAddress()
  local group = groups[key] or { owner = owner, crystals = {} }
  groups[key] = group
  local record = { address = address, actor = actor, anchor = base, nextActivation = 0 }
  records[address] = record
  group.crystals[#group.crystals + 1] = record
  anchor(record)
  if not ensureHooks() then return nil, 'crystal hooks unavailable' end
  log(('crystal adopted owner=%s crystals=%d z=%.1f'):format(tostring(owner:GetFullName()), #group.crystals, base.Z))
  if not timer then
    timer = Scheduler.loop(120, function()
      local ok, why = pcall(update)
      if not ok then
        log('update failed ' .. tostring(why))
        M.stop()
        return true
      end
      return why
    end)
  end
  return record
end

function M.stop()
  for _, hook in ipairs(hooks) do pcall(UnregisterHook, table.unpack(hook)) end
  hooks = {}
  if timer then pcall(Scheduler.cancel, timer); timer = nil end
  for _, record in pairs(records) do pcall(removeTriangleTarget, record) end
  records, groups = {}, {}
  beamClass = nil
end

return M
