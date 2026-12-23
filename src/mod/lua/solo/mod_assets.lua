-- Runtime mod icon bridge: imports PNG icons from mod assets through the
-- engine's KismetRenderingLibrary and applies them to the donor item art
-- (plus any already-created DCItemCommonWidget instances).
local Runtime = assert(_G.__DARKERLAB_RUNTIME, 'runtime.lua is not initialized')
local Bridge = assert(_G.__SOLO_BRIDGE, 'solo bridge is not initialized')

local M = {}

local S = {
  last = 0,
  applied = {},
  failed = {},
  widgetLogged = {},
}

local valid = Runtime.valid

local function log(message)
  Bridge.log(message)
end

local function modBindings()
  local mods = rawget(_G, '__DARKERLAB_MODS')
  if type(mods) ~= 'table' or type(mods.itemAssetBindings) ~= 'function' then return {} end
  local ok, bindings = pcall(mods.itemAssetBindings)
  if ok and type(bindings) == 'table' then return bindings end
  return {}
end

local function itemArt(itemId)
  local paths = assert(Runtime.adapt and Runtime.adapt.paths, 'adapt/profile.lua paths missing')
  local path = paths.itemRoot .. itemId .. '.' .. itemId
  local okItem, item = pcall(function() return LoadAsset(path) end)
  if not okItem or not valid(item) then return nil, 'item asset unavailable' end
  local artPath, pathError
  local okPath, errPath = pcall(function()
    artPath = item.ArtData:GetObjectID():GetAssetPathName():ToString()
  end)
  if not okPath then pathError = tostring(errPath) end
  if type(artPath) ~= 'string' or artPath == '' then
    local okText, text = pcall(function() return tostring(item.ArtData) end)
    if okText and type(text) == 'string' and text:match('^/Game/') then artPath = text end
  end
  if type(artPath) ~= 'string' or artPath == '' then
    return nil, 'ArtData path unavailable' .. (pathError and (': ' .. pathError) or '')
  end
  local okArt, art = pcall(function() return LoadAsset(artPath) end)
  if not okArt or not valid(art) then return nil, 'art asset unavailable' end
  return art
end

local function importTexture(path)
  local okRenderer, renderer = pcall(StaticFindObject, '/Script/Engine.Default__KismetRenderingLibrary')
  if not okRenderer or not valid(renderer) then return nil, 'KismetRenderingLibrary unavailable' end
  local ok, texture = pcall(function() return renderer:ImportFileAsTexture2D(renderer, path) end)
  if not ok then return nil, tostring(texture) end
  if not valid(texture) then return nil, 'texture import returned invalid object' end
  return texture
end

local function widgetItemIds(widget)
  local ids = {}
  pcall(function()
    if valid(widget.DataAsset) then
      ids[#ids + 1] = widget.DataAsset.IdTag.TagName:ToString()
      ids[#ids + 1] = widget.DataAsset:GetName()
    end
  end)
  return ids
end

local function refreshWidgets(binding, texture)
  local ok, widgets = pcall(function() return FindAllOf('DCItemCommonWidget') end)
  if not ok or type(widgets) ~= 'table' then return end
  local changed = false
  for _, widget in ipairs(widgets) do
    if valid(widget) then
      local matches = false
      for _, id in ipairs(widgetItemIds(widget)) do
        if id == binding.item then matches = true break end
      end
      if matches then
        pcall(function()
          if valid(widget.ItemImage) then
            local resource = widget.ItemImage.Brush and widget.ItemImage.Brush.ResourceObject
            if not valid(resource) or resource:GetAddress() ~= texture:GetAddress() then
              widget.ItemImage:SetBrushFromTexture(texture, false)
              changed = true
            end
          end
          local own = widget.IconTexture
          if not valid(own) or own:GetAddress() ~= texture:GetAddress() then
            widget.IconTexture = texture
            changed = true
          end
        end)
      end
    end
  end
  if changed and not S.widgetLogged[binding.itemId] then
    S.widgetLogged[binding.itemId] = true
    log('mod asset widget applied item=' .. tostring(binding.itemId)
      .. ' gameItem=' .. tostring(binding.item))
  end
end

local function restoreBinding(binding, state)
  if valid(state.art) then
    pcall(function()
      if valid(state.originalIcon) then state.art.ItemIconTexture = state.originalIcon end
      if valid(state.originalLow) then state.art.LowViolenceItemIconTexture = state.originalLow end
    end)
  end
  log('mod asset restored item=' .. tostring(binding.itemId))
end

local function applyBinding(binding)
  local art, artErr = itemArt(binding.item)
  if not art then return nil, artErr end
  local texture, texErr = importTexture(binding.texture)
  if not texture then return nil, texErr end
  local originalIcon, originalLow
  pcall(function() originalIcon = art.ItemIconTexture end)
  pcall(function() originalLow = art.LowViolenceItemIconTexture end)
  local ok, setErr = pcall(function()
    art.ItemIconTexture = texture
    pcall(function() art.LowViolenceItemIconTexture = texture end)
  end)
  if not ok then return nil, 'set icon failed: ' .. tostring(setErr) end
  local appliedIcon
  pcall(function() appliedIcon = art.ItemIconTexture end)
  if not valid(appliedIcon) or appliedIcon:GetAddress() ~= texture:GetAddress() then
    return nil, 'icon assignment did not stick'
  end
  return {
    texture = texture,
    originalIcon = originalIcon,
    originalLow = originalLow,
    art = art,
    binding = binding,
  }
end

function M.tick()
  local now = os.time()
  if now == S.last then return end
  S.last = now
  local bindings = modBindings()
  local active = {}
  for _, binding in ipairs(bindings) do
    active[binding.itemId] = binding
    local state = S.applied[binding.itemId]
    if state and state.binding.item == binding.item and state.binding.texture == binding.texture then
      refreshWidgets(binding, state.texture)
    else
      local result, err = applyBinding(binding)
      if result then
        if state then restoreBinding(state.binding, state) end
        S.applied[binding.itemId] = result
        S.failed[binding.itemId] = nil
        log('mod asset imported item=' .. tostring(binding.itemId)
          .. ' mod=' .. tostring(binding.modId)
          .. ' gameItem=' .. tostring(binding.item)
          .. ' path=' .. tostring(binding.texture))
        refreshWidgets(binding, result.texture)
      else
        if S.failed[binding.itemId] ~= err then
          S.failed[binding.itemId] = err
          log('mod asset import failed item=' .. tostring(binding.itemId)
            .. ' path=' .. tostring(binding.texture)
            .. ' reason=' .. tostring(err))
        end
      end
    end
  end
  for itemId, state in pairs(S.applied) do
    if not active[itemId] then
      restoreBinding(state.binding, state)
      S.applied[itemId] = nil
      S.widgetLogged[itemId] = nil
    end
  end
end

return M
