-- Discover training data from the running game. Items, classes, class options,
-- monsters, module levels, spawner-to-monster links and spawner-to-module
-- placements are all rebuilt from the package manifest and loaded data assets.
-- Missing or incomplete data is fatal; there is no loaded-asset fallback.
local M={}
local BUILD=os.getenv('DARKERLAB_GAME_BUILD')or''
local CATEGORIES={
  {key='perks',class='DCPerkDataAsset'},
  {key='skills',class='DCSkillDataAsset'},
  {key='spells',class='DCSpellDataAsset'},
  {key='musics',class='DCMusicDataAsset'},
  {key='shapeShifts',class='DCShapeShiftDataAsset'},
}
local LEVELS={
  {source='SubLevelAssetA',target='SubLevelAssetA'},
  {source='SubLevelAssetD',target='SubLevelAssetD'},
  {source='SubLevelAssetD_HR',target='SubLevelAssetHR_D'},
  {source='SubLevelAssetS',target='SubLevelAssetS'},
  {source='SubLevelAssetD_S2R',target='SubLevelAssetSR_D'},
}
local function log(s)print('[RUNTIME-DISCOVERY] '..tostring(s))end
local function count(t)local n=0 for _ in pairs(t or{})do n=n+1 end return n end
local function listOf(class)
  local ok,list=pcall(function()return FindAllOf(class)end)
  if ok and type(list)=='table'then return list end
  return{}
end
local function fullName(o)
  local ok,name=pcall(function()return o:GetFullName()end)
  return ok and type(name)=='string'and name or nil
end
local function assetPath(o)
  local name=fullName(o);if not name then return nil end
  local path=name:match('(/Game/[^%s]+)');if not path then return nil end
  path=path:gsub('%.[^%.]+$','')
  if path:find('Default__',1,true)then return nil end
  return path
end
local function keyOf(o)
  local path=assetPath(o);if not path then return nil end
  return path:match('([^/]+)$')
end
local function len(v)local ok,n=pcall(function()return #v end);return ok and n or 0 end
local function idOf(v)
  local ok,id=pcall(function()return v.PrimaryAssetName:ToString()end)
  if ok and id and id~=''then return id end
  return nil
end
local function ids(value)
  local out={}
  for i=1,len(value)do local id=idOf(value[i]);if id then out[#out+1]=id end end
  return out
end
local function prop(o,k)local ok,v=pcall(function()return o[k]end);return ok and v or nil end
local kismet=nil
local function softPath(v)
  kismet=kismet or StaticFindObject('/Script/Engine.KismetSystemLibrary');local lib=kismet;if not lib then return nil end
  local ok,s=pcall(function()return lib:Conv_SoftObjectReferenceToString(v)end)
  if not ok or not s then return nil end
  local ok2,t=pcall(function()return s:ToString()end)
  local text=tostring(ok2 and t or s)
  if text==''then return nil end
  return text:gsub('%.[^%.]+$','')
end
local function sortUnique(list)
  table.sort(list)
  local out={}
  for _,v in ipairs(list)do if out[#out]~=v then out[#out+1]=v end end
  return out
end

local function loadAsset(path)
  if type(path)~='string'or path==''then return nil end
  local leaf=path:match('([^/]+)$')or path
  local ok,a=pcall(LoadAsset,path..'.'..leaf)
  if not ok or not a then return nil end
  local okv,valid=pcall(function()return a:IsValid()end)
  return okv and valid==true and a or nil
end

local function fromManifest(manifest)
  local started=os.clock()
  local items,classes,monsters,modules={},{},{},{}
  for _,row in ipairs(manifest.items or{})do
    items[row.id]={path=row.path,primary='',secondary={}}
  end
  for _,row in ipairs(manifest.classes or{})do
    classes[row.id]={path=row.path,options={perks={},skills={},spells={},musics={},shapeShifts={}}}
  end
  local abilityFailures=0
  for _,row in ipairs(manifest.abilities or{})do
    local asset=loadAsset(row.path)
    if asset then
      for _,classId in ipairs(ids(prop(asset,'Classes')))do
        local class=classes[classId]
        if class and class.options[row.category]and not classId:find('GrandMaster',1,true)then
          class.options[row.category][#class.options[row.category]+1]=row.id
        end
      end
    else
      abilityFailures=abilityFailures+1
    end
  end
  for _,class in pairs(classes)do
    for _,category in ipairs(CATEGORIES)do class.options[category.key]=sortUnique(class.options[category.key])end
  end
  local monsterSpawners={}
  local spawnerFailures=0
  local system=StaticFindObject('/Script/Engine.Default__KismetSystemLibrary')
  local identify=StaticFindObject('/Script/Engine.KismetSystemLibrary:GetPrimaryAssetIdFromSoftObjectReference')
  for _,row in ipairs(manifest.spawners or{})do
    local asset=loadAsset(row.path)
    if asset then
      local entries=prop(asset,'SpawnerItemArray')
      for i=1,len(entries)do
        local item=entries[i]
        local mid=prop(item,'MonsterId')
        local id=mid and idOf(mid)
        if not id and mid and identify then
          local ok,pid=pcall(identify,system,mid)
          if ok and pid then id=idOf(pid) end
        end
        if id and id~=''then
          local list=monsterSpawners[id]
          if not list then list={};monsterSpawners[id]=list end
          list[#list+1]=row.path
        end
      end
    else
      spawnerFailures=spawnerFailures+1
    end
  end
  for id,list in pairs(monsterSpawners)do
    local seen={};local out={}
    for _,p in ipairs(list)do if not seen[p]then seen[p]=true;out[#out+1]=p end end
    table.sort(out);monsterSpawners[id]=out
  end
  local spawnerModules={}
  for _,row in ipairs(manifest.spawnerModules or{})do spawnerModules[row.spawner]=row.modules or{} end
  for _,row in ipairs(manifest.monsters or{})do
    if not row.id:find('^Id_NPC_')then
      local list={};local seen={}
      for _,spawner in ipairs(monsterSpawners[row.id] or{})do
        for _,moduleId in ipairs(spawnerModules[spawner] or{})do
          if not seen[moduleId]then seen[moduleId]=true;list[#list+1]=moduleId end
        end
      end
      table.sort(list)
      monsters[row.id]={path=row.path,modules=list,spawners=monsterSpawners[row.id]or{}}
    end
  end
  local moduleFailures=0
  for _,row in ipairs(manifest.modules or{})do
    local asset=loadAsset(row.path)
    local levels={}
    if asset then
      for _,entry in ipairs(LEVELS)do
        local value=prop(asset,entry.source)
        if value then
          local level=softPath(value)
          if level then levels[entry.target]=level end
        end
      end
    else
      moduleFailures=moduleFailures+1
    end
    modules[row.id]={levels=levels}
  end
  local withSpawners,withModules=0,0
  for _,row in pairs(monsters)do
    if #(row.spawners or{})>0 then withSpawners=withSpawners+1 end
    if #(row.modules or{})>0 then withModules=withModules+1 end
  end
  log(string.format('manifest items=%d classes=%d monsters=%d modules=%d spawners=%d spawnerModules=%d linkedMonsters=%d withSpawners=%d withModules=%d abilities=%d failures=%d/%d/%d %.2fs',
    count(items),count(classes),count(monsters),count(modules),count(manifest.spawners or{}),count(manifest.spawnerModules or{}),count(monsterSpawners),withSpawners,withModules,
    count(manifest.abilities or{}),abilityFailures,moduleFailures,spawnerFailures,os.clock()-started))
  if count(items)==0 or count(classes)==0 or count(monsters)==0 or count(modules)==0
    or count(manifest.spawners or{})==0 or count(manifest.spawnerModules or{})==0 or count(manifest.abilities or{})==0 then
    log('ERROR incomplete runtime_paths manifest; refusing to build')
    return nil
  end
  if abilityFailures>0 or moduleFailures>0 or spawnerFailures>0 then
    log(string.format('ERROR asset load failures abilities=%d modules=%d spawners=%d',abilityFailures,moduleFailures,spawnerFailures))
    return nil
  end
  return{build=manifest.build or BUILD,items=items,classes=classes,monsters=monsters,modules=modules}
end

function M.build(manifest)
  if type(manifest)~='table'or type(manifest.items)~='table'or #manifest.items==0 then
    log('ERROR runtime_paths.lua is missing or empty')
    return nil
  end
  local ok,paths=pcall(fromManifest,manifest)
  if not ok then
    log('ERROR manifest build threw: '..tostring(paths))
    return nil
  end
  if not paths then log('ERROR manifest build returned no data') end
  return paths
end

return M
