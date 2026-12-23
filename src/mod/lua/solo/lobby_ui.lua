-- Native lobby controls: bind StartButton and DungeonListButton and expose the
-- selected class/map/difficulty plus the minimal hall data state.
local Runtime = assert(_G.__DARKERLAB_RUNTIME, 'runtime.lua is not initialized')
local Scheduler = assert(_G.__DARKERLAB_SCHEDULER, 'scheduler.lua is not initialized')
local Bridge = assert(_G.__SOLO_BRIDGE, 'solo bridge is not initialized')
local MapPicker = assert(_G.__SOLO_MAP_PICKER, 'map picker is not initialized')
local Session = assert(_G.__SOLO_SESSION, 'session is not initialized')
local Maps = assert(_G.__DARKERLAB_SOLO_MAPS, 'adapt/maps.lua is not initialized')

local U = { bound = false }

local isValid, field, addressOf, fullName = Runtime.valid, Runtime.field, Runtime.address, Runtime.fullName

local function logOnce(key, message)
  if U.lastErrors and U.lastErrors[key] == message then return end
  U.lastErrors = U.lastErrors or {}
  U.lastErrors[key] = message
  Bridge.log(message)
end

local function difficultyLabel(difficulty)
  return difficulty == 'highroller' and '豪客赛' or '普通模式'
end

function U.reset()
  U.root = nil
  U.address = nil
  U.startButton = nil
  U.mapButton = nil
  U.bound = false
end

-- Expose the lobby selection to callers/tests without reaching into H.state().
function U.state(H)
  local state = H and H.state and H.state() or {}
  local map = Maps.maps[state.selectedMap]
  local classId = tonumber(state.selectedClass) or Session.defaults.classId
  local difficulty = (state.difficulty == 'normal' or state.difficulty == 'highroller') and state.difficulty or Session.defaults.difficulty
  return {
    phase = state.phase,
    classId = classId,
    className = state.className or Session.classNames[classId],
    mapId = state.selectedMap,
    mapName = state.mapName or (map and map.name) or tostring(state.selectedMap or ''),
    difficulty = difficulty,
    difficultyLabel = state.difficultyName or state.difficultyLabel or difficultyLabel(state.difficulty),
    highRollerAvailable = map ~= nil and type(map.highRollerPath) == 'string' and map.highRollerPath ~= '',
    gender = state.gender,
    level = state.level,
    bound = U.bound == true,
  }
end

local function setup(H, root)
  local main = field(root, 'WB_PlayGroupMain')
  if not isValid(main) then U.reset(); return false end
  local play = field(main, 'WB_Play')
  if not isValid(play) then U.reset(); return false end
  U.root = root
  U.address = addressOf(root)
  U.startButton = field(play, 'StartButton')
  U.mapButton = field(play, 'DungeonListButton')
  if isValid(U.mapButton) then
    pcall(function() U.mapButton:SetIsEnabled(true) end)
    pcall(function() U.mapButton:SetIsInteractionEnabled(true) end)
    pcall(function() U.mapButton:SetBlockClick(false) end)
    pcall(function() U.mapButton:SetButtonText(FText('选择地图')) end)
  end
  if isValid(U.startButton) then
    pcall(function() U.startButton:SetIsEnabled(true) end)
    pcall(function() U.startButton:SetIsInteractionEnabled(true) end)
    pcall(function() U.startButton:SetBlockClick(false) end)
  end
  for _, name in ipairs({ 'WB_InvitePartyBtnLeft', 'WB_InvitePartyBtnRight', 'WB_PlayRandomMatchmaking', 'WB_PartyChat' }) do
    local button = field(play, name)
    if isValid(button) then
      pcall(function() button:SetVisibility(0) end)
      pcall(function() button:SetIsEnabled(true) end)
    end
  end
  U.bound = true
  local selection = U.state(H)
  Bridge.log(string.format('lobby ui bound class=%s(%s) map=%s difficulty=%s',
    tostring(selection.className), tostring(selection.classId),
    tostring(selection.mapName), tostring(selection.difficultyLabel)))
  return true
end

function U.tick(H)
  if not H or not H.state or H.state().phase ~= 'hall' then U.reset(); return end
  local pc = Session.controller()
  if not pc then U.reset(); return end
  local world
  pcall(function() world = pc:GetWorld() end)
  if not isValid(world) or not fullName(world):find('/Maps/Lobby_P', 1, true) then
    U.reset()
    return
  end
  local worldAddress = addressOf(world)
  local root
  if isValid(U.root) and fullName(U.root):find('/Engine/Transient.', 1, true) then
    local currentWorld, visible
    pcall(function()
      currentWorld = U.root:GetWorld()
      visible = U.root:IsVisible()
    end)
    if visible and isValid(currentWorld) and addressOf(currentWorld) == worldAddress then root = U.root end
  end
  if not root then
    local okList, widgets = pcall(function() return FindAllOf('WB_Lobby_C') or {} end)
    if okList and type(widgets) == 'table' then
      for _, widget in ipairs(widgets) do
        if isValid(widget) and fullName(widget):find('/Engine/Transient.', 1, true) then
          local widgetWorld, visible
          pcall(function()
            widgetWorld = widget:GetWorld()
            visible = widget:IsVisible()
          end)
          if visible and isValid(widgetWorld) and addressOf(widgetWorld) == worldAddress then
            root = widget
            break
          end
        end
      end
    end
  end
  if not root then U.reset(); return end
  if U.address ~= addressOf(root) or not U.bound then
    local ok, bound = pcall(setup, H, root)
    if not ok then
      logOnce('setup', 'lobby ui setup failed: ' .. tostring(bound))
      U.reset()
      return
    end
    if not bound then return end
  end
  if isValid(U.startButton) then
    pcall(function()
      U.startButton:SetIsEnabled(true)
      U.startButton:SetBlockClick(false)
    end)
  end
  if isValid(U.mapButton) then
    pcall(function()
      U.mapButton:SetIsEnabled(true)
      U.mapButton:SetIsInteractionEnabled(true)
      U.mapButton:SetBlockClick(false)
    end)
  end
end

function U.install(H)
  if U.installed then return end
  U.installed = true
  if type(RegisterHook) ~= 'function' then
    Bridge.log('lobby ui hooks unavailable')
    return
  end
  local ok, err = pcall(RegisterHook, '/Script/CommonUI.CommonButtonBase:HandleButtonClicked', function(context)
    local state = H.state()
    if state.phase ~= 'hall' or not (state.world or ''):find('/Maps/Lobby_P', 1, true) then return end
    local okRead, object = pcall(function() return context:get() end)
    if not okRead or not isValid(object) then return end
    local address = addressOf(object)
    if address == nil then return end
    if address == addressOf(U.mapButton) then
      MapPicker.request()
      return
    end
    if address == addressOf(U.startButton) then
      Scheduler.dispatch(function()
        if H.state().phase ~= 'hall' then return end
        local current = H.state()
        local entered, startError = pcall(H.enter, current.selectedMap, current.selectedClass, 'exploration', current.difficulty)
        if not entered then Bridge.log('start failed: ' .. tostring(startError)) end
      end)
    end
  end)
  if not ok then
    Bridge.log('lobby ui hook failed: ' .. tostring(err))
  end
end

return U
