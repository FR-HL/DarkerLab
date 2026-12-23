-- Domain module. Generated from the old single-purpose Lua modules.
local Runtime=assert(_G.__DARKERLAB_RUNTIME,"runtime.lua is not initialized")
local ROOT=Runtime.root
local MOD=Runtime.mod.."scripts/"
local loadDomain=Runtime.load
local Core=loadDomain('core')
local function make_Grounding()
-- Placement/update prerequisites only. Original movement performs actual landing.
-- Never set MovementMode, HP, death flags, interaction tags or collision profiles.
local G={}
local valid=Runtime.valid
function G.enableUpdates(monster)
 assert(valid(monster)and valid(monster.Mesh)and valid(monster.CharacterMovement),'Original components unavailable')
 local optimize=monster.OptimizeComponent
 if valid(optimize)then
  optimize:SetNeverOptimize(true);optimize:SetFreezeIdle(false);optimize:SetForceRefreshBones(true)
  optimize:Activate(false);optimize:SetComponentTickEnabled(true)
 end
 monster.Mesh.bNoSkeletonUpdate=false;monster.Mesh:SetComponentTickEnabled(true)
 monster.CharacterMovement:Activate(false);monster.CharacterMovement:SetComponentTickEnabled(true)
end
function G.prepare(monster)
 assert(valid(monster),'Grounding requires an original monster')
 local living=false
 for i=1,#monster.AbilitySystemComponent.SpawnedAttributes do
  local a=monster.AbilitySystemComponent.SpawnedAttributes[i]
  if valid(a)and a:GetClass():GetFName():ToString()=='DCAttributeSet' then living=a.Health.CurrentValue>0;break end
 end
 assert(living,'Do not reposition a dead or uninitialized monster')
 local movement,mesh=monster.CharacterMovement,monster.Mesh
 assert(valid(movement)and valid(mesh),'Original movement/mesh unavailable')
 local origin=monster:K2_GetActorLocation()
 local radius=monster.CapsuleComponent:GetScaledCapsuleRadius()
 local destination=nil
 local offsets={{0,0},{100,0},{-100,0},{0,100},{0,-100},{150,150},{-150,150},{150,-150},{-150,-150}}
 for _,offset in ipairs(offsets)do
  local point={X=origin.X+offset[1],Y=origin.Y+offset[2],Z=origin.Z+15}
  local floor={}
  movement:K2_ComputeFloorDist(point,220,220,radius,floor)
  local hit=floor.HitResult
  if floor.bWalkableFloor and floor.bBlockingHit and hit and hit.bBlockingHit
   and (not hit.bStartPenetrating or (tonumber(hit.PenetrationDepth)or math.huge)<=0.1)then
   destination=point;break
  end
 end
 assert(destination,'No nonpenetrating walkable spawn candidate; keep original actor unchanged')
 local changed=destination.X~=origin.X or destination.Y~=origin.Y
 if changed then assert(monster:K2_SetActorLocation(destination,false,{},true),'Original actor placement failed')end
 G.enableUpdates(monster)
 return {moved=changed,from=origin,to=destination,mode=movement.MovementMode,falling=movement:IsFalling()}
end
return G

end
local Grounding=make_Grounding()
local function make_AiStart()
-- Supply the missing original controller-start callback, once per living actor.
local A={}
local Types=Core.types
local OUT=ROOT..'/src/build/output/native/'
local BuildProfile=dofile(MOD..'build_profile.lua')
local valid=Runtime.valid
function A.prepare(m)
 assert(_G.__AI_PAUSED==true,'Custom AI must remain disabled')
 assert(Types.isA(m,'DCMonsterBase'),'Original monster inheritance required')
 assert(m.AbilitySystemComponent.bGASInitilized,'Original GAS initialization required')
 local c=m.Controller
 assert(Types.isA(c,'DCMonsterAIController'),'Original monster controller inheritance required')
 assert(valid(c)and valid(c.BrainComponent)and c.BrainComponent:IsRunning(),'Original BT must already run')
 assert(valid(c.Pawn)and c.Pawn:GetAddress()==m:GetAddress(),'Original controller possession required')
 local perception=c.PerceptionComponent
 if not valid(perception)then return nil,'original_perception_pending'end
 local fn,e=package.loadlib(OUT..BuildProfile.core,'native_training_ai_start_direct')
 assert(fn,e)
 local result=fn(c:GetAddress(),perception:GetAddress())
 if result==1 then return 'original_ai_started'
 elseif result==2 then return 'original_ai_already_started'
 elseif result==3 then return 'original_ai_partial_not_replayed'
 elseif result==4 then return nil,'original_perception_pending'end
 error('Original MsgMonsterAIStart callback or layout rejected')
end
return A

end
local AiStart=make_AiStart()
local function make_Bootstrap()
-- Restore the same shipped setup/AI callbacks for every DCMonsterBase subclass.
local B={}
local T=Core.types
local Positions=Core.positions
local OUT=ROOT..'/src/build/output/native/'
local BuildProfile=dofile(MOD..'build_profile.lua')
local state=_G.__DARKERLAB_COMMON_BOOTSTRAP or{};_G.__DARKERLAB_COMMON_BOOTSTRAP=state
function B.ready(m)
 if not T.isA(m,'DCMonsterBase')then return false,'not_original_monster'end
 local data
 local ok,why=pcall(function()
  assert(m:HasAuthority(),'no_authority')
  data=m.DesignDataAssetMonster
  if not T.valid(data)then
   local okGet,value=pcall(function()return m:GetMonsterDataAsset()end)
   if okGet and T.valid(value)then data=value end
  end
  if not T.valid(data)then data=m.MonsterDataAsset end
  if not T.valid(data)then
   local rec=Core.catalog and Core.catalog.actorRecord(m)
   local path=rec and rec.path
   if path then
    local asset=LoadAsset(path..'.'..path:match('([^/]+)$'))
    if T.valid(asset)then data=asset;m.DesignDataAssetMonster=asset end
   end
  end
  assert(T.valid(data),'monster_design_data_not_ready')
  local abilities=data.Abilities
  local effects=data.Effects
  if abilities~=nil then assert(#abilities>0,'design_abilities_not_ready')end
  if effects~=nil then assert(#effects>0,'design_effects_not_ready')end
 end)
 return ok,ok and'original_data_ready'or tostring(why),data
end
function B.initialize(m)
 assert(T.isA(m,'DCMonsterBase'),'Original DCMonsterBase required')
 Positions.captureMonster(m)
 local id=T.identity(m);local s=state[id]or{};state[id]=s
 if m.AbilitySystemComponent.bGASInitilized then s.gas=true;return #m.AbilitySystemComponent.AbilityHandleDataArray.Items end
 local ready,why,designData=B.ready(m);assert(ready,why)
 assert(not s.initializing,'Reentrant original GAS setup')
 s.initializing=true
 local ok,e=pcall(function()
  local asc=m.AbilitySystemComponent
  if not T.valid(asc) then
    local ok,value=pcall(function()return m:GetAbilitySystemComponent()end)
    if ok and T.valid(value) then asc=value end
  end
  assert(T.valid(asc),'Original AbilitySystemComponent unavailable')
  local okAuth,auth=pcall(function()return m:HasAuthority()end)
  assert(okAuth and auth==true,'Original monster authority rejected: '..tostring(auth))
  local okObj,objectAddress=pcall(function()return m:GetAddress()end)
  local okAsc,ascAddress=pcall(function()return asc:GetAddress()end)
  assert(okObj and objectAddress,'Monster address unavailable: '..tostring(objectAddress))
  assert(okAsc and ascAddress,'ASC address unavailable: '..tostring(ascAddress))
  objectAddress=tonumber(objectAddress);ascAddress=tonumber(ascAddress)
  assert(objectAddress and ascAddress,'Address values are not numeric')
  local initialize=assert(package.loadlib(OUT..BuildProfile.core,'native_training_initialize_direct'))
  local graph=0
  if m:GetClass():GetFName():ToString()=='BP_SkeletonWarlord_Crystal_C' then
   local fn=m.ExecuteUbergraph_BP_SkeletonWarlord_Crystal
   assert(T.valid(fn),'Original crystal initialization graph unavailable')
   graph=fn:GetAddress()
  end
  assert(initialize(objectAddress,ascAddress,0,graph)==1,'Original GAS callback was rejected')
  -- The shipped callback may replace the component; re-read before asserting.
  asc=m.AbilitySystemComponent
  if not T.valid(asc) then
    local ok,value=pcall(function()return m:GetAbilitySystemComponent()end)
    if ok and T.valid(value) then asc=value end
  end
  assert(T.valid(asc),'Original AbilitySystemComponent vanished after callback')
  assert(asc.bGASInitilized,'Original GAS callback did not complete')
 end)
 s.initializing=false;assert(ok,e);s.gas=true
 return #m.AbilitySystemComponent.AbilityHandleDataArray.Items
end
function B.start(m)
 assert(T.isA(m,'DCMonsterBase')and m.AbilitySystemComponent.bGASInitilized,'Original GAS required')
 Positions.captureMonster(m)
 local id=T.identity(m);local s=state[id]or{};state[id]=s
 local c=m.Controller
 assert(T.isA(c,'DCMonsterAIController'),'Original monster controller not ready')
 assert(T.valid(c.Pawn)and c.Pawn:GetAddress()==m:GetAddress(),'Original possession not ready')
 local tree=T.valid(m['Custom Behavior Tree'])and m['Use Custom Behavior Tree']and m['Custom Behavior Tree']or nil
 if not T.isA(tree,'BehaviorTree')then tree=T.valid(m.BehaviorAsset)and m.BehaviorAsset or nil end
 if not T.isA(tree,'BehaviorTree')then tree=T.valid(m.MonsterBehaviorData)and m.MonsterBehaviorData.MainBehaviorTree or nil end
 assert(T.isA(tree,'BehaviorTree'),'Original configured tree not ready')
 if s.started then return tree:GetFullName(),'already_started'end
 -- Existing live actors are adopted without replaying their spawn action.
 local running=T.valid(c.BrainComponent)and c.BrainComponent:IsRunning()
 if not running then
  Grounding.enableUpdates(m)
  assert(c:RunBehaviorTree(tree),'Original configured tree failed')
  m:SetActorTickEnabled(true);c.BrainComponent:SetComponentTickEnabled(true)
  assert(T.valid(c.PerceptionComponent),'Original perception missing')
  c.PerceptionComponent:Activate(false);c.PerceptionComponent:SetComponentTickEnabled(true)
  m:OnSetAI()
 end
 assert(T.valid(c.BrainComponent)and c.BrainComponent:IsRunning(),'Original brain not running')
 local started,why=AiStart.prepare(m)
 if not started then return nil,why end
 s.started=true
 return tree:GetFullName(),started
end
return B

end
local Bootstrap=make_Bootstrap()
local function make_LifecycleCore()
-- Host-independent lifecycle state machine. Original behavior stays in adapter.
local Core={}
function Core.new(env)
 local self={records={},order={},events={},generation=0}
 local function emit(r,phase,why)
  r.phase=phase;r.reason=why;r.changed=env.now()
  self.events[#self.events+1]={id=r.id,phase=phase,reason=why,at=r.changed}
  if env.log then env.log(r.id,phase,why)end
 end
 function self.adopt(o,root)
  if not env.valid(o)then return nil end
  local id=env.identity(o)
  if self.records[id]then return self.records[id]end
  local r={id=id,actor=o,root=root or id,created=env.now()};self.records[id]=r;self.order[#self.order+1]=id
  if env.onAdopt then env.onAdopt(o)end
  emit(r,'waiting_data','new_original_actor');return r
 end
 function self.tick()
  if env.discover then for _,pair in ipairs(env.discover(self)or{})do self.adopt(pair.actor,pair.root).summoner=pair.summoner end end
  local initial=#self.order;local initialized=false
  for _,id in ipairs(self.order)do
   local r=self.records[id]
   if r.phase=='ready'and env.valid(r.actor)and env.initialized(r.actor)and env.dead(r.actor)then emit(r,'corpse','natural_death_not_restarted')end
   if r.phase~='removed'and r.phase~='blocked'and r.phase~='ready'and r.phase~='corpse'then
    if not env.valid(r.actor)then emit(r,'removed','actor_invalid')
    elseif env.initialized(r.actor)and env.dead(r.actor)then emit(r,'corpse','natural_death_not_restarted')
    elseif env.now()-r.created>(env.timeout or 45)then emit(r,'blocked',r.reason or'lifecycle_timeout')
    elseif r.phase=='waiting_data'then
     if env.initialized(r.actor)then emit(r,'waiting_controller','original_gas_already_ready')
     else
      local ready,why=env.dataReady(r.actor)
      if ready then
       -- Bosses may receive their GAS asynchronously from the original
       -- spawner; normal and sub-boss records do not, so do not make the
       -- player wait for a grace window that will never complete.
       local grace=env.grace and env.grace(r.actor) or 8
       if env.now()-r.created<grace then
        r.reason='waiting_original_gas'
       else
        local ok,e=pcall(env.initialize,r.actor)
        if ok and env.initialized(r.actor)then emit(r,'waiting_controller','original_gas_completed');initialized=true
        else emit(r,'blocked','original_initialize_failed: '..tostring(e))end
       end
      else r.reason=why end
     end
    end
   end
  end
  -- Initialization may synchronously create summons. Discover before AI starts.
  if initialized and env.discover then for _,pair in ipairs(env.discover(self)or{})do self.adopt(pair.actor,pair.root).summoner=pair.summoner end end
  if #self.order>initial then return end
  -- Children created later in the queue start before their encounter root.
  for i=#self.order,1,-1 do local r=self.records[self.order[i]]
   if r.phase=='waiting_controller'and env.valid(r.actor)then
    local ready,why=env.controllerReady(r.actor)
    if ready and r.root==r.id then
     for _,otherId in ipairs(self.order)do local child=self.records[otherId]
      if child.root==r.id and child.id~=r.id and child.phase~='ready'and child.phase~='corpse'and child.phase~='removed'then
       ready=false;why='owned_dependency_'..child.phase..': '..child.id;break
      end
     end
    end
    if ready then
     local ok,tree,result=pcall(env.start,r.actor)
     if not ok then emit(r,'blocked','original_start_failed: '..tostring(tree))
     elseif tree then emit(r,'ready','original_controller_started '..tostring(result))
     else r.reason=result end
    else r.reason=why end
   end
  end
 end
 function self.clear(root)
  for i=#self.order,1,-1 do local r=self.records[self.order[i]]
   if r.root==root and r.phase~='removed'then
    if env.valid(r.actor)then env.destroy(r.actor)end
    emit(r,'removed','explicit_encounter_clear')
   end
  end
 end
 return self
end
return Core

end
local LifecycleCore=make_LifecycleCore()
local function make_Ownership()
-- Common encounter ownership graph; independent of monster class names.
local T=Core.types
local O={}
local summoner
local summonerLibrary
function O.parents(o)
 local a={}
 for _,method in ipairs({'GetOwner','GetInstigator','GetAttachParentActor'})do
  local ok,v=pcall(function()return o[method](o)end);if ok and T.valid(v)then a[#a+1]=v end
 end
 if T.isA(o,'DCMonsterBase')then
  summoner=summoner or StaticFindObject('/Script/DungeonCrawler.DCMonsterAISystemBlueprintLibrary:GetSummoner')
  summonerLibrary=summonerLibrary or StaticFindObject('/Script/DungeonCrawler.Default__DCMonsterAISystemBlueprintLibrary')
  if T.valid(summoner)and T.valid(summonerLibrary)then
   local parent=T.unwrap(summoner(summonerLibrary,o))
   if T.valid(parent)then a[#a+1]=parent end
  end
 end
 for _,name in ipairs({'Summoner','TargetProvider','Spawner','SpawnOwner'})do
  local ok,v=pcall(function()return o[name]end);if ok and T.valid(v)then a[#a+1]=v end
 end
 return a
end
function O.belongs(o,owners)
 local q={o};local visited={}
 for i=1,24 do local a=q[i];if not a then break end
  if T.valid(a)then local id=T.identity(a);if owners[id]then return true end
   if not visited[id]then visited[id]=true;for _,parent in ipairs(O.parents(a))do q[#q+1]=parent end end
  end
 end
 return false
end
-- SpawnMonster's Blueprint caller owns this authoritative forward list even
-- on client builds where the native reverse lookup has no implementation.
function O.summons(owner,world,visit)
 if not T.isA(owner,'BP_DCMonsterBaseWithOptions_C')then return end
 local list=owner.Summonee
 if not list then return end
 for i=1,#list do
  local child=T.unwrap(list[i])
  if T.isA(child,'DCMonsterBase')and child:HasAuthority()then
   local childWorld=T.world(child)
   if T.valid(childWorld)and childWorld:GetAddress()==world then visit(child)end
  end
 end
end
function O.references(o)
 local result={};local c=o:GetClass()
 for _=1,12 do
  if not T.valid(c)then break end
  c:ForEachProperty(function(p)
   pcall(function()
    local kind=p:GetClass():GetFName():ToString();local name=p:GetFName():ToString()
    local function take(v)v=T.unwrap(v);if T.isA(v,'Actor')and not T.isA(v,'DCPlayerCharacterBase')and not T.isA(v,'PlayerController')then result[#result+1]=v end end
    if kind=='ObjectProperty'or kind=='WeakObjectProperty'then take(o[name])
    elseif kind=='ArrayProperty'then
     local inner=p:GetInner():GetClass():GetFName():ToString()
     if inner=='ObjectProperty'or inner=='WeakObjectProperty'then local a=o[name];for i=1,math.min(#a,128)do take(a[i])end end
    end
   end)
  end)
  c=c:GetSuperStruct()
 end
 return result
end
function O.collect(root)
 local owners={[T.identity(root)]=true};local list={root}
 local world=T.world(root)
 local worldAddress=T.valid(world)and world:GetAddress()or nil
 local function add(candidate)
  local id=T.identity(candidate)
  if not owners[id]then owners[id]=true;list[#list+1]=candidate end
 end
 for i=1,128 do local o=list[i];if not o then break end
  if worldAddress then O.summons(o,worldAddress,add)end
  for _,candidate in ipairs(O.references(o))do
   if not owners[T.identity(candidate)]and O.belongs(candidate,owners)then add(candidate)end
  end
 end
 return list,owners
end
return O

end
local Ownership=make_Ownership()
local function make_Lifecycle()
-- One public lifecycle service for roots and any original spawned descendants.
local existing=_G.__DARKERLAB_COMMON_LIFECYCLE
if existing and existing.apiVersion==10 then return existing end
if existing then
 if existing.timer then _G.__DARKERLAB_SCHEDULER.cancel(existing.timer)end
end
local T=Core.types
local B=Bootstrap
local CoreDomain=Core
local OwnershipDomain=Ownership
local Core=LifecycleCore
local Ownership=OwnershipDomain
local Positions=CoreDomain.positions
local Q=assert(_G.__DARKERLAB_SCHEDULER)
local M={apiVersion=10,roots={},discoveryAt=0,dirty=true}
local out=assert(io.open(ROOT..'/runtime/common-lifecycle-'..os.date('%Y%m%d-%H%M%S')..'.log','a'))
local function log(id,phase,why)out:write(os.date('%Y-%m-%d %H:%M:%S')..' '..phase..' '..id..' '..tostring(why)..'\n');out:flush()end
local summonPath='/Script/DungeonCrawler.DCMonsterAISystemBlueprintLibrary:GetSummoner'
local function installSummonLookup()
 if M.summonHook then return end
 local query=StaticFindObject(summonPath)
 if not T.valid(query)then return end
 local pre,post=RegisterHook(summonPath,function()end,function(_,result,childArg)
  if T.valid(T.unwrap(result))or not next(M.roots)then return end
  local child=T.unwrap(childArg)
  if not T.isA(child,'DCMonsterBase')or not child:HasAuthority()then return end
  local record=M.core.records[T.identity(child)]
  if not record or record.phase=='removed'or not record.summoner then return end
  local parent=M.core.records[record.summoner]
  if not parent or parent.phase=='removed'or not T.valid(parent.actor)then return end
  local childWorld,parentWorld=T.world(child),T.world(parent.actor)
  if T.valid(childWorld)and T.valid(parentWorld)and childWorld:GetAddress()==parentWorld:GetAddress()then return parent.actor end
 end)
 M.summonHook={pre,post}
end
local function parentRoot(o,core)
 local queue={o};local seen={}
 for i=1,16 do local a=queue[i];if not a then break end
  if T.valid(a)then
   local id=T.identity(a)
   local record=core.records[id];if record and record.phase~='removed'then return record.root end
   if not seen[id]then
    seen[id]=true
    for _,parent in ipairs(Ownership.parents(a))do queue[#queue+1]=parent end
   end
  end
 end
end
local function discover(core)
 installSummonLookup()
 if not next(M.roots)or(not M.dirty and os.time()-M.discoveryAt<1)then return{}end
 M.dirty=false;M.discoveryAt=os.time();local found={}
 local pc=require('UEHelpers').GetPlayerController()
 local world=T.world(pc)
 if not T.valid(world)then return found end
 local worldAddress=world:GetAddress()
 local queued={}
 local function offer(o,root,parent)
  local id=T.identity(o)
  local pair=core.records[id]or queued[id]
  if not pair then
   pair={actor=o,root=root};queued[id]=pair;found[#found+1]=pair
  end
  if parent and id~=root and pair.root==root and not pair.summoner then pair.summoner=T.identity(parent)end
 end
 local i=1
 local function expand()
  while i<=#found do
   local pair=found[i];i=i+1
   Ownership.summons(pair.actor,worldAddress,function(child)offer(child,pair.root,pair.actor)end)
  end
 end
 -- Preserve the game's forward relation; don't treat arbitrary Actor references
 -- as summons or require each child to have a working GetSummoner first.
 for _,id in ipairs(core.order)do
  local record=core.records[id]
  if record.phase~='removed'and T.valid(record.actor)then
   local actorWorld=T.world(record.actor)
   if T.valid(actorWorld)and actorWorld:GetAddress()==worldAddress then
    Ownership.summons(record.actor,worldAddress,function(child)offer(child,record.root,record.actor)end)
   end
  end
 end
 expand()
 for _,o in ipairs(FindAllOf('DCMonsterBase')or{})do
  if T.valid(o)then
   local id=T.identity(o)
   if not core.records[id]and not queued[id]then
    local actorWorld=T.world(o)
    if T.valid(actorWorld)and actorWorld:GetAddress()==worldAddress and o:HasAuthority()then
     local root=parentRoot(o,core)
     if root then offer(o,root)end
    end
   end
  end
 end
 expand()
 return found
end
local function initializationGrace(o)
 if os.getenv('DARKERLAB_DIRECT_INIT')=='1' then return 60 end
 local record=Core.catalog and Core.catalog.actorRecord(o) or nil
 local kind=record and tostring(record.class_type or '') or ''
 local rootBoss=kind:find('Class.Boss',1,true)and not kind:find('Class.SubBoss',1,true)
 return rootBoss and 8 or 0
end
local env={now=os.time,valid=T.valid,identity=T.identity,initialized=function(o)return o.AbilitySystemComponent.bGASInitilized end,dead=function(o)local hp=T.health(o);return hp~=nil and hp<=0 end,dataReady=B.ready,initialize=function(o)B.initialize(o);M.dirty=true end,start=B.start,discover=discover,grace=initializationGrace,log=log}
env.onAdopt=function(o)
 Positions.captureMonster(o)
 if os.getenv('DARKERLAB_DIRECT_INIT')=='1' then
  _G.LoopAsync(9000,function()
   local ok,e=pcall(B.initialize,o)
   print('[DIRECT-INIT] ok='..tostring(ok)..' '..tostring(e))
   return true
  end)
 end
end
env.controllerReady=function(o)
 local c=o.Controller
 if not T.isA(c,'DCMonsterAIController')then return false,'original_controller_pending'end
 if not T.valid(c.Pawn)or c.Pawn:GetAddress()~=o:GetAddress()then return false,'original_possession_pending'end
 local tree=T.valid(o['Custom Behavior Tree'])and o['Use Custom Behavior Tree']and o['Custom Behavior Tree']or nil
 if not T.isA(tree,'BehaviorTree')then tree=T.valid(o.BehaviorAsset)and o.BehaviorAsset or nil end
 if not T.isA(tree,'BehaviorTree')then tree=T.valid(o.MonsterBehaviorData)and o.MonsterBehaviorData.MainBehaviorTree or nil end
 return T.isA(tree,'BehaviorTree'),'configured_tree_pending'
end
env.destroy=function(o)
 local c=o.Controller
 if T.valid(c)and T.valid(c.BrainComponent)then c.BrainComponent:StopLogic('Explicit training switch')end
 o:K2_DestroyActor();if T.valid(c)then c:K2_DestroyActor()end
end
M.core=Core.new(env)
if existing and existing.core then
 for _,id in ipairs(existing.core.order)do local prior=existing.core.records[id]
  if prior.phase~='removed'and T.valid(prior.actor)then
   local record=M.core.adopt(prior.actor,prior.root);record.phase=prior.phase;record.reason=prior.reason;record.created=prior.created
   M.roots[prior.root]=true
  end
 end
end
function M.adopt(o)
 assert(T.isA(o,'DCMonsterBase'),'Original monster required')
 assert(_G.__AI_PAUSED==true,'Custom AI must remain disabled')
 local pc=require('UEHelpers').GetPlayerController()
 local actorWorld=T.world(o);local currentWorld=T.world(pc)
 assert(T.valid(pc)and T.valid(actorWorld)and T.valid(currentWorld)and actorWorld:GetAddress()==currentWorld:GetAddress(),'Actor outside active offline world')
 local r=M.core.adopt(o);M.roots[r.root]=true;M.dirty=true;return r
end
function M.status(o)
 local r=T.valid(o)and M.core.records[T.identity(o)]or nil
 return r and r.phase or'not_managed',r and r.reason or nil
end
function M.clear(o)
 if not T.valid(o)then return end
 local id=T.identity(o);local r=M.core.records[id]
 if not r then r=M.adopt(o)end
 M.dirty=true
 for _,pair in ipairs(discover(M.core))do if pair.root==r.root then M.core.adopt(pair.actor,pair.root).summoner=pair.summoner end end
 local owned=Ownership.collect(o)
 for i=#owned,2,-1 do local child=owned[i]
  if T.isA(child,'DCMonsterBase')then M.core.adopt(child,r.root)
  elseif T.valid(child)then local identity=T.identity(child);child:K2_DestroyActor();log(identity,'removed','original_owned_auxiliary_actor')end
 end
 M.core.clear(r.root);M.roots[r.root]=nil
end
function M.tick()M.core.tick()end
M.timer=Q.loop(250,function()local ok,e=pcall(M.tick);if not ok then log('SERVICE','PARTIAL',e)end;return false end)
log('SERVICE','START','summon_discovery=original_forward_and_reverse interval=1s class_whitelist=NONE')
_G.__DARKERLAB_COMMON_LIFECYCLE=M
return M

end
local Lifecycle=make_Lifecycle()
return {bootstrap=Bootstrap, lifecycle=Lifecycle}
