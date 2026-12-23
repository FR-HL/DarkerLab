-- Build the training data view from game assets using the generated path/relation
local Runtime=assert(_G.__DARKERLAB_RUNTIME,"runtime.lua is not initialized")
local ROOT=Runtime.root
local MOD=Runtime.mod.."scripts/"
local M={}
local BASE=assert(Runtime.adapt and Runtime.adapt.paths and Runtime.adapt.paths.generatedRoot,'adapt/profile.lua paths.generatedRoot missing')
local function log(s)print('[RUNTIME-DATA] '..tostring(s))end
local function setChinese()
  local lib=StaticFindObject('/Script/Engine.Default__KismetInternationalizationLibrary')
  if not lib then log('internationalization library unavailable');return end
  for _,name in ipairs({'SetCurrentLanguage','SetCurrentCulture'})do
    local fn=StaticFindObject('/Script/Engine.KismetInternationalizationLibrary:'..name)
    if fn then
      local ok,e=pcall(fn,lib,'zh-Hans',false)
      log(name..' zh-Hans ok='..tostring(ok)..' '..tostring(e))
    end
  end
end
local function txt(v)local ok,t=pcall(function()return v:ToString()end);return ok and tostring(t)or'' end
local function tag(v)
  local ok,t=pcall(function()return v.TagName:ToString()end)
  if ok and t and t~=''then return t end
  return txt(v)
end
local valid=Runtime.valid
local function leaf(path)return path:match('([^/]+)$')or path end
local function short(v)local ok,n=pcall(function()return v:GetFName():ToString()end);return ok and n or'' end
local function load(path)
  if type(path)~='string'or path==''then return nil end
  local ok,a=pcall(LoadAsset,path..'.'..leaf(path))
  return ok and valid(a)and a or nil
end
local function rarityKey(v)
  local s=tag(v);local key=s:match('Rarity%.([%w_]+)')or s:match('([%w_]+)$')or s
  return key
end
local propertyNames={}
local rarityNames={}
local function rarityText(v,key)
 if key and key~=''and rarityNames[key]then return rarityNames[key]end
 local lib=StaticFindObject('/Script/DungeonCrawler.Default__DCDataBlueprintLibrary')
 local fn=StaticFindObject('/Script/DungeonCrawler.DCDataBlueprintLibrary:GetItemRarityText')
 if fn then
  for _,arg in ipairs({v,key})do
   local ok,res=pcall(fn,lib,arg)
   if ok and res then local text=txt(res);if text~=''and text~=key then if key and key~=''then rarityNames[key]=text end;return text end end
  end
 end
 return key
end
local function idOf(v)
  local ok,id=pcall(function()return v.PrimaryAssetName:ToString()end)
  if ok and id then return id end
  local ksl=StaticFindObject('/Script/Engine.Default__KismetSystemLibrary')
  local fn=StaticFindObject('/Script/Engine.KismetSystemLibrary:GetPrimaryAssetIdFromSoftObjectReference')
  if not ksl or not fn then return nil end
  local ok2,pid=pcall(fn,ksl,v)
  if not ok2 or not pid then return nil end
  local ok3,n=pcall(function()return pid.PrimaryAssetName:ToString()end)
  return ok3 and n or nil
end
local function ids(value)
  local out={}
  if not value then return out end
  local ok,n=pcall(function()return #value end);if not ok then return out end
  for i=1,n do local id=idOf(value[i]);if id and id~=''then out[#out+1]=id end end
  return out
end
local function prop(o,k)local ok,v=pcall(function()return o[k]end);return ok and v or nil end
local function propertyName(typeId)
 local key=tostring(typeId or''):gsub('^Id_ItemPropertyType_',''):gsub('^Effect_','')
 if propertyNames[typeId]then return propertyNames[typeId]end
 local a=load(BASE..'ItemProperty/ItemPropertyType/'..tostring(typeId or''))
 local lib=StaticFindObject('/Script/DungeonCrawler.Default__DCDataBlueprintLibrary')
 local function try(fnName,...)
  local fn=StaticFindObject('/Script/DungeonCrawler.DCDataBlueprintLibrary:'..fnName)
  if not fn then return nil end
  local ok,res=pcall(fn,lib,...)
  if ok and res then local text=txt(res);if text~=''and not text:match('^Effect_')then return text end end
  return nil
 end
 local localized=nil
 if a then localized=try('GetItemPropertyTypeText',prop(a,'PropertyType')) end
 if not localized then localized=try('GetItemPropertyTypeText',typeId) end
 if not localized then localized=try('GetItemPropertyTypeText',key) end
 if localized then propertyNames[typeId]=localized;return localized end
 local name=a and txt(prop(a,'Name'))or''
 if name==''or name:match('^Effect_')then name=key end
 propertyNames[typeId]=name
 return name
end
local function build(paths)
  local records,modules,items,pools,monsters,classes,abilities={},{},{},{},{},{},{}
  local failures={modules=0,monsters=0,items=0,classes=0,pools=0}
  for id,row in pairs(paths.modules or{})do
    local a=load(row.path or (BASE..'Dungeon/DungeonModule/'..id))
    if not a then failures.modules=failures.modules+1 end
    modules[id]={id=id,name=a and txt(prop(a,'Name'))or id,levels=row.levels or{},monsters={},spawner_relations={}}
  end
  for id,row in pairs(paths.monsters or{})do
    local a=load(row.path)
    if a then
      local r={id=id,name=txt(prop(a,'Name')),path=row.path,class=short(prop(a,'ActorClass')),class_type=tag(prop(a,'ClassType')),grade=tag(prop(a,'GradeType')),spawners={},modules=row.modules or{},runtime_status='RUNTIME'}
      for _,p in ipairs(row.spawners or{})do r.spawners[#r.spawners+1]={path=p,monster_path=id,loot=''} end
      records[id]=r;monsters[id]={name=r.name}
      for _,mid in ipairs(r.modules)do local m=modules[mid];if m then m.monsters[#m.monsters+1]=id;m.spawner_relations[#m.spawner_relations+1]={monster_ids={id}} end end
    else
      failures.monsters=failures.monsters+1
    end
  end
  for id,row in pairs(paths.items or{})do
    local a=load(row.path)
    if a then
      local rarityType=prop(a,'RarityType');local rarity=rarityKey(rarityType);local slot=tag(prop(a,'SlotType'));local secondary=ids(prop(a,'SecondaryProperties'))
      local rarityLabel=rarityText(rarityType,rarity);rarityNames[rarity]=rarityLabel
      local item={name=txt(prop(a,'Name')),path=row.path,rarity=rarity,rarity_label=rarityLabel,slot_type=slot,hand_type=tag(prop(a,'HandType')),primary_property_id=idOf(prop(a,'PrimaryProperty'))or row.primary or'',secondary_pool_ids=secondary,secondary_pool_count=#secondary,variant_family=id:gsub('_[1-8]001$',''),properties={ItemType=tostring(prop(a,'ItemType')or'')},arrays={}}
      items[id]=item
      for _,pid in ipairs(secondary)do
        if pools[pid]==nil then
          local pool=load(BASE..'ItemProperty/ItemProperty/'..pid)
          pools[pid]=pool or false
          if not pool then failures.pools=failures.pools+1 end
        end
      end
    else
      failures.items=failures.items+1
    end
  end
  local outPools={}
  for id,a in pairs(pools)do
    if a then
      local entries={};local rows=prop(a,'ItemPropertyItemArray');local n=0;pcall(function()n=#rows end)
      for i=1,n do
        local e=rows[i];local typeId=idOf(prop(e,'PropertyTypeId'))or'';local key=typeId:gsub('^Id_ItemPropertyType_','')
        entries[#entries+1]={property_type_reference=typeId,property={property_id=key,name_cn=propertyName(typeId),minimum_raw=tostring(prop(e,'MinValue')or''),maximum_raw=tostring(prop(e,'MaxValue')or'')}}
      end
      outPools[id]={pool_id=id,entries=entries,entry_count=#entries}
    end
  end
  for id,row in pairs(paths.classes or{})do
    local a=load(row.path);local c={name=a and txt(prop(a,'Name'))or id,options=row.options or{},arrays={}}
    if not a then failures.classes=failures.classes+1 end
    if a then c.arrays={Skills=ids(prop(a,'Skills')),Spells=ids(prop(a,'Spells')),Perks=ids(prop(a,'Perks')),Musics=ids(prop(a,'Musics')),ShapeShifts=ids(prop(a,'ShapeShifts'))}end
    classes[id]=c
  end
  ui={schema=1,build=paths.build,classes=classes,items=items,property_pools=outPools,monsters=monsters,abilities=abilities,rarity_names=rarityNames,terms={}}
  local catalog={schema=1,build=paths.build,records=records,modules=modules,aliases={},items=items,property_pools=outPools}
  for id,r in pairs(records)do
    for _,alias in ipairs({id,id:gsub('^Id_Monster_',''),r.name})do local k=tostring(alias):lower();catalog.aliases[k]=catalog.aliases[k]or{};catalog.aliases[k][#catalog.aliases[k]+1]=id end
  end
  local totalFailures=failures.modules+failures.monsters+failures.items+failures.classes+failures.pools
  if totalFailures>0 then
    log(string.format('ERROR asset load failures modules=%d monsters=%d items=%d classes=%d pools=%d',
      failures.modules,failures.monsters,failures.items,failures.classes,failures.pools))
    return nil
  end
  return {catalog=catalog,ui=ui}
end
function M.build()
  if _G.__DARKERLAB_RUNTIME_DATA then return _G.__DARKERLAB_RUNTIME_DATA end
  local mOk,manifest=pcall(dofile,MOD..'runtime_paths.lua')
  if not mOk then
    local message='runtime_paths.lua unavailable: '..tostring(manifest)
    log('ERROR '..message)
    error(message)
  end
  local dOk,discovery=pcall(dofile,MOD..'runtime_discovery.lua')
  if not dOk or not discovery or not discovery.build then
    local message='runtime_discovery.lua unavailable: '..tostring(discovery)
    log('ERROR '..message)
    error(message)
  end
  local bOk,discovered=pcall(discovery.build,manifest)
  if not bOk then
    log('ERROR runtime discovery threw: '..tostring(discovered))
    error(discovered)
  end
  if not discovered then
    local message='runtime discovery refused to build; see [RUNTIME-DISCOVERY] ERROR above'
    log('ERROR '..message)
    error(message)
  end
  log('runtime discovery used')
  setChinese()
  local data=build(discovered)
  if not data then
    local message='runtime data build failed; see [RUNTIME-DATA] ERROR above'
    log('ERROR '..message)
    error(message)
  end
  _G.__DARKERLAB_RUNTIME_DATA=data;log('built monsters/items/classes');return data
end
return M
