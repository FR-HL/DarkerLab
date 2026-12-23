-- Domain module. Generated from the old single-purpose Lua modules.
local Runtime=assert(_G.__DARKERLAB_RUNTIME,"runtime.lua is not initialized")
local ROOT=Runtime.root
local loadDomain=Runtime.load
local valid=Runtime.valid
local Core=loadDomain('core')
local NativeLoadout=loadDomain('native_loadout')
local PATHS=assert(Runtime.adapt and Runtime.adapt.paths,'adapt/profile.lua paths missing')
local function make_Classes()
-- Choose original tutorial inputs before its first native player initialization.
local C={}
local GAME_ROOT=_G.__DARKERLAB_GAME_ROOT
_G.__DARKERLAB_GAME_ROOT=GAME_ROOT
local MOD=GAME_ROOT..'/DungeonCrawler/Binaries/Win64/ue4ss/Mods/TrainingCamp/'
local OUT=ROOT..'/src/build/output/native/'
C.names=assert(Runtime.adapt and Runtime.adapt.classNames,'adapt/profile.lua classNames missing')
C.keys=assert(Runtime.adapt and Runtime.adapt.classKeys,'adapt/profile.lua classKeys missing')
local DEFAULT_CLASS=assert(Runtime.adapt and Runtime.adapt.defaults and Runtime.adapt.defaults.classId,'adapt/profile.lua defaults.classId missing')
local S=_G.__DARKERLAB_NATIVE_CLASSES or {}
_G.__DARKERLAB_NATIVE_CLASSES=S
local function log(s)print('[NATIVE-CLASS] '..tostring(s))end
local SELECTED=ROOT..'/user/selected-class.txt'
local function readSelected()
 local file=io.open(SELECTED,'r')
 if not file then return nil end
 local text=file:read('*a');file:close()
 local index=tonumber(text and text:match('(%d+)'))
 return index and C.names[index] and index or nil
end
local function startupChoice()
 local path=os.getenv('DARKERLAB_STARTUP_LOADOUT')
 if not path or path=='' then return nil end
 local ok,data=pcall(dofile,path)
 if not ok or type(data)~='table' then return nil end
 for index,entry in pairs(data)do
  if type(index)=='number' and type(entry)=='table' and type(entry.class)=='string' and C.names[index]then return index end
 end
end
local function writeSelected(index)
 local dir=(ROOT..'/user'):gsub('/','\\')
 os.execute('if not exist "'..dir..'" mkdir "'..dir..'" >nul 2>nul')
 local file=assert(io.open(SELECTED,'w'),'Could not write selected class')
 file:write(tostring(index));file:close()
end
if not S.choice then S.choice=startupChoice() or readSelected() end
if not C.names[S.choice]then S.choice=DEFAULT_CLASS end
function C.selected()return S.choice,C.names[S.choice]end
function C.select(choice)
 assert(C.names[choice],'Unknown original class')
 S.choice=choice
 local okLoad,report=pcall(NativeLoadout.apply,choice)
 if not okLoad then S.lastApplyError='native loadout: '..tostring(report);log(S.lastApplyError)
 elseif report and report.applied then log('native loadout row='..tostring(report.class))end
 local okWrite,writeError=pcall(writeSelected,choice)
 if not okWrite then log('training class persistence failed: '..tostring(writeError)) end
 return C.names[choice]
end
function C.apply(mode)
 assert(valid(mode)and mode:GetFullName():find(PATHS.tutorialGameModeClass..' ',1,true),'Not local tutorial mode')
 local n=require('UEHelpers').FindOrAddFName
 local class=C.names[S.choice];assert(class,'Invalid selected class')
 mode.TutorialLoadoutClassId={PrimaryAssetType={Name=n('DesignDataPlayerCharacter')},PrimaryAssetName=n(C.keys[S.choice])}
 local run,e=package.loadlib(OUT..'training_core.dll','native_training_select_class_direct');assert(run,e)
 local bound=run(mode:GetAddress(),S.choice)
 assert(bound==1,'Native class getter rejected this game build')
 S.lastApplyError=nil;S.lastAppliedChoice=S.choice
 log('original initialization inputs class='..class..' mode='..mode:GetFullName()..' bind=ok')
 return true
end
S.beforeInit=function(context)
 local ok,e=pcall(function()
  local yes,v=pcall(function()return context:get()end);local mode=yes and v or context
  if valid(mode)and mode:GetFullName():find(PATHS.tutorialGameModeClass..' ',1,true)then
   local applied,reason=C.apply(mode);if applied==false then error(S.lastApplyError or reason or'class binding rejected')end
   -- Write the original class row before the original player initializer runs.
   -- A missing/failed write never blocks class binding; it is reported instead.
   local okLoad,report=pcall(NativeLoadout.apply,S.choice)
   if okLoad then
    if report and report.applied then log('native loadout row='..tostring(report.class)..' path='..tostring(report.path))end
   else
    S.lastApplyError='native loadout: '..tostring(report)
    log(S.lastApplyError)
   end
  end
 end)
 if not ok then log('UNKNOWN '..tostring(e))end
end
if not S.installed then
 if type(RegisterInitGameStatePreHook)~='function' then print('[CAMP] InitGameState hook unavailable; class pre-init skipped');return end
 RegisterInitGameStatePreHook(function(context)S.beforeInit(context)end);S.installed=true
end
return C

end
local Classes=make_Classes()


local function make_Guard()
-- Own only the original GameplayEffect handles created by this module.
local G={}
-- Keep ownership across module reloads and panel/respawn callback ordering.
local owned=_G.__DARKERLAB_OWNED_GUARDS or {}
_G.__DARKERLAB_OWNED_GUARDS=owned
local function key(p)return tostring(p:GetAddress())..' '..p:GetFullName()end
local function unwrap(v)local ok,r=pcall(function()return v:get()end);return ok and r or v end
local function api()
 local lib=StaticFindObject('/Script/DungeonCrawler.Default__DCAbilitySystemBlueprintLibrary')
 local has=StaticFindObject('/Script/DungeonCrawler.DCAbilitySystemBlueprintLibrary:HasMatchingGameplayTag')
 local name=require('UEHelpers').FindOrAddFName
 return lib,has,name,{TagName=name('State.Immune.Damage')}
end
function G.has(p)local lib,has,_,tag=api();return has(lib,p,tag)end
function G.enable(p,state)
 local identity=key(p)
 state=owned[identity]or state
 if state and state.address==p:GetAddress()and G.has(p)then return state end
 local lib,has,name,tag=api()
 local result={address=p:GetAddress(),preexisting=has(lib,p,tag),handles={}}
 if result.preexisting then return result end
 local apply=StaticFindObject('/Script/DungeonCrawler.DCAbilitySystemBlueprintLibrary:ApplyGameplayEffectByIds')
 local returned=apply(lib,p,{{PrimaryAssetType={Name=name('DesignDataGameplayEffect')},PrimaryAssetName=name('Id_MonsterEffect_Lib_Immune_Damage')}},p)
 for i=1,#returned do
  local h=unwrap(returned[i]);assert(type(h.Handle)=='number' and h.Handle>0,'Original effect returned invalid handle')
  result.handles[#result.handles+1]={Handle=h.Handle}
 end
 assert(#result.handles>0 and has(lib,p,tag),'Original immunity did not activate')
 owned[identity]=result
 return result
end
function G.disable(p,state)
 local identity=key(p)
 local ownedState=owned[identity]
 state=ownedState or state
 if not state or state.address~=p:GetAddress()then return nil end
 for _,h in ipairs(state.handles)do
  local ok=pcall(function()return p.AbilitySystemComponent:RemoveActiveGameplayEffect(h,-1)end)
 end
 owned[identity]=nil
 return nil
end
return G

end
local Guard=make_Guard()
local function make_AbilityRecovery()
-- Explicit recovery for a player ability that has released its input but still
-- keeps the original attack-disabled state. Cancels active instances; never
-- removes the granted ability spec.
local R={}

-- Read the shipped design-data reference. Ability names are not a reliable
-- source for effect IDs and Lua patterns do not support regex alternation.
function R.cooldownAsset(data)
 local ok,effect=pcall(function()
  local id=data.SkillCooldownEffect
  local kind=id.PrimaryAssetType.Name:ToString()
  local name=id.PrimaryAssetName:ToString()
  if kind~='DesignDataGameplayEffect'or name==''or name=='None'then return nil end
  return id
 end)
 return ok and effect or nil
end

local function unwrap(v)
 local ok,result=pcall(function()return v:get()end)
 return ok and result or v
end

local function eachArray(array,fn)
 local ok,count=pcall(function()return #array end)
 if not ok or type(count)~='number'then return false end
 count=math.min(count,512)
 for i=1,count do
  local got,value=pcall(function()return array[i]end)
  if got then fn(value,i)end
 end
 return true
end

function R.isWaitForEnd(ability)
 if not valid(ability)then return false end
 local ok,class=pcall(function()return ability:GetClass()end)
 if not ok or not class then return false end
 for _=1,32 do
  local nameOk,name=pcall(function()return class:GetFullName()end)
  if nameOk and type(name)=='string'then
   local lower=name:lower()
   if name:find('GA_PlayerSkillInstantAndWaitForEnd',1,true)or lower:find('/rupture/',1,true)or lower:find('ga_rupture',1,true)then return true end
  end
  local superOk,super=pcall(function()return class:GetSuperStruct()end)
  if not superOk or not super or super==class then break end
  class=super
 end
 return false
end

function R.recover(specs,attackBlocked,env)
 local arrayType=type(specs)
 assert(arrayType=='table'or arrayType=='userdata','Ability specs unavailable')
 assert(type(env)=='table'and type(env.valid)=='function'and type(env.name)=='function'and type(env.cancel)=='function'and type(env.cooldown)=='function','Recovery adapter incomplete')
 local result={status='no_candidate',ended=0,cancelled=0,failed=0,preserved=0,deferred=0,cooldownApplied=0,cooldownFailed=0,cooldownFailedName=nil,endedName=nil}
 local seen={}
 local function field(object,key)
  local ok,value=pcall(function()return object[key]end)
  return ok and value or nil
 end
 eachArray(specs,function(raw)
  local spec=unwrap(raw)
  -- Read the cheap scalar first. Only touch Ability/class data for specs that
  -- are actually active; this avoids native access on uninitialized objects.
  local active=tonumber(field(spec,'ActiveCount'))or 0
  if active<=0 then return end
  if field(spec,'InputPressed')==true then return end
  local ability=unwrap(field(spec,'Ability'))
  if not env.valid(ability)then return end
  local abilityName=env.name(ability)
  if type(abilityName)~='string'then abilityName=''end
  local lowerName=abilityName:lower()
  if lowerName:find('passive',1,true)then
   result.preserved=result.preserved+1
   return
  end
  local isSkill=lowerName:find('/skill/',1,true)or lowerName:find('/spell/',1,true)
  local waitForEnd=false
  if isSkill or lowerName:find('rupture',1,true)or lowerName:find('waitforend',1,true)then waitForEnd=R.isWaitForEnd(ability)end
  if not isSkill and not waitForEnd then return end
  if env.onlyWaitForEnd and not waitForEnd then return end
  for _,arrayName in ipairs({'NonReplicatedInstances','ReplicatedInstances'})do
   local instances=field(spec,arrayName)
   if instances~=nil then
    eachArray(instances,function(rawInstance)
     local instance=unwrap(rawInstance)
     if env.valid(instance)then
      local identity=env.identity and env.identity(instance)or tostring(instance)
      if not seen[identity]then
       seen[identity]=true
       local stale=true
       if env.stale then
        local ok,value=pcall(env.stale,instance,abilityName,spec)
        stale=ok and value==true
       end
       if not stale then
        result.deferred=result.deferred+1
       else
        local cooldownReady=true
        if waitForEnd then
         local cdOk,cdErr=pcall(env.cooldown,instance,abilityName)
         cooldownReady=cdOk and cdErr~=false
         if cooldownReady then result.cooldownApplied=result.cooldownApplied+1
         else result.cooldownFailed=result.cooldownFailed+1;result.lastError=tostring(cdErr or 'cooldown unavailable');if not result.cooldownFailedName then result.cooldownFailedName=abilityName end end
        end
        -- Background recovery must not skip cooldown. Explicit recovery may
        -- still end the ability when the design data has no cooldown asset.
        if cooldownReady or not env.requireCooldown then
         local ended=false
         if waitForEnd and env.finish then
          local endOk,endErr=pcall(env.finish,instance,spec,waitForEnd)
          ended=endOk and endErr~=false and (tonumber(field(spec,'ActiveCount'))or 0)==0
         end
         if ended then
          result.ended=result.ended+1;result.status='recovered';if not result.endedName then result.endedName=abilityName end
          if env.cleanup then pcall(env.cleanup,abilityName) end
         else
          -- Non-WaitForEnd skills (held/channeled, e.g. Whirlwind) use the
          -- original cancel entry only; ending them through K2_EndAbility can
          -- hit an unsafe native path.
          local ok,err=pcall(env.cancel,instance)
          if ok then result.cancelled=result.cancelled+1;result.status='recovered' else result.failed=result.failed+1;result.lastError=tostring(err)end
         end
        end
       end
      end
     end
     end)
    end
   end
 end)
 if result.status=='no_candidate' and not attackBlocked then result.status='not_blocked' end
 return result
end

function R.diagnose(specs)
 local out={}
 eachArray(specs,function(raw)
  local spec=unwrap(raw)
  local ability=unwrap(spec.Ability)
  if not valid(ability)then return end
  local name='?'
  pcall(function()name=ability:GetFullName()end)
  local lowerName=name:lower()
  local wait=false
  if lowerName:find('/skill/',1,true)or lowerName:find('/spell/',1,true)or lowerName:find('rupture',1,true)or lowerName:find('waitforend',1,true)then wait=R.isWaitForEnd(ability)end
  local active=tonumber(spec.ActiveCount)or -1
  local pressed=tostring(spec.InputPressed)
  out[#out+1]=string.format('ability=%s wait=%s active=%s pressed=%s',name,tostring(wait),tostring(active),pressed)
  for _,arrayName in ipairs({'NonReplicatedInstances','ReplicatedInstances'})do
   local instances=spec[arrayName]
   if instances~=nil then
    eachArray(instances,function(rawInstance)
     local instance=unwrap(rawInstance)
     if valid(instance)then
      local montage='nil'
      pcall(function()local m=instance:GetCurrentMontage();if m then montage=m:GetFullName()end end)
      local instanceName='?'
      pcall(function()instanceName=instance:GetFullName()end)
      local activeFlag='?';pcall(function()activeFlag=tostring(instance.bIsActive)end)
      local endingFlag='?';pcall(function()endingFlag=tostring(instance.bIsAbilityEnding)end)
      out[#out+1]=string.format(' instance=%s active=%s ending=%s montage=%s',instanceName,activeFlag,endingFlag,montage)
     end
    end)
   end
  end
 end)
 return out
end

return R

end
local AbilityRecovery=make_AbilityRecovery()
local function make_CharacterReset()
-- Reset transient state on the current player pawn. Persistent original
-- equipment/perk effects are retained through a per-pawn baseline.
local R={}
local function unwrap(v)local ok,r=pcall(function()return v:get()end);return ok and r or v end
local function each(a,fn)for i=1,math.min(#a,512)do fn(unwrap(a[i]))end end
function R.isTransientTags(tags)
 for _,raw in ipairs(tags or{})do
  local ok,value=pcall(function()return raw.TagName:ToString()end);local name=ok and value or''
  if name=='Type.Effect.Cooldown'or name=='Type.ActorStatus.Buff.Removable'or name=='Type.ActorStatus.Debuff.Removable'or name:find('State.Character.Skill.Cooldown.',1,true)==1 then return true end
 end
 return false
end

function R.capture(p,env)
 local baseline={address=p:GetAddress(),handles={}}
 each(p.AbilitySystemComponent:GetActiveEffects({}),function(h)
  local ok,keep=pcall(function()
   local effect=env.effect(h)
   if not effect then return true end
   local name=env.name(effect)
   return not env.transient(effect,name)
  end)
  if not ok or keep then baseline.handles[h.Handle]=true end
 end)
 return baseline
end

function R.reset(p,baseline,env)
 assert(baseline and baseline.address==p:GetAddress(),'Character state baseline unavailable')
 local asc=unwrap(p.AbilitySystemComponent);local result={abilities=0,ownedEffects=0,transientEffects=0,localState=false}
 local seen={}
 each(asc.ActivatableAbilities.Items,function(spec)
  local ability=unwrap(spec.Ability);local abilityName=env.name(ability):lower()
  if (tonumber(spec.ActiveCount)or 0)>0 and not abilityName:find('passive',1,true)then
   for _,field in ipairs({'NonReplicatedInstances','ReplicatedInstances'})do each(spec[field],function(instance)
    if env.valid(instance)and not seen[instance:GetAddress()]then
     seen[instance:GetAddress()]=true
     each(instance.ActiveEffectHandles or{},function(h)if type(h.Handle)=='number'and h.Handle>0 and asc:RemoveActiveGameplayEffect({Handle=h.Handle},-1)then result.ownedEffects=result.ownedEffects+1 end end)
     env.cancel(instance);result.abilities=result.abilities+1
    end
   end)end
  end
 end)
 local preserve=env.preserveHandles()
 local remove={}
 each(asc:GetActiveEffects({}),function(h)if not baseline.handles[h.Handle]and not preserve[h.Handle]then remove[#remove+1]=h.Handle end end)
 for _,id in ipairs(remove)do if asc:RemoveActiveGameplayEffect({Handle=id},-1)then result.transientEffects=result.transientEffects+1 end end
 env.removeLocalState(p);result.localState=true
 return result
end
return R

end
local CharacterReset=make_CharacterReset()
return {classes=Classes, guard=Guard, ability_recovery=AbilityRecovery, character_reset=CharacterReset}
