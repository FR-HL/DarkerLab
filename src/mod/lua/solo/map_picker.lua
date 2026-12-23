-- Native WB_DungeonSelectV2 interaction built from adapt/maps.lua.
-- Supports every map in adapt/maps.lua and both normal/highroller difficulties
-- (where the map defines highRollerPath). Clicking a map card selects it;
-- confirming writes the selection and enters the real dungeon. Cancel closes.
local Runtime = assert(_G.__DARKERLAB_RUNTIME, 'runtime.lua is not initialized')
local DEFAULTS = assert(Runtime.adapt and Runtime.adapt.defaults, 'adapt/profile.lua defaults missing')
local Scheduler = assert(_G.__DARKERLAB_SCHEDULER, 'scheduler.lua is not initialized')
local Bridge = assert(_G.__SOLO_BRIDGE, 'solo bridge is not initialized')
local Maps = assert(_G.__DARKERLAB_SOLO_MAPS, 'adapt/maps.lua is not initialized')

local M = {
  requested = false,
  opened = false,
  finishing = false,
  cards = {},
  buttons = {},
  buttonCards = {},
  difficultyButtons = {},
}

local DIFFICULTY_ORDER = { 'normal', 'highroller' }
local DIFFICULTY_LABELS = { normal = '普通模式', highroller = '豪客赛' }
local SLOT_PREFIX = 'WB_DungeonSlot_'

local function resolveDifficulty(value)
  if value == 'normal' or value == 'highroller' then return value end
  return DEFAULTS.difficulty
end

local function logError(key, message)
  if M.loggedErrors and M.loggedErrors[key] == message then return end
  M.loggedErrors = M.loggedErrors or {}
  M.loggedErrors[key] = message
  Bridge.log(message)
end

local isValid, field, fullName, addressOf = Runtime.valid, Runtime.field, Runtime.fullName, Runtime.address

local function mapOrder()
  local order, seen = {}, {}
  for _, id in ipairs(Maps.order or {}) do
    if type(id) == 'string' and type(Maps.maps) == 'table' and Maps.maps[id] and not seen[id] then
      seen[id] = true
      order[#order + 1] = id
    end
  end
  local extras = {}
  for id in pairs(Maps.maps or {}) do
    if type(id) == 'string' and not seen[id] then extras[#extras + 1] = id end
  end
  table.sort(extras)
  for _, id in ipairs(extras) do order[#order + 1] = id end
  return order
end

local function mapInfo(id)
  return type(Maps.maps) == 'table' and Maps.maps[id] or nil
end

local function mapName(id)
  local map = mapInfo(id)
  return map and (map.name or id) or tostring(id)
end

local function difficultyLabel(difficulty)
  return DIFFICULTY_LABELS[difficulty] or DIFFICULTY_LABELS.normal
end

local function supportsDifficulty(id, difficulty)
  if difficulty == 'normal' then return mapInfo(id) ~= nil end
  if difficulty == 'highroller' then
    local map = mapInfo(id)
    return map ~= nil and type(map.highRollerPath) == 'string' and map.highRollerPath ~= ''
  end
  return false
end

local function mapsForDifficulty(difficulty)
  local result = {}
  for _, id in ipairs(mapOrder()) do
    if supportsDifficulty(id, difficulty) then result[#result + 1] = id end
  end
  return result
end

local function findView()
  local okList, widgets = pcall(function() return FindAllOf('WB_DungeonSelectV2_C') end)
  if not okList or type(widgets) ~= 'table' then return nil end
  for _, widget in ipairs(widgets) do
    if isValid(widget) then
      local name = fullName(widget)
      if name:find('/Engine/Transient.', 1, true) then
        local okWorld, world = pcall(function() return widget:GetWorld() end)
        if okWorld and isValid(world) and fullName(world):find('/Maps/Lobby_P', 1, true) then
          return widget
        end
      end
    end
  end
  return nil
end

local function setText(object, text)
  if not isValid(object) or type(text) ~= 'string' then return end
  pcall(function() object:SetText(FText(text)) end)
end

local function readCardButtonText(button)
  if not isValid(button) then return '' end
  local value = field(button, 'ButtonTextBlock')
  if isValid(value) then
    local ok, text = pcall(function() return value:GetText():ToString() end)
    if ok and type(text) == 'string' then return text end
  end
  local ok, text = pcall(function() return button:GetText():ToString() end)
  if ok and type(text) == 'string' then return text end
  return ''
end

local function collectButtons(widget, output, depth)
  if not isValid(widget) or (depth or 0) > 6 then return end
  local okClass, className = pcall(function() return widget:GetClass():GetFName():ToString() end)
  if okClass and type(className) == 'string' and className:find('Button', 1, true) then
    output[#output + 1] = widget
  end
  local okCount, count = pcall(function() return widget:GetChildrenCount() end)
  if okCount and type(count) == 'number' then
    for index = 0, math.min(count - 1, 64) do
      local okChild, child = pcall(function() return widget:GetChildAt(index) end)
      if okChild then collectButtons(child, output, (depth or 0) + 1) end
    end
  end
end

local function bindButton(card)
  local button = field(card.widget, 'SlotButtonWidget')
  if not isValid(button) and card.button ~= nil and isValid(card.button) then button = card.button end
  if not isValid(button) then return false end
  card.button = button
  local address = addressOf(button)
  if address == nil then return false end
  M.buttons[address] = card.id or card.kind
  M.buttonCards[address] = card
  pcall(function() button:SetIsEnabled(true) end)
  pcall(function() button:SetBlockClick(false) end)
  pcall(function() button:SetVisibility(0) end)
  return true
end

local function prepareCardDecorations(wrapper, button)
  if isValid(wrapper) then
    for _, name in ipairs({ 'LegendaryStatusOnly', 'WB_ModeLocked_Gold', 'WB_ModeLocked_Rank', 'Hover', 'Hbox_RarityLimit' }) do
      local element = field(wrapper, name)
      if isValid(element) then pcall(function() element:SetVisibility(1) end) end
    end
    local switcher = field(wrapper, 'LimitWidgetSwitcher')
    if isValid(switcher) then pcall(function() switcher:SetActiveWidgetIndex(0) end) end
  end
  if isValid(button) then
    pcall(function() button:SetIsEnabled(true) end)
    pcall(function() button:SetBlockClick(false) end)
  end
end

local function addCard(card)
  if card == nil or not isValid(card.widget) then return false end
  if not bindButton(card) then
    Bridge.log('map picker: unusable card ' .. tostring(card.id or card.kind) .. ' (missing SlotButtonWidget)')
    return false
  end
  if card.kind == 'map' then
    card.name = mapName(card.id)
  end
  prepareCardDecorations(card.widget, card.button)
  M.cards[#M.cards + 1] = card
  return true
end

local function findGenericCards(view)
  local generic = {}
  local known = {
    { name = 'RandomNormal', difficulty = 'normal' },
    { name = 'RandomHR', difficulty = 'highroller' },
  }
  for _, entry in ipairs(known) do
    local wrapper = field(view, SLOT_PREFIX .. entry.name)
    if isValid(wrapper) then
      generic[#generic + 1] = {
        kind = 'group', difficulty = entry.difficulty, id = entry.difficulty,
        name = difficultyLabel(entry.difficulty), widget = wrapper,
      }
    end
  end
  return generic
end

local function findDynamicCards(view)
  local found = {}
  local roots = { field(view, 'SuperSpicy'), field(view, 'WB_DungeonSelectV2Dungeon') }
  local seen = {}
  local function visit(widget, depth)
    if not isValid(widget) or depth > 4 then return end
    local address = addressOf(widget)
    if address and seen[address] then return end
    if address then seen[address] = true end
    local name = fullName(widget)
    local leaf = name:match('([^.:]+)$') or ''
    if leaf:find('WB_DungeonSelectV2SlotDungeon', 1, true) or leaf:find('WB_DungeonSelectV2SlotArena', 1, true) then
      if leaf:find('Arena', 1, true) then return end
      if not leaf:find('RandomNormal', 1, true) and not leaf:find('RandomHR', 1, true) then
        found[#found + 1] = widget
      end
    end
    local okCount, count = pcall(function() return widget:GetChildrenCount() end)
    if okCount and type(count) == 'number' then
      for index = 0, math.min(count - 1, 32) do
        local okChild, child = pcall(function() return widget:GetChildAt(index) end)
        if okChild then visit(child, depth + 1) end
      end
    end
  end
  for _, root in ipairs(roots) do visit(root, 0) end
  return found
end

local function findDifficultyButtons(view)
  local tabs = field(view, 'DungeonCategoryTab')
  if not isValid(tabs) then return end
  local parent = field(tabs, 'TabParent')
  local buttons = {}
  if isValid(parent) then
    local okCount, count = pcall(function() return parent:GetChildrenCount() end)
    if okCount and type(count) == 'number' then
      for index = 0, math.min(count - 1, 8) do
        local okChild, child = pcall(function() return parent:GetChildAt(index) end)
        if okChild and isValid(child) then
          local childButtons = {}
          collectButtons(child, childButtons, 0)
          if #childButtons == 0 and isValid(child) then childButtons[1] = child end
          for _, button in ipairs(childButtons) do
            local address = addressOf(button)
            if address then
              local label = readCardButtonText(button)
              local lower = label:lower()
              local difficulty
              if label:find('豪客', 1, true) or lower:find('high', 1, true) then
                difficulty = 'highroller'
              elseif label:find('普通', 1, true) or lower:find('normal', 1, true) then
                difficulty = 'normal'
              elseif index == 0 then
                difficulty = 'normal'
              elseif index == 1 then
                difficulty = 'highroller'
              end
              if difficulty then
                M.difficultyButtons[address] = difficulty
                pcall(function() button:SetIsEnabled(true) end)
                pcall(function() button:SetBlockClick(false) end)
              end
            end
          end
        end
      end
    end
  end
end

function M.build(view)
  assert(isValid(view), 'invalid map picker view')
  M.cards = {}
  M.buttons = {}
  M.buttonCards = {}
  M.difficultyButtons = {}
  M.loggedErrors = nil
  local order = mapOrder()
  assert(#order > 0, 'adapt/maps.lua has no maps')
  for _, id in ipairs(order) do
    local entry = mapInfo(id)
    local slot = entry and entry.slot
    if type(slot) == 'string' and slot ~= '' then
      local normal = field(view, SLOT_PREFIX .. slot)
      if isValid(normal) then
        addCard({ kind = 'map', id = id, difficulty = 'normal', widget = normal })
      end
      if supportsDifficulty(id, 'highroller') then
        local high = field(view, SLOT_PREFIX .. slot .. '_HR')
        if isValid(high) then
          addCard({ kind = 'map', id = id, difficulty = 'highroller', widget = high })
        end
      end
    end
  end
  local boundMaps = {}
  for _, card in ipairs(M.cards) do
    if card.kind == 'map' then boundMaps[card.id] = true end
  end
  local missingMaps = 0
  for _, id in ipairs(order) do
    if not boundMaps[id] then missingMaps = missingMaps + 1 end
  end
  local generic = findGenericCards(view)
  local addedGeneric = 0
  if missingMaps > 0 or #M.cards == 0 then
    for _, card in ipairs(generic) do
      if addCard(card) then addedGeneric = addedGeneric + 1 end
    end
  end
  if #M.cards == 0 or (missingMaps > 0 and addedGeneric == 0) then
    local dynamic = findDynamicCards(view)
    local mapIndex = { normal = 1, highroller = 1 }
    for _, wrapper in ipairs(dynamic) do
      local name = fullName(wrapper)
      local difficulty = name:find('HR', 1, true) and 'highroller' or 'normal'
      local candidates = mapsForDifficulty(difficulty)
      local cursor = mapIndex[difficulty] or 1
      local id = candidates[((cursor - 1) % math.max(1, #candidates)) + 1]
      if id then
        mapIndex[difficulty] = cursor + 1
        local bound = false
        for _, existing in ipairs(M.cards) do
          if existing.kind == 'map' and existing.id == id and existing.difficulty == difficulty then
            bound = true
            break
          end
        end
        if not bound then
          addCard({ kind = 'map', id = id, difficulty = difficulty, widget = wrapper })
        end
      end
    end
  end
  assert(#M.cards > 0, 'native map cards unavailable')
  findDifficultyButtons(view)
  M.view = view
  M.address = addressOf(view)
  M.ok = field(view, 'WB_Btn_DungeonSelect_OK')
  M.cancel = field(view, 'WB_Btn_DungeonSelect_Cancel')
  M.left = field(view, 'WB_DungeonSelectV2Dungeon')
  local switcher = field(view, 'GameTypeWidgetSwitcher')
  if isValid(switcher) then pcall(function() switcher:SetActiveWidgetIndex(0) end) end
  setText(M.cancel, '取消')
  setText(M.ok, '确认')
  if isValid(M.cancel) then
    pcall(function() M.cancel:SetIsEnabled(true) end)
    pcall(function() M.cancel:SetBlockClick(false) end)
  end
  if isValid(M.ok) then
    pcall(function() M.ok:SetIsEnabled(true) end)
    pcall(function() M.ok:SetBlockClick(false) end)
  end
  M.opened = false
  M.pendingMap = M.pendingMap or mapOrder()[1]
  M.pendingDifficulty = M.pendingDifficulty or DEFAULTS.difficulty
  Bridge.log(string.format('map picker built maps=%d cards=%d generic=%d', #order, #M.cards, #generic))
end

local function cardsForDifficulty(difficulty)
  local count = 0
  for _, card in ipairs(M.cards or {}) do
    if card.difficulty == difficulty then count = count + 1 end
  end
  return count
end

local function chooseMapForDifficulty(difficulty, preferred)
  if preferred and supportsDifficulty(preferred, difficulty) then return preferred end
  local candidates = mapsForDifficulty(difficulty)
  return candidates[1] or mapOrder()[1]
end

function M.paint()
  if not M.cards or #M.cards == 0 then return end
  local selected = M.pendingMap
  if not mapInfo(selected) then selected = mapOrder()[1] end
  M.pendingMap = selected
  local difficulty = resolveDifficulty(M.pendingDifficulty)
  if difficulty == 'highroller' and not supportsDifficulty(selected, 'highroller') then
    selected = chooseMapForDifficulty('highroller', selected)
    M.pendingMap = selected
  end
  local fallbackNormalCards = difficulty == 'highroller' and cardsForDifficulty('highroller') == 0
  M.pendingDifficulty = difficulty
  for _, card in ipairs(M.cards) do
    local active = card.difficulty == difficulty or (fallbackNormalCards and card.kind == 'map' and card.difficulty == 'normal')
    local chosen = active and (card.kind == 'group' or card.id == selected)
    pcall(function()
      if isValid(card.widget) then
        card.widget:SetVisibility(active and 0 or 1)
      end
      if isValid(card.button) then
        card.button:SetVisibility(active and 0 or 1)
        card.button:SetIsEnabled(true)
        card.button:SetBlockClick(false)
      end
    end)
    if active and isValid(card.widget) then
      pcall(function()
        local data = card.widget.WidgetHandleData
        if data ~= nil then
          data.bSelected = chosen
          data.bSelectable = true
          data.bIsLegendaryStatusOnly = false
        end
      end)
      local arrow = field(card.widget, 'WB_SelectedArrow_WorldMap')
      if isValid(arrow) then
        pcall(function() arrow:SetVisibility(chosen and 4 or 1) end)
      end
      if isValid(card.button) then
        local off = field(card.button, 'Off')
        local on = field(card.button, 'On')
        if isValid(off) then pcall(function() off:SetVisibility(4) end) end
        if isValid(on) then pcall(function() on:SetVisibility(chosen and 4 or 2) end) end
        local label = readCardButtonText(card.button)
        local wanted
        if card.kind == 'map' then
          wanted = (card.name or mapName(card.id)) .. ' · ' .. difficultyLabel(difficulty)
        else
          wanted = difficultyLabel(difficulty) .. ' · ' .. mapName(selected)
        end
        local textBlock = field(card.button, 'ButtonTextBlock')
        if isValid(textBlock) and label ~= wanted then
          setText(textBlock, wanted)
        end
      end
    end
  end
  if isValid(M.left) then
    local title = field(M.left, 'Text_DungeonTypeName')
    if isValid(title) then
      setText(title, mapName(selected) .. ' · ' .. difficultyLabel(difficulty))
    end
    local body = field(M.left, 'GearScoreText')
    if isValid(body) then
      setText(body, '单人探索 · ' .. difficultyLabel(difficulty))
    end
  end
  if isValid(M.ok) then
    pcall(function()
      M.ok:SetVisibility(0)
      M.ok:SetBlockClick(false)
      M.ok:SetIsEnabled(selected ~= nil)
      M.ok:SetButtonText(FText('确认'))
    end)
  end
  if isValid(M.cancel) then
    pcall(function()
      M.cancel:SetVisibility(0)
      M.cancel:SetBlockClick(false)
      M.cancel:SetIsEnabled(true)
      M.cancel:SetButtonText(FText('取消'))
    end)
  end
end

function M.open(H)
  if not isValid(M.view) then return false end
  local active = false
  pcall(function() active = M.view:IsActivated() == true end)
  if not active then return false end
  if M.opened then return true end
  if next(M.difficultyButtons or {}) == nil then
    local okButtons, buttonError = pcall(findDifficultyButtons, M.view)
    if not okButtons then logError('buttons', 'map picker difficulty buttons failed: ' .. tostring(buttonError)) end
  end
  local hall = H.state()
  local selectedMap = mapInfo(hall.selectedMap) and hall.selectedMap or mapOrder()[1]
  local difficulty = resolveDifficulty(hall.difficulty)
  if difficulty == 'highroller' and not supportsDifficulty(selectedMap, 'highroller') then
    difficulty = 'normal'
  end
  M.pendingMap = selectedMap
  M.pendingDifficulty = difficulty
  local ok, err = pcall(M.paint)
  if not ok then logError('paint', 'map picker paint failed: ' .. tostring(err)) end
  M.opened = true
  Bridge.log('map picker opened map=' .. tostring(M.pendingMap) .. ' difficulty=' .. tostring(M.pendingDifficulty))
  return true
end

function M.close()
  M.requested = false
  M.opened = false
  if isValid(M.view) then
    pcall(function()
      if M.view:IsActivated() == true then M.view:DeactivateWidget() end
      M.view:SetVisibility(1)
    end)
  end
end

function M.request()
  M.requested = true
end

function M.setDifficulty(H, difficulty)
  if difficulty ~= 'normal' and difficulty ~= 'highroller' then return false, 'invalid difficulty' end
  if difficulty == 'highroller' and #mapsForDifficulty('highroller') == 0 then
    return false, '没有支持豪客赛的地图'
  end
  M.pendingDifficulty = difficulty
  local preferred = M.pendingMap
  if difficulty == 'highroller' and not supportsDifficulty(preferred, 'highroller') then
    preferred = chooseMapForDifficulty('highroller', nil)
  elseif not mapInfo(preferred) then
    preferred = chooseMapForDifficulty(difficulty, nil)
  end
  M.pendingMap = preferred
  local ok, err = pcall(M.paint)
  if not ok then
    logError('paint', 'map picker paint failed: ' .. tostring(err))
    return false, err
  end
  if H and H.state then
    Bridge.log('map picker difficulty=' .. tostring(difficulty) .. ' map=' .. tostring(M.pendingMap))
  end
  return true
end

function M.cycleMap(H, delta)
  delta = tonumber(delta) or 1
  local difficulty = resolveDifficulty(M.pendingDifficulty)
  local candidates = mapsForDifficulty(difficulty)
  if #candidates == 0 then return false, '当前难度没有可用地图' end
  local index = 1
  for i, id in ipairs(candidates) do
    if id == M.pendingMap then index = i break end
  end
  index = ((index - 1 + delta) % #candidates) + 1
  M.pendingMap = candidates[index]
  local ok, err = pcall(M.paint)
  if not ok then
    logError('paint', 'map picker paint failed: ' .. tostring(err))
    return false, err
  end
  if H and H.state then
    Bridge.log('map picker map=' .. tostring(M.pendingMap) .. ' difficulty=' .. tostring(difficulty))
  end
  return true
end

function M.finish(H, confirm)
  if M.finishing then return end
  local view, map = M.view, M.pendingMap
  local difficulty = resolveDifficulty(M.pendingDifficulty)
  if map == nil or not mapInfo(map) then
    map = mapOrder()[1]
  end
  if difficulty == 'highroller' and not supportsDifficulty(map, 'highroller') then
    difficulty = 'normal'
  end
  if confirm and (not M.opened or not map) then return end
  M.finishing = true
  Scheduler.loop(1, function()
    M.finishing = false
    if isValid(view) and isValid(M.view) and addressOf(M.view) == addressOf(view) then
      M.close()
      if confirm and map and H.state().phase == 'hall' then
        local ok, err = pcall(H.setMap, map, difficulty)
        if not ok then
          Bridge.log('map picker setMap failed: ' .. tostring(err))
        elseif H.state().phase == 'hall' then
          local entered, enterError = pcall(H.enter, map, H.state().selectedClass, 'exploration', difficulty)
          if not entered then Bridge.log('map picker enter failed: ' .. tostring(enterError)) end
        end
      end
    end
    return true
  end)
end

function M.click(H, object)
  if not isValid(object) then return false end
  local address = addressOf(object)
  if address == nil then return false end
  if isValid(M.cancel) and address == addressOf(M.cancel) then
    M.finish(H, false)
    return true
  end
  if not M.opened or M.finishing then return false end
  local difficulty = M.difficultyButtons and M.difficultyButtons[address]
  if difficulty then
    local ok, err = pcall(M.setDifficulty, H, difficulty)
    if not ok then Bridge.log('map picker setDifficulty failed: ' .. tostring(err)) end
    return true
  end
  local card = M.buttonCards and M.buttonCards[address]
  if card then
    if card.kind == 'group' then
      local targetDifficulty = card.difficulty or DEFAULTS.difficulty
      if M.pendingDifficulty == targetDifficulty then
        pcall(M.cycleMap, H, 1)
      else
        local ok, err = pcall(M.setDifficulty, H, targetDifficulty)
        if not ok then Bridge.log('map picker difficulty failed: ' .. tostring(err)) end
      end
    else
      local keepHighroller = M.pendingDifficulty == 'highroller' and card.difficulty == 'normal'
        and cardsForDifficulty('highroller') == 0
      M.pendingMap = card.id
      if not keepHighroller then
        M.pendingDifficulty = card.difficulty or DEFAULTS.difficulty
      end
      local ok, err = pcall(M.paint)
      if not ok then logError('paint', 'map picker paint failed: ' .. tostring(err)) end
    end
    return true
  end
  if isValid(M.ok) and address == addressOf(M.ok) then
    M.finish(H, true)
    return true
  end
  return false
end

function M.tick(H)
  if H.state().phase ~= 'hall' then return end
  local view = findView()
  if not view then return end
  local address = addressOf(view)
  if address == nil then return end
  if M.address ~= address and M.buildError ~= address then
    local ok, err = pcall(M.build, view)
    if not ok then
      M.buildError = address
      M.view = nil
      M.address = nil
      M.cards = {}
      Bridge.log('map picker unavailable: ' .. tostring(err))
      return
    end
    M.buildError = nil
  end
  if M.address ~= address or not M.cards or #M.cards == 0 then return end
  if M.requested then
    local active = false
    pcall(function() active = view:IsActivated() == true end)
    if not active then
      pcall(function()
        view:SetVisibility(0)
        view:ActivateWidget()
      end)
    end
    if not M.opened and not M.finishing then
      local ok, err = pcall(M.open, H)
      if not ok then
        Bridge.log('map picker open failed: ' .. tostring(err))
        M.close()
      end
    end
  elseif M.opened then
    M.close()
  else
    local active = false
    pcall(function() active = view:IsActivated() == true end)
    if active then
      pcall(function()
        view:DeactivateWidget()
        view:SetVisibility(1)
      end)
    end
  end
end

function M.leaveLobby()
  M.view = nil
  M.address = nil
  M.buttons = {}
  M.buttonCards = {}
  M.cards = {}
  M.difficultyButtons = {}
  M.ok = nil
  M.cancel = nil
  M.left = nil
  M.requested = false
  M.opened = false
  M.finishing = false
  M.buildError = nil
  M.loggedErrors = nil
end

function M.install(H)
  if M.installed then return end
  M.installed = true
  if type(RegisterHook) ~= 'function' then
    Bridge.log('map picker hooks unavailable')
    return
  end
  local okClick, clickError = pcall(RegisterHook, '/Script/CommonUI.CommonButtonBase:HandleButtonClicked', function(context)
    local ok, object = pcall(function() return context:get() end)
    if not ok or not isValid(object) then return end
    local okView = isValid(M.view) and M.opened
    local okCancel = isValid(M.cancel) and addressOf(object) == addressOf(M.cancel)
    if not okView and not okCancel then return end
    local clicked, err = pcall(M.click, H, object)
    if not clicked then Bridge.log('map picker click failed: ' .. tostring(err)) end
  end)
  if not okClick then Bridge.log('map picker click hook failed: ' .. tostring(clickError)) end
  local okCancel, cancelError = pcall(RegisterHook, '/Script/DungeonCrawler.DungeonSelectV2Widget:OnCancel', function(context)
    local ok, widget = pcall(function() return context:get() end)
    if ok and isValid(widget) and isValid(M.view) and addressOf(widget) == addressOf(M.view) then
      M.finish(H, false)
    end
  end)
  if not okCancel then Bridge.log('map picker cancel hook failed: ' .. tostring(cancelError)) end
  local okOk, okError = pcall(RegisterHook, '/Script/DungeonCrawler.DungeonSelectV2Widget:OnOk', function(context)
    local ok, widget = pcall(function() return context:get() end)
    if ok and isValid(widget) and isValid(M.view) and addressOf(widget) == addressOf(M.view) then
      M.finish(H, true)
    end
  end)
  if not okOk then Bridge.log('map picker ok hook failed: ' .. tostring(okError)) end
end

return M
