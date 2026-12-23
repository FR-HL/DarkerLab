-- Panel recovery actions, loaded by panel.lua with its live state/dependencies.
return function(env)
 local Runtime=assert(_G.__DARKERLAB_RUNTIME,'runtime.lua is not initialized')
 local PATHS=assert(Runtime.adapt and Runtime.adapt.paths,'adapt/profile.lua paths missing')
 local S,player,valid,health,log=env.S,env.player,env.valid,env.health,env.log
 local Scheduler,AbilityRecovery=env.Scheduler,env.AbilityRecovery
 local function autoHeal()
   local _,p=player();if not p then return end
   local hp,max=health(p);if not max then return end
   if S.actionUntil and os.time()<S.actionUntil then return end
   if hp>=max then S.action='Auto heal: health already full';return end
   local name=require('UEHelpers').FindOrAddFName
   local lib=StaticFindObject('/Script/DungeonCrawler.Default__DCAbilitySystemBlueprintLibrary')
   local apply=StaticFindObject('/Script/DungeonCrawler.DCAbilitySystemBlueprintLibrary:ApplyGameplayEffectByIds')
   local returned=apply(lib,p,{{PrimaryAssetType={Name=name('DesignDataGameplayEffect')},PrimaryAssetName=name('Id_MonsterEffect_Lib_Heal_50')}},p)
   S.action='Auto heal: applied original 50 heal effect; handles='..#returned
 end
 local function isAttackDisabledTag(name)
  return type(name)=='string'and name:find('LocalState.Character.Act.Attack.Disabled.',1,true)==1
 end
 local function attackBlockedNow()
  local _,p=player();if not p then return false end
  local lib=StaticFindObject('/Script/DungeonCrawler.Default__DCAbilitySystemBlueprintLibrary')
  local getTags=StaticFindObject('/Script/DungeonCrawler.DCAbilitySystemBlueprintLibrary:GetOwnedGameplayTags')
  if not(valid(lib)and valid(getTags))then return false end
  local out={};getTags(lib,p,out)
  for _,rawTag in ipairs(out.GameplayTags or{})do
   local tag=rawTag;local ok,value=pcall(function()return rawTag:get()end);if ok then tag=value end
   if isAttackDisabledTag(tag.TagName:ToString())then return true end
  end
  return false
 end
 local function cancelSkill(target)
  local _,p=player();assert(p,'No dungeon player')
  local asc=p.AbilitySystemComponent
  local items=asc and asc.ActivatableAbilities and asc.ActivatableAbilities.Items
  assert(items,'No ability list')
  local cancel=StaticFindObject('/Script/GameplayAbilities.GameplayAbility:K2_CancelAbility')
  assert(valid(cancel),'Original ability-cancel entrypoint unavailable')
  local needle=type(target)=='string'and target:lower()or''
  assert(needle~='','Ability name is required')
  local cancelled,matched=0,0
  local seen={}
  local function each(a,fn)for i=1,math.min(#a,512)do local raw=a[i];local ok,v=pcall(function()return raw:get()end);fn(ok and v or raw)end end
  each(items,function(spec)
   local active=tonumber(spec.ActiveCount)or 0
   if active<=0 then return end
   local ability=spec.Ability
   if not valid(ability)then return end
   local name='';pcall(function()name=ability:GetFullName()end)
   if not name:lower():find(needle,1,true)then return end
   matched=matched+1
   for _,fieldName in ipairs({'NonReplicatedInstances','ReplicatedInstances'})do
    local instances=spec[fieldName]
    if instances~=nil then each(instances,function(instance)
     if valid(instance)then
      local id=tostring(instance:GetAddress())
      if not seen[id]then
       seen[id]=true;cancelled=cancelled+1
       log('TARGET cancel begin '..name)
       local ok,err=pcall(cancel,instance)
       log('TARGET cancel end ok='..tostring(ok)..' err='..tostring(err))
      end
     end
    end)end
   end
  end)
  S.action='Targeted cancel '..target..': matched='..matched..' cancelled='..cancelled
  log(S.action)
 end
 local function cooldownByName(abilityName)
  local short=type(abilityName)=='string'and(abilityName:match('GA_([%w_]+)_C$')or abilityName:match('GA_([%w_]+)$'))or nil
  if not short then return false end
  local fname=require('UEHelpers').FindOrAddFName
  local lib=StaticFindObject('/Script/DungeonCrawler.Default__DCAbilitySystemBlueprintLibrary')
  local apply=StaticFindObject('/Script/DungeonCrawler.DCAbilitySystemBlueprintLibrary:ApplyGameplayEffectByIds')
  if not(valid(lib)and valid(apply))then return false end
  local _,p=player();if not p then return false end
  for _,suffix in ipairs({'_Cooldown','_StackCooldown'})do
   local effectName='Id_SkillEffect_'..short..suffix
   local ok,result=pcall(function()return apply(lib,p,{{PrimaryAssetType={Name=fname('DesignDataGameplayEffect')},PrimaryAssetName=fname(effectName)}},p)end)
   if ok and type(result)=='table'and #result>0 then
    for i=1,#result do
     local h=result[i];local unwrapped,value=pcall(function()return h:get()end);if unwrapped then h=value end
     if type(h.Handle)=='number'and h.Handle>0 then log('RELEASE cooldown '..effectName);return true end
    end
   end
  end
  return false
 end
 -- Do not register a hook on AbilitySystemComponent:RemoveActiveGameplayEffect.
 -- UE4SS passes the FActiveGameplayEffectHandle argument to the post-hook in a
 -- form that crashes DungeonCrawler.exe when it is converted back to the struct
 -- (0xC0000005 at 0x10000); buff expiry does not route through that UFunction.
 -- Cooldown handling stays on the BUFF hooks and the explicit recovery chain.
 local function cleanupEffects(abilityName)
  local short=type(abilityName)=='string'and(abilityName:match('GA_([%w_]+)_C$')or abilityName:match('GA_([%w_]+)$'))or nil
  local _,p=player();if not p then return end
  local asc=p.AbilitySystemComponent
  if not short or not asc then return end
  local libEffect=StaticFindObject('/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary')
  local getEffect=StaticFindObject('/Script/GameplayAbilities.AbilitySystemBlueprintLibrary:GetGameplayEffectFromActiveEffectHandle')
  if not(valid(libEffect)and valid(getEffect))then return end
  local okHandles,handles=pcall(function()return asc:GetActiveEffects({})end)
  if not okHandles or handles==nil then return end
  local removed=0
  for i=1,#handles do
   local raw=handles[i];local h=raw;local ok,value=pcall(function()return raw:get()end);if ok then h=value end
   local effect=getEffect(libEffect,h)
   local name='';if effect then pcall(function()name=effect:GetFullName()end)end
   if name:find(short,1,true)and not name:lower():find('cooldown',1,true)then
    if asc:RemoveActiveGameplayEffect({Handle=h.Handle},-1)then
     removed=removed+1;pcall(function()log('RECOVERY cleaned effect '..name)end)
    end
   end
  end
  if removed==0 then pcall(function()log('RECOVERY no owned effect found for '..short)end)end
 end
 local function applyBuffCooldownForName(name)
  if type(name)~='string'or name==''then return end
  local short=name:match('GA_([%w_]+)_C')or name:match('GA_([%w_]+)')
  if not short then return end
  local key=nil
  for pendingName in pairs(S.buffCooldownPending or{})do
   local pendingShort=pendingName:match('GA_([%w_]+)_C')or pendingName:match('GA_([%w_]+)')
   if pendingShort==short then key=pendingName;break end
  end
  if not key then return end
  log('BUFF removed event '..name)
  cooldownByName(key)
  S.buffCooldownPending[key]=nil
 end
 local function installBuffRemovedHook()
  if S.buffRemovedHookInstalled then return end
  S.buffRemovedHookInstalled=true
  for _,path in ipairs({
   '/Script/DungeonCrawler.GA_PlayerSkillInstantAndWaitForEndBase:OnSkillBuffTagRemoved',
   '/Script/DungeonCrawler.GA_PlayerSkillInstantAndWaitForEndBase:ServerBuffRemoved'
  })do
   local ok=pcall(RegisterHook,path,function(self)
    local name='';pcall(function()name=self:GetFullName()end)
    pcall(applyBuffCooldownForName,name)
   end)
   log('BUFF removed hook '..path..' ok='..tostring(ok))
  end
 end
 local function unlockBuffSkills()
  local _,p=player();if not p then return end
  local asc=p.AbilitySystemComponent
  local items=asc and asc.ActivatableAbilities and asc.ActivatableAbilities.Items
  if not items then return end
  local lib=StaticFindObject('/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary')
  local getEffect=StaticFindObject('/Script/GameplayAbilities.AbilitySystemBlueprintLibrary:GetGameplayEffectFromActiveEffectHandle')
  local getGranted=StaticFindObject('/Script/GameplayAbilities.AbilitySystemBlueprintLibrary:GetGameplayEffectGrantedTags')
  local getOwned=StaticFindObject('/Script/DungeonCrawler.DCAbilitySystemBlueprintLibrary:GetOwnedGameplayTags')
  local has=StaticFindObject('/Script/DungeonCrawler.DCAbilitySystemBlueprintLibrary:HasMatchingGameplayTag')
  local endAbility=StaticFindObject('/Script/GameplayAbilities.GameplayAbility:K2_EndAbility')
  local endLocally=StaticFindObject('/Script/GameplayAbilities.GameplayAbility:K2_EndAbilityLocally')
  local function each(a,fn)for i=1,math.min(#a,512)do local raw=a[i];local ok,v=pcall(function()return raw:get()end);fn(ok and v or raw)end end
  S.buffCooldownPending=S.buffCooldownPending or{}
  local unlocked=false
  each(items,function(spec)
   if(tonumber(spec.ActiveCount)or 0)<=0 then return end
   local ability=spec.Ability
   if not valid(ability)then return end
   local abilityName='';pcall(function()abilityName=ability:GetFullName()end)
   local lowerName=abilityName:lower()
   if abilityName==''or not lowerName:find('/skill/',1,true)or lowerName:find('passive',1,true)or lowerName:find('/perk/',1,true)then return end
   local okBuff,buff=pcall(function()return ability.SkillBuffTag end)
   if not okBuff or not buff then return end
   local short=abilityName:match('GA_([%w_]+)_C')or abilityName:match('GA_([%w_]+)')
   S.buffCooldownStrip=S.buffCooldownStrip or{}
   if short then S.buffCooldownStrip[short]=true end
   if abilityName~=''and not S.buffCooldownPending[abilityName]then S.buffCooldownPending[abilityName]={tag=buff,seen=false}end
   local ended=0
   for _,fieldName in ipairs({'NonReplicatedInstances','ReplicatedInstances'})do
    local instances=spec[fieldName]
    if instances~=nil then each(instances,function(instance)
     if valid(instance)then
      local skillTag,cooldownTag,runtimeDuration=nil,nil,nil
      local sc=p.SkillComponent
      local dataList=sc and sc.CurSkillDataList
      if dataList~=nil then
        local count=tonumber(#dataList)or 0
        for i=1,math.min(count,32)do
          local d=dataList[i]
          if d~=nil then
            local st,ct=d.SkillTag,d.CooldownTag
            local stName=st and st.TagName and st.TagName:ToString()or''
            local ctName=ct and ct.TagName and ct.TagName:ToString()or''
            if stName:find(short,1,true)or ctName:find(short,1,true)then
              skillTag,cooldownTag=st,ct
              local max=tonumber(d.MaxDuration)or 0
              local remain=tonumber(d.RemainDuration)or 0
              runtimeDuration=max>0 and max or remain
              log('GAS skill data '..short..' skill='..stName..' cooldown='..ctName..' max='..tostring(d.MaxDuration)..' remain='..tostring(d.RemainDuration))
              break
            end
          end
        end
      end
      if not skillTag then
        local okTag,tag=pcall(function()return instance.SkillBuffTag end)
        local nm=require('UEHelpers').FindOrAddFName
        skillTag=okTag and tag or{TagName=nm('State.ActorStatus.Buff.'..short)}
        cooldownTag={TagName=nm('State.Character.Skill.Cooldown.'..short)}
      end
      local okAct,resAct=pcall(function()return instance:ServerOnSkillActivate(skillTag,cooldownTag)end)
      log('GAS ServerOnSkillActivate '..abilityName..' tag='..tostring(skillTag and skillTag.TagName)..' cooldown='..tostring(cooldownTag and cooldownTag.TagName)..' ok='..tostring(okAct)..' res='..tostring(resAct))
      if valid(endLocally)then pcall(endLocally,instance)end
      if(tonumber(spec.ActiveCount)or 0)>0 and valid(endAbility)then pcall(endAbility,instance)end
      ended=ended+1
     end
    end)end
   end
   if ended>0 then
    log('BUFF end ability '..abilityName..' instances='..ended)
    local short=abilityName:match('GA_([%w_]+)_C')or abilityName:match('GA_([%w_]+)')
    if short then
     local ms=runtimeDuration
     if not ms or ms<=0 then
      local path=PATHS.generatedRoot..'ActorStatus/StatusEffect/Id_ActorStatusEffect_'..short..'.Id_ActorStatusEffect_'..short
      local asset=StaticFindObject(path)
      ms=asset and tonumber(asset.duration)or nil
      log('BUFF runtime duration missing '..short..' fallback asset='..tostring(ms))
     end
     if ms and ms>0 then
      if ms<100 then ms=ms*1000 end
      log('BUFF runtime duration '..short..' ms='..tostring(ms))
      Scheduler.loop(ms,function()
       S.buffCooldownStrip=S.buffCooldownStrip or{}
       S.buffCooldownStrip[short]=nil
       S.buffCooldownPending[abilityName]=nil
       log('BUFF runtime duration elapsed '..short)
       cooldownByName(abilityName)
       return true
      end)
     else
      log('BUFF runtime duration missing '..short)
     end
    end
   end
   unlocked=true
  end)
  if not unlocked then
   return
  end
  local remove={}
  if valid(lib)and valid(getEffect)and valid(getGranted)then
   local okHandles,handles=pcall(function()return asc:GetActiveEffects({})end)
   if okHandles and handles then
    for i=1,#handles do
     local raw=handles[i];local h=raw;local ok,value=pcall(function()return raw:get()end);if ok then h=value end
     local effect=getEffect(lib,h)
     if effect then
      local okTags,tags=pcall(function()return getGranted(lib,effect:GetClass())end)
      if okTags and tags then
       for _,rawTag in ipairs(tags.GameplayTags or{})do
        local tag=rawTag;local ok,value=pcall(function()return rawTag:get()end);if ok then tag=value end
        local okName,name=pcall(function()return tag.TagName:ToString()end)
        local cdShort=okName and name:match('State%.Character%.Skill%.Cooldown%.([%w_]+)')or nil
        local strip=cdShort and S.buffCooldownStrip and S.buffCooldownStrip[cdShort]
        if okName and(name=='State.Character.Act.Skill.Activate'or name=='State.Character.Act.Skill.Animating'or name:find('LocalState.Character.Act.Attack.Disabled.',1,true)==1 or strip)then
         if strip then log('BUFF strip early cooldown '..name)end
         remove[#remove+1]=h.Handle;break
        end
       end
      end
     end
    end
   end
  end
  for _,handle in ipairs(remove)do pcall(function()asc:RemoveActiveGameplayEffect({Handle=handle},-1)end)end
  if valid(getOwned)then
   local out={};pcall(function()getOwned(lib,p,out)end)
   for _,rawTag in ipairs(out.GameplayTags or{})do
    local tag=rawTag;local ok,value=pcall(function()return rawTag:get()end);if ok then tag=value end
    local okName,name=pcall(function()return tag.TagName:ToString()end)
    if okName and(name=='State.Character.Act.Skill.Activate'or name=='State.Character.Act.Skill.Animating'or name:find('LocalState.Character.Act.Attack.Disabled.',1,true)==1)then pcall(function()asc:RemoveLooseGameplayTag(tag)end)end
   end
  end
  log('BUFF unlock cast tags for active buff skill(s)')
 end
 local function recoverAttack(auto,forceWait)
  if S.recoveryLock then if not auto then S.action='Attack recovery already running; wait for the current request' end;return end
  S.recoveryLock=true
  Scheduler.loop(1500,function()S.recoveryLock=false;return true end)
  local _,p=player();assert(p,'No dungeon player')
  local lib=StaticFindObject('/Script/DungeonCrawler.Default__DCAbilitySystemBlueprintLibrary')
  local getTags=StaticFindObject('/Script/DungeonCrawler.DCAbilitySystemBlueprintLibrary:GetOwnedGameplayTags')
  assert(valid(lib)and valid(getTags),'Original gameplay-tag query unavailable')
  local function attackBlocked()
   local out={};getTags(lib,p,out)
   for _,rawTag in ipairs(out.GameplayTags or{})do
    local tag=rawTag;local ok,value=pcall(function()return rawTag:get()end);if ok then tag=value end
    if isAttackDisabledTag(tag.TagName:ToString())then return true end
   end
   return false
  end
  log('RECOVERY blocked-check')
  local blocked=attackBlocked()
  log('RECOVERY blocked='..tostring(blocked))
  -- Manual recovery always scans. Background recovery scans when the original
  -- attack-disabled tag is present, or when the user enabled auto recovery.
  if auto and not blocked and not forceWait then
   S.recoveryLock=false
   return
  end
  local asc=p.AbilitySystemComponent
  if not asc or not asc.bGASInitilized then
   S.recoveryLock=false
   if not auto then S.action='Ability system is not ready' end
   return
  end
  local items=asc.ActivatableAbilities and asc.ActivatableAbilities.Items
  if not items then
   S.recoveryLock=false
   if not auto then S.action='Ability system is not ready' end
   return
  end
  local cancel=StaticFindObject('/Script/GameplayAbilities.GameplayAbility:K2_CancelAbility')
  assert(valid(cancel),'Original ability-cancel entrypoint unavailable')
  local endAbility=StaticFindObject('/Script/GameplayAbilities.GameplayAbility:K2_EndAbility')
  local endLocally=StaticFindObject('/Script/GameplayAbilities.GameplayAbility:K2_EndAbilityLocally')
  local consumeBuff=StaticFindObject('/Script/DungeonCrawler.GA_PlayerSkillInstantAndWaitForEndBase:ConsumeBuff')
  local apply=StaticFindObject('/Script/DungeonCrawler.DCAbilitySystemBlueprintLibrary:ApplyGameplayEffectByIds')
  assert(valid(apply),'Original cooldown effect application unavailable')
  local has=StaticFindObject('/Script/DungeonCrawler.DCAbilitySystemBlueprintLibrary:HasMatchingGameplayTag')
  assert(valid(has),'Original cooldown tag query unavailable')
  local function effectHandleApplied(result)
   if type(result)~='table'or #result==0 then return false end
   for i=1,#result do
    local h=result[i];local unwrapped,value=pcall(function()return h:get()end);if unwrapped then h=value end
    if type(h.Handle)=='number'and h.Handle>0 then return true end
   end
   return false
  end
  local function applyCooldown(instance,abilityName)
   local got,data=pcall(function()return instance:GetCurrentDesignDataSkill()end)
   local effect=data~=nil and AbilityRecovery.cooldownAsset(data)or nil
   if effect and data.SkillCooldownTag then
    local okTag,hasTag=pcall(function()return has(lib,p,data.SkillCooldownTag)end)
    if okTag and hasTag then return true end
    local ok,result=pcall(function()return apply(lib,p,{effect},p)end)
    if ok and effectHandleApplied(result)then
     local okAfter,hasAfter=pcall(function()return has(lib,p,data.SkillCooldownTag)end)
     if okAfter and hasAfter then
      pcall(function()log('Applied original cooldown effect '..effect.PrimaryAssetName:ToString())end)
      return true
     end
    end
   end
   -- Generic fallback for instances whose design data is unavailable. The
   -- original cooldown assets follow the ability name: <Skill>_Cooldown, or
   -- <Skill>_StackCooldown for skills that use stacked cooldowns.
   local short=type(abilityName)=='string'and(abilityName:match('GA_([%w_]+)_C$')or abilityName:match('GA_([%w_]+)$'))or nil
   if not short then pcall(function()log('RECOVERY cooldown unavailable for '..tostring(abilityName))end);return false end
   local fname=require('UEHelpers').FindOrAddFName
   for _,suffix in ipairs({'_Cooldown','_StackCooldown'})do
    local effectName='Id_SkillEffect_'..short..suffix
    local ok,result=pcall(function()return apply(lib,p,{{PrimaryAssetType={Name=fname('DesignDataGameplayEffect')},PrimaryAssetName=fname(effectName)}},p)end)
    if ok and effectHandleApplied(result)then
     pcall(function()log('Applied fallback original cooldown effect '..effectName)end)
     return true
    end
   end
   pcall(function()log('RECOVERY cooldown unavailable for '..tostring(abilityName))end)
   return false
  end
  local function activeCount(spec)
   local ok,value=pcall(function()return tonumber(spec.ActiveCount)or 0 end)
   return ok and value or 0
  end
  S.abilityRecoveryClock=(S.abilityRecoveryClock or 0)+0.25
  S.abilityRecoverySeen=S.abilityRecoverySeen or {}
  log('RECOVERY scan begin')
  local result=AbilityRecovery.recover(items,blocked,{
   valid=valid,
   name=function(o)local ok,n=pcall(function()return o:GetFullName()end);return ok and n or''end,
   identity=function(o)local ok,a=pcall(function()return o:GetAddress()end);return ok and tostring(a)or tostring(o)end,
   cooldown=applyCooldown,
   cleanup=cleanupEffects,
   requireCooldown=auto,
   onlyWaitForEnd=forceWait==true,
   stale=function(instance,abilityName)
    -- Explicit recovery request. Only the background sweep waits to
    -- distinguish a genuinely stale ability from a short normal transition.
    if not auto then return true end
    local id=tostring(instance:GetAddress())
    local row=S.abilityRecoverySeen[id]
    if not row then row={first=S.abilityRecoveryClock};S.abilityRecoverySeen[id]=row end
    row.last=S.abilityRecoveryClock
    local ok,m=pcall(function()return instance:GetCurrentMontage()end)
    local montage=ok and m or nil
    if valid(montage) then row.first=S.abilityRecoveryClock;return false end
    return S.abilityRecoveryClock-row.first>=2.0
   end,
   finish=function(instance,spec,waitForEnd)
    -- Original cleanup chain: the WaitForEnd family consumes its buff first,
    -- then the ability ends through its own end entry. K2_EndAbility may be
    -- authority-gated; K2_EndAbilityLocally is the local fallback.
    if waitForEnd and valid(consumeBuff)then pcall(function()return consumeBuff(instance)end)end
    if activeCount(spec)==0 then return true end
    if valid(endAbility)then
     pcall(function()return endAbility(instance)end)
     if activeCount(spec)==0 then return true end
    end
    if valid(endLocally)then
     pcall(function()return endLocally(instance)end)
     if activeCount(spec)==0 then return true end
    end
    return false
   end,
   cancel=function(instance)
    local okName,name=pcall(function()return instance:GetFullName()end)
    log('RECOVERY cancel begin '..tostring(okName and name or '?'))
    local ok,err=pcall(cancel,instance)
    log('RECOVERY cancel end ok='..tostring(ok)..' err='..tostring(err))
    if not ok then error(err,0) end
   end,
  })
  -- Fallback: remove leftover loose attack-disabled tags after the ability was
  -- ended/cancelled. This no longer replaces ability recovery.
  local removed=0
  if p.AbilitySystemComponent then
   local out={};getTags(lib,p,out)
   for _,rawTag in ipairs(out.GameplayTags or{})do
    local tag=rawTag;local ok,value=pcall(function()return rawTag:get()end);if ok then tag=value end
    local tagName=''
    pcall(function()tagName=tag.TagName:ToString()end)
    if isAttackDisabledTag(tagName)then
     local okRemove=pcall(function()p.AbilitySystemComponent:RemoveLooseGameplayTag(tag)end)
     if okRemove then removed=removed+1 end
    end
   end
  end
  local stillBlocked=attackBlocked()
  if auto then
   if result.status=='recovered' then log('Automatic released ability recovery'..(forceWait and' (wait-for-attack)'or'')..': cooldown_applied='..result.cooldownApplied..' ended='..(result.ended or 0)..' cancelled='..result.cancelled..' cleared='..removed) end
  elseif result.status=='recovered'and not stillBlocked then
   S.action='Recovered attack input; cooldown applied '..result.cooldownApplied..'; ended '..(result.ended or 0)..'; cancelled '..result.cancelled..' stuck original ability instance(s); cleared '..removed..' tag(s); abilities retained'
  elseif result.status=='recovered'then
   S.action='Ended '..((result.ended or 0)+(result.cancelled or 0))..' active ability instance(s); cleared '..removed..' tag(s); attack remains blocked by another original state'
  elseif result.status=='not_blocked'then
   S.action='No stale active ability found; attack is not blocked by original gameplay tags; cleared '..removed..' tag(s)'
  else
   S.action='No released active ability could be finished; cooldown_applied='..result.cooldownApplied..' cooldown_failed='..result.cooldownFailed..' failed='..result.failed..' deferred='..result.deferred..' '..tostring(result.lastError or'')
  end
  log(S.action)
  if result.endedName then log('RECOVERY ended ability '..tostring(result.endedName)) end
  if result.cooldownFailed>0 then log('RECOVERY cooldown failed ability '..tostring(result.cooldownFailedName or '?')) end
 end
 
 installBuffRemovedHook()
 return {autoHeal=autoHeal,recoverAttack=recoverAttack,attackBlocked=attackBlockedNow,cancelSkill=cancelSkill,unlockBuffSkills=unlockBuffSkills,installBuffRemovedHook=installBuffRemovedHook}
end
