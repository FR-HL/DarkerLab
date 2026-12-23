-- Private 10393 candidate for the observed original wheel -> cast-trigger gap.
-- Install explicitly and tick on the existing game thread. No input, timeout,
-- mesh/stat construction or charge refill.
-- Adapted from the Miaoqu V8.5 source exchange package
-- (engine-allboss/Scripts/NativeDruidShapeLifecycle.lua, 2026-11-12).
local Runtime=assert(_G.__DARKERLAB_RUNTIME,'runtime.lua is not initialized')
local M={}
local BASE=assert(Runtime.adapt and Runtime.adapt.paths and Runtime.adapt.paths.generatedRoot,'adapt/profile.lua paths.generatedRoot missing')
local function classKeyFor(name)
 local adapt=Runtime.adapt
 if not adapt or not adapt.classNames or not adapt.classKeys then return nil end
 for i,entry in ipairs(adapt.classNames) do if entry==name then return adapt.classKeys[i] end end
end
local DRUID_KEY=assert(classKeyFor('Druid'),'adapt/profile.lua Druid class key missing')
local allowed={DefaultCharacter=true,Panther=true,Bear=true,Rat=true,Chicken=true}
local function read(fn)local ok,v=pcall(fn);if ok then return v end end
local function valid(o)return read(function()return o and o:IsValid()end)==true end
local function same(a,b)return valid(a)and valid(b)and a:GetAddress()==b:GetAddress()end
local function str(v)return read(function()return v:ToString()end)or tostring(v)end
local function tag(v)return read(function()return str(v.TagName)end)end
local function unwrap(v)return read(function()return v:get()end)or v end
local function each(a,limit,fn,name)
 local count=a and #a
 assert(count and count<=limit,'Native Druid array bound differs: '..tostring(name or'unnamed')..' count='..tostring(count)..' max='..limit)
 for i=1,count do fn(unwrap(a[i]),i)end
end
local function shapePath(n)local id='Id_ShapeShift_'..n;return BASE..'ShapeShift/ShapeShift/'..id..'.'..id end
local function rootPath(n)local id='Id_ShapeShiftAbility_'..(n=='DefaultCharacter'and'UnShapeShift'or n);return BASE..'ShapeShift/ShapeShiftAbility/'..id..'.'..id end
local function copyHandle(h)h=unwrap(h);return{Handle=h.Handle,_owner=read(function()return h.WeakOwningASC:Get()end)or h._owner}end
function M.install(options)
 assert(type(options)=='table'and options.enabled==true and type(options.getContext)=='function','Explicit owned Druid context required')
 local b={hooks={},started=0,triggered=0,applied=0,finished=0,skippedNative=0,errors=0,stopped=false}
 local tickets,queue,record={},{},nil
 local function context()
  local c=options.getContext();assert(c and valid(c.pawn)and valid(c.world),'Current Druid owner missing')
  assert(c.pawn.CharacterKey.CharacterClass==9 and not c.pawn.bIsDead,'Current living Druid required')
  assert(same(c.pawn:GetWorld(),c.world)and c.pawn:IsLocallyControlled()and c.pawn:GetLocalRole()==3 and not valid(c.world.NetDriver),'Current standalone authority Druid required')
  local g=StaticFindObject('/Script/Engine.Default__GameplayStatics')
  assert(valid(g)and same(g:GetPlayerPawn(c.world,0),c.pawn),'Current local Druid differs')
  for _,field in ipairs({'AbilitySystemComponent','ShapeShiftComponent','ClassShapeShiftComponent','SkillComponent'})do assert(valid(c.pawn[field]),'Native Druid component missing: '..field)end
  assert(same(c.pawn.ShapeShiftComponent:GetOwner(),c.pawn)and same(c.pawn.ClassShapeShiftComponent:GetOwner(),c.pawn),'Native Druid component owner differs')
  return c
 end
 local function current(r,c)return r and r.world_id==c.world_id and same(r.pawn,c.pawn)and same(r.world,c.world)end
 local function identity(c)return{pawn=c.pawn,world=c.world,world_id=c.world_id}end
 local function instances(c,fn)
  each(c.pawn.AbilitySystemComponent.ActivatableAbilities.Items,1024,function(spec)
   for _,field in ipairs({'NonReplicatedInstances','ReplicatedInstances'})do each(spec[field],32,function(a)
    if valid(a)and same(a:GetAvatarActorFromActorInfo(),c.pawn)and same(a:GetWorld(),c.world)then fn(a,spec)end
   end)end
  end)
 end
 local function ownedCast(c,a)
  if not valid(a)or not a.bIsActive or a.bIsAbilityEnding or not a:IsA('/Script/DungeonCrawler.GA_PlayerShapeShiftCastBase')then return false end
  local found=false;instances(c,function(v)if same(v,a)then found=true end end);return found
 end
 local function selected(a)
  local asset=read(function()return a.CurrentShapeShiftDataAsset:Get()end)
  local n=valid(asset)and tag(asset.ShapeShiftTag):match('^Ability%.ShapeShift%.([%w]+)$')
  assert(n and allowed[n],'Original default Druid shape required');return asset,n
 end
 local function memorySlot(c)
  local slot;each(c.pawn.SkillComponent.AccountSkillDatas,2,function(d,i)
   if tag(d.SkillTag)=='Ability.Player.Skill.ShapeShiftMemory1'then assert(not slot,'Ambiguous original Druid memory');slot=i end
  end);assert(slot,'Original ShapeShiftMemory1 must remain equipped');return slot
 end
 local function memoryContains(c,asset,n)
  local found=false;each(c.pawn.ClassShapeShiftComponent.ShapeShiftDatas,10,function(d)
   if str(d.ShapeShiftId.PrimaryAssetName)=='Id_ShapeShift_'..n and tag(d.ShapeShiftTag)==tag(asset.ShapeShiftTag)then found=true end
  end);assert(found,'Cast shape is no longer in current original memory')
 end
 local function collision(c,asset)
  local accepted=false;each(FindAllOf('GameShapeShiftSlotWidget')or{},128,function(w)
   if valid(w)and same(w:GetOwningPlayerPawn(),c.pawn)and same(w:GetWorld(),c.world)and same(w.ShapeShiftDataAsset,asset)and w:IsShapeShiftCastable()==true then accepted=true end
  end);assert(accepted,'Original shape collision test did not accept this form')
 end
 local function nativeHandle(c,h)
  local result;each(c.pawn.AbilitySystemComponent:GetActiveEffects({}),4096,function(v)if v.Handle==h.Handle then result=v end end)
  return result or{Handle=-1}
 end
 local function active(c)
  local out={};each(c.pawn.AbilitySystemComponent:GetActiveEffects({EffectSource=c.pawn}),4096,function(h)out[h.Handle]=copyHandle(h)end);return out
 end
 local function nativeDefinition(path,lib,system)
  local data=LoadAsset(path);assert(valid(data),'Original Druid ability asset missing: '..path)
  lib:GetDCGameplayAbilityData(system:Conv_ObjectToSoftObjectReference(data),{})
  local count,native=0;data.CachedDataMap:ForEach(function(_,p)count=count+1;native=p:get()end)
  assert(count==1 and native and valid(native.GameplayAbilityClass),'Original Druid ability cache differs');return native
 end
 local function definition(n)
  local asset=LoadAsset(shapePath(n));assert(valid(asset)and asset:IsA('/Script/DungeonCrawler.DCShapeShiftDataAsset')and tag(asset.ShapeShiftTag)=='Ability.ShapeShift.'..n,'Original Druid shape asset differs')
  local druid=false;each(asset.Classes,8,function(id)if str(id.PrimaryAssetName)==DRUID_KEY then druid=true end end);assert(druid,'Shape does not belong to original Druid')
  local system=StaticFindObject('/Script/Engine.Default__KismetSystemLibrary')
  assert(str(system:Conv_SoftObjectReferenceToString(asset.ShapeShiftingAbility))==rootPath(n),'Original transforming ability differs')
  return asset,system
 end
 local function preflight(c,asset,n)
  local loaded,system=definition(n);assert(same(asset,loaded),'Cast selected a different native form asset')
  memorySlot(c);memoryContains(c,asset,n);collision(c,asset)
  local component=c.pawn.ShapeShiftComponent
  if not record then assert(not valid(component.Data)and not valid(component.AppliedData)and #component.AbilitySpecHandles==0 and #component.GameplayEffectHandles==0,'Existing or partial native form is not owned by this bridge')
  else assert(current(record,c)and same(component.Data,record.asset)and same(component.AppliedData,record.asset),'Tracked native form no longer matches')end
  assert(#c.pawn.SkillComponent.CurSkillDataList==2,'Native two-slot skill storage differs')
  local lib=StaticFindObject('/Script/DungeonCrawler.Default__DCAbilitySystemBlueprintLibrary');assert(valid(lib)and valid(system),'Native ability libraries unavailable')
  local result={asset=asset,n=n,lib=lib,root=nativeDefinition(rootPath(n),lib,system),extras={},skills={}}
  assert(#asset.Abilities==(n=='DefaultCharacter'and 0 or 4)and #asset.Skills==(n=='DefaultCharacter'and 0 or 2),'Original default form layout differs')
  each(asset.Abilities,8,function(ref)
   local path=str(system:Conv_SoftObjectReferenceToString(ref));assert(path:find(BASE..'ShapeShift/ShapeShiftAbility/Id_ShapeShiftAbility_'..n,1,true)==1,'Foreign form ability reference')
   result.extras[#result.extras+1]=nativeDefinition(path,lib,system)
  end)
  each(asset.Skills,2,function(ref)local path=str(system:Conv_SoftObjectReferenceToString(ref));assert(path:find(BASE..'Skill/Skill/Id_Skill_',1,true)==1,'Foreign form skill reference');local d=LoadAsset(path);assert(valid(d),'Original form skill missing');result.skills[#result.skills+1]=d end)
  return result
 end
 local function refresh(c,skills)
  local component=c.pawn.SkillComponent;local wanted={}
  if skills then
   local slot=memorySlot(c);wanted[slot]=component.AccountSkillDatas[slot]
   for _,asset in ipairs(skills)do if tag(asset.SkillTag)~='Ability.Player.Skill.ShapeShiftMemory1'then
    local other=3-slot;local t=tag(asset.SkillTag);wanted[other]={SkillTag=asset.SkillTag,CooldownTag=asset.SkillCooldownTag,EffectHandle={Handle=-1},RemainDuration=0,MaxDuration=0,StartTime=0}
    -- This is the native history cache, not the current two HUD slots. Native
    -- OnRep_Data retains Rush/InsectPredation/etc. after returning to human.
    each(component.ShapeShiftSkillDatas,32,function(d)if tag(d.SkillTag)==t then wanted[other]=d end end,'SkillComponent.ShapeShiftSkillDatas')
    each(component.SkillActors,8,function(a)if valid(a)and tag(a.SkillData.SkillTag)==t and a.SkillData.SlotIndex~=other-1 then local old=a:GetSkillData();a.SkillData.SlotIndex=other-1;a:OnRep_SkillData(old)end end,'SkillComponent.SkillActors')
   end end
  else each(component.AccountSkillDatas,2,function(d,i)wanted[i]=d end)end
  assert(wanted[1]and wanted[2],'Original Druid skill pair missing')
  local saved={};for i=1,2 do local d=wanted[i];saved[i]={s=d.SkillTag.TagName,c=d.CooldownTag.TagName,h=d.EffectHandle.Handle,r=d.RemainDuration,m=d.MaxDuration,t=d.StartTime}end
  for i=1,2 do local d,v=component.CurSkillDataList[i],saved[i];d.SkillTag={TagName=v.s};d.CooldownTag={TagName=v.c};d.EffectHandle={Handle=v.h};d.RemainDuration=v.r;d.MaxDuration=v.m;d.StartTime=v.t end
  component:OnRep_SkillDataList({})
 end
 local function removeOwn(c,r)
  local asc=c.pawn.AbilitySystemComponent;local component=c.pawn.ShapeShiftComponent
  for _,h in pairs(r.effects)do local native=nativeHandle(c,h);if native.Handle>=0 then asc:RemoveActiveGameplayEffect(native,-1)end end
  if valid(r.running)and r.running.bIsActive and same(r.running:GetAvatarActorFromActorInfo(),c.pawn)then r.running:K2_EndAbility()end
  for _,h in ipairs(r.grants)do asc:ClearAbility(h)end
  local a,e={},{};each(component.AbilitySpecHandles,128,function(h)if not r.grantSet[h.Handle]then a[#a+1]={Handle=h.Handle}end end)
  each(component.GameplayEffectHandles,128,function(h)if not r.effects[h.Handle]then e[#e+1]=copyHandle(h)end end)
  component.AbilitySpecHandles:Empty();component.GameplayEffectHandles:Empty()
  for i,h in ipairs(a)do component.AbilitySpecHandles[i]=h end;for i,h in ipairs(e)do component.GameplayEffectHandles[i]=nativeHandle(c,h)end
  if same(component.Data,r.asset)then local old=component.Data;component.Data=nil;component:OnRep_Data(old);refresh(c,nil)end
 end
 local function rootSpecs(c,native)
  local specs={};each(c.pawn.AbilitySystemComponent.ActivatableAbilities.Items,1024,function(s)
   if valid(s.Ability)and same(s.Ability:GetClass(),native.GameplayAbilityClass)and same(s.SourceObject:Get(),c.pawn)then specs[#specs+1]=s end
  end);assert(#specs<=1,'Ambiguous original transforming ability');return specs
 end
 local function countSnapshot(c)
  local out={};each(c.pawn.SkillComponent.SkillActors,8,function(a)if valid(a)and tag(a.SkillData.SkillTag)=='Ability.Player.Skill.ShapeShiftMemory1'then out[#out+1]={count=a.SkillData.Count,charge=a.SkillData.ChargeAmount,actor=a:GetAddress()}end end,'SkillComponent.SkillActors')
  out.cooldown=c.pawn.AbilitySystemComponent:GetGameplayTagCount({TagName=FName('State.Character.Skill.Cooldown.ShapeShiftMemory1')})
  return out
 end
 local function complete(c,t)
  local cast=t.cast;assert(ownedCast(c,cast),'Original triggered cast is no longer active')
  local asset,n=selected(cast);assert(same(asset,t.asset),'Original triggered selection changed')
  local component=c.pawn.ShapeShiftComponent
  if not record and same(component.Data,asset)and same(component.AppliedData,asset)then b.skippedNative=b.skippedNative+1;b.lastStage='native_already_applied';return end
  local d=preflight(c,asset,n)
  b.countBefore=countSnapshot(c)
  -- Match the previously tested completion order: retire this exact cast before
  -- native OnRep_Data can replace its animation instance. Charge state is never
  -- set here; Count/stack-cooldown parity remains a separate native QA criterion.
  cast:K2_EndAbility();assert(not cast.bIsActive,'Original shape cast did not retire')
  if record then local old=record;record=nil;removeOwn(c,old)end
  if n=='DefaultCharacter'then refresh(c,nil);b.finished=b.finished+1;b.lastStage='restored_original_human';b.countAfter=countSnapshot(c);return end
  local r=identity(c);r.asset=asset;r.grants={};r.grantSet={};r.effects={};r.before=active(c);record=r
  local function grant(native)
   local prior={};each(c.pawn.AbilitySystemComponent.ActivatableAbilities.Items,1024,function(s)prior[s.Handle.Handle]=s end)
   local h=unwrap(d.lib:GiveAbility(c.pawn,c.pawn,native,false,true,{},asset));assert(h.Handle>=0,'Original Druid ability grant rejected')
   if prior[h.Handle]then local s=prior[h.Handle];assert(valid(s.Ability)and same(s.Ability:GetClass(),native.GameplayAbilityClass)and same(s.SourceObject:Get(),c.pawn),'Native grant returned a foreign existing ability');return end
   r.grants[#r.grants+1]={Handle=h.Handle};r.grantSet[h.Handle]=true
  end
  if #rootSpecs(c,d.root)==0 then grant(d.root)end
  local old=component.Data;component.Data=asset;component:OnRep_Data(old);refresh(c,d.skills)
  for _,native in ipairs(d.extras)do grant(native)end
  local again=context();assert(current(r,again),'Druid owner changed during native completion')
  local event={TagName=asset.ShapeShiftTag.TagName}
  StaticFindObject('/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary'):SendGameplayEventToActor(c.pawn,event,{EventTag=event,Instigator=c.pawn,Target=c.pawn,OptionalObject=asset})
  local roots=rootSpecs(c,d.root);assert(#roots==1,'Original transforming ability unavailable after native event')
  local running;for _,field in ipairs({'NonReplicatedInstances','ReplicatedInstances'})do each(roots[1][field],32,function(a)
   if valid(a)and a.bIsActive and same(a:GetAvatarActorFromActorInfo(),c.pawn)and same(a:GetWorld(),c.world)then assert(not running or same(running,a),'Ambiguous native form instance');running=a end
  end)end
  assert(running,'Original form event did not activate its own ability');r.running=running
  local stateTag=read(function()return running.ShapeShiftStateTag end)
  local nativeApplied=tag(stateTag)=='State.ActorStatus.Buff.ShapeShift.Animal.'..n and c.pawn.AbilitySystemComponent:GetGameplayTagCount(stateTag)>0
  local hs={};if not nativeApplied then hs=running:ApplyEffectContainer({TagName=FName('Event.ShapeShift.Activate')},{Instigator=c.pawn,Target=c.pawn},-1,1,true)end
  for id,h in pairs(active(c))do if not r.before[id]then r.effects[id]=h end end
  each(hs,128,function(h)if h.Handle>=0 then r.effects[h.Handle]=copyHandle(h)end end)
  for _,h in ipairs(r.grants)do component.AbilitySpecHandles[#component.AbilitySpecHandles+1]=h end
  for _,h in pairs(r.effects)do component.GameplayEffectHandles[#component.GameplayEffectHandles+1]=nativeHandle(c,h)end
  assert(same(component.Data,asset)and same(component.AppliedData,asset),'Original model notification did not apply selected data')
  b.applied=b.applied+1;b.lastShape=n;b.lastStage='applied_original_form';b.countAfter=countSnapshot(c)
 end
 local function observe(label,parameter)
  if b.stopped then return end
  local ok,c=pcall(context);if not ok then return end
  local a=unwrap(parameter);if not valid(a)then return end;local key=a:GetAddress()
  if label=='OnCancelled'or label=='OnInterrupted'or label=='OnCompleted'then tickets[key]=nil;queue[key]=nil;return end
  if not ownedCast(c,a)then return end
  if label=='OnStartSync'then
   if current(tickets[key],c)then return end
   local asset=selected(a);local t=identity(c);t.cast=a;t.asset=asset;t.serial=b.started+1;tickets[key]=t;b.started=b.started+1
  else
   local t=tickets[key];if not current(t,c)or t.queued then return end
   local asset=selected(a);if not same(asset,t.asset)then return end
   t.queued=true;queue[key]=t;b.triggered=b.triggered+1;b.lastStage='queued_original_cast_trigger'
  end
 end
 for _,label in ipairs({'OnStartSync','OnCastTriggerSync','OnCancelled','OnInterrupted','OnCompleted'})do
  local path='/Script/DungeonCrawler.GA_PlayerShapeShiftCastBase:'..label
  local pre,post=RegisterHook(path,function()end,function(p)
   local ok,err=pcall(observe,label,p);if not ok then b.lastObservation=tostring(err):gsub('[%z\r\n]',' '):sub(1,350)end
   pcall(b.tick,b)
  end);b.hooks[#b.hooks+1]={path,pre,post}
 end
 function b:tick()
  if self.stopped or self.ticking then return false end;self.ticking=true
  local ok,c=pcall(context);if not ok then self.lastContextError=tostring(c);tickets={};queue={};record=nil;self.ticking=false;return false end
  if record and not current(record,c)then record=nil end
  local good=true
  for key,t in pairs(queue)do
   queue[key]=nil;tickets[key]=nil
   if current(t,c)then
    local previous=record;local worked,err=pcall(complete,c,t)
    if not worked then
     good=false;self.errors=self.errors+1;self.lastStage='native_completion_failed';self.lastError=tostring(err):gsub('[%z\r\n]',' '):sub(1,500)
     if record~=previous and current(record,c)then
      local old=record;record=nil;local rolled,why=pcall(function()for id,h in pairs(active(c))do if not old.before[id]then old.effects[id]=h end end;removeOwn(c,old)end)
      if not rolled then self.lastError=self.lastError..'; receipt rollback failed: '..tostring(why)end
     end
    end
   end
  end
  self.ticking=false;return good
 end
 return b
end
M.new=M.install
return M
