-- Domain module. Generated from the old single-purpose Lua modules.
local Runtime=assert(_G.__DARKERLAB_RUNTIME,"runtime.lua is not initialized")
local ROOT=Runtime.root
local loadDomain=Runtime.load
local Core=loadDomain('core')
local Mailbox=loadDomain('panel_runtime')
local function make_ItemVariant()
-- Build ItemData values from original PAK pools. The original inventory hook
-- transfers the two arrays into the live ItemData before its native add runs.
local V={}

function V.generate(id,row,inventory,slot,base,pools,api,affixes)
 assert(type(id)=='string'and id:match('^Id_Item_[%w_]+$'),'Invalid PAK item variant ID')
 assert(type(row)=='table'and type(row.path)=='string'and row.path~='','PAK item variant path missing')
 assert(inventory==2 or inventory==3,'Unsupported original inventory')
 assert(type(slot)=='number','Original inventory slot missing')
 assert(type(base)=='table'and type(base.ItemId)=='table','Original ItemData template missing for '..id)
 assert(type(pools)=='table'and type(api)=='table'and type(api.makeAssetId)=='function'and type(api.randomInt)=='function','Original property-pool adapter incomplete')
 local data={};for k,v in pairs(base)do data[k]=v end
 data.ItemId=api.makeAssetId('ItemData',id);data.ItemUniqueId=0;data.InventoryId=inventory;data.SlotId=slot;data.ItemCount=1;data.bEquipped=inventory==3
 data.ItemDataPrimaryPropertyArray={};data.ItemDataSecondaryPropertyArray={}
 local function property(entry,forcedValue)
  assert(type(entry)=='table'and type(entry.id)=='string'and entry.id:match('^Id_ItemPropertyType_[%w_]+$'),'Invalid original property type')
  local lo=assert(tonumber(entry.minimum),'Original property minimum missing');local hi=assert(tonumber(entry.maximum),'Original property maximum missing');assert(lo<=hi,'Invalid original property bounds')
  local value=forcedValue==nil and api.randomInt(lo,hi) or math.max(lo,math.min(hi,tonumber(forcedValue)or lo))
  return{PropertyTypeId=api.makeAssetId('DesignDataItemPropertyType',entry.id),PropertyValue=value,EnchantSourceItemId=api.makeAssetId('None','None')}
 end
 local primary=api.primaryEntries(row.primary_property_id)
 if primary then for _,entry in ipairs(primary)do data.ItemDataPrimaryPropertyArray[#data.ItemDataPrimaryPropertyArray+1]=property(entry)end end
 local slots=tonumber(row.secondary_pool_count)or 0;assert(slots==#(row.secondary_pool_ids or{}),'PAK secondary slot count mismatch')
 local selected={}
 for slotIndex,poolId in ipairs(row.secondary_pool_ids or{})do
  local pool=assert(pools[poolId],'Original PAK property pool missing: '..poolId);local candidates={}
  for _,entry in ipairs(pool.entries or{})do
   local typeId=tostring(entry.property_type_reference or''):match('(Id_ItemPropertyType_[%w_]+)')
   local key=tostring((entry.property or{}).property_id or'')
   if typeId then candidates[#candidates+1]={id=typeId,key=key,minimum=entry.property.minimum_raw,maximum=entry.property.maximum_raw}end
  end
  local forced=affixes and affixes[slotIndex]
  local chosen=nil
  if forced then
   for _,candidate in ipairs(candidates)do if candidate.key==forced.key and not selected[candidate.id]then chosen=candidate;break end end
   assert(chosen,'Requested affix not available in pool '..poolId..': '..tostring(forced.key))
  end
  if not chosen then
   local available={};for _,candidate in ipairs(candidates)do if not selected[candidate.id]then available[#available+1]=candidate end end
   assert(#available>0,'No unused original affix candidates in pool '..poolId)
   chosen=available[api.randomInt(1,#available)]
  end
  selected[chosen.id]=true
  data.ItemDataSecondaryPropertyArray[#data.ItemDataSecondaryPropertyArray+1]=property(chosen,forced and forced.value or nil)
 end
 assert(#data.ItemDataSecondaryPropertyArray==slots,'Original affix count does not match PAK rarity slots')
 return data,{itemId=id,rarity=row.rarity or'',primaryCount=#data.ItemDataPrimaryPropertyArray,secondaryCount=#data.ItemDataSecondaryPropertyArray,poolSlots=slots}
end

return V

end
local ItemVariant=make_ItemVariant()
local function make_Inventory()
local BUILD=assert(os.getenv('DARKERLAB_GAME_BUILD'),'DARKERLAB_GAME_BUILD is not set')
-- Complete records produced by original GetItemData; original inventory validates adds.
local I={}
local writeEquipmentView
local GAME_ROOT=_G.__DARKERLAB_GAME_ROOT
_G.__DARKERLAB_GAME_ROOT=GAME_ROOT
local MOD=GAME_ROOT..'/DungeonCrawler/Binaries/Win64/ue4ss/Mods/TrainingCamp/'
local catalog=assert(_G.__DARKERLAB_RUNTIME_DATA,'Runtime data not ready').ui
local S=_G.__DARKERLAB_NATIVE_ITEMS or {seq=0,templates={},names={}}
_G.__DARKERLAB_NATIVE_ITEMS=S
local valid=Runtime.valid
local function unwrap(v)local ok,r=pcall(function()return v:get()end);return ok and r or v end
local function inventory(p,id)
 for i=1,#p.InventoryComponentV2.InventoryList do local v=unwrap(p.InventoryComponentV2.InventoryList[i]);if valid(v)and v.InventoryId==id then return v end end
 error('Original inventory missing: '..id)
end
local function api()return StaticFindObject('/Script/DungeonCrawler.Default__DCDataBlueprintLibrary'),StaticFindObject('/Script/DungeonCrawler.DCDataBlueprintLibrary:GetItemData')end
-- Keep value records across worlds, never UE struct/array/string wrappers.
local function copyValue(prop,v)
 local kind=prop:GetClass():GetFName():ToString()
 if kind=='StructProperty'then
  local result={};prop:GetStruct():ForEachProperty(function(p)local n=p:GetFName():ToString();result[n]=copyValue(p,v[n])end);return result
 elseif kind=='ArrayProperty'then
  local result={};local inner=prop:GetInner();for i=1,#v do result[i]=copyValue(inner,unwrap(v[i]))end;return result
 elseif kind=='NameProperty'then return require('UEHelpers').FindOrAddFName(v:ToString())
 elseif kind=='StrProperty'then return type(v)=='string'and v or v:ToString()
 elseif kind=='ObjectProperty'then assert(not valid(v),'Unexpected UObject in retained ItemData');return nil
 elseif kind=='SoftObjectProperty'then
  -- Shipped default kits have no SoulHeart skin reference. Resolve nonempty
  -- references before extending this copier to arbitrary dropped items.
  return nil
 elseif type(v)=='number'or type(v)=='boolean'or type(v)=='string'then return v
 end
 error('Unsupported retained item field '..prop:GetFName():ToString()..' '..kind)
end
local function copyData(source)
 local d={};StaticFindObject('/Script/DungeonCrawler.ItemData'):ForEachProperty(function(prop)local n=prop:GetFName():ToString();d[n]=copyValue(prop,source[n])end);return d
end
local function encode(s)return (s:gsub('[%%\t\r\n]',function(c)return string.format('%%%02X',string.byte(c))end))end
local function decode(s)return (s:gsub('%%(%x%x)',function(h)return string.char(tonumber(h,16))end))end
local function flatten(value,path,lines)
 if type(value)=='table'then
  lines[#lines+1]=path..'\tt\t'
  local keys={};for k in pairs(value)do keys[#keys+1]=k end;table.sort(keys,function(a,b)return tostring(a)<tostring(b)end)
  for _,k in ipairs(keys)do flatten(value[k],path..'/'..tostring(k),lines)end
 elseif type(value)=='number'then lines[#lines+1]=path..'\tn\t'..string.format('%.17g',value)
 elseif type(value)=='boolean'then lines[#lines+1]=path..'\tb\t'..(value and '1'or '0')
 elseif type(value)=='string'then lines[#lines+1]=path..'\ts\t'..encode(value)
 else lines[#lines+1]=path..'\tf\t'..encode(value:ToString())end
end
local function save()
 local lines={'DARKERLAB_ITEM_CATALOG_V1\t'..BUILD,'seq\tn\t'..tostring(S.seq)}
 flatten(S.templates,'items',lines)
 local f=assert(io.open(MOD..'item-catalog.tmp','wb'));f:write(table.concat(lines,'\n')..'\n');f:close()
 os.remove(MOD..'item-catalog.tsv');assert(os.rename(MOD..'item-catalog.tmp',MOD..'item-catalog.tsv'))
end
local function restore()
 local f=io.open(MOD..'item-catalog.tsv','rb');if not f then return end
 if f:read('*l')~='DARKERLAB_ITEM_CATALOG_V1\t'..BUILD then f:close();print('[NATIVE-ITEM] ignored catalog for other build');return end
 local root={};local count=0
 local ok,e=pcall(function()
  for line in f:lines()do
   count=count+1;assert(count<=100000,'Catalog exceeds bound')
   local path,kind,data=line:match('^([^\t]+)\t([tnbsf])\t(.*)$');assert(path,'Malformed catalog record')
   local value
   if kind=='t'then value={}elseif kind=='n'then value=assert(tonumber(data))elseif kind=='b'then value=data=='1'
   elseif kind=='s'then value=decode(data)else value=require('UEHelpers').FindOrAddFName(decode(data))end
   local parts={};for part in path:gmatch('[^/]+')do parts[#parts+1]=tonumber(part)or part end
   assert(#parts>0 and #parts<=16,'Invalid catalog path')
   local parent=root;for i=1,#parts-1 do parent=assert(parent[parts[i]],'Missing catalog parent')end;parent[parts[#parts]]=value
  end
  assert(type(root.items)=='table'and type(root.seq)=='number','Incomplete catalog')
  S.templates=root.items;S.seq=math.max(S.seq,root.seq)
 end);f:close()
 if not ok then print('[NATIVE-ITEM] catalog rejected: '..tostring(e))end
end
if S.version~=2 then S.templates={};S.names={};S.version=2 end
if not S.diskLoaded then restore();S.diskLoaded=true end
function I.capture(p)
 assert(valid(p)and p.AbilitySystemComponent.bGASInitilized,'Original player not initialized')
 local lib,get=api();local current={}
 S.slotByType={}
 local infos=p.EquipmentComponentV2:GetEquippedItemInfos()
 for i=1,#infos do local info=unwrap(infos[i]);local data=get(lib,info);local name=data.ItemId.PrimaryAssetName:ToString()
  local captured=copyData(data);local retained=S.templates[name]
  -- A failed insertion must never erase the last native property-bearing kit.
  local function propertyCount(d)return d and (#d.ItemDataPrimaryPropertyArray+#d.ItemDataSecondaryPropertyArray)or 0 end
  if not retained or propertyCount(captured)>=propertyCount(retained)then S.templates[name]=captured
  else print('[NATIVE-ITEM] retained richer original properties for '..name)end
  if captured.InventoryId==3 then
   local row=catalog.items[name]
   if row and row.slot_type and row.slot_type~=''then
    S.slotByType=S.slotByType or{}
    local slots=S.slotByType[row.slot_type] or{}
    local duplicate=false
    for _,slot in ipairs(slots)do if tonumber(slot)==tonumber(captured.SlotId)then duplicate=true;break end end
    if not duplicate then slots[#slots+1]=tonumber(captured.SlotId);table.sort(slots);S.slotByType[row.slot_type]=slots end
   end
  end
  current[#current+1]=name
 end
 S.names={};for name in pairs(S.templates)do S.names[#S.names+1]=name end;table.sort(S.names)
 save()
 if writeEquipmentView then pcall(writeEquipmentView,p) end
 return S.names,current
end
function I.names()return S.names end
local function variantFamily(name)return tostring(name):gsub('_[1-8]001$','')end
function I.generateData(name,inventoryId,slot,affixes)
 local row=assert(catalog.items[name],'Selected item variant missing from current PAK cache: '..tostring(name))
 local lib=StaticFindObject('/Script/DungeonCrawler.Default__DCDataBlueprintLibrary')
 local make=StaticFindObject('/Script/DungeonCrawler.DCDataBlueprintLibrary:MakePrimaryAssetId')
 assert(valid(lib)and valid(make),'Original primary-asset ID constructor unavailable')
 local function makeId(assetType,assetName)local value=make(lib,assetType..':'..assetName);assert(value and value.PrimaryAssetName,'Original primary-asset ID construction failed: '..assetType..':'..assetName);return value end
 local function primaryEntries(propertyId)
  if not propertyId or propertyId==''or propertyId=='None'then return nil end
  local pool=catalog.property_pools[propertyId]
  if type(pool)=='table'and type(pool.entries)=='table'then
   local result={}
   for _,entry in ipairs(pool.entries)do
    local p=entry.property or{};local id=entry.id
    if not id then id=tostring(entry.property_type_reference or''):match('(Id_ItemPropertyType_[%w_]+)') end
    if not id then local short=tostring(p.property_id or'');if short~=''then id='Id_ItemPropertyType_'..short end end
    assert(id,'Invalid catalog primary property type: '..propertyId)
    local lo=tonumber(entry.minimum or p.minimum_raw);local hi=tonumber(entry.maximum or p.maximum_raw)
    assert(lo and hi and lo<=hi,'Invalid catalog primary property bounds: '..propertyId)
    result[#result+1]={id=id,minimum=lo,maximum=hi}
   end
   assert(#result>0,'Catalog primary property array is empty: '..propertyId)
   return result
  end
  local propertyPath=Runtime.adapt.paths.itemPropertyRoot..propertyId
  local assetOk,asset=pcall(LoadAsset,propertyPath..'.'..propertyId)
  assert(assetOk and valid(asset),'Original primary property asset missing: '..propertyId)
  local rows=asset.ItemPropertyItemArray
  assert(type(rows)=='table'or type(rows)=='userdata','Original primary property array missing: '..propertyId)
  local result={}
  local function softId(v)
   local ok,id=pcall(function()return v.PrimaryAssetName:ToString()end)
   if ok and id and id~=''then return id end
   local ksl=StaticFindObject('/Script/Engine.Default__KismetSystemLibrary')
   local fn=StaticFindObject('/Script/Engine.KismetSystemLibrary:GetPrimaryAssetIdFromSoftObjectReference')
   if not ksl or not fn then return nil end
   local ok2,pid=pcall(fn,ksl,v)
   if not ok2 or not pid then return nil end
   local ok3,name=pcall(function()return pid.PrimaryAssetName:ToString()end)
   return ok3 and name or nil
  end
  for i=1,#rows do
   local source=unwrap(rows[i]);local typeId=source.PropertyTypeId
   local id=softId(typeId)
   assert(id and id~='','Original primary property type missing: '..propertyId)
   result[#result+1]={id=id,minimum=source.MinValue,maximum=source.MaxValue}
  end
  assert(#result>0,'Original primary property array is empty: '..propertyId)
  catalog.property_pools[propertyId]={pool_id=propertyId,entries=result,entry_count=#result}
  return result
 end
 local base=S.templates[name]
 if not base then local family=variantFamily(name);for templateName,record in pairs(S.templates)do if variantFamily(templateName)==family then base=record;break end end end
 if not base then base=next(S.templates)and S.templates[next(S.templates)]end
 assert(base,'No captured original ItemData template; initialize the original inventory first')
 local data,evidence=ItemVariant.generate(name,row,inventoryId,slot,base,catalog.property_pools,{
  makeAssetId=makeId,
  primaryEntries=primaryEntries,
  randomInt=function(minimum,maximum)return math.random(minimum,maximum)end,
 },affixes)
 print(string.format('[NATIVE-ITEM] generated original design-data instance id=%s rarity=%s primary=%d secondary=%d',name,tostring(row.rarity),evidence.primaryCount,evidence.secondaryCount))
 return data,row,evidence
end
local USER=ROOT..'/user/'
local userEnsured=false
local function ensureUser()
 if userEnsured then return end
 userEnsured=true
 local native=USER:gsub('/','\\');os.execute('if not exist "'..native..'" mkdir "'..native..'" >nul 2>nul')
end
local function loadoutClass(p)
 local class=tonumber(p.CharacterKey.CharacterClass)
 assert(class and class>=1 and class<=10,'Original class not initialized')
 return class
end
local LOADOUT_STORE=USER..'loadouts.lua'
local function hexEncode(value)
 return tostring(value or''):gsub('.',function(ch)return string.format('%02x',string.byte(ch))end)
end
local function hexDecode(value)
 return tostring(value or''):gsub('%x%x',function(byte)return string.char(tonumber(byte,16))end)
end
local function readStore()
 ensureUser()
 local file=io.open(LOADOUT_STORE,'r')
 if not file then return {} end
 local text=file:read('*a');file:close()
 if not text or text=='' then return {} end
 local chunk=load(text,'darkerlab loadouts')
 if chunk then
  local ok,data=pcall(chunk)
  if ok and type(data)=='table' then
   for class,presets in pairs(data)do
    if type(presets)=='table' then
     local decoded={}
     for name,entry in pairs(presets)do
      if type(entry)=='table' then
       decoded[hexDecode(name)]={auto=entry.auto==true,count=tonumber(entry.count)or 0,body=hexDecode(entry.body)}
      end
     end
     data[class]=decoded
    end
   end
   return data
  end
 end
 print('[NATIVE-LOADOUT] local loadout store unreadable; starting empty')
 return {}
end
local function writeStore(store)
 ensureUser()
 local temp=LOADOUT_STORE..'.tmp'
 local file=assert(io.open(temp,'w'),'Could not write local loadout store')
 file:write('return {\n')
 for class,presets in pairs(store)do
  if type(presets)=='table' then
   file:write(string.format(' [%d] = {\n',tonumber(class)or 0))
   for name,entry in pairs(presets)do
    if type(entry)=='table' then
     file:write(string.format('  ["%s"] = { auto=%s, count=%d, body="%s" },\n',
      hexEncode(name),entry.auto and'true'or'false',tonumber(entry.count)or 0,hexEncode(entry.body)))
    end
   end
   file:write(' },\n')
  end
 end
 file:write('}\n');file:close()
 os.remove(LOADOUT_STORE)
 assert(os.rename(temp,LOADOUT_STORE),'Could not replace local loadout store')
end
local function classStore(store,class)
 local presets=store[class]
 if type(presets)~='table' then presets={};store[class]=presets end
 return presets
end
local function apiLoadouts(class,wait)
 if not class then return {} end
 local rows={}
 local presets=readStore()[class]
 if type(presets)=='table' then
  for name,entry in pairs(presets)do
   if type(entry)=='table' then rows[#rows+1]={class=class,name=name,count=tonumber(entry.count)or 0,auto=entry.auto==true} end
  end
 end
 table.sort(rows,function(a,b)if a.auto~=b.auto then return a.auto==true end;return a.name<b.name end)
 return rows
end
local function apiLoadoutRecords(class,name,wait)
 local presets=readStore()[class]
 local entry=type(presets)=='table' and presets[name] or nil
 return type(entry)=='table' and entry.body or nil
end
local function apiSaveLoadout(class,name,auto,records,count)
 local store=readStore()
 classStore(store,class)[name]={auto=auto==true,count=tonumber(count)or 0,body=tostring(records or'')}
 writeStore(store)
end
local function loadLoadoutContent(p,text)
 local class=loadoutClass(p)
 local lines={}
 for line in text:gmatch('[^\r\n]+')do lines[#lines+1]=line end
 local root={};local count=0
 local ok,e=pcall(function()
  assert(lines[1]=='DARKERLAB_LOADOUT_V2\t'..BUILD..'\t'..class,'Loadout build/class mismatch')
  for i=2,#lines do
   local line=lines[i];count=count+1;assert(count<=100000,'Loadout exceeds bound')
   local path,kind,data=line:match('^([^\t]+)\t([tnbsf])\t(.*)$');assert(path,'Malformed loadout')
   local value
   if kind=='t'then value={}elseif kind=='n'then value=assert(tonumber(data))elseif kind=='b'then assert(data=='0'or data=='1','Invalid boolean');value=data=='1'
   elseif kind=='s'then value=decode(data)else value=require('UEHelpers').FindOrAddFName(decode(data))end
   local parts={};for part in path:gmatch('[^/]+')do parts[#parts+1]=tonumber(part)or part end
   assert(#parts>0 and #parts<=16 and parts[1]=='records','Invalid loadout path')
   local parent=root;for j=1,#parts-1 do parent=assert(parent[parts[j]],'Missing loadout parent')end;parent[parts[#parts]]=value
  end
  assert(type(root.records)=='table'and #root.records>0 and #root.records<=100,'Invalid loadout count')
  local ids,slots={},{}
  for _,d in ipairs(root.records)do
   assert((d.InventoryId==2 or d.InventoryId==3)and type(d.SlotId)=='number'and d.SlotId>=0,'Invalid original inventory/slot')
   assert(type(d.ItemUniqueId)=='number'and not ids[d.ItemUniqueId],'Invalid duplicate item ID');ids[d.ItemUniqueId]=true
   local slot=d.InventoryId..':'..d.SlotId;assert(not slots[slot],'Duplicate original slot');slots[slot]=true
   assert(d.ItemId and d.ItemId.PrimaryAssetName and type(d.ItemDataPrimaryPropertyArray)=='table'and type(d.ItemDataSecondaryPropertyArray)=='table'and type(d.PermittedAreas)=='table','Incomplete original record')
  end
 end);assert(ok,e)
 return root.records,class
end
function I.saveLoadout(p)
 local class=loadoutClass(p)
 local records=I.snapshot(p)
 assert(#records>0,'Refusing an empty loadout')
 local lines={'DARKERLAB_LOADOUT_V2\t'..BUILD..'\t'..class};flatten(records,'records',lines)
 apiSaveLoadout(class,'__auto__',true,table.concat(lines,'\n'),#records)
 return #records,class
end
function I.loadLoadout(p)
 local class=loadoutClass(p)
 for _,row in ipairs(apiLoadouts(class,true))do
  if row.auto then
   local text=apiLoadoutRecords(class,row.name,true)
   if text then
    local ok,records=pcall(loadLoadoutContent,p,text)
    if ok then return records end
    print('[NATIVE-LOADOUT] skipped stale auto loadout: '..tostring(records))
   end
  end
 end
 return nil
end
-- Keep the existing R1/R2 preset pair and add the native L1/L2 pair.
local weaponNames={[0]='Weapon_R1',[1]='Weapon_R2',[12]='Weapon_L1',[13]='Weapon_L2'}
local weaponSlots, weaponDisplay
local function resolveWeapons()
 if weaponSlots then return weaponSlots,weaponDisplay end
 local enum=StaticFindObject('/Script/DungeonCrawler.EDCEquipmentSlotIndex')
 if not valid(enum)then return end
 local values={}
 local ok=pcall(function()enum:ForEachName(function(name,value)values[name:ToString():match('[^:]+$')]=value end)end)
 if not ok then return end
 local forward,reverse={},{}
 for index,name in pairs(weaponNames)do
  local value=values[name]
  if type(value)~='number'or value<=0 or reverse[value]then return end
  forward[index]=value;reverse[value]=index
 end
 weaponSlots,weaponDisplay=forward,reverse
 return weaponSlots,weaponDisplay
end
local gearSlots={['Type.Item.Slot.Head']=1,['Type.Item.Slot.Chest']=2,['Type.Item.Slot.Hands']=3,['Type.Item.Slot.Legs']=4,['Type.Item.Slot.Foot']=5,['Type.Item.Slot.Necklace']=19,['Type.Item.Slot.Back']=22,['Type.Item.Slot.Sash']=23,['Type.Item.Slot.Ring']=20}
local function presetSlots()
 local slots={}
 local weapons=resolveWeapons()
 if weapons then
  for _,slot in pairs(weapons)do slots[slot]=true end
  for _,slot in pairs(gearSlots)do slots[slot]=true end
  slots[21]=true
 else for i=0,13 do slots[i]=true end end
 return slots
end
function I.savePreset(p,name)
 local class=loadoutClass(p)
 name=tostring(name or''):gsub('[|\t\r\n]',' '):gsub('^%s+',''):gsub('%s+$','')
 assert(name~='','Preset name is empty');name=name:sub(1,64)
 local records,slots={},presetSlots()
 for _,record in ipairs(I.snapshot(p))do if record.InventoryId==3 and slots[tonumber(record.SlotId)]then records[#records+1]=record end end
 assert(#records>0,'No equipped items to save')
 local lines={'DARKERLAB_LOADOUT_V2\t'..BUILD..'\t'..class};flatten(records,'records',lines)
 apiSaveLoadout(class,name,false,table.concat(lines,'\n'),#records)
 print('[NATIVE-LOADOUT] saved local preset class='..class..' name='..name..' records='..#records)
 return #records,class,name
end
function I.presetNames(class)
 local names={}
 if class then for _,row in ipairs(apiLoadouts(class))do if not row.auto then names[#names+1]=row.name end end end
 return names
end
function I.loadPreset(p,name)
 local class=loadoutClass(p)
 local text=apiLoadoutRecords(class,name,true)
 if not text then return nil,'Preset not found: '..tostring(name) end
 local records,fileClass=loadLoadoutContent(p,text)
 return records,class,name,fileClass
end
local function liveEquipped(p,slot)
 local inv=inventory(p,3);if not inv then return nil end
 local lib,get=api();local found
 inv.Values:ForEach(function(_,raw)local v=unwrap(raw);local d=get(lib,v);if d.SlotId==slot then found={value=v,data=d} end end)
 return found
end
local function refreshEquipment(p)
 pcall(function()p.EquipmentComponentV2:OnRep_EquipArmorInfo()end)
 pcall(function()p.EquipmentComponentV2:OnRep_EquipHoldInfo()end)
 pcall(function()p.EquipmentComponentV2:OnRep_EquipAnimData()end)
end
local slotDisplay={['Type.Item.Slot.Primary']=0,['Type.Item.Slot.Secondary']=1,['Type.Item.Slot.Head']=2,['Type.Item.Slot.Chest']=3,['Type.Item.Slot.Hands']=4,['Type.Item.Slot.Legs']=5,['Type.Item.Slot.Foot']=6,['Type.Item.Slot.Necklace']=7,['Type.Item.Slot.Back']=8,['Type.Item.Slot.Sash']=9,['Type.Item.Slot.Ring']=10}
local function displaySlot(record,itemType,weapons)
 local actual=tonumber(record.SlotId)
 local base=slotDisplay[itemType]
 if weapons then
  local index=weapons[actual];if index then return index end
  if base==10 and (actual==20 or actual==21)then return base+actual-20 end
  if base and base>=2 and gearSlots[itemType]==actual then return base end
 elseif base then
  for i,slot in ipairs((S.slotByType and S.slotByType[itemType])or{})do
   if tonumber(slot)==actual then return base+i-1 end
  end
 end
end
writeEquipmentView=function(p)
 local _,weapons=resolveWeapons()
 local out={weapons and 'DARKERLAB_EQUIPMENT_V3' or 'DARKERLAB_EQUIPMENT_V2'}
 for _,d in ipairs(I.snapshot(p))do
  local okId,id=pcall(function()return d.ItemId.PrimaryAssetName:ToString()end)
  if okId and type(id)=='string' and id~='' then
   local row=catalog.items[id]
   local type=row and row.slot_type or''
   local display=displaySlot(d,type,weapons)
   if d.InventoryId==3 and display then
    local name=row and row.name or id;local rarity=row and row.rarity or''
    local affixes={}
    pcall(function()
     for _,property in ipairs(d.ItemDataSecondaryPropertyArray or{})do
      local okProp,value=pcall(function()return property.PropertyTypeId.PrimaryAssetName:ToString()end)
      if okProp and type(value)=='string' and value~='' then
       local k=value:gsub('^Id_ItemPropertyType_Effect_','')
       affixes[#affixes+1]=k..'='..tostring(property.PropertyValue)
      end
     end
    end)
    out[#out+1]=display..'\t'..id..'\t'..name..'\t'..rarity..'\t'..table.concat(affixes,'|')
   end
  end
 end
 Mailbox.publishModel('panel-equipment.tsv',table.concat(out,'\n')..'\n')
end
I.writeEquipmentView=writeEquipmentView
local applyProperties,insert
local function freshRecord(record)
 local d=copyData(record);S.seq=S.seq+1;d.ItemUniqueId=2026102200000+S.seq
 return d
end
local function rebuildFor(p,dropSlots,newRecords,before)
 local legacy=before==nil
 before=before or I.snapshot(p)
 p.InventoryComponentV2:ClearInventoryItems()
 for _,record in ipairs(before)do
  local slot=tonumber(record.SlotId)
  local drop=record.InventoryId==3 and slot and dropSlots[slot]
  if not drop then insert(p,legacy and freshRecord(record) or record)end
 end
 for _,record in ipairs(newRecords)do insert(p,legacy and freshRecord(record) or record)end
end
local function mutateEquipment(p,before,apply)
 local ok,err=pcall(apply)
 if ok then return end
 local restored,restoreError=pcall(function()
  rebuildFor(p,{},before,{})
  assert(I.matches(p,before),'restored inventory did not match the previous inventory')
 end)
 refreshEquipment(p);pcall(I.capture,p)
 assert(restored,tostring(err)..'; original inventory restore failed: '..tostring(restoreError))
 error(err,0)
end
function I.applyPreset(p,name)
 local records,class=I.loadPreset(p,name);assert(records,'Preset not found: '..tostring(name))
 if resolveWeapons()then
  local slots,before=presetSlots(),I.snapshot(p)
  for i,d in ipairs(records)do
   assert(d.InventoryId==3 and (slots[d.SlotId] or d.SlotId<14),'Preset contains an unsupported equipment slot')
   slots[d.SlotId]=true
   records[i]=freshRecord(d)
  end
  mutateEquipment(p,before,function()
   rebuildFor(p,slots,records,before)
   for _,d in ipairs(records)do
    local got=liveEquipped(p,d.SlotId)
    assert(got and got.data.ItemUniqueId==d.ItemUniqueId,'Original inventory did not restore equipped slot '..d.SlotId)
   end
  end)
 else
  rebuildFor(p,presetSlots(),records)
 end
 local applied=#records
 save();refreshEquipment(p);I.capture(p);writeEquipmentView(p);I.saveLoadout(p)
 print('[NATIVE-LOADOUT] applied preset class='..class..' name='..name..' records='..applied)
 return applied,class
end
-- Retain native value records, then let the original inventory rebuild its
-- actors, modifiers and equipment notifications. Never synthesize effects.
function I.revision(p)
 local parts={}
 for i=1,#p.InventoryComponentV2.InventoryList do
  local inv=unwrap(p.InventoryComponentV2.InventoryList[i]);local v=inv.Version
  parts[#parts+1]=tostring(inv.InventoryId)..':'..tostring(v.BaseSequence)..':'..tostring(v.AuthorizedSequence)..':'..tostring(v.LocalSequence)
 end
 return table.concat(parts,'|')
end
function I.snapshot(p)
 local lib,get=api();local records={}
 for i=1,#p.InventoryComponentV2.InventoryList do local inv=unwrap(p.InventoryComponentV2.InventoryList[i])
  assert(valid(inv)and(inv.InventoryId==2 or inv.InventoryId==3),'Unexpected owned inventory')
  inv.Values:ForEach(function(_,raw)
   local d=copyData(get(lib,unwrap(raw)));local permitted=#d.PermittedAreas==0
   for _,area in ipairs(d.PermittedAreas)do if area==d.InventoryId then permitted=true;break end end
   if permitted then records[#records+1]=d end
  end)
 end
 table.sort(records,function(a,b)if a.InventoryId~=b.InventoryId then return a.InventoryId>b.InventoryId end;return a.SlotId<b.SlotId end)
 return records
end
local function sameValue(a,b)
 if type(a)~=type(b)then return false end
 if type(a)=='table'then
  for k,v in pairs(a)do if not sameValue(v,b[k])then return false end end
  for k in pairs(b)do if a[k]==nil then return false end end
  return true
 elseif type(a)=='userdata'then return a:ToString()==b:ToString()end
 return a==b
end
-- UE4SS's nested table marshaller drops whole TArrays in this build.
-- Write each element into the real ItemData from the original add hook.
local ARRAY_FIELDS={'ItemDataPrimaryPropertyArray','ItemDataSecondaryPropertyArray','PermittedAreas'}
local function writeArray(target,field,source)
 local array=target[field]
 assert(array,'ItemData array missing: '..field)
 for i,v in ipairs(source)do
  if field=='PermittedAreas'then
   array[i]=v
  else
   array[i]={PropertyTypeId=v.PropertyTypeId,PropertyValue=v.PropertyValue,EnchantSourceItemId=v.EnchantSourceItemId}
  end
 end
end
applyProperties=function(target,source)
 target.Tradable=source.Tradable
 target.bEquipped=source.bEquipped
 for _,field in ipairs(ARRAY_FIELDS)do writeArray(target,field,source[field])end
end
insert=function(p,d)
 assert(not S.pendingInsert,'Nested training insertion')
 if not S.arrayHook then
  S.arrayHook={RegisterHook('/Script/DungeonCrawler.DCInventoryComponent:AddItemDataToInventory',function(context,inv,param)
   local pending=S.pendingInsert;if not pending then return end
   if context:get():GetAddress()~=pending.owner then return end
   local target=param:get();if target.ItemUniqueId~=pending.data.ItemUniqueId then return end
   local ok,e=pcall(applyProperties,target,pending.data);pending.repaired=ok;pending.error=e
  end)}
 end
 local request={owner=p.InventoryComponentV2:GetAddress(),data=d};S.pendingInsert=request
 local outgoing=copyData(d);for _,n in ipairs(ARRAY_FIELDS)do outgoing[n]={}end
 local ok,accepted=pcall(function()return p.InventoryComponentV2:AddItemDataToInventory(d.InventoryId,outgoing)end)
 S.pendingInsert=nil
 assert(ok and accepted and request.repaired,'Original insertion failed for '..d.ItemId.PrimaryAssetName:ToString()..' inventory='..tostring(d.InventoryId)..' equipped='..tostring(d.bEquipped)..': '..tostring(request.error or accepted))
 return accepted
end
-- Native inventory placement may change its internal slot identifiers.
-- Verify the complete item records, not those implementation-specific numbers.
local function difference(p,records)
 local actual={};local count=0;local lib,get=api()
 for i=1,#p.InventoryComponentV2.InventoryList do local inv=unwrap(p.InventoryComponentV2.InventoryList[i])
  inv.Values:ForEach(function(_,raw)local d=copyData(get(lib,unwrap(raw)));actual[d.ItemUniqueId]=d;count=count+1 end)
 end
 if count~=#records then return string.format('record count %d ~= %d',count,#records)end
 for _,d in ipairs(records)do
  local a=actual[d.ItemUniqueId]
  if not a then return 'missing ItemUniqueId '..tostring(d.ItemUniqueId)end
  local left,right=copyData(a),copyData(d)
  left.SlotId=-1;right.SlotId=-1
  if not sameValue(left,right)then
   local keys={};for k in pairs(left)do keys[k]=true end;for k in pairs(right)do keys[k]=true end
   local sorted={};for k in pairs(keys)do sorted[#sorted+1]=k end;table.sort(sorted,function(a,b)return tostring(a)<tostring(b)end)
   local field='<unknown>'
   for _,k in ipairs(sorted)do if not sameValue(left[k],right[k])then field=tostring(k);break end end
   local detail='ItemUniqueId '..tostring(d.ItemUniqueId)..' differs at '..field
   if field=='InventoryId'then detail=detail..' actual='..tostring(left[field])..' expected='..tostring(right[field])end
   return detail
  end
 end
end
local function matches(p,records)return difference(p,records)==nil end
function I.matches(p,records)return matches(p,records)end
function I.restore(p,records)
 assert(valid(p)and p.AbilitySystemComponent.bGASInitilized and not p.bIsDead,'Player not ready for original inventory restore')
 local before=I.snapshot(p)
 local unchanged=difference(p,records)
 if not unchanged then
  print('[NATIVE-LOADOUT] inventory already matches records='..#records)
  return true,#records
 end
 local added=0
 -- Restore equipped records before backpack contents through the original add.
 local ordered={}
 for i=1,#records do ordered[i]=records[i] end
 table.sort(ordered,function(a,b)
  if a.InventoryId~=b.InventoryId then return a.InventoryId>b.InventoryId end
  return(tonumber(a.SlotId)or -1)<(tonumber(b.SlotId)or -1)
 end)
 local function apply()
  p.InventoryComponentV2:ClearInventoryItems()
  for _,record in ipairs(ordered)do
   local d=copyData(record)
   assert(insert(p,d),'Original inventory rejected restored item: '..record.ItemId.PrimaryAssetName:ToString())
   added=added+1
  end
  local mismatch=difference(p,records)
  assert(not mismatch,'Restored loadout does not match the saved inventory snapshot: '..tostring(mismatch))
 end
 local ok,err=pcall(apply)
 if not ok then
  local restored,restoreError=pcall(function()
   rebuildFor(p,{},before,{})
   assert(I.matches(p,before),'restored inventory did not match the previous inventory')
  end)
  refreshEquipment(p);pcall(I.capture,p)
  assert(restored,'Loadout restore failed: '..tostring(err)..'; rollback failed: '..tostring(restoreError))
  error(err,0)
 end
 if added>0 then save()end
 refreshEquipment(p);I.capture(p)
 -- saveLoadout refuses an empty inventory; an empty snapshot is a valid
 -- death state (clear the respawned pawn), not an __auto__ loadout to keep.
 if #records>0 then I.saveLoadout(p) end
 print('[NATIVE-LOADOUT] restored inventory records='..added)
 return added>0 or #records==0,added
end
function I.unequipSlot(p,slot,name)
 local _,weapons=resolveWeapons()
 if slot>=12 then assert(weapons,'Second weapon group is unavailable; equipment was not changed')end
 local itemType=assert(catalog.items[name],'Equipped item is missing from the catalog').slot_type
 local before=I.snapshot(p)
 local equipped
 for _,record in ipairs(before)do
  if record.InventoryId==3 and displaySlot(record,itemType,weapons)==slot and record.ItemId.PrimaryAssetName:ToString()==name then equipped=record;break end
 end
 assert(equipped,'Equipment slot changed; nothing was removed')
 local moved=copyData(equipped)
 moved.InventoryId=2;moved.SlotId=-1;moved.bEquipped=false
 mutateEquipment(p,before,function()
  rebuildFor(p,{[equipped.SlotId]=true},{moved},before)
  local actual={};local count=0
  for _,record in ipairs(I.snapshot(p))do actual[record.ItemUniqueId]=record;count=count+1 end
  local bag=actual[moved.ItemUniqueId]
  assert(bag and bag.InventoryId==2 and bag.SlotId>=0,'Original bag rejected unequipped item')
  moved.SlotId=bag.SlotId
  assert(count==#before and sameValue(bag,moved),'Original bag changed the unequipped item')
  for _,record in ipairs(before)do
   if record~=equipped then local other=actual[record.ItemUniqueId];assert(other,'Original inventory lost another item');assert(other.InventoryId==record.InventoryId,'Original inventory moved another item to a different inventory')end
  end
 end)
 refreshEquipment(p);writeEquipmentView(p);I.saveLoadout(p)
end
function I.equipSlot(p,name,slot,affixes)
 local itemRow=assert(catalog.items[name],'Selected item variant missing from current PAK cache: '..tostring(name))
 local weapons=resolveWeapons()
 if slot>=12 then assert(weapons,'Second weapon group is unavailable; equipment was not changed')end
 I.capture(p)
 if weapons then
  local weapon=weaponNames[slot]
  local base=slotDisplay[itemRow.slot_type]
  local expected=slot%2==0 and 0 or 1
  assert((weapon and base==expected)or(not weapon and (base==slot or (slot==11 and base==10))), 'Item does not match the equipment slot: '..name)
  local target=weapon and weapons[slot] or (slot==11 and 21 or gearSlots[itemRow.slot_type])
  local function equippedName(actualSlot)
   local found=liveEquipped(p,actualSlot)
   if not found then return nil end
   local ok,id=pcall(function()return found.data.ItemId.PrimaryAssetName:ToString()end)
   if ok then return id end
  end
  local function handType(item)
   local row=catalog.items and catalog.items[item]
   local h=row and (row.HandType or row.hand_type)
   if type(h)=='table'then h=h.TagName or h.Name end
   return type(h)=='string'and h or''
  end
  local function twoHanded(item)
   return type(item)=='string'and handType(item):find('TwoHanded',1,true)~=nil
  end
  if slot==1 or slot==13 then
   local primaryName=equippedName(weapons[slot-1])
   if twoHanded(primaryName)then error('当前主手是双手武器，不能同时装备副手；请先换单手主手。')end
  elseif (slot==0 or slot==12) and twoHanded(name) then
   local offName=equippedName(weapons[slot+1])
   if offName then
    local ok,err=pcall(I.unequipSlot,p,slot+1,offName)
    if not ok then error('双手武器不能和副手同时装备；自动卸下副手失败：'..tostring(err))end
    print('[NATIVE-LOADOUT] auto-unequipped offhand='..offName..' for two-handed '..name)
   end
  end
  local before=I.snapshot(p)
  if base==10 then
   local partner=S.equippedRingIds and S.equippedRingIds[slot==10 and 11 or 10]
   for _,record in ipairs(before)do
    if record.InventoryId==3 and record.SlotId==target and record.ItemUniqueId==partner then
     target=target==20 and 21 or 20
     break
    end
   end
  end
  local d=freshRecord(I.generateData(name,3,target,affixes))
  local occupied=false;local actualSlot=target
  for _,record in ipairs(before)do if record.InventoryId==3 and record.SlotId==target then occupied=true;break end end
  mutateEquipment(p,before,function()
   if occupied then rebuildFor(p,{[target]=true},{d},before) else insert(p,d)end
   local actual=I.snapshot(p)
   local byId={};for _,record in ipairs(actual)do byId[record.ItemUniqueId]=record end
   local got=byId[d.ItemUniqueId]
   assert(got and got.InventoryId==3 and got.bEquipped==true,'Original inventory did not equip selected item: '..name)
   actualSlot=got.SlotId
   assert(#actual==#before+(occupied and 0 or 1),'Original inventory returned an unexpected item count')
   for _,record in ipairs(before)do
    if not (record.InventoryId==3 and record.SlotId==target) then
     local other=byId[record.ItemUniqueId]
     assert(other and other.InventoryId==record.InventoryId,'Original inventory lost an item: '..record.ItemUniqueId)
    end
   end
  end)
  if base==10 then S.equippedRingIds=S.equippedRingIds or{};S.equippedRingIds[slot]=d.ItemUniqueId end
  refreshEquipment(p);I.capture(p)
  print(string.format('[NATIVE-ITEM] equipped original item id=%s slot=%d',name,actualSlot))
  return d.ItemUniqueId,actualSlot
 end
 local slots=(S.slotByType and S.slotByType[itemRow.slot_type])or{}
 local missing=#slots==0
 -- 真实槽位与 UI 显示序号不同；这里是从原版装备结果学到的默认映射。
 local defaultSlot=itemRow.slot_type=='Type.Item.Slot.Primary' and 12 or itemRow.slot_type=='Type.Item.Slot.Secondary' and 13 or gearSlots[itemRow.slot_type]
 local actualSlot=missing and (defaultSlot or -1) or slots[1]
 if actualSlot<0 then
  error('No original equipment slot mapping for item='..tostring(name)..' type='..tostring(itemRow.slot_type or'?'))
 end
 if itemRow.slot_type=='Type.Item.Slot.Ring'then
  local used={};for _,record in ipairs(I.snapshot(p))do if record.InventoryId==3 then used[tonumber(record.SlotId)or-1]=true end end
  if slot==11 then actualSlot=21
  elseif not used[20] then actualSlot=20
  elseif not used[21] then actualSlot=21
  else actualSlot=20 end
 end
 local function equippedName(record)
  return record and record.ItemId and record.ItemId.PrimaryAssetName and record.ItemId.PrimaryAssetName:ToString()or''
 end
 local function findByName()
  for _,record in ipairs(I.snapshot(p))do
   if record.InventoryId==3 and (tonumber(record.SlotId)or-1)>=0 and equippedName(record)==name then return record end
  end
 end
 local function verifySlot()
  if actualSlot<0 then return findByName() end
  local got=liveEquipped(p,actualSlot)
  return got and equippedName(got.data)==name and got or nil
 end
 local existing=verifySlot()
 if existing then
  writeEquipmentView(p)
  print(string.format('[NATIVE-ITEM] already equipped original item id=%s slot=%d',name,actualSlot))
  return existing.data.ItemUniqueId,actualSlot
 end
 for _,record in ipairs(I.snapshot(p))do
  if record.InventoryId==3 and record.SlotId==actualSlot and equippedName(record)==name then
   writeEquipmentView(p)
   print(string.format('[NATIVE-ITEM] already equipped original item id=%s slot=%d',name,actualSlot))
   return record.ItemUniqueId,actualSlot
  end
 end
 local function attempt(candidate)
  local d,row=I.generateData(name,3,candidate,affixes)
  d=copyData(d);S.seq=S.seq+1;local id=2026102200000+S.seq
  d.ItemUniqueId=id;d.InventoryId=3;d.SlotId=candidate;d.bEquipped=true
  actualSlot=candidate
  local inserted=pcall(insert,p,d)
  local verified=inserted and verifySlot()
  if not verified and candidate>=0 then
   local found=findByName()
   if found then actualSlot=tonumber(found.SlotId)or actualSlot;verified=found end
  end
  if not verified then
   local drop={}
   if candidate>=0 then drop[candidate]=true end
   for _,record in ipairs(I.snapshot(p))do
    if record.InventoryId==3 then
     local rid=equippedName(record);local rrow=catalog.items[rid]
     if (rrow and rrow.slot_type==itemRow.slot_type)or rid==name then drop[tonumber(record.SlotId)or-1]=true end
    end
   end
   rebuildFor(p,drop,{d})
   verified=verifySlot()
   if not verified and candidate>=0 then
    local found=findByName()
    if found then actualSlot=tonumber(found.SlotId)or actualSlot;verified=found end
   end
  end
  return verified,d
 end
 local verified,data=attempt(actualSlot)
 assert(verified,'Equipped item did not occupy its original slot: '..name..' slot='..tostring(actualSlot))
 save();refreshEquipment(p);I.capture(p);writeEquipmentView(p);I.saveLoadout(p)
 print(string.format('[NATIVE-ITEM] equipped original item id=%s slot=%d',name,actualSlot))
 return data.ItemUniqueId,actualSlot
end
function I.equip(p,name)
 local id=I.add(p,name)
 print(string.format('[NATIVE-ITEM] added to bag; equip manually id=%s',name))
 return id,-1
end
local function bagState(p,name)
 local lib,get=api();local inv=inventory(p,2);local count,uid=0,nil
 inv.Values:ForEach(function(_,raw)
  local v=unwrap(raw);local d=get(lib,v)
  local ok,nm=pcall(function()return d.ItemId.PrimaryAssetName:ToString()end)
  if ok and nm==name then
   count=count+(tonumber(d.ItemCount)or 0)
   if uid==nil then uid=v.ID._ end
  end
 end)
 return count,uid
end
function I.add(p,name)
 I.capture(p)
 local d,row=I.generateData(name,2,-1)
 local bag=inventory(p,2)
 local before=bagState(p,name)
 d=copyData(d)
 S.seq=S.seq+1;local id=2026102200000+S.seq
 save()
 d.ItemUniqueId=id;d.InventoryId=2;d.SlotId=-1;d.bEquipped=false
 assert(insert(p,d),'Original bag rejected item (space or class restrictions)')
 local found=false;local lib,get=api();bag.Values:ForEach(function(_,raw)local v=unwrap(raw);if v.ID._==id then
  assert(valid(v.DataAsset),'Original item data missing');local actual=copyData(get(lib,v))
  local actualName='';pcall(function()actualName=actual.ItemId.PrimaryAssetName:ToString()end)
  assert(actual.ItemUniqueId==id and actual.InventoryId==2,'Inserted bag record identity differs')
  assert(actualName==name,'Inserted bag record item ID differs: '..actualName..' / '..name)
  assert(#actual.ItemDataPrimaryPropertyArray==#d.ItemDataPrimaryPropertyArray,'Inserted bag primary properties differ')
  assert(#actual.ItemDataSecondaryPropertyArray==#d.ItemDataSecondaryPropertyArray,'Inserted bag secondary properties differ')
  found=true
 end end)
 if not found then
  local after,existing=bagState(p,name)
  assert(after==before+1 and existing,'Original insertion returned without matching inventory state')
  print(string.format('[NATIVE-ITEM] original rarity variant stacked id=%s count=%d',name,after))
  return existing
 end
 print(string.format('[NATIVE-ITEM] original rarity variant added id=%s rarity=%s primary=%d secondary=%d',name,tostring(row.rarity),#d.ItemDataPrimaryPropertyArray,#d.ItemDataSecondaryPropertyArray))
 return id
end
function I.infinite(p)
 if S.infiniteDisabled then return end
 local now=os.time();if S.infiniteNextAt and now<S.infiniteNextAt then return end;S.infiniteNextAt=now+3
 if S.infiniteBusy then return end
 S.infiniteBusy=true
 S.infiniteCounts=S.infiniteCounts or{}
 S.infiniteTemplates=S.infiniteTemplates or{}
 S.infiniteWhere=S.infiniteWhere or{}
 local ok,e=pcall(function()
  local lib,get=api()
  local seen,missing={},{}
  for i=1,#p.InventoryComponentV2.InventoryList do
   local inv=unwrap(p.InventoryComponentV2.InventoryList[i])
   if valid(inv) and (inv.InventoryId==2 or inv.InventoryId==3) then
    inv.Values:ForEach(function(_,raw)
     local v=raw:get();local d=get(lib,v);local n=d.ItemId.PrimaryAssetName:ToString();seen[n]=true
     S.infiniteWhere[n]=d.InventoryId
     if not S.infiniteTemplates[n] then S.infiniteTemplates[n]=copyData(d) end
     local c=tonumber(v.Stack) or tonumber(d.ItemCount) or 0
     local b=S.infiniteCounts[n]
     if not b or c>b then S.infiniteCounts[n]=c
     elseif c<b then
      local written,why=pcall(function() v.Stack=b end)
      if not written then print('[NATIVE-ITEM] stack write failed '..n..': '..tostring(why)) end
     end
    end)
   end
  end
  for n,_ in pairs(S.infiniteCounts) do
   if not seen[n] and S.infiniteTemplates[n] then missing[#missing+1]=n end
  end
  if #missing>0 then
   local records=I.snapshot(p)
   for _,n in ipairs(missing) do
    local d=freshRecord(S.infiniteTemplates[n])
    d.ItemCount=S.infiniteCounts[n] or d.ItemCount or 1
    d.bEquipped=d.InventoryId==3
    records[#records+1]=d
   end
   I.restore(p,records)
   I.writeEquipmentView(p)
   print('[NATIVE-ITEM] restored infinite items='..#missing)
  end
 end)
 S.infiniteBusy=false
 if not ok then print('[NATIVE-ITEM] infinite audit failed: '..tostring(e)) end
end
return I

end
local Inventory=make_Inventory()
return {item_variant=ItemVariant, inventory=Inventory}
