-- Login/session flow: Login_P -> CharacterSelect_P -> Lobby_P, lobby account
-- repair, and the active solo run record.
local Runtime = assert(_G.__DARKERLAB_RUNTIME, 'runtime.lua is not initialized')
local Scheduler = assert(_G.__DARKERLAB_SCHEDULER, 'scheduler.lua is not initialized')
local Bridge = assert(_G.__SOLO_BRIDGE, 'solo bridge is not initialized')
local Persistence = assert(_G.__SOLO_PERSISTENCE, 'persistence is not initialized')
local Maps = assert(_G.__DARKERLAB_SOLO_MAPS, 'adapt/maps.lua is not initialized')

local S = {
  classNames = assert(Runtime.adapt and Runtime.adapt.classNames, 'adapt/profile.lua classNames missing'),
  classKeys = assert(Runtime.adapt and Runtime.adapt.classKeys, 'adapt/profile.lua classKeys missing'),
  defaults = assert(Runtime.adapt and Runtime.adapt.defaults, 'adapt/profile.lua defaults missing'),
  sessionKey = os.getenv('DARKERLAB_SESSION') or '',
  run = nil,
}

local loginFixed = false
local loginReadyAt = nil
local characterSelectRequested = false
local loginWaitingLogged = false
local signalMismatchLogged = nil
local lobbyRepairDone = false
local selectionAddress = nil
local dismissedPopups = {}

function S.sessionId()
  if S.sessionKey == nil or S.sessionKey == '' then return 'local' end
  return S.sessionKey
end

function S.adoptSession(id)
  if (S.sessionKey == nil or S.sessionKey == '') and type(id) == 'string' and id ~= '' then
    S.sessionKey = id
  end
end

function S.worldName(pc)
  if not Runtime.valid(pc) then return '' end
  local ok, world = pcall(function() return pc:GetWorld() end)
  if ok and Runtime.valid(world) then return world:GetFullName() or '' end
  return ''
end

function S.phaseOf(world)
  if type(world) ~= 'string' or world == '' then return 'other' end
  if world:find('/Maps/Login_P', 1, true) then return 'login' end
  if world:find('/Maps/CharacterSelect_P', 1, true) then return 'charselect' end
  if world:find('/Maps/Lobby_P', 1, true) then return 'lobby' end
  for _, id in ipairs(Maps.order) do
    local map = Maps.maps[id]
    if map and ((map.path and world:find(map.path, 1, true))
      or (map.highRollerPath and world:find(map.highRollerPath, 1, true))) then
      return 'dungeon'
    end
  end
  if world:find('/Maps/Dungeon/', 1, true) then return 'dungeon' end
  return 'other'
end

function S.controller()
  local pc = FindFirstOf('PlayerController')
  if Runtime.valid(pc) then return pc end
  return nil
end

function S.switchLevel(destination)
  local dispatched, dispatchError = pcall(Scheduler.dispatch, function()
    local ok, reason = pcall(function()
      local pc = S.controller()
      if not pc then error('PlayerController not ready') end
      pc:SwitchLevel(destination)
    end)
    if not ok then Bridge.log('switch failed: ' .. tostring(reason)) end
  end)
  if not dispatched then
    Bridge.log('switch dispatch failed: ' .. tostring(dispatchError))
    return false
  end
  return true
end

function S.fixLogin()
  if loginFixed then return true end
  for _, object in ipairs(FindAllOf('LoginWidget') or {}) do
    if Runtime.valid(object) then
      local ok, state = pcall(function() return object.LoginState end)
      if ok and state == 2 then
        local setOk = pcall(function() object.LoginState = 17 end)
        if setOk then
          loginFixed = true
          Bridge.log('login fix 2->17')
          return true
        end
      end
    end
  end
  return false
end

function S.dismissAccountPopup()
  for _, widget in ipairs(FindAllOf('CreateAccountNicknamePopup') or {}) do
    if Runtime.valid(widget) then
      local address = widget:GetAddress()
      if not dismissedPopups[address] then
        local name = widget:GetFullName() or ''
        if name:find('/Engine/Transient.', 1, true) then
          local active = false
          pcall(function() active = widget:IsActivated() or widget:IsInViewport() end)
          if active then
            dismissedPopups[address] = true
            pcall(function() widget:DeactivateWidget() end)
            pcall(function() widget:SetVisibility(1) end)
            pcall(function() widget:RemoveFromParent() end)
            Bridge.log('skipped local account-name popup')
          end
        end
      end
    end
  end
end

-- Called on Login_P. Returns the published phase/message pair.
function S.tickLogin(pc)
  S.fixLogin()
  local signal = Persistence.readLoginSignal()
  if signal then
    S.adoptSession(signal.session)
    local matched = true
    if signal.session and signal.session ~= '' and signal.session ~= S.sessionId() then
      matched = false
      if signalMismatchLogged ~= signal.session then
        signalMismatchLogged = signal.session
        Bridge.log('ignoring login signal for another session: ' .. tostring(signal.session))
      end
    end
    if matched then
      if not loginReadyAt then
        loginReadyAt = os.time()
        Bridge.log('local login ready via ' .. tostring(signal.source))
      end
      if not characterSelectRequested and os.time() - loginReadyAt >= 5 then
        characterSelectRequested = true
        Bridge.log('login ready -> CharacterSelect_P')
        S.switchLevel(Maps.characterSelect .. '?Name=Player?AccountId=1')
        return 'loading-hall', '正在进入原版角色选择'
      end
      return 'waiting', '本地登录已就绪，正在切换角色选择'
    end
  end
  if not loginWaitingLogged then
    loginWaitingLogged = true
    Bridge.log('waiting for local login service signal')
  end
  return 'waiting', '正在连接本地登录服务'
end

function S.restoreCharacterSelection()
  local identity = Persistence.readActiveCharacter()
  local selection = Persistence.readNativeSelection()
  local id = identity and identity.id
  if (not id or id == '') and selection then id = selection.character_id or selection.characterId or selection.id end
  if not id or id == '' then return end
  for _, list in ipairs(FindAllOf('WB_CharacterSelect_CharacterList_C') or {}) do
    if Runtime.valid(list) then
      local name = list:GetFullName() or ''
      if name:find('/Engine/Transient.', 1, true) then
        local address = list:GetAddress()
        if selectionAddress ~= address then
          local currentId
          pcall(function()
            local current = list:GetSelectedCharacterWidgetData()
            if Runtime.valid(current) and current.CharacterSlot then
              currentId = current.CharacterSlot.CharacterId:ToString()
            end
          end)
          if currentId ~= id then
            local ok, err = pcall(function() list:OnSelectedCharacterId(id) end)
            if ok then
              selectionAddress = address
              Bridge.log('restored selected character ' .. tostring(id))
            else
              Bridge.log('restore character selection failed: ' .. tostring(err))
            end
          else
            selectionAddress = address
          end
        end
        break
      end
    end
  end
end

-- First native lobby travel may bind an empty AccountId; travel once with the
-- real account context so native profession/equipment initialization works.
function S.repairLobbyAccount(pc)
  if lobbyRepairDone then return false end
  local account
  local okAccount = pcall(function() account = pc.TargetAccountId._:ToString() end)
  if not okAccount or type(account) ~= 'string' or not account:match('^[%w%-]+$') then return false end
  local world = pc:GetWorld()
  if not Runtime.valid(world) then return false end
  local worldAddress = world:GetAddress()
  local center
  for _, actor in ipairs(FindAllOf('BP_LobbyPlayerCharacter_Center_C') or {}) do
    if Runtime.valid(actor) then
      local actorWorld
      pcall(function() actorWorld = actor:GetWorld() end)
      if Runtime.valid(actorWorld) and actorWorld:GetAddress() == worldAddress then
        center = actor
        break
      end
    end
  end
  if not center then return false end
  local bound
  pcall(function() bound = center.AccountId._:ToString() end)
  if bound == '' then
    lobbyRepairDone = true
    Bridge.log('correcting first lobby account context account=' .. account)
    S.switchLevel(Maps.lobby .. '?Name=Player?AccountId=' .. account .. '?game=' .. Maps.lobbyGameMode)
    return true
  end
  lobbyRepairDone = true
  return false
end

function S.beginRun(run)
  assert(not S.run, '请先结束当前地牢')
  S.run = run
  return run
end

function S.finishRun()
  local run = S.run
  S.run = nil
  return run
end

return S
