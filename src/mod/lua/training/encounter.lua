-- Domain module. Generated from the old single-purpose Lua modules.
local Runtime=assert(_G.__DARKERLAB_RUNTIME,"runtime.lua is not initialized")
local ROOT=Runtime.root
local loadDomain=Runtime.load
local Core=loadDomain('core')
local World=loadDomain('world')
local Monster=loadDomain('monster')
local function make_Switchboard()
-- One asynchronous public entry: select -> scene -> original spawn -> lifecycle.
local previous=_G.__DARKERLAB_SWITCHBOARD;if previous and previous.apiVersion==14 then return previous end
if previous and previous.timer then _G.__DARKERLAB_SCHEDULER.cancel(previous.timer)end
local T=Core.types
local C=Core.catalog
local Scenes=World.stages
local Life=Monster.lifecycle
local Positions=Core.positions
local Q=assert(_G.__DARKERLAB_SCHEDULER)
local S=assert(_G.__DARKERLAB_TRAINING_PANEL)
local M={apiVersion=14,generation=previous and previous.generation or 0,retainedCorpses=previous and previous.retainedCorpses or{}}
local f=assert(io.open(ROOT..'/runtime/unified-switch-'..os.date('%Y%m%d-%H%M%S')..'.log','a'))
local function log(s)f:write(os.date('%Y-%m-%d %H:%M:%S')..' '..s..'\n');f:flush()end
local function isCursed(boss,player)
 local cursed=boss['Cursed Player']
 for i=1,#cursed do
  local actor=T.unwrap(cursed[i])
  if T.valid(actor)and actor:GetAddress()==player:GetAddress()then return true end
 end
 return false
end
local function syncExplosionOverlap(encounter)
 local boss=encounter.actor
 if not T.valid(boss)or not boss:HasAuthority()then return end
 local lib=StaticFindObject('/Script/DungeonCrawler.Default__DCAbilitySystemBlueprintLibrary')
 local has=StaticFindObject('/Script/DungeonCrawler.DCAbilitySystemBlueprintLibrary:HasMatchingGameplayTag')
 local ue=require('UEHelpers')
 if not has(lib,boss,{TagName=ue.FindOrAddFName('State.Monster.Skill.Fourty')})then
  encounter.explosionArea=nil
  return
 end
 local pc=ue.GetPlayerController()
 local player=T.valid(pc)and pc.Pawn or nil
 if not T.valid(player)or not isCursed(boss,player)then return end
 for _,area in ipairs(FindAllOf('BP_SkeletonWarlord_ExplosionExceptionArea_C')or{})do
  if T.valid(area)and area:HasAuthority()then
   local owner=area:GetInstigator()
   local capsule=area.Capsule
   if T.valid(owner)and owner:GetAddress()==boss:GetAddress()and
      T.valid(capsule)and capsule:IsOverlappingActor(player)then
    local id=T.identity(area)
    if encounter.explosionArea==id then return end
    encounter.explosionArea=id
    -- The UE overlap is already present; let the original callback handle a
    -- player inserted into Cursed Player after that first overlap notification.
    area:AddBeginOverlapActor(player)
    log('explosion_exception original_overlap_reconciled='..tostring(not isCursed(boss,player))..' area='..id)
    return
   end
  end
 end
end
local function set(phase,text)
 M.phase=phase;S.action=text;log(phase..' '..text)
 if S.onTrainingPhase then S.onTrainingPhase(phase,text,M.generation)end
end
local current=_G.__NATIVE_TRAINING_MONSTER
if T.isA(current,'DCMonsterBase')then
 Life.adopt(current);M.current=previous and previous.current or{actor=current,record=C.actorRecord(current)}
 if M.current.scene and Scenes.activate then Scenes.activate(M.current.scene)end
 set('adopted','Existing original encounter retained; shared lifecycle enabled')
end
function M.clear()
 M.generation=M.generation+1
 S.idleClearPending=true
 local pending=M.pending
 if pending then local restored,e=pcall(Scenes.cancelPreparation,pending);if not restored then log('navigation_restore_failed '..tostring(e))end end
 if pending and T.valid(pending.actor)and(not M.current or not T.valid(M.current.actor)or pending.actor:GetAddress()~=M.current.actor:GetAddress())then Life.clear(pending.actor)end
 M.pending=nil;S.spawnStage=nil;S.victoryAt=nil;S.observedMonster=nil;S.restartMonster=nil;S.replayPending=nil
 if M.current and T.valid(M.current.actor)then Life.clear(M.current.actor)end
 for _,corpse in ipairs(M.retainedCorpses)do if T.valid(corpse)then Life.clear(corpse)end end
 M.retainedCorpses={}
 M.current=nil;_G.__NATIVE_TRAINING_MONSTER=nil;S.activeMonster=nil;S.monsters={};S.roomReady=false
 set('idle','Current managed encounter cleared; player inventory retained')
end
function M.enterRoom(moduleId)
 assert(_G.__AI_PAUSED==true,'Custom AI must remain disabled')
 assert(not S.deathFailure,'Previous original death failure requires a fresh isolated process')
 assert(S.gameInfoFallbackInstalled,'Existing process runtime dependency required')
 local pc=require('UEHelpers').GetPlayerController();local world=T.world(pc)
 assert(T.valid(world)and T.valid(world.GameState)and S.gameInfoFallbackState==world.GameState:GetAddress(),'GameInfo fallback must be bound to the current offline world')
 assert(not M.pending,'A selection is already in progress; wait or clear it first')
 M.clear()
 local scene=Scenes.requestRoom(moduleId)
 M.generation=M.generation+1
 local request={generation=M.generation,room=moduleId,started=os.time(),mode='room',roomOnly=true,previous=M.current,world=T.identity(world),scene=scene}
 M.pending=request;S.spawnStage='boss-room';S.nextStage=math.huge;S.roomReady=false;S.sceneMode='room'
 S.action='Loading boss room '..tostring(scene.module.name or moduleId)
 set('loading_scene',S.action)
 return request
end
function M.select(key,options)
 assert(_G.__AI_PAUSED==true,'Custom AI must remain disabled')
 assert(not S.deathFailure,'Previous original death failure requires a fresh isolated process')
 assert(S.gameInfoFallbackInstalled,'Existing process runtime dependency required')
 local pc=require('UEHelpers').GetPlayerController();local world=T.world(pc)
 assert(T.valid(world)and T.valid(world.GameState)and S.gameInfoFallbackState==world.GameState:GetAddress(),'GameInfo fallback must be bound to the current offline world')
 local r=C.resolve(key);options=options or{}
 assert(not M.pending,'A selection is already in progress; wait or clear it first')
 local mode=options.mode or S.sceneMode or'current'
 assert(mode=='current'or mode=='original'or mode=='room','Unknown scene mode')
 local scene
 local room
 if mode=='room'then
  room=Scenes.originalModule(r,options.module).id
  if Scenes.invalidate then pcall(Scenes.invalidate,room) end
  scene=Scenes.requestRoom(room,r)
 else scene=Scenes.request(r,options.module,mode)end
 M.generation=M.generation+1
 local request={generation=M.generation,record=r,started=os.time(),options=options,previous=M.current,world=T.identity(world)}
 request.room=room
 request.freshSpawn=(mode=='room')
 if mode=='current'then request.entry=Positions.snapshot(pc.Pawn)end
 M.pending=request;S.spawnStage='unified-switch';S.nextStage=math.huge
 S.selectedMonster=r.id;S.victoryAt=nil
 request.scene=scene;request.mode=mode
 set('loading_scene',(mode=='current'and'Keeping player here; preparing 'or mode=='room'and'Preparing selected monster in boss room 'or'Loading original scene for ')..r.name)
 return request
end
function M.refresh()
 assert(M.current and M.current.record,'Select a catalog record before refresh')
 return M.select(M.current.record.id,{mode=M.current.mode or'current',module=M.current.room})
end
function M.canResetPositions(player)
 if M.pending then return false end
 return Positions.plan(player,M.current,Life)~=nil
end
function M.resetPositions()
 assert(not M.pending,'Wait for current training initialization')
 local player=require('UEHelpers').GetPlayerController().Pawn
 local result=Positions.reset(player,M.current,Life)
 S.uiPositionReset=result;S.action='Recorded training positions restored; monsters='..result.monsters
 log('position_reset '..S.action);return result
end
function M.tick()
 local idleClear=function()
  if not S.idleClearPending then return end
  if M.pending or S.spawnStage or not S.roomReady or S.activeMonster then return end
  if M.current and M.current.actor then S.idleClearPending=false;return end
  S.idleClearPending=false
  local ok,e=pcall(Scenes.clearScene,{})
  if not ok then log('idle scene clear failed: '..tostring(e)) end
 end
 local okIdle,idleError=pcall(idleClear)
 if not okIdle then log('idle scene clear tick failed: '..tostring(idleError)) end
 local sample=M.pending and M.pending.actor and M.pending or M.current
 if sample and sample.record and sample.record.id=='Id_Monster_SkeletonWarlord_Elite'then
  local ok,e=pcall(syncExplosionOverlap,sample)
  if not ok and sample.explosionError~=e then sample.explosionError=e;log('explosion_exception observation_failed '..tostring(e))end
 end
 local p=M.pending;if not p then return end
 if p.generation~=M.generation then return end
 local ok,e=pcall(function()
  if os.time()-p.started>120 then error('Unified switch timeout; original dependency not satisfied')end
  local pc=require('UEHelpers').GetPlayerController()
  assert(T.valid(T.world(pc))and T.identity(T.world(pc))==p.world,'World changed during selection; cancelling stale request')
  if p.mode~='current'and not Scenes.poll(p.scene)then return end
  if p.mode=='room'and p.roomOnly and not p.actor then
   local player=pc.Pawn
   local point=Scenes.roomPoint(p.scene,nil,true)
   if not point then
    p.roomEntryWait=p.roomEntryWait or os.time()
    if os.time()-p.roomEntryWait<15 then set("preparing_scene","Waiting for original room entry");return end
   end
   assert(point,'Boss room has no PlayerStart or boss spawn anchor; refusing to leave player in another room')
   assert(player:K2_SetActorLocation(point,false,{},true),'Boss room player placement failed')
   local context=Scenes.positionContext(p.scene)
   Positions.captureEntry(player,context,'boss-room-entry')
   M.current={mode='room',room=p.room,scene=p.scene,positionContext=context}
   S.activeMonster=nil;S.monsters={};S.spawnStage=nil;S.roomReady=(p.mode=='room');if p.mode=='room'and p.room then S.bossRoom=p.room end;M.pending=nil
   if Scenes.activate then Scenes.activate(p.scene)end
   pcall(Scenes.clearScene,{})
   S.idleClearPending=true
  set('room_ready','Original room loaded; select a training monster')
   Scenes.trim(p.scene.id,3)
   return
  end
  if not p.actor then
   if p.mode~='current'then
    local point=Scenes.roomPoint(p.scene)
    if point then
     assert(pc.Pawn:K2_SetActorLocation(point,false,{},true),'Original scene player placement failed')
     p.placed=true
    elseif p.mode=='room'and p.record then
     p.entryAfterSpawn=true
    else
     p.roomEntryWait=p.roomEntryWait or os.time()
     if os.time()-p.roomEntryWait<15 then set("preparing_scene","Waiting for original room entry");return end
     assert(point,'Original room entry unavailable')
    end
   end
   if not p.sceneCleared then
    Scenes.clearScene({})
    p.sceneCleared=true
    log('scene_cleared_original_monsters mode='..tostring(p.mode))
   end
   local actor,source=Scenes.spawn(p.record,p.scene,p.previous and p.previous.actor,p.freshSpawn)
   p.actor=actor
   if p.mode=='current'then local at=pc.Pawn:K2_GetActorLocation();p.scene.anchorActor=actor;p.scene.anchorPoint={X=at.X,Y=at.Y,Z=at.Z}end
   p.source=source
   if p.mode~='current'then Positions.captureMonster(actor)end
   if p.entryAfterSpawn and not p.placed then
    local point=Scenes.playerPoint(actor,p.scene)
    assert(point,'Boss room player placement failed')
    assert(pc.Pawn:K2_SetActorLocation(point,false,{},true),'Boss room player placement failed')
    Positions.captureEntry(pc.Pawn,Scenes.positionContext(p.scene),'boss-room-entry')
    p.placed=true
    p.entryAfterSpawn=nil
    log(string.format('placement mode=room anchor=actor point=%.3f,%.3f,%.3f',point.X,point.Y,point.Z))
   end
   set('preparing_scene','Original '..p.record.name..' created; checking scene before original initialization')
   return
  end
  if p.mode=='current'and not p.placed then
   local point=Scenes.placeCurrent(p.actor,p.scene)
   Positions.captureMonster(p.actor)
   p.placed=true;log(string.format('placement mode=%s actor=%.3f,%.3f,%.3f fixed_forward=true player_moved=false',p.mode,point.X,point.Y,point.Z))
  end
  if not p.adopted then
   local ready,why=Scenes.prepare(p.actor,p.scene,p)
   if not ready then
    if p.lastPreparation~=why then p.lastPreparation=why;set('preparing_scene',why)end
    return
   end
   log('scene_dependencies '..tostring(why))
   Life.adopt(p.actor);p.adopted=true
   set('initializing','Original '..p.record.name..' scene prepared; shared lifecycle: '..p.source)
   return
  end
  local phase,why=Life.status(p.actor)
  if phase=='blocked'or phase=='removed'then error('Original lifecycle '..phase..': '..tostring(why))end
  if phase~='ready'and phase~='corpse'then return end
  assert(phase~='corpse','Selected original actor died before switch completed')
  local player=pc.Pawn
  log('encounter_ready source='..p.source..' room='..tostring(p.room or p.scene.id))
  local context=Scenes.positionContext(p.scene)
  Positions.captureEntry(player,context,p.mode=='original'and'scene-entry'or p.mode=='room'and'boss-room-spawn'or'training-start',p.mode=='current'and p.entry or nil)
  M.current={actor=p.actor,record=p.record,scene=p.scene,mode=p.mode,room=p.room,positionContext=context,explosionArea=p.explosionArea}
  _G.__NATIVE_TRAINING_MONSTER=p.actor;S.activeMonster=p.record.id;S.monsters={p.actor};S.spawnStage=nil;S.roomReady=(p.mode=='room');if p.mode=='room'and p.room then S.bossRoom=p.room end;M.pending=nil
  p.committed=true
  if Scenes.activate then Scenes.activate(p.scene)end
  if p.previous and T.valid(p.previous.actor)and p.previous.actor:GetAddress()~=p.actor:GetAddress()then
   local hp=T.health(p.previous.actor)
   if hp and hp<=0 then M.retainedCorpses[#M.retainedCorpses+1]=p.previous.actor;log('retained_corpse '..T.identity(p.previous.actor))
   else Life.clear(p.previous.actor)end
  end
  set('ready',p.record.name..(p.mode=='current'and' ready nearby; player not moved' or p.mode=='room'and' ready in boss room' or' ready in original scene')..'; full gameplay UNVERIFIED')
  Scenes.trim(p.scene.id,3)
 end)
 if not ok then
  if p.committed then set('ready_with_warning','Selected encounter retained; post-switch cleanup needs attention: '..tostring(e));return end
  local restored,restoreError=pcall(Scenes.cancelPreparation,p);if not restored then log('navigation_restore_failed '..tostring(restoreError))end
  if p.source=='original_spawnmonster'and T.valid(p.actor) then pcall(Life.clear,p.actor)end
  M.pending=nil;S.spawnStage=nil;S.roomReady=M.current and M.current.mode=='room' or false
  set('blocked','Original encounter preparation failed: '..tostring(e))
 end
end
M.timer=Q.loop(250,function()M.tick();return false end)
_G.__DARKERLAB_SWITCHBOARD=M
return M

end
local Switchboard=make_Switchboard()
return {switchboard=Switchboard}
