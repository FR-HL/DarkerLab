-- Solo class initialization before the original tutorial player initializer.
--
-- Pure Lua: writes the tutorial GameMode input and the pre-init pawn
-- CharacterKey, and reads the original class data row for verification.
-- It never writes saves, never loads training/native DLLs, and never
-- synthesizes combat data. A native/external GameMode getter binder can be
-- injected through M.setBinder(fn) when the host supplies one.

local Runtime = assert(_G.__DARKERLAB_RUNTIME, 'runtime.lua is not initialized')
local PATHS = assert(Runtime.adapt and Runtime.adapt.paths, 'adapt/profile.lua paths missing')
local M = {}
M.classNames = assert(Runtime.adapt and Runtime.adapt.classNames, 'adapt/profile.lua classNames missing')
M.classKeys = assert(Runtime.adapt and Runtime.adapt.classKeys, 'adapt/profile.lua classKeys missing')

local NAME_TO_ID, KEY_TO_ID = {}, {}
for index, name in ipairs(M.classNames) do
  NAME_TO_ID[name:lower()] = index
  KEY_TO_ID[M.classKeys[index]:lower()] = index
end

local STATE = rawget(_G, '__DARKERLAB_SOLO_CLASS_PVE_STATE')
if type(STATE) ~= 'table' then
  STATE = {}
  _G.__DARKERLAB_SOLO_CLASS_PVE_STATE = STATE
end
STATE.installed = STATE.installed == true
STATE.hooks = type(STATE.hooks) == 'table' and STATE.hooks or {}
STATE.overrides = type(STATE.overrides) == 'table' and STATE.overrides or {}
STATE.pawns = type(STATE.pawns) == 'table' and STATE.pawns or {}
STATE.appearanceApplied = type(STATE.appearanceApplied) == 'table' and STATE.appearanceApplied or {}

local function log(message)
  local text = '[CLASS-PVE] ' .. tostring(message)
  local bridge = rawget(_G, '__SOLO_BRIDGE')
  if type(bridge) == 'table' and type(bridge.log) == 'function' then
    if pcall(bridge.log, text) then return end
  end
  print(text)
end

local isValid, fullName, addressOf = Runtime.valid, Runtime.fullName, Runtime.address

local function unwrapOwner(context)
  if context == nil then return nil end
  local ok, value = pcall(function() return context:get() end)
  if ok and value ~= nil then return value end
  return context
end

local function normalizeClass(value)
  local numeric = tonumber(value)
  if numeric and numeric == math.floor(numeric) and M.classNames[numeric] then
    return numeric
  end
  if type(value) == 'string' then
    local trimmed = value:match('^%s*(.-)%s*$')
    local mapped = NAME_TO_ID[trimmed:lower()] or KEY_TO_ID[trimmed:lower()]
    if mapped then return mapped end
    local tail = trimmed:match(':(.+)$')
    if tail then
      mapped = NAME_TO_ID[tail:lower()] or KEY_TO_ID[tail:lower()]
      if mapped then return mapped end
    end
  end
  return nil
end

local function isTutorialMode(value)
  if not isValid(value) then return false end
  local name = fullName(value)
  if name == '' or name:find('Default__', 1, true) then return false end
  return name:find(PATHS.tutorialGameModeClass, 1, true) ~= nil
end

local function isDungeonPawn(value)
  if not isValid(value) then return false end
  local name = fullName(value)
  if name == '' or name:find('Default__', 1, true) then return false end
  return name:find(PATHS.dungeonPawnClass, 1, true) ~= nil
end

local function readGenderFromLobby()
  local gender
  pcall(function()
    local pc = FindFirstOf('PlayerController')
    if not isValid(pc) then return end
    local pawn = pc.Pawn
    if not isValid(pawn) then return end
    local key = pawn.CharacterKey
    if key then
      local value = tonumber(key.Gender)
      if value == 1 or value == 2 then gender = value end
    end
  end)
  return gender
end

local function readActiveGender()
  local persistence = rawget(_G, '__SOLO_PERSISTENCE')
  if type(persistence) == 'table' and type(persistence.readActiveCharacter) == 'function' then
    local character = persistence.readActiveCharacter()
    if character and (character.gender == 1 or character.gender == 2) then return character.gender end
  end
  return nil
end

local function resolveGender(explicit)
  if explicit == 1 or explicit == 2 then return explicit end
  if STATE.prepared and (STATE.prepared.gender == 1 or STATE.prepared.gender == 2) then
    return STATE.prepared.gender
  end
  return readActiveGender() or readGenderFromLobby() or 1
end

local function fname(value)
  local ok, helpers = pcall(require, 'UEHelpers')
  if ok and type(helpers) == 'table' and type(helpers.FindOrAddFName) == 'function' then
    local okName, result = pcall(helpers.FindOrAddFName, value)
    if okName and result ~= nil then return result end
  end
  error('UEHelpers.FindOrAddFName unavailable', 0)
end

local function fnameText(value)
  if value == nil then return nil end
  if type(value) == 'string' then return value end
  local ok, text = pcall(function() return value:ToString() end)
  if ok and type(text) == 'string' then return text end
  local okGet, unwrapped = pcall(function() return value:get() end)
  if okGet and unwrapped ~= nil then
    if type(unwrapped) == 'string' then return unwrapped end
    local okInner, inner = pcall(function() return unwrapped:ToString() end)
    if okInner and type(inner) == 'string' then return inner end
  end
  return nil
end

local function readClassInput(mode)
  local ok, value = pcall(function() return mode.TutorialLoadoutClassId end)
  if not ok or value == nil then return nil end
  local okType, typeName = pcall(function() return fnameText(value.PrimaryAssetType.Name) end)
  local okAsset, assetName = pcall(function() return fnameText(value.PrimaryAssetName) end)
  if okType and okAsset and type(typeName) == 'string' and type(assetName) == 'string' then
    return { typeName = typeName, assetName = assetName }
  end
  return nil
end

local function setClassInput(mode, typeName, assetName)
  mode.TutorialLoadoutClassId = {
    PrimaryAssetType = { Name = fname(typeName) },
    PrimaryAssetName = fname(assetName),
  }
end

local function readAppearance(classId, options)
  options = type(options) == 'table' and options or {}
  local explicit = tonumber(options.gender)
  local gender, source
  if explicit == 1 or explicit == 2 then
    gender, source = explicit, 'options'
  elseif readActiveGender() then
    gender, source = readActiveGender(), 'character'
  else
    local lobby = readGenderFromLobby()
    if lobby == 1 or lobby == 2 then gender, source = lobby, 'lobby' else gender, source = 1, 'default' end
  end
  return { classId = classId, gender = gender, genderSource = source }
end

local function readCharacterKey(pawn)
  local classId, gender
  pcall(function()
    local key = pawn.CharacterKey
    if key ~= nil then
      classId = tonumber(key.CharacterClass)
      gender = tonumber(key.Gender)
    end
  end)
  return classId, gender
end

local function applyPawnAppearance(pawn, classId, gender, report)
  if not isValid(pawn) or (gender ~= 1 and gender ~= 2) then return false end
  local currentClass, currentGender = readCharacterKey(pawn)
  if currentGender == gender then
    report.genderAlreadySet = true
    return true
  end
  if currentClass ~= nil and currentClass ~= classId then return false end
  local old = { CharacterClass = currentClass or classId, Gender = currentGender or 1 }
  local okWrite, writeError = pcall(function()
    pawn.CharacterKey = { CharacterClass = classId, Gender = gender }
  end)
  if not okWrite then
    report.appearanceError = tostring(writeError)
    return false
  end
  pcall(function() pawn:OnRep_CharacterKey(old) end)
  report.genderApplied = true
  return true
end

function M.setBinder(fn)
  if fn ~= nil and type(fn) ~= 'function' then
    return false, 'binder must be a function or nil'
  end
  STATE.binder = fn
  return true
end

local function activeBinder()
  if type(STATE.binder) == 'function' then return STATE.binder end
  local global = rawget(_G, '__SOLO_CLASS_BINDER') or rawget(_G, '__DARKERLAB_SOLO_CLASS_BINDER')
  if type(global) == 'function' then return global end
  return nil
end

local function applyMode(mode, classId, source)
  local id = normalizeClass(classId)
  if not id then
    return { ok = false, kind = 'mode', error = 'invalid class: ' .. tostring(classId), source = source }
  end
  if not isTutorialMode(mode) then
    return { ok = false, kind = 'mode', error = 'not BP_GameModeTutorial instance', source = source }
  end
  local class = M.classNames[id]
  local address = addressOf(mode) or tostring(mode)
  local entry = STATE.overrides[address]
  local binder = activeBinder()
  if entry and entry.classId == id and entry.settled then
    return {
      ok = true, kind = 'mode', classId = id, className = class, source = source,
      mode = fullName(mode), skipped = true, bound = entry.bound == true,
    }
  end
  if not entry then
    entry = { mode = mode, original = readClassInput(mode), attempts = 0 }
    STATE.overrides[address] = entry
  elseif entry.classId ~= id then
    entry.attempts = 0
    entry.settled = false
    entry.bound = nil
    entry.binderError = nil
    entry.loggedClass = nil
  end
  local report = { ok = false, kind = 'mode', classId = id, className = class, source = source, bound = false }
  local okSet, setError = pcall(setClassInput, mode, 'DesignDataPlayerCharacter', M.classKeys[id])
  if not okSet then
    report.error = 'TutorialLoadoutClassId write failed: ' .. tostring(setError)
    log(report.error .. ' mode=' .. fullName(mode))
    return report
  end
  entry.mode, entry.classId = mode, id
  if binder then
    entry.attempts = (entry.attempts or 0) + 1
    local okBind, result, reason = pcall(binder, mode, id, class)
    if okBind and result ~= false and result ~= 0 then
      report.bound, entry.bound, entry.binderError = true, true, nil
    else
      entry.binderError = okBind and tostring(reason or 'binder rejected') or tostring(result)
      report.binderError = entry.binderError
    end
    entry.settled = report.bound or entry.attempts >= 3
  else
    report.warning = 'no GameMode getter binder supplied; pure-Lua inputs only'
    entry.bound, entry.settled = false, true
  end
  report.ok = true
  if entry.loggedClass ~= id then
    entry.loggedClass = id
    log(string.format('applied class=%s(%d) mode=%s source=%s bind=%s%s%s',
      class, id, fullName(mode), tostring(source), entry.bound and 'ok' or 'none',
      report.binderError and (' binder_error=' .. report.binderError) or '',
      report.warning and (' warning=' .. report.warning) or ''))
  end
  return report
end

local function applyPawn(pawn, classId, gender, source)
  local id = normalizeClass(classId)
  if not id then
    return { ok = false, kind = 'pawn', error = 'invalid class: ' .. tostring(classId), source = source }
  end
  if not isDungeonPawn(pawn) then
    return { ok = false, kind = 'pawn', error = 'not BP_PlayerCharacterDungeon instance', source = source }
  end
  local class = M.classNames[id]
  local address = addressOf(pawn) or tostring(pawn)
  local gasReady = false
  local ascValid = false
  pcall(function()
    local asc = pawn.AbilitySystemComponent
    ascValid = asc ~= nil and isValid(asc)
    gasReady = ascValid and asc.bGASInitilized == true
  end)
  local report = {
    ok = false,
    kind = 'pawn',
    classId = id,
    className = class,
    pawn = fullName(pawn),
    source = source,
    gasInitialized = gasReady,
    ascValid = ascValid,
  }
  local existing = STATE.pawns[address]
  local resolvedGender
  local function targetGender()
    if resolvedGender == nil then resolvedGender = resolveGender(gender) end
    return resolvedGender
  end
  if gasReady then
    if existing and existing.classId == id and existing.applied then
      report.ok = true
      report.skipped = true
      return report
    end
    report.alreadyInitialized = true
    report.error = 'player already initialized; preserving current class'
    local genderTarget = targetGender()
    report.gender = genderTarget
    if STATE.appearanceApplied[address] ~= genderTarget then
      local okAppearance, applied = pcall(applyPawnAppearance, pawn, id, genderTarget, report)
      if not okAppearance then
        report.appearanceError = tostring(applied)
        STATE.appearanceApplied[address] = genderTarget
        log('appearance apply failed class=' .. tostring(class) .. ' pawn=' .. tostring(report.pawn) .. ': ' .. tostring(applied))
      elseif applied then
        STATE.appearanceApplied[address] = genderTarget
        if report.genderApplied then
          log(string.format('appearance gender applied class=%s(%d) gender=%d pawn=%s',
            class, id, genderTarget, report.pawn))
        end
      else
        STATE.appearanceApplied[address] = genderTarget
      end
    else
      report.appearanceSkipped = true
    end
    if not existing then
      STATE.pawns[address] = { classId = id, gas = true, reported = true }
      log(report.error .. ' pawn=' .. report.pawn)
    end
    return report
  end
  local currentClass, currentGender = readCharacterKey(pawn)
  report.keyClass = currentClass
  report.keyGender = currentGender
  if existing and existing.classId == id and existing.applied then
    if currentClass == id and (currentGender == nil or currentGender == targetGender()) then
      report.ok = true
      report.skipped = true
      return report
    end
  end
  local genderTarget = targetGender()
  report.gender = genderTarget
  local okSet, setError = pcall(function()
    pawn.CharacterKey = { CharacterClass = id, Gender = genderTarget }
  end)
  if not okSet then
    report.error = 'CharacterKey write failed: ' .. tostring(setError)
    log(report.error .. ' pawn=' .. report.pawn)
    return report
  end
  report.ok = true
  report.characterKeySet = true
  STATE.pawns[address] = { classId = id, applied = true, gender = genderTarget }
  STATE.appearanceApplied[address] = genderTarget
  local keyClass, keyGender = readCharacterKey(pawn)
  report.keyClass, report.keyGender = keyClass, keyGender
  if keyClass ~= id then
    report.keyMismatch = true
    log(string.format('CharacterKey readback mismatch expected=%d(%s) read=%s/%s pawn=%s source=%s',
      id, class, tostring(keyClass), tostring(keyGender), report.pawn, tostring(source)))
  end
  log(string.format('pre-initialization player key class=%s(%d) gender=%d pawn=%s source=%s key_read=%s/%s asc_valid=%s gas=%s',
    class, id, genderTarget, report.pawn, tostring(source),
    tostring(keyClass), tostring(keyGender), tostring(ascValid), tostring(gasReady)))
  return report
end

local function handleContext(context, source)
  local ok, err = pcall(function()
    local prepared = STATE.prepared
    if not prepared then return end
    local target = unwrapOwner(context)
    if not isValid(target) then return end
    if isTutorialMode(target) then
      local report = applyMode(target, prepared.classId, source)
      if report and report.error and not report.skipped then
        log('mode hook ' .. tostring(source) .. ' failed: ' .. tostring(report.error))
      end
    elseif isDungeonPawn(target) then
      local report = applyPawn(target, prepared.classId, prepared.gender, source)
      if report and report.error and report.error:find('write failed', 1, true) then
        log('pawn hook ' .. tostring(source) .. ' failed: ' .. tostring(report.error))
      end
    end
  end)
  if not ok then log('hook failed (' .. tostring(source) .. '): ' .. tostring(err)) end
end

local function installPawnConstructHook(hooks)
  if type(NotifyOnNewObject) ~= 'function' then return false end
  local paths = { PATHS.playerDungeon, PATHS.playerCharacter }
  local installed = false
  for _, path in ipairs(paths) do
    local ok, err = pcall(NotifyOnNewObject, path, function(pawn)
      handleContext(pawn, 'Construct')
    end)
    if ok then
      installed = true
    else
      log('NotifyOnNewObject pawn failed ' .. path .. ': ' .. tostring(err))
    end
  end
  if installed then hooks.pawnNotify = true end
  return installed
end

function M.install()
  local prior = STATE.installed and type(STATE.hooks) == 'table' and STATE.hooks or {}
  if prior.pawnNotify and prior.preInit then
    return true, { installed = true, hooks = STATE.hooks, already = true }
  end
  local hooks = {
    init = prior.init == true,
    beginPlay = prior.beginPlay == true,
    notify = prior.notify == true,
    pawnNotify = prior.pawnNotify == true,
    preInit = prior.preInit == true,
  }
  if not hooks.init then
    if type(RegisterInitGameStatePreHook) == 'function' then
      local ok, err = pcall(RegisterInitGameStatePreHook, function(context)
        handleContext(context, 'InitGameState')
      end)
      if ok then hooks.init = true else log('RegisterInitGameStatePreHook failed: ' .. tostring(err)) end
    else
      log('RegisterInitGameStatePreHook unavailable')
    end
  end
  if not hooks.beginPlay then
    if type(RegisterBeginPlayPreHook) == 'function' then
      local ok, err = pcall(RegisterBeginPlayPreHook, function(context)
        handleContext(context, 'BeginPlay')
      end)
      if ok then hooks.beginPlay = true else log('RegisterBeginPlayPreHook failed: ' .. tostring(err)) end
    else
      log('RegisterBeginPlayPreHook unavailable')
    end
  end
  if not hooks.preInit then
    if type(RegisterHook) == 'function' then
      local okHook, preId = pcall(RegisterHook,
        PATHS.playerPreInit,
        function(context) handleContext(context, 'PreInitComponents') end,
        function() end)
      if okHook then hooks.preInit = true else log('RegisterHook PreInitializeComponents failed: ' .. tostring(preId)) end
    else
      log('RegisterHook unavailable for PreInitializeComponents')
    end
  end
  if not hooks.notify then
    if type(NotifyOnNewObject) == 'function' then
      local ok, err = pcall(NotifyOnNewObject,
        PATHS.tutorialGameMode,
        function(mode) handleContext(mode, 'Construct') end)
      if ok then hooks.notify = true else log('NotifyOnNewObject failed: ' .. tostring(err)) end
    else
      log('NotifyOnNewObject unavailable')
    end
  end
  if not hooks.pawnNotify then
    if type(NotifyOnNewObject) ~= 'function' then
      log('NotifyOnNewObject pawn unavailable')
    else
      installPawnConstructHook(hooks)
    end
  end
  STATE.hooks = hooks
  STATE.installed = hooks.init or hooks.beginPlay or hooks.notify or hooks.pawnNotify
  if STATE.installed then
    log(string.format('installed hooks init=%s beginPlay=%s notify=%s pawnNotify=%s preInit=%s',
      tostring(hooks.init), tostring(hooks.beginPlay), tostring(hooks.notify), tostring(hooks.pawnNotify), tostring(hooks.preInit)))
  else
    log('no UE4SS hooks available; class pre-init disabled')
  end
  return STATE.installed, { installed = STATE.installed, hooks = hooks }
end

-- Remember the selected class for the upcoming dungeon and verify the original
-- class data row. Call from the lobby before SwitchLevel/Session.beginRun.
function M.prepare(classId, options)
  options = type(options) == 'table' and options or {}
  local id = normalizeClass(classId)
  if not id then
    local message = 'invalid class: ' .. tostring(classId)
    log(message)
    return { ok = false, error = message, classId = classId }
  end
  local class = M.classNames[id]
  local appearance = readAppearance(id, options)
  local gender = appearance.gender
  if gender ~= 1 and gender ~= 2 then gender = readGenderFromLobby() or readActiveGender() or 1 end
  appearance.gender = gender
  for address, entry in pairs(STATE.overrides) do
    if not isValid(entry.mode) then STATE.overrides[address] = nil end
  end
  STATE.pawns = {}
  STATE.appearanceApplied = {}
  local classKey = M.classKeys[id]
  STATE.prepared = {
    classId = id, className = class, classKey = classKey, gender = gender,
    appearance = appearance, preparedAt = os.time(),
  }
  log(string.format('prepared class=%s(%d) gender=%d', class, id, gender))
  return {
    ok = true, classId = id, className = class, classKey = classKey,
    gender = gender, appearance = appearance, binder = activeBinder() ~= nil,
  }
end

-- Apply an explicit UE object (GameMode or dungeon pawn) with the prepared or
-- supplied class id.
function M.applyTo(target, classId, options)
  if type(classId) == 'table' then
    options = classId
    classId = options.classId
  end
  options = type(options) == 'table' and options or {}
  local id = normalizeClass(classId)
  if not id and STATE.prepared then id = STATE.prepared.classId end
  if not id then return { ok = false, kind = 'applyTo', error = 'no class selected' } end
  local object = unwrapOwner(target)
  if not isValid(object) then return { ok = false, kind = 'applyTo', error = 'invalid target' } end
  if isTutorialMode(object) then
    return applyMode(object, id, 'applyTo')
  elseif isDungeonPawn(object) then
    local gender = options.gender or (STATE.prepared and STATE.prepared.gender)
    return applyPawn(object, id, gender, 'applyTo')
  end
  return { ok = false, kind = 'applyTo', error = 'unsupported target: ' .. fullName(object) }
end

function M.restore()
  local restored, skipped = 0, 0
  for address, entry in pairs(STATE.overrides) do
    local mode = entry.mode
    local original = entry.original
    if isValid(mode) and type(original) == 'table'
      and type(original.typeName) == 'string' and type(original.assetName) == 'string' then
      if pcall(setClassInput, mode, original.typeName, original.assetName) then
        restored = restored + 1
      else
        skipped = skipped + 1
      end
    else
      skipped = skipped + 1
    end
    STATE.overrides[address] = nil
  end
  STATE.prepared = nil
  STATE.pawns = {}
  STATE.appearanceApplied = {}
  log(string.format('restored class state modes_restored=%d skipped=%d', restored, skipped))
  return { ok = true, restored = restored, skipped = skipped }
end

_G.__SOLO_CLASS_PVE = M
return M
