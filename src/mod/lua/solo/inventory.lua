-- Minimal solo player inventory snapshot/restore over the file bridge.
-- Persistent data lives in SQLite (containers/items); the files below are
-- transient request/response IPC with C++ SoloService:
--   inventory-load-request.txt -> inventory-restore.txt
--   inventory-save-request.txt -> inventory-save-done.txt
local Runtime = assert(_G.__DARKERLAB_RUNTIME, 'runtime.lua is not initialized')
local Bridge = assert(_G.__SOLO_BRIDGE, 'solo bridge is not initialized')
local Session = assert(_G.__SOLO_SESSION, 'session is not initialized')

local M = {}

local S = {
  load = nil,
  restoredRecords = nil,
  restoredPawn = nil,
  reapplyErrorLogged = nil,
}

local valid, unwrap, text, number = Runtime.valid, Runtime.unwrap, Runtime.text, Runtime.number

local function itemDataApi()
  local okLib, lib = pcall(StaticFindObject, '/Script/DungeonCrawler.Default__DCDataBlueprintLibrary')
  local okGet, get = pcall(StaticFindObject, '/Script/DungeonCrawler.DCDataBlueprintLibrary:GetItemData')
  if okLib and lib and okGet and get then return lib, get end
  return nil, nil
end

local function eachOwnedItem(p, callback)
  if not valid(p) then return false, 'pawn unavailable' end
  local component = p.InventoryComponentV2
  if not valid(component) then return false, 'InventoryComponentV2 unavailable' end
  local list = component.InventoryList
  if not list then return false, 'InventoryList unavailable' end
  local ok, err = pcall(function()
    for index = 1, #list do
      local inventory = unwrap(list[index])
      if valid(inventory) then
        local inventoryId = number(inventory.InventoryId, 0)
        if inventoryId == 2 or inventoryId == 3 then
          local values = inventory.Values
          if values and values.ForEach then
            values:ForEach(function(_, raw)
              callback(inventory, raw)
            end)
          elseif values then
            for _, raw in pairs(values) do callback(inventory, raw) end
          end
        end
      end
    end
  end)
  if not ok then return false, tostring(err) end
  return true
end

local PROPERTY_BLOB_LIMIT = 4096
local PROPERTY_ROW_LIMIT = 64
local PROPERTY_TYPE_DEFAULT = 'DesignDataItemPropertyType'

local capturePropertyArray
local encodePropertyArray
local decodePropertyArray

local function propertyField(object, name)
  if object == nil then return nil end
  local ok, value = pcall(function() return object[name] end)
  if ok then return value end
  return nil
end

local function encodePropertyText(value)
  return (tostring(value):gsub('[^A-Za-z0-9_.:%-]', function(char)
    return string.format('%%%02X', string.byte(char))
  end))
end

local function decodePropertyText(value)
  return (tostring(value):gsub('%%(%x%x)', function(hex)
    return string.char(tonumber(hex, 16))
  end))
end

local function readAssetReference(value)
  if value == nil then return nil, nil end
  local name = text(propertyField(value, 'PrimaryAssetName'))
  if name == '' then return nil, nil end
  local typeValue = propertyField(value, 'PrimaryAssetType')
  local typeName = typeValue ~= nil and text(propertyField(typeValue, 'Name')) or nil
  if typeName == '' then typeName = nil end
  return name, typeName
end

local function capturePropertyRow(raw, depth)
  if raw == nil then return nil end
  local name, typeName = readAssetReference(propertyField(raw, 'PropertyTypeId'))
  if not name then return nil end
  local value = number(propertyField(raw, 'PropertyValue'), nil)
  if value == nil or value ~= value or value == math.huge or value == -math.huge then return nil end
  local row = {
    name = name,
    type = typeName or PROPERTY_TYPE_DEFAULT,
    value = value,
  }
  local enchantName, enchantType = readAssetReference(propertyField(raw, 'EnchantSourceItemId'))
  if enchantName then
    row.enchant = enchantName
    row.enchantType = enchantType or 'None'
  end
  local tagValue = propertyField(raw, 'PropertyType')
  if tagValue ~= nil then
    local tag = text(propertyField(tagValue, 'TagName'))
    if tag ~= '' then row.tag = tag end
  end
  if (depth or 0) < 2 then
    local nested = propertyField(raw, 'SecondaryEnchantArray')
    if nested ~= nil then
      local rows = capturePropertyArray(nested, (depth or 0) + 1)
      if #rows > 0 then row.secondary = rows end
    end
  end
  return row
end

capturePropertyArray = function(rawArray, depth)
  local rows = {}
  if rawArray == nil then return rows end
  pcall(function()
    local count = #rawArray
    if type(count) ~= 'number' or count <= 0 then return end
    for index = 1, math.min(count, PROPERTY_ROW_LIMIT) do
      local ok, row = pcall(capturePropertyRow, unwrap(rawArray[index]), depth or 0)
      if ok and row then rows[#rows + 1] = row end
    end
  end)
  return rows
end

local function encodePropertyRow(row)
  local parts = {
    't=' .. encodePropertyText(row.name),
    'tt=' .. encodePropertyText(row.type or PROPERTY_TYPE_DEFAULT),
    'v=' .. string.format('%.17g', row.value),
  }
  if row.enchant then
    parts[#parts + 1] = 'e=' .. encodePropertyText(row.enchant)
    parts[#parts + 1] = 'et=' .. encodePropertyText(row.enchantType or 'None')
  end
  if row.tag then parts[#parts + 1] = 'tg=' .. encodePropertyText(row.tag) end
  if row.secondary and #row.secondary > 0 then
    local nested = encodePropertyArray(row.secondary)
    if nested ~= '' then parts[#parts + 1] = 'sa=' .. encodePropertyText(nested) end
  end
  return table.concat(parts, ',')
end

encodePropertyArray = function(rows)
  if type(rows) ~= 'table' or #rows == 0 then return '' end
  local entries = {}
  local length = 3 -- "v1|"
  for index = 1, math.min(#rows, PROPERTY_ROW_LIMIT) do
    local entry = encodePropertyRow(rows[index])
    local added = #entry + (#entries > 0 and 1 or 0)
    if length + added > PROPERTY_BLOB_LIMIT then
      if #entries == 0 then return '' end
      break
    end
    entries[#entries + 1] = entry
    length = length + added
  end
  if #entries == 0 then return '' end
  return 'v1|' .. table.concat(entries, ';')
end

local function parsePropertyRow(entry, depth)
  local fields = {}
  for key, value in string.gmatch(entry, '([a-z]+)=([^,;|]*)') do fields[key] = value end
  if not fields.t then return nil end
  local name = decodePropertyText(fields.t)
  if name == '' then return nil end
  local typeName = fields.tt and decodePropertyText(fields.tt) or ''
  if typeName == '' then typeName = PROPERTY_TYPE_DEFAULT end
  local value = tonumber(fields.v or '')
  if value == nil or value ~= value then return nil end
  local row = { name = name, type = typeName, value = value }
  if fields.e then
    local enchant = decodePropertyText(fields.e)
    if enchant ~= '' then
      row.enchant = enchant
      local enchantType = fields.et and decodePropertyText(fields.et) or ''
      row.enchantType = enchantType ~= '' and enchantType or 'None'
    end
  end
  if fields.tg then
    local tag = decodePropertyText(fields.tg)
    if tag ~= '' then row.tag = tag end
  end
  if (depth or 0) < 2 and fields.sa then
    local nested = decodePropertyText(fields.sa)
    local rows = decodePropertyArray(nested, (depth or 0) + 1)
    if #rows > 0 then row.secondary = rows end
  end
  return row
end

decodePropertyArray = function(blob, depth)
  if type(blob) ~= 'string' or blob == '' or #blob > PROPERTY_BLOB_LIMIT then return {} end
  local payload = blob:match('^v1|(.*)$')
  if not payload then return {} end
  local rows = {}
  pcall(function()
    for entry in payload:gmatch('[^;]+') do
      if #rows >= PROPERTY_ROW_LIMIT then break end
      local parsed, row = pcall(parsePropertyRow, entry, depth or 0)
      if parsed and row then rows[#rows + 1] = row end
    end
  end)
  return rows
end

local function capturePropertyBlob(data, fieldName)
  local ok, blob = pcall(function()
    return encodePropertyArray(capturePropertyArray(propertyField(data, fieldName), 0))
  end)
  if ok and type(blob) == 'string' then return blob end
  Bridge.log('inventory property capture failed ' .. fieldName .. ': ' .. tostring(blob))
  return ''
end

local EXTRA_BLOB_LIMIT = 8192
local EXTRA_ENTRY_LIMIT = 256
local EXTRA_ARRAY_LIMIT = 64
local EXTRA_DEPTH_LIMIT = 2
local EXTRA_SKIP = {
  ItemId = true,
  ItemUniqueId = true,
  InventoryId = true,
  SlotId = true,
  ItemCount = true,
  ItemDataPrimaryPropertyArray = true,
  ItemDataSecondaryPropertyArray = true,
}
local EXTRA_NUMBER_KINDS = {
  IntProperty = true,
  Int8Property = true,
  Int16Property = true,
  Int32Property = true,
  Int64Property = true,
  UInt16Property = true,
  UInt32Property = true,
  UInt64Property = true,
  ByteProperty = true,
  FloatProperty = true,
  DoubleProperty = true,
  EnumProperty = true,
}
local EXTRA_STRING_KINDS = { StrProperty = true, TextProperty = true, NameProperty = true }

local function finiteNumber(value)
  local parsed = number(value, nil)
  if parsed == nil or parsed ~= parsed or parsed == math.huge or parsed == -math.huge then return nil end
  return parsed
end

local function extraKindTag(kind)
  if kind == 'BoolProperty' then return 'b' end
  if EXTRA_NUMBER_KINDS[kind] then return 'n' end
  if EXTRA_STRING_KINDS[kind] then return 's' end
  return nil
end

local function encodeExtraScalar(kind, raw)
  local value = unwrap(raw)
  if kind == 'BoolProperty' then
    if type(value) == 'boolean' then return 'b', value and '1' or '0' end
    local flag = finiteNumber(value)
    if flag == nil then return nil end
    return 'b', flag ~= 0 and '1' or '0'
  end
  if EXTRA_NUMBER_KINDS[kind] then
    local parsed = finiteNumber(value)
    if parsed == nil then return nil end
    return 'n', string.format('%.17g', parsed)
  end
  if EXTRA_STRING_KINDS[kind] then
    if value == nil then return nil end
    return 's', encodePropertyText(text(value))
  end
  return nil
end

local captureExtraProperty

captureExtraProperty = function(entries, prefix, prop, value, depth)
  local kind = ''
  pcall(function() kind = prop:GetClass():GetFName():ToString() end)
  if kind == 'StructProperty' then
    if depth >= EXTRA_DEPTH_LIMIT then return end
    local struct
    pcall(function() struct = prop:GetStruct() end)
    if not struct then return end
    pcall(function()
      struct:ForEachProperty(function(child)
        local childOk, childName = pcall(function() return child:GetFName():ToString() end)
        if not childOk or type(childName) ~= 'string' or childName == '' then return end
        local valueOk, childValue = pcall(function() return value[childName] end)
        if not valueOk or childValue == nil then return end
        captureExtraProperty(entries, prefix .. '.' .. childName, child, childValue, depth + 1)
      end)
    end)
    return
  end
  if kind == 'ArrayProperty' then
    local innerKind, innerProp
    pcall(function()
      innerProp = prop:GetInner()
      if innerProp then innerKind = innerProp:GetClass():GetFName():ToString() end
    end)
    local tag = extraKindTag(innerKind)
    if tag then
      local items = {}
      local complete = true
      local readOk = pcall(function()
        local length = tonumber(#value) or 0
        if length > EXTRA_ARRAY_LIMIT then length = EXTRA_ARRAY_LIMIT end
        for index = 1, length do
          local okItem, rawItem = pcall(function() return value[index] end)
          if not okItem then complete = false; break end
          local itemTag, encoded = encodeExtraScalar(innerKind, rawItem)
          if itemTag ~= tag then complete = false; break end
          items[#items + 1] = encoded
        end
      end)
      if not readOk then complete = false end
      if complete then entries[prefix] = 'a:' .. tag .. ':' .. table.concat(items, ',') end
      return
    end
    if innerKind == 'StructProperty' and innerProp and depth < EXTRA_DEPTH_LIMIT then
      pcall(function()
        local length = tonumber(#value) or 0
        if length > EXTRA_ARRAY_LIMIT then length = EXTRA_ARRAY_LIMIT end
        for index = 1, length do
          local okItem, itemValue = pcall(function() return value[index] end)
          if okItem and itemValue ~= nil then
            captureExtraProperty(entries, prefix .. '.' .. index, innerProp, unwrap(itemValue), depth + 1)
          end
        end
      end)
    end
    return
  end
  local tag, encoded = encodeExtraScalar(kind, value)
  if tag then entries[prefix] = tag .. ':' .. encoded end
end

local function encodeExtraEntries(entries)
  local keys = {}
  for key in pairs(entries) do keys[#keys + 1] = key end
  table.sort(keys)
  local parts = {}
  local length = 3
  for _, key in ipairs(keys) do
    if #parts >= EXTRA_ENTRY_LIMIT then break end
    local value = entries[key]
    if type(value) == 'string' and value ~= '' and type(key) == 'string' and key:match('^[%w_%.]+$') then
      local entry = key .. '=' .. value
      local added = #entry + (#parts > 0 and 1 or 0)
      if length + added > EXTRA_BLOB_LIMIT then
        if #parts == 0 then return '' end
        break
      end
      parts[#parts + 1] = entry
      length = length + added
    end
  end
  if #parts == 0 then return '' end
  return 'v1|' .. table.concat(parts, ';')
end

local function captureExplicitNumber(entries, data, name)
  if entries[name] ~= nil then return end
  local ok, raw = pcall(function() return data[name] end)
  if not ok or raw == nil then return end
  local parsed = finiteNumber(unwrap(raw))
  if parsed ~= nil then entries[name] = 'n:' .. string.format('%.17g', parsed) end
end

local function captureExplicitBool(entries, data, name)
  if entries[name] ~= nil then return end
  local ok, raw = pcall(function() return data[name] end)
  if not ok or raw == nil then return end
  local value = unwrap(raw)
  if type(value) == 'boolean' then
    entries[name] = value and 'b:1' or 'b:0'
    return
  end
  local parsed = finiteNumber(value)
  if parsed ~= nil then entries[name] = parsed ~= 0 and 'b:1' or 'b:0' end
end

local function captureExplicitNumberArray(entries, data, name)
  if entries[name] ~= nil then return end
  local ok, raw = pcall(function() return data[name] end)
  if not ok or raw == nil then return end
  local items = {}
  local complete = true
  local readOk = pcall(function()
    local length = tonumber(#raw) or 0
    if length > EXTRA_ARRAY_LIMIT then length = EXTRA_ARRAY_LIMIT end
    for index = 1, length do
      local okItem, item = pcall(function() return raw[index] end)
      local parsed = okItem and finiteNumber(unwrap(item)) or nil
      if parsed == nil then complete = false; break end
      items[#items + 1] = string.format('%.17g', parsed)
    end
  end)
  if not readOk then complete = false end
  if complete then entries[name] = 'a:n:' .. table.concat(items, ',') end
end

local function captureExtra(data)
  local ok, blob = pcall(function()
    local entries = {}
    pcall(function()
      local struct = StaticFindObject('/Script/DungeonCrawler.ItemData')
      if not struct then return end
      struct:ForEachProperty(function(prop)
        local nameOk, name = pcall(function() return prop:GetFName():ToString() end)
        if not nameOk or type(name) ~= 'string' or name == '' or EXTRA_SKIP[name] or entries[name] ~= nil then return end
        local valueOk, value = pcall(function() return data[name] end)
        if not valueOk or value == nil then return end
        captureExtraProperty(entries, name, prop, value, 0)
      end)
    end)
    captureExplicitNumber(entries, data, 'ItemAmmoCount')
    captureExplicitNumber(entries, data, 'ItemContentsCount')
    captureExplicitNumber(entries, data, 'ItemOriginType')
    captureExplicitNumber(entries, data, 'LootState')
    captureExplicitNumber(entries, data, 'Durability')
    captureExplicitNumber(entries, data, 'ItemDurability')
    captureExplicitNumber(entries, data, 'CurrentDurability')
    captureExplicitNumber(entries, data, 'MaxDurability')
    captureExplicitBool(entries, data, 'bEquipped')
    captureExplicitBool(entries, data, 'Tradable')
    captureExplicitNumberArray(entries, data, 'PermittedAreas')
    return encodeExtraEntries(entries)
  end)
  if ok and type(blob) == 'string' then return blob end
  Bridge.log('inventory extra capture failed: ' .. tostring(blob))
  return ''
end

local function validExtraEncodedText(value)
  if type(value) ~= 'string' then return false end
  local index, length = 1, #value
  while index <= length do
    local char = value:sub(index, index)
    if char == '%' then
      if not value:sub(index + 1, index + 2):match('^%x%x$') then return false end
      index = index + 3
    elseif char:match('[A-Za-z0-9_.:%-]') then
      index = index + 1
    else
      return false
    end
  end
  return true
end

local function validExtraNumberText(value)
  if type(value) ~= 'string' or value == '' then return false end
  if not value:match('^[0-9eE%+%-%.]+$') then return false end
  local parsed = tonumber(value)
  return parsed ~= nil and parsed == parsed and parsed ~= math.huge and parsed ~= -math.huge
end

local function validExtraKey(key)
  if type(key) ~= 'string' or key == '' or key:sub(1, 1) == '.' or key:sub(-1) == '.' then return false end
  if key:find('%.%.') then return false end
  return key:match('^[A-Za-z0-9_.]+$') ~= nil
end

local function parseExtraValue(raw)
  if type(raw) ~= 'string' then return nil end
  local kind, sep, body = raw:sub(1, 1), raw:sub(2, 2), raw:sub(3)
  if sep ~= ':' then return nil end
  if kind == 'n' then
    if not validExtraNumberText(body) then return nil end
    return tonumber(body)
  end
  if kind == 'b' then
    if body == '1' then return true end
    if body == '0' then return false end
    return nil
  end
  if kind == 's' then
    if not validExtraEncodedText(body) then return nil end
    return decodePropertyText(body)
  end
  if kind == 'a' then
    local itemTag, itemSep, list = body:sub(1, 1), body:sub(2, 2), body:sub(3)
    if itemTag == '' or itemSep ~= ':' then return nil end
    local result = {}
    if list == '' then return result end
    local count = 0
    for item in (list .. ','):gmatch('([^,]*),') do
      count = count + 1
      if count > EXTRA_ARRAY_LIMIT or item == '' then return nil end
      if itemTag == 'n' then
        if not validExtraNumberText(item) then return nil end
        result[#result + 1] = tonumber(item)
      elseif itemTag == 'b' then
        if item == '1' then result[#result + 1] = true
        elseif item == '0' then result[#result + 1] = false
        else return nil end
      elseif itemTag == 's' then
        if not validExtraEncodedText(item) then return nil end
        result[#result + 1] = decodePropertyText(item)
      else
        return nil
      end
    end
    return result
  end
  return nil
end

local function decodeExtra(blob)
  if type(blob) ~= 'string' or blob == '' then return {} end
  if #blob > EXTRA_BLOB_LIMIT then return nil, 'extra blob too large' end
  local payload = blob:match('^v1|(.*)$')
  if not payload or payload == '' then return nil, 'invalid extra header' end
  local result = {}
  local count = 0
  for entry in (payload .. ';'):gmatch('([^;]*);') do
    count = count + 1
    if count > EXTRA_ENTRY_LIMIT then return nil, 'too many extra entries' end
    if entry == '' then return nil, 'empty extra entry' end
    local key, raw = entry:match('^([^=]+)=(.*)$')
    if not key or not raw or not validExtraKey(key) then return nil, 'malformed extra entry' end
    if result[key] ~= nil then return nil, 'duplicate extra entry' end
    local value = parseExtraValue(raw)
    if value == nil then return nil, 'malformed extra value' end
    result[key] = value
  end
  if count == 0 then return nil, 'empty extra payload' end
  return result
end

local function snapshot(p)
  local lib, get = itemDataApi()
  if not lib or not get then return nil, 'ItemData API unavailable' end
  local records = {}
  local failure
  local ok, err = eachOwnedItem(p, function(inventory, raw)
    if failure then return end
    local readOk, readErr = pcall(function()
      local data = get(lib, unwrap(raw))
      if not data then error('GetItemData returned nil') end
      local itemId = text(data.ItemId and data.ItemId.PrimaryAssetName)
      if itemId:find(':', 1, true) then itemId = itemId:match('([^:]+)$') end
      if itemId == '' then error('missing ItemId') end
      local inventoryId = number(data.InventoryId, number(inventory.InventoryId, 0))
      if inventoryId ~= 2 and inventoryId ~= 3 then error('invalid InventoryId ' .. tostring(inventoryId)) end
      local slot = math.floor(number(data.SlotId, 0))
      if inventoryId == 3 and slot < 0 then error('invalid equipment slot') end
      records[#records + 1] = {
        itemId = itemId,
        quantity = math.max(1, math.floor(number(data.ItemCount, 1))),
        inventoryId = inventoryId,
        slot = slot,
        uniqueId = math.floor(number(data.ItemUniqueId, 0)),
        propsPrimary = capturePropertyBlob(data, 'ItemDataPrimaryPropertyArray'),
        propsSecondary = capturePropertyBlob(data, 'ItemDataSecondaryPropertyArray'),
        extra = captureExtra(data),
      }
    end)
    if not readOk then failure = tostring(readErr) end
  end)
  if not ok then return nil, err end
  if failure then return nil, 'snapshot read failed: ' .. failure end
  table.sort(records, function(a, b)
    if a.inventoryId ~= b.inventoryId then return a.inventoryId > b.inventoryId end
    if a.slot ~= b.slot then return a.slot < b.slot end
    return a.uniqueId < b.uniqueId
  end)
  return records
end

local function bridgePath(name)
  return Bridge.hallDir .. name
end

local function writeFields(name, fields)
  return Bridge.writeText(bridgePath(name), Bridge.serializeFields(fields))
end

local function putItemFields(fields, index, record)
  local prefix = 'item_' .. tostring(index) .. '_'
  fields[prefix .. 'id'] = record.itemId
  fields[prefix .. 'quantity'] = tostring(record.quantity)
  fields[prefix .. 'inventory'] = tostring(record.inventoryId)
  fields[prefix .. 'slot'] = tostring(record.slot)
  fields[prefix .. 'unique'] = string.format('%.0f', record.uniqueId or 0)
  if type(record.propsPrimary) == 'string' and record.propsPrimary ~= '' then
    fields[prefix .. 'props_primary'] = record.propsPrimary
  end
  if type(record.propsSecondary) == 'string' and record.propsSecondary ~= '' then
    fields[prefix .. 'props_secondary'] = record.propsSecondary
  end
  if type(record.extra) == 'string' and record.extra ~= '' then
    fields[prefix .. 'extra'] = record.extra
  end
end

function M.requestLoad(characterId, classId, runId)
  if type(characterId) ~= 'string' or characterId == '' then
    Bridge.log('inventory load skipped: missing character id')
    return false
  end
  local nonce = tostring(runId or '') .. '-' .. tostring(os.time()) .. '-' .. tostring(math.random(100000, 999999))
  Bridge.remove(bridgePath('inventory-restore.txt'))
  local ok, err = writeFields('inventory-load-request.txt', {
    session = Session.sessionId(),
    id = characterId,
    ['class'] = tostring(classId or 0),
    run = tostring(runId or ''),
    nonce = nonce,
  })
  if not ok then
    Bridge.log('inventory load request failed: ' .. tostring(err))
    return false
  end
  S.load = {
    nonce = nonce,
    id = characterId,
    class = tonumber(classId) or 0,
    run = tostring(runId or ''),
    done = false,
    startedAt = os.time(),
  }
  S.restoredRecords = nil
  S.restoredPawn = nil
  S.reapplyErrorLogged = nil
  Bridge.log('inventory load requested id=' .. characterId .. ' run=' .. tostring(runId))
  return true
end

function M.requestSave(pc, run, characterId, classId)
  local p = pc and pc.Pawn
  if not valid(p) then
    Bridge.log('inventory save skipped: pawn unavailable')
    return false
  end
  local records, err = snapshot(p)
  if not records then
    Bridge.log('inventory save skipped: ' .. tostring(err))
    return false
  end
  local fields = {
    session = Session.sessionId(),
    id = tostring(characterId or ''),
    ['class'] = tostring(classId or 0),
    run = tostring(run or ''),
    count = tostring(#records),
  }
  local extraCount = 0
  for index, record in ipairs(records) do
    putItemFields(fields, index - 1, record)
    if type(record.extra) == 'string' and record.extra ~= '' then extraCount = extraCount + 1 end
  end
  local ok, writeErr = writeFields('inventory-save-request.txt', fields)
  if not ok then
    Bridge.log('inventory save request failed: ' .. tostring(writeErr))
    return false
  end
  Bridge.log('inventory save requested count=' .. tostring(#records) .. ' extras=' .. tostring(extraCount) .. ' run=' .. tostring(run))
  return true
end

local function fname(value)
  local ok, helpers = pcall(require, 'UEHelpers')
  if ok and helpers and helpers.FindOrAddFName then
    local made, result = pcall(helpers.FindOrAddFName, value)
    if made then return result end
  end
  return value
end

local function assetId(assetType, assetName)
  return {
    PrimaryAssetName = fname(assetName),
    PrimaryAssetType = { Name = fname(assetType) },
  }
end

local function buildPropertyRow(entry)
  local row = {
    PropertyTypeId = assetId(entry.type or PROPERTY_TYPE_DEFAULT, entry.name),
    PropertyValue = entry.value,
    EnchantSourceItemId = assetId(entry.enchantType or 'None', entry.enchant or 'None'),
  }
  if entry.tag then row.PropertyType = { TagName = fname(entry.tag) } end
  if entry.secondary and #entry.secondary > 0 then
    local nested = {}
    for index, child in ipairs(entry.secondary) do nested[index] = buildPropertyRow(child) end
    row.SecondaryEnchantArray = nested
  end
  return row
end

local function buildPropertyArray(blob)
  local rows = decodePropertyArray(blob, 0)
  local result = {}
  for index, entry in ipairs(rows) do result[index] = buildPropertyRow(entry) end
  return result
end

local MATERIALIZE_RESERVED = {
  ItemId = true,
  ItemUniqueId = true,
  InventoryId = true,
  SlotId = true,
  ItemCount = true,
  ItemDataPrimaryPropertyArray = true,
  ItemDataSecondaryPropertyArray = true,
}

local function applyExtraField(data, path, value)
  local parts = {}
  for part in tostring(path):gmatch('[^.]+') do parts[#parts + 1] = part end
  if #parts == 0 or MATERIALIZE_RESERVED[parts[1]] then return end
  if #parts == 1 then
    data[parts[1]] = value
    return
  end
  local node = data
  for index = 1, #parts - 1 do
    local key = tonumber(parts[index]) or parts[index]
    local child = node[key]
    if type(child) ~= 'table' then
      child = {}
      node[key] = child
    end
    node = child
  end
  local last = parts[#parts]
  node[tonumber(last) or last] = value
end

local function aliasTarget(alias)
  if type(alias) == 'string' then return alias ~= '' and alias or nil end
  if type(alias) == 'table' then
    local base = alias.baseItemId
    if type(base) == 'string' and base ~= '' then return base end
    local gameItemId = alias.gameItemId
    if type(gameItemId) == 'string' and gameItemId ~= '' then return gameItemId end
  end
  return nil
end

local function resolveModItemId(itemId)
  if type(itemId) ~= 'string' or itemId == '' then return nil end
  local aliases = rawget(_G, '__DARKERLAB_MOD_ITEM_ALIASES')
  if type(aliases) == 'table' then
    local modId, localId = itemId:match('^([^:]+):(.+)$')
    if modId then
      local modAliases = aliases[modId]
      if type(modAliases) == 'table' then
        local base = aliasTarget(modAliases[itemId])
          or aliasTarget(modAliases[localId])
          or aliasTarget(modAliases[modId .. ':' .. localId])
        if base then return base end
      end
      local direct = aliasTarget(aliases[itemId])
      if direct then return direct end
    else
      local direct = aliasTarget(aliases[itemId])
      if direct then return direct end
    end
  end
  local mods = rawget(_G, '__DARKERLAB_MODS')
  if type(mods) == 'table' and type(mods.resolveItemAlias) == 'function' then
    local ok, resolved = pcall(mods.resolveItemAlias, itemId)
    if ok then
      local base = aliasTarget(resolved)
      if base then return base end
    end
  end
  return nil
end

local function materialize(record)
  local extra = record.extraFields
  if extra == nil and type(record.extra) == 'string' and record.extra ~= '' then
    extra = decodeExtra(record.extra) or {}
  end
  extra = extra or {}
  local function pick(name, fallback)
    local value = extra[name]
    if value == nil then return fallback end
    return value
  end
  local resolvedItemId = resolveModItemId(record.itemId) or record.itemId
  local data = {
    ItemId = assetId('ItemData', resolvedItemId),
    ItemUniqueId = record.uniqueId,
    InventoryId = record.inventoryId,
    SlotId = record.slot,
    ItemCount = record.quantity,
    ItemAmmoCount = pick('ItemAmmoCount', 0),
    ItemContentsCount = pick('ItemContentsCount', 0),
    ItemOriginType = pick('ItemOriginType', 0),
    LootState = pick('LootState', 3),
    bEquipped = pick('bEquipped', record.inventoryId == 3),
    Tradable = pick('Tradable', true),
    ItemDataPrimaryPropertyArray = buildPropertyArray(record.propsPrimary),
    ItemDataSecondaryPropertyArray = buildPropertyArray(record.propsSecondary),
    PermittedAreas = pick('PermittedAreas', {}),
  }
  for path, value in pairs(extra) do
    local top = tostring(path):match('^([^.]+)')
    if top and not MATERIALIZE_RESERVED[top] then
      applyExtraField(data, path, value)
    end
  end
  return data
end

local function applyRecords(p, records)
  local component = p.InventoryComponentV2
  if not valid(component) then return false, 'InventoryComponentV2 unavailable' end
  local hasApi = pcall(function()
    if component.ClearInventoryItems == nil then error('ClearInventoryItems missing') end
    if component.AddItemDataToInventory == nil then error('AddItemDataToInventory missing') end
  end)
  if not hasApi then return false, 'inventory API unavailable' end
  local used = {}
  for index, record in ipairs(records) do
    local unique = math.floor(number(record.uniqueId, 0))
    if unique <= 0 or used[tostring(unique)] then
      unique = 4000000000000 + index
      while used[tostring(unique)] do unique = unique + 1 end
    end
    used[tostring(unique)] = true
    record.uniqueId = unique
  end
  local cleared, clearErr = pcall(function() component:ClearInventoryItems() end)
  if not cleared then return false, 'ClearInventoryItems failed: ' .. tostring(clearErr) end
  for _, record in ipairs(records) do
    local added, addErr = pcall(function()
      local accepted = component:AddItemDataToInventory(record.inventoryId, materialize(record))
      if accepted == false then error('native item insertion rejected') end
    end)
    if not added then return false, 'AddItemDataToInventory failed: ' .. tostring(addErr) end
  end
  return true
end

function M.capture(p)
  if not valid(p) then return nil, 'pawn unavailable' end
  local ok, records = pcall(snapshot, p)
  if not ok then return nil, tostring(records) end
  if type(records) ~= 'table' then return nil, 'snapshot unavailable' end
  return records
end

function M.restoreCaptured(p, records)
  if not valid(p) then return false, 'pawn unavailable' end
  if type(records) ~= 'table' then return false, 'no records' end
  local ok, applied, err = pcall(applyRecords, p, records)
  if not ok then return false, tostring(applied) end
  if not applied then return false, tostring(err) end
  return true
end

local function readRestoreItems(fields)
  local count = tonumber(fields.count)
  if not count or count < 0 or count > 512 then return nil, 'invalid item count' end
  local records = {}
  for index = 0, count - 1 do
    local prefix = 'item_' .. tostring(index) .. '_'
    local itemId = fields[prefix .. 'id']
    if itemId == nil or itemId == '' then return nil, 'missing item id at ' .. tostring(index) end
    itemId = resolveModItemId(itemId) or itemId
    if itemId:find(':', 1, true) then itemId = itemId:match('([^:]+)$') end
    local inventoryId = tonumber(fields[prefix .. 'inventory'])
    if inventoryId ~= 2 and inventoryId ~= 3 then return nil, 'invalid inventory at ' .. tostring(index) end
    local slot = tonumber(fields[prefix .. 'slot'])
    local quantity = tonumber(fields[prefix .. 'quantity']) or 1
    local unique = tonumber(fields[prefix .. 'unique']) or 0
    if slot == nil then return nil, 'invalid slot at ' .. tostring(index) end
    local extra = fields[prefix .. 'extra'] or ''
    local extraFields
    if extra ~= '' then
      local decoded, decodeErr = decodeExtra(extra)
      if not decoded then
        return nil, 'invalid item extra at ' .. tostring(index) .. ': ' .. tostring(decodeErr)
      end
      extraFields = decoded
    end
    records[#records + 1] = {
      itemId = itemId,
      quantity = math.max(1, math.floor(quantity)),
      inventoryId = inventoryId,
      slot = math.floor(slot),
      uniqueId = math.floor(unique),
      propsPrimary = fields[prefix .. 'props_primary'] or '',
      propsSecondary = fields[prefix .. 'props_secondary'] or '',
      extra = extra,
      extraFields = extraFields,
    }
  end
  return records
end

local function highestOwnedUniqueId(p)
  local highest = 0
  local lib, get = itemDataApi()
  if not lib or not get then return highest end
  pcall(eachOwnedItem, p, function(_, raw)
    local ok, data = pcall(function() return get(lib, unwrap(raw)) end)
    if ok and data then
      local id = math.floor(number(data.ItemUniqueId, 0))
      if id > highest then highest = id end
    end
  end)
  return highest
end

local function nextItemUniqueId(p)
  local highest = highestOwnedUniqueId(p)
  local stamp = math.floor(os.time()) % 100000000
  local candidate = 4100000000000 + stamp * 1000 + math.random(0, 999)
  if candidate <= highest then candidate = highest + 1 end
  return candidate
end

-- Grants a stack into the player's backpack inventory. Unlike restore, this
-- never clears existing items: it only appends one materialized ItemData record
-- through the native inventory component. Mod item aliases resolve to their
-- base/game item id before insertion.
function M.grantItem(p, itemId, quantity)
  if type(itemId) ~= 'string' or itemId == '' or #itemId > 256 then
    return nil, 'itemId must be a non-empty string'
  end
  if quantity == nil then quantity = 1 end
  if type(quantity) ~= 'number' or quantity ~= quantity
    or quantity == math.huge or quantity == -math.huge
    or quantity ~= math.floor(quantity) or quantity < 1 or quantity > 999 then
    return nil, 'quantity must be an integer between 1 and 999'
  end
  local pawn = p
  if not valid(pawn) then
    local innerOk, inner = pcall(function() return p and p.Pawn end)
    if innerOk and valid(inner) then pawn = inner end
  end
  if not valid(pawn) then
    Bridge.log('inventory grant failed item=' .. itemId .. ' qty=' .. tostring(quantity) .. ' reason=pawn unavailable')
    return nil, 'pawn unavailable'
  end
  local resolved = resolveModItemId(itemId) or itemId
  if resolved:find(':', 1, true) then
    Bridge.log('inventory grant failed item=' .. itemId .. ' qty=' .. tostring(quantity) .. ' reason=unknown mod item alias')
    return nil, 'unknown mod item alias: ' .. itemId
  end
  local component = pawn.InventoryComponentV2
  if not valid(component) then
    Bridge.log('inventory grant failed item=' .. resolved .. ' qty=' .. tostring(quantity) .. ' reason=InventoryComponentV2 unavailable')
    return nil, 'InventoryComponentV2 unavailable'
  end
  local hasApi = pcall(function()
    if component.AddItemDataToInventory == nil then error('AddItemDataToInventory missing') end
  end)
  if not hasApi then
    Bridge.log('inventory grant failed item=' .. resolved .. ' qty=' .. tostring(quantity) .. ' reason=inventory API unavailable')
    return nil, 'inventory API unavailable'
  end
  local record = {
    itemId = resolved,
    quantity = quantity,
    inventoryId = 2,
    slot = -1,
    uniqueId = nextItemUniqueId(pawn),
    propsPrimary = '',
    propsSecondary = '',
    extra = '',
    extraFields = {},
  }
  local builtOk, data = pcall(materialize, record)
  if not builtOk then
    Bridge.log('inventory grant failed item=' .. resolved .. ' qty=' .. tostring(quantity) .. ' reason=' .. tostring(data))
    return nil, 'materialize failed: ' .. tostring(data)
  end
  local added, addErr = pcall(function()
    local accepted = component:AddItemDataToInventory(2, data)
    if accepted == false then error('native item insertion rejected') end
  end)
  if not added then
    Bridge.log('inventory grant failed item=' .. resolved .. ' qty=' .. tostring(quantity) .. ' reason=' .. tostring(addErr))
    return nil, 'AddItemDataToInventory failed: ' .. tostring(addErr)
  end
  Bridge.log('inventory grant item=' .. resolved .. ' qty=' .. tostring(quantity))
  return true
end

-- Removes up to `quantity` of an item from the player's live owned inventory
-- (backpack/equipment). The snapshot is validated first; when the player has
-- enough of the resolved item, remaining records are re-applied through
-- ClearInventoryItems/AddItemDataToInventory and rolled back on failure.
function M.takeItem(p, itemId, quantity)
  if type(itemId) ~= 'string' or itemId == '' or #itemId > 256 then
    return nil, 'itemId must be a non-empty string'
  end
  if quantity == nil then quantity = 1 end
  if type(quantity) ~= 'number' or quantity ~= quantity
    or quantity == math.huge or quantity == -math.huge
    or quantity ~= math.floor(quantity) or quantity < 1 or quantity > 999 then
    return nil, 'quantity must be an integer between 1 and 999'
  end
  local pawn = p
  if not valid(pawn) then
    local innerOk, inner = pcall(function() return p and p.Pawn end)
    if innerOk and valid(inner) then pawn = inner end
  end
  if not valid(pawn) then
    Bridge.log('inventory take failed item=' .. itemId .. ' qty=' .. tostring(quantity) .. ' reason=pawn unavailable')
    return nil, 'pawn unavailable'
  end
  local resolved = resolveModItemId(itemId) or itemId
  if resolved:find(':', 1, true) then
    Bridge.log('inventory take failed item=' .. itemId .. ' qty=' .. tostring(quantity) .. ' reason=unknown mod item alias')
    return nil, 'unknown mod item alias: ' .. itemId
  end
  local snapOk, records, snapErr = pcall(snapshot, pawn)
  if not snapOk then
    local message = tostring(records)
    Bridge.log('inventory take failed item=' .. resolved .. ' qty=' .. tostring(quantity) .. ' reason=snapshot failed: ' .. message)
    return nil, 'snapshot failed: ' .. message
  end
  if type(records) ~= 'table' then
    local message = tostring(snapErr or 'snapshot unavailable')
    Bridge.log('inventory take failed item=' .. resolved .. ' qty=' .. tostring(quantity) .. ' reason=' .. message)
    return nil, message
  end
  local remaining = quantity
  local nextRecords = {}
  for _, record in ipairs(records) do
    if remaining > 0 and record.itemId == resolved then
      local take = math.min(record.quantity, remaining)
      remaining = remaining - take
      if take < record.quantity then
        local copy = {}
        for key, value in pairs(record) do copy[key] = value end
        copy.quantity = record.quantity - take
        nextRecords[#nextRecords + 1] = copy
      end
    else
      nextRecords[#nextRecords + 1] = record
    end
  end
  if remaining > 0 then
    local have = quantity - remaining
    local message = 'insufficient items: have ' .. tostring(have) .. ' need ' .. tostring(quantity)
    Bridge.log('inventory take failed item=' .. resolved .. ' qty=' .. tostring(quantity)
      .. ' have=' .. tostring(have) .. ' reason=insufficient')
    return nil, message
  end
  local function rollback(reason)
    local rollOk, rolled, rollErr = pcall(applyRecords, pawn, records)
    Bridge.log('inventory take failed item=' .. resolved .. ' qty=' .. tostring(quantity)
      .. ' reason=' .. reason .. ' rollback=' .. tostring(rollOk and rolled == true)
      .. (rollOk and rolled == true and '' or (' ' .. tostring(rollOk and rollErr or rolled))))
    return nil, reason
  end
  local applyOk, applied, applyErr = pcall(applyRecords, pawn, nextRecords)
  if not applyOk then
    return rollback('inventory update failed: ' .. tostring(applied))
  end
  if not applied then
    return rollback('inventory update failed: ' .. tostring(applyErr))
  end
  Bridge.log('inventory take item=' .. resolved .. ' qty=' .. tostring(quantity))
  return true
end

-- Read-only item count for mods. Resolves mod aliases the same way as
-- grantItem/takeItem, and only counts live owned backpack/equipment stacks.
function M.countItem(p, itemId)
  if type(itemId) ~= 'string' or itemId == '' or #itemId > 256 then
    return nil, 'itemId must be a non-empty string'
  end
  local pawn = p
  if not valid(pawn) then
    local innerOk, inner = pcall(function() return p and p.Pawn end)
    if innerOk and valid(inner) then pawn = inner end
  end
  if not valid(pawn) then return nil, 'pawn unavailable' end
  local resolved = resolveModItemId(itemId) or itemId
  if resolved:find(':', 1, true) then
    return nil, 'unknown mod item alias: ' .. itemId
  end
  local snapOk, records = pcall(snapshot, pawn)
  if not snapOk then return nil, 'snapshot failed: ' .. tostring(records) end
  if type(records) ~= 'table' then return nil, 'snapshot unavailable' end
  local total = 0
  for _, record in ipairs(records) do
    if record.itemId == resolved and type(record.quantity) == 'number' then
      total = total + record.quantity
    end
  end
  return total
end

local function applyRestore(p, fields)
  local records, err = readRestoreItems(fields)
  if not records then return false, err end
  if #records == 0 then
    Bridge.log('inventory restore: database empty, keeping native starter')
    return true
  end
  local previous
  local snapshotOk, captured = pcall(snapshot, p)
  if snapshotOk and captured then previous = captured end
  local ok, applyErr = applyRecords(p, records)
  if not ok then
    Bridge.log('inventory restore failed: ' .. tostring(applyErr))
    if previous and #previous > 0 then
      local rolled, rollErr = pcall(applyRecords, p, previous)
      Bridge.log('inventory restore rollback=' .. tostring(rolled) .. ' ' .. tostring(rollErr))
    end
    return false
  end
  Bridge.log('inventory restored items=' .. tostring(#records))
  S.restoredRecords = records
  local address = nil
  pcall(function() address = p:GetAddress() end)
  S.restoredPawn = address
  S.reapplyErrorLogged = nil
  return true
end

function M.tick(H, pc, run)
  local p = pc and pc.Pawn
  local load = S.load
  if not valid(p) then return end
  if load and load.done and S.restoredRecords and #S.restoredRecords > 0 then
    local address = nil
    pcall(function() address = p:GetAddress() end)
    if address and address ~= S.restoredPawn and valid(p.InventoryComponentV2) then
      local okReapply, applied, applyErr = pcall(applyRecords, p, S.restoredRecords)
      if okReapply and applied then
        S.restoredPawn = address
        S.reapplyErrorLogged = nil
        Bridge.log('inventory reapplied items=' .. tostring(#S.restoredRecords))
      elseif not S.reapplyErrorLogged or S.reapplyErrorLogged ~= tostring(okReapply and applied or applyErr) then
        S.reapplyErrorLogged = tostring(okReapply and applied or applyErr)
        Bridge.log('inventory reapply pending: ' .. tostring(S.reapplyErrorLogged))
      end
    end
  end
  if not load or load.done then return end
  if run and load.run ~= '' and tostring(run.run) ~= '' and tostring(run.run) ~= load.run then return end
  local dead = false
  pcall(function() dead = p.bIsDead == true end)
  if dead then return end
  if not valid(p.InventoryComponentV2) then return end

  local content = Bridge.readText(bridgePath('inventory-restore.txt'))
  if not content then
    if not load.timeoutLogged and os.time() - load.startedAt >= 15 then
      load.timeoutLogged = true
      Bridge.log('inventory restore response timed out run=' .. tostring(load.run))
    end
    return
  end
  local fields = Bridge.parseFields(content)
  if fields.session ~= Session.sessionId() then return end
  if fields.nonce ~= load.nonce or fields.id ~= load.id then
    Bridge.remove(bridgePath('inventory-restore.txt'))
    Bridge.log('inventory restore ignored stale response')
    return
  end
  load.done = true
  Bridge.remove(bridgePath('inventory-restore.txt'))
  if fields.ok ~= '1' then
    Bridge.log('inventory restore rejected by service run=' .. tostring(load.run))
    return
  end
  local ok, err = pcall(applyRestore, p, fields)
  if not ok then Bridge.log('inventory restore error: ' .. tostring(err)) end
end

return M
