-- Domain module. Generated from the old single-purpose Lua modules.
local Runtime=assert(_G.__DARKERLAB_RUNTIME,"runtime.lua is not initialized")
local Paths={game=Runtime.gameRoot,mod=Runtime.mod,output=Runtime.output,runtime=Runtime.runtime}
_G.__DARKERLAB_PATHS=Paths
local loadDomain=Runtime.load
local Core=loadDomain('core')
local Character=loadDomain('player_character')
local Inventory=loadDomain('player_inventory').inventory
local Mailbox=loadDomain('panel_runtime')
local function publishModel(name,text) if text and text~='' then Mailbox.publishModel(name,text) end end

local Monster=loadDomain('monster')
local World=loadDomain('world')
_G.__DARKERLAB_TRAINING_PANEL = _G.__DARKERLAB_TRAINING_PANEL or {visible=false,guard=true,guardOriginal={}}
local Encounter=loadDomain('encounter')
local UIModel=loadDomain('panel_view')
local function make_Panel()
-- In-process training UI; only the game thread accesses Unreal objects.
local GAME_ROOT=Paths.game
_G.__DARKERLAB_GAME_ROOT=GAME_ROOT
local MOD=Paths.mod
local OUT=Paths.output
local BuildProfile=dofile(MOD..'scripts/build_profile.lua')
local Scheduler=dofile(MOD..'scripts/scheduler.lua')
local Guard=Character.guard
local AbilityRecovery=Character.ability_recovery
local CharacterReset=Character.character_reset
local Classes=Character.classes
local Catalog=Core.catalog
local UI=UIModel
local Abilities=loadDomain('abilities')
local NativeLoadout=loadDomain('native_loadout')
local NativeShapeMemory=loadDomain('native_shape_memory')
local NativeDruidLifecycle=loadDomain('native_druid_lifecycle')
local RUNTIME=Paths.runtime
local startGui

local Positions=Core.positions
local S=_G.__DARKERLAB_TRAINING_PANEL or {visible=false,guard=true,guardOriginal={}}
_G.__DARKERLAB_TRAINING_PANEL=S
S.generation=(S.generation or 0)+1
S.lastCommandId=Mailbox.readAck()
local generation=S.generation
S.action=S.action or 'Ready; original combat remains experimental'
S.deathFailure=S.deathFailure or false
S.monsters=S.monsters or {}
S.selectedMonster=S.selectedMonster or 'lich'
S.loadoutCount=S.loadoutCount or 0
S.lastEquipCommands=S.lastEquipCommands or {}
if S.repeatTraining==nil then S.repeatTraining=true end
if S.autoHeal==nil then S.autoHeal=true end
if S.autoRecover==nil then S.autoRecover=false end
if S.monsterHealthBar==nil then S.monsterHealthBar=true end
if S.infiniteStackables==nil or not S.infiniteDefaultApplied then
  S.infiniteStackables=false
  S.infiniteDefaultApplied=true
end
S.sceneMode=S.sceneMode or'current'
if S.roomReady==nil then S.roomReady=false end
local HOST_PATH=assert(Runtime.adapt and Runtime.adapt.trainingHost,'adapt/profile.lua trainingHost missing')
local HOST_MODULE=nil
local DEFAULT_ROOM=World.stages.defaultRoom
S.pendingRoom=os.getenv('DARKERLAB_BOSS_ROOM') or os.getenv('DARKERLAB_BOSS_WORLD') or DEFAULT_ROOM
if S.pendingRoom=='' then S.pendingRoom=nil end
if S.pendingRoom then S.sceneMode='room' end
S.pendingRoomReceipt=nil
-- Qt is the only training UI. Only genuine Lua key callbacks request a toggle.
-- No gameplay hotkeys are registered; all operations come from the Qt UI or command bridge.
if S.panelVisible==nil then S.panelVisible=false end
-- Refresh the visible catalog after loading a new inventory module.
S.inventoryCaptured=nil
local function log(s) print('[TRAINING-PANEL] '..tostring(s)) end
local function valid(o)
  if o==nil then return false end
  local ok,v=pcall(function()return o:IsValid()end)
  if ok then return v==true end
  local ok2,addr=pcall(function()return o:GetAddress()end)
  return ok2 and addr~=nil and addr~=0
end
-- Capture the persistent build effects for reset-character. The baseline is
-- refreshed after equipment changes so gear applied after the pawn initialized
-- stays part of the character instead of being removed as a transient effect.
local function captureCharacterResetBaseline(p)
  local lib=StaticFindObject('/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary')
  local getEffect=StaticFindObject('/Script/GameplayAbilities.AbilitySystemBlueprintLibrary:GetGameplayEffectFromActiveEffectHandle')
  local getGranted=StaticFindObject('/Script/GameplayAbilities.AbilitySystemBlueprintLibrary:GetGameplayEffectGrantedTags')
  local ok,base=pcall(function()return CharacterReset.capture(p,{effect=function(h)return getEffect(lib,h)end,name=function(o)return o and o:GetFullName()or''end,transient=function(effect,n)
   if n:find('/Perk/',1,true)then return false end
   if n:find('/Skill/',1,true)or n:find('/Spell/',1,true)then return true end
   local ok,tags=pcall(function()return getGranted(lib,effect:GetClass())end)
   return ok and CharacterReset.isTransientTags(tags.GameplayTags)
  end})end)
  if ok and base then
   S.characterResetBaseline=base;S.characterResetError=nil
   log('Character reset baseline captured effects='..tostring((function()local n=0;for _ in pairs(base.handles)do n=n+1 end;return n end)()))
  else
   S.characterResetBaseline=nil
   if not S.characterResetError then S.characterResetError=tostring(base);log('Character reset baseline unavailable: '..tostring(base)) end
  end
end
local function worldName(world)
  if not valid(world)then return '' end
  local ok,name=pcall(function()return world:GetFullName()end)
  return ok and type(name)=='string' and name or ''
end
local function worldIsLobby(world)
  local name=worldName(world)
  return name:find('/Lobby',1,true)~=nil or name:find('Lobby_P',1,true)~=nil or name:find('Login_P',1,true)~=nil
end
local function moduleLevel(moduleId)
  local module=Catalog.modules[moduleId]
  if not module or not module.levels then return nil end
  return module.levels.SubLevelAssetD or module.levels.SubLevelAssetA or module.levels.SubLevelAssetS
end
local function worldHostsTraining(world)
  return worldName(world):find(HOST_PATH..'.',1,true)~=nil
end
local function ensureGameInfoFallback(world)
  if not worldHostsTraining(world)then return false end
  local ok,result=pcall(function()
    local gs=world.GameState;assert(valid(gs),'Current training GameState missing')
    local address=gs:GetAddress()
    if S.gameInfoFallbackInstalled and S.gameInfoFallbackState==address then return true end
    if S.gameInfoFallbackRetryAt and os.time()<S.gameInfoFallbackRetryAt then return false end
    S.gameInfoFallbackRetryAt=os.time()+3
    local dll=OUT..'training_core.dll'
    local install,loadError=package.loadlib(dll,'native_training_gameinfo_fallback_install_direct');assert(install,loadError)
    local gi=gs.GameInfo
    local giAddress=valid(gi) and gi:GetAddress() or 0
    assert(install(address,giAddress)==1,'GameInfo fallback rejected this GameState')
    S.gameInfoFallbackInstalled=true;S.gameInfoFallbackState=address;S.gameInfoFallbackRetryAt=nil
    log('null-only GameInfo fallback installed state='..string.format('%x',address))

    return true
  end)
  if not ok then S.gameInfoFallbackInstalled=false;S.gameInfoFallbackState=nil;log('GameInfo fallback pending: '..tostring(result))end
  return ok and result==true
end
local function player()
  local pc=require('UEHelpers').GetPlayerController()
  if not valid(pc) then return nil,nil end
  local p=pc.Pawn
  if not valid(p) then return pc,nil end
  local full=p:GetFullName()
  if not full:find('BP_PlayerCharacter',1,true) then return pc,nil end
  return pc,p
end
-- Reference completion bridge: ends the original stuck shape cast and applies
-- the selected native form asset through the original abilities/events.
if not S.druidLifecycle then
  local okLifecycle,lifecycle=pcall(NativeDruidLifecycle.install,{enabled=true,getContext=function()
    local _,p=player()
    if not valid(p) then return nil end
    local world=p:GetWorld()
    if not valid(world) then return nil end
    return {pawn=p,world=world,world_id=world:GetAddress()}
  end})
  if okLifecycle then S.druidLifecycle=lifecycle;log('native druid lifecycle installed')
  else log('native druid lifecycle install failed: '..tostring(lifecycle)) end
end
-- Republish the host memory as soon as the shape wheel becomes visible instead
-- of waiting for the 250 ms panel tick.
if not S.shapeVisibilityHook then
  local okHook,pre,post=pcall(RegisterHook,'/Script/DungeonCrawler.GameGroupWidgetBase:OnGroupWidgetVisibilityChanged',function()end,function()
    local _,p=player()
    if not valid(p)then return end
    Scheduler.dispatch(function()
      pcall(NativeShapeMemory.tick,p)
      if S.druidLifecycle then pcall(S.druidLifecycle.tick,S.druidLifecycle) end
    end)
  end)
  if okHook then S.shapeVisibilityHook={pre,post};log('shape visibility hook registered')
  else log('shape visibility hook failed: '..tostring(pre)) end
end
local function health(p)
  local asc=p.AbilitySystemComponent
  if not valid(asc) then return end
  local sets=asc.SpawnedAttributes
  for i=1,#sets do local a=sets[i]
    if valid(a) and a:GetClass():GetFName():ToString()=='DCAttributeSet' then return a.Health.CurrentValue,a.MaxHealth.CurrentValue,a end
  end
end
local function monsterLabel(m,hp,max)
  local record=Catalog.records and Catalog.records[S.activeMonster or '']
  local title=record and record.name
  if not title and m then title=tostring(m:GetFullName()):match('([^%.%s]+)_C')or tostring(m:GetFullName())end
  return string.format('%s  %d / %d',title or'MONSTER',math.floor(math.max(hp,0)),math.floor(max))
end
local function clearUmgBar()
  local b=S.umgBar;S.umgBar=nil
  if not b then return end
  for _,w in pairs(b.widgets)do
    if valid(w)then pcall(function()w:RemoveFromParent()end)end
  end
end
local function buildUmgBar(m,hp,max)
  local root
  for _,o in ipairs(FindAllOf('WB_DungeonGroupMain_C')or{})do
    local ok,found=pcall(function()
      local tree=o.WidgetTree
      return valid(tree)and valid(tree.RootWidget)and o:IsVisible()
        and tree.RootWidget:GetClass():GetFName():ToString()=='CanvasPanel'
    end)
    if ok and found then root=o;break end
  end
  if not root then return end
  -- Asset templates have no live WidgetTree; only attach to the runtime HUD.
  local tree=root.WidgetTree;local canvas=tree.RootWidget
  local rootPath=root:GetFullName():match('%s(.+)')
  if not rootPath then return end
  local source
  for _,o in ipairs(FindAllOf('WB_GamePlayerCharacter_C')or{})do
    local ok,found=pcall(function()
      return o:GetFullName():find(rootPath..'.WidgetTree',1,true)
        and valid(o.NickNameTextBlock)and valid(o.HealthProgressBar)
    end)
    if ok and found then source=o;break end
  end
  if not source then return end
  local factory=StaticFindObject('/Script/Engine.Default__GameplayStatics')
  local b={root=root,canvas=canvas,world=m:GetWorld():GetAddress(),widgets={}}
  S.umgBar=b
  local function create(class)
    local w=factory:SpawnObject(StaticFindObject('/Script/UMG.'..class),tree)
    assert(valid(w),'Monster UMG '..class..' construction failed')
    b.widgets[#b.widgets+1]=w
    return w
  end
  local txt=create('TextBlock');local bar=create('ProgressBar')
  local frame=create('Border');local track=create('Border')
  b.text=txt;b.bar=bar
  -- Copy presentation only; never write to the player's original widgets.
  txt.Font=source.NickNameTextBlock.Font;txt.Font.Size=48;txt.Justification=1
  txt.ColorAndOpacity.SpecifiedColor={R=1,G=1,B=1,A=1}
  txt.ColorAndOpacity.ColorUseRule=0
  txt.ShadowOffset={X=2,Y=2};txt.ShadowColorAndOpacity={R=0,G=0,B=0,A=1}
  bar.WidgetStyle=source.HealthProgressBar.WidgetStyle
  bar.WidgetStyle.BackgroundImage.DrawAs=0
  bar.FillColorAndOpacity={R=0.8157,G=0,B=0.0863,A=1};bar.BarFillType=0
  -- Solid fixed rectangles preserve the full HP range when the fill shrinks.
  frame.Background.DrawAs=3;track.Background.DrawAs=3
  frame.Background.TintColor.SpecifiedColor={R=1,G=1,B=1,A=1}
  track.Background.TintColor.SpecifiedColor={R=1,G=1,B=1,A=1}
  frame.Background.TintColor.ColorUseRule=0;track.Background.TintColor.ColorUseRule=0
  frame.BrushColor={R=0.45,G=0.31,B=0.12,A=1}
  track.BrushColor={R=0.018,G=0.008,B=0.009,A=1}
  txt.Text=FText(monsterLabel(m,hp,max));bar.Percent=math.min(1,math.max(0,hp/max))
  local function place(w,y,width,height,z)
    w.Visibility=3
    local slot=canvas:AddChildToCanvas(w);assert(valid(slot),'Monster UMG canvas slot missing')
    slot:SetAnchors({Minimum={X=0.5,Y=0},Maximum={X=0.5,Y=0}})
    slot:SetAlignment({X=0.5,Y=0})
    slot:SetPosition({X=0,Y=y});slot:SetSize({X=width,Y=height});slot:SetZOrder(z)
  end
  place(frame,190,1296,44,78);place(track,194,1288,36,79)
  place(bar,198,1280,28,80);place(txt,108,1280,76,81)
  log('[MONSTER-UMG] built centered width=1280 font=48 widgets='..#b.widgets..' root='..root:GetFullName()..' label='..monsterLabel(m,hp,max))
  return S.umgBar
end
local function updateUmgBar(m,hp,max)
  local b=S.umgBar
  if b then
    local intact=valid(b.root)and valid(b.canvas)
    for _,w in pairs(b.widgets)do if not valid(w)then intact=false;break end end
    if not intact or(valid(m)and b.world~=m:GetWorld():GetAddress())then clearUmgBar();b=nil end
  end
  if not S.monsterHealthBar or not valid(m)or not hp or not max or max<=0 then
    if b and b.visible then
      for _,w in ipairs(b.widgets)do w:SetVisibility(1)end
      b.visible=false
    end
    return
  end
  if not b then
    if os.time()<(S.umgRetryAt or 0)then return end
    S.umgRetryAt=os.time()+3
    b=buildUmgBar(m,hp,max);if not b then return end
  end
  if not b.visible then
    for _,w in ipairs(b.widgets)do w:SetVisibility(3)end
    b.visible=true
  end
  local address=m:GetAddress()
  if b.actor~=address or b.hp~=hp or b.max~=max then
    b.text:SetText(FText(monsterLabel(m,hp,max)))
    b.bar:SetPercent(math.min(1,math.max(0,hp/max)))
    b.actor=address;b.hp=hp;b.max=max
  end
end
local function syncUmgBar(m,hp,max)
  local ok,err=pcall(updateUmgBar,m,hp,max)
  if not ok then
    local message=tostring(err)
    if S.umgError~=message then log('[MONSTER-UMG] '..message)end
    S.umgError=message;clearUmgBar();S.umgRetryAt=os.time()+3
  else S.umgError=nil end
end
local function publish()
  S.visible=S.panelVisible and true or false
  local choice,class=Classes.selected()
  -- The published class is the original pawn's class; a preview only changes
  -- the offered models, never the reported index/name pair.
  local shownChoice=tonumber(S.uiActualClass) or S.abilityPreviewClass or choice
  local shownClass=Classes.keys[shownChoice] or Classes.keys[choice] or class
  S.uiPresets=table.concat(Inventory.presetNames(tonumber(S.uiActualClass) or choice),'|')
  local values=UI.stateTable(S,_G.__DARKERLAB_SWITCHBOARD,nil,shownChoice,shownClass)
  local parts={}
  for k,v in pairs(values)do parts[#parts+1]=tostring(k)..'='..tostring(v)end
  table.sort(parts)
  local signature=table.concat(parts,'\1')
  if signature==S.publishSignature then return false end
  S.publishSignature=signature
  Mailbox.publishState(values)
  return true
end
local Recovery=loadDomain('panel_recovery')({S=S,player=player,valid=valid,health=health,log=log,Scheduler=Scheduler,AbilityRecovery=AbilityRecovery})
local autoHeal=Recovery.autoHeal
local recoverAttack=Recovery.recoverAttack
local Switch=Encounter.switchboard
local function clearMonsters()
  for _,actor in ipairs(S.monsters or{})do if valid(actor)then Monster.lifecycle.clear(actor)end end
  if not valid(_G.__NATIVE_TRAINING_MONSTER)then _G.__NATIVE_TRAINING_MONSTER=nil end
end
S.onTrainingPhase=function(phase,raw,generation)UI.trainingPhase(S,phase,raw,generation,S.executingReceipt)end
publishModel('panel-monsters.tsv',(UI.writeMonsters(Catalog)))
publishModel('panel-classes.tsv',(UI.writeClasses(Classes.keys)))
publishModel('panel-boss-rooms.tsv',(Catalog.writeBossRooms()))
publishModel('panel-items.tsv',(UI.writeItems(Inventory.names())))
publishModel('panel-property-pools.tsv',(UI.writePropertyPools()))
local abilityModels={}
local abilityModelByClass={}
for i,classId in ipairs(Classes.keys)do
  local ok,text,catalogue=pcall(Abilities.write,classId)
  if ok and text then abilityModels[#abilityModels+1]=text;abilityModelByClass[classId]=text end
end
publishModel('panel-abilities-all.tsv',table.concat(abilityModels))
-- Equipment model exists before a pawn is ready; writeEquipmentView overwrites it.
publishModel('panel-equipment.tsv','DARKERLAB_EQUIPMENT_V2\n')
local function setMonsterSpeed(m,speed)
  if not valid(m)then return end
  pcall(function()
    if m.CustomTimeDilation~=speed then m.CustomTimeDilation=speed end
  end)
end
local function applySpeed(force)
  local _,p=player()
  if p and S.playerSpeed and (force or p.CustomTimeDilation~=S.playerSpeed) then
    pcall(function() p.CustomTimeDilation=S.playerSpeed end)
  end
  if not S.monsterSpeed then return end
  if force then
    pcall(function()
      local list=FindAllOf('BP_DCMonsterBaseWithOptions_C')
      if list then for _,m in ipairs(list) do setMonsterSpeed(m,S.monsterSpeed) end end
    end)
  end
  local seen={}
  local function applyTracked(m)
    if not valid(m)then return end
    local address=m:GetAddress();if seen[address]then return end
    seen[address]=true;setMonsterSpeed(m,S.monsterSpeed)
  end
  for _,m in ipairs(S.monsters or{})do applyTracked(m)end
  applyTracked(_G.__NATIVE_TRAINING_MONSTER)
end
local ABILITY_LIMITS={skill=2,perk=4,spell=5,shift=5,music=5}
local ABILITY_NAMES={skill='技能',perk='天赋',spell='法术',shift='变形',music='音乐'}
local function classIdOf(p)
  local class=tonumber(p and p.CharacterKey and p.CharacterKey.CharacterClass)
  return class and Classes.keys[class] or nil
end
local function writeAbilitySlots(classId,useDefaults,skipNativeCapture)
  local source=Abilities.defaults(classId)
  local equipped=(not useDefaults and S.abilityEquipped and S.abilityEquippedClass==classId) and S.abilityEquipped or nil
  if not useDefaults and not skipNativeCapture then
    local index
    for i,key in ipairs(Classes.keys)do if classId==key then index=i;break end end
    if index then
      local ok,snapshot=pcall(NativeLoadout.capture,index)
      if ok and snapshot and snapshot.row then
        for cat,values in pairs(snapshot.row)do source[cat]=values end
      elseif not ok then log('ability slot snapshot failed: '..tostring(snapshot))end
    end
  end
  local out={}
  for _,cat in ipairs({'skill','spell','perk','shift','music'})do
    local values=(equipped and equipped[cat])or source[cat]or{}
    if cat=='spell'or cat=='music'then
      for group=1,2 do
        local grouped=equipped and equipped[cat..'#'..group]
        for slot=1,5 do
          local id
          if grouped then id=grouped[slot]else id=values[(group-1)*5+slot]end
          if id~=nil then out[#out+1]=cat..'#'..group..'\t'..slot..'\t'..id end
        end
      end
    else
      for slot=1,(ABILITY_LIMITS[cat]or 5)do
        if values[slot]~=nil then out[#out+1]=cat..'\t'..slot..'\t'..values[slot]end
      end
    end
  end
  return table.concat(out,'\n')..'\n'
end
local function ensureHostLayers(pc)
  if S.hostLayers then return S.hostLayers.ready,S.hostLayers end
  local module=HOST_MODULE and Catalog.modules[HOST_MODULE]
  if not module then return true,nil end
  local hostLevel=moduleLevel(HOST_MODULE)
  local state={levels={},started=os.time(),ready=false}
  S.hostLayers=state
  local lib=StaticFindObject('/Script/Engine.Default__LevelStreamingDynamic')
  local fn=StaticFindObject('/Script/Engine.LevelStreamingDynamic:LoadLevelInstance')
  if not(lib and fn)then state.ready=true;return true,state end
  for _,field in ipairs({'SubLevelAssetA','SubLevelAssetS','SubLevelAssetD'})do
    local path=module.levels[field]
    if path and path~=hostLevel then
      local success={}
      local ok,o=pcall(fn,lib,pc,path,{X=0,Y=0,Z=0},{Pitch=0,Yaw=0,Roll=0},success,'DarkerLabHost_'..field,nil,false)
      if ok and valid(o)then
        state.levels[#state.levels+1]=o
        log('[DIRECT-BOSS] layer '..field..' '..path)
      else
        log('[DIRECT-BOSS] layer failed '..field..' '..tostring(o))
      end
    end
  end
  return false,state
end
local function loadHostWorld()
  S.hostReady=false
  S.hostLayers=nil
  S.bossRoom=nil
  S.roomReady=false
  S.travelWorld=nil
  local pc=require('UEHelpers').GetPlayerController()
  local ok,world=pcall(function()return pc and pc:GetWorld()end)
  if ok and valid(world)then S.travelWorld=world:GetAddress()end
  S.travelUntil=os.time()+30
  _G.__DARKERLAB_DIRECT_WORLD_ROOM=HOST_MODULE
  log('[HOST] world load '..HOST_PATH)
  _G.loadMapPath(HOST_PATH)
end
local function enterBossRoom(moduleId,monsterId)
  local module=Catalog.modules[moduleId] or (Catalog.levelRooms and Catalog.levelRooms[moduleId])
  assert(module,'Unknown boss room module or level: '..tostring(moduleId))
  S.sceneMode='room'
  if monsterId then S.selectedMonster=monsterId end
  if not S.hostReady then
    S.pendingRoom=moduleId
    S.pendingRoomSpawn=monsterId
    S.pendingRoomReceipt=S.executingReceipt
    S.action='正在准备首领测试房间'
    log('[HOST] queued room '..moduleId)
    return
  end
  if monsterId then return Switch.select(monsterId,{mode='room',module=moduleId})end
  return Switch.enterRoom(moduleId)
end
local function clearStaleLoadingScreen()
  local removed=0
  for _,o in ipairs(FindAllOf('WB_LoadingScreen_C')or{})do
    if valid(o)then
      local gone=pcall(function()o:RemoveFromParent()end)
      if gone then removed=removed+1 end
    end
  end
  log('[RELOAD] stale loading screen removed='..removed)
  return removed
end
local function currentTrainingRoom()
  local current=Switch.current
  if current and current.mode=='room' and current.room then return current.room end
  return S.bossRoom or DEFAULT_ROOM
end
local function reloadTrainingWorld()
  local room=currentTrainingRoom()
  local pc=require('UEHelpers').GetPlayerController()
  local ok,world=pcall(function()return pc and pc:GetWorld()end)
  local oldWorld=ok and valid(world) and world:GetAddress() or nil
  S.pendingRoom=room
  S.pendingRoomSpawn=nil
  S.pendingRoomReceipt=nil
  S.sceneMode='room'
  S.activeMonster=nil;S.restartMonster=nil;S.replayPending=nil;S.victoryAt=nil;S.observedMonster=nil
  S.spawnStage=nil;S.monsters={}
  S.playerDeathHandled=nil;S.playerDeathAt=nil;S.playerDeathRoom=nil;S.playerDeathMonster=nil
  S.playerRestartPending=nil;S.playerRestartRoom=nil;S.playerRestartMonster=nil
  S.deathEquipment=nil;S.deathEquipmentError=nil;S.deathEquipmentFallback=nil
  S.deathEquipmentRestorePawn=nil;S.deathEquipmentRestoredPawn=nil;S.deathEquipmentTakenFor=nil;S.deathEquipmentAt=nil
  S.pawnAddress=nil;S.uiActualClass=nil
  pcall(function() Switch.clear() end)
  clearMonsters()
  S.worldReload={started=os.time(),room=room,oldWorld=oldWorld}
  log('[RELOAD] world reload room='..tostring(room))
  loadHostWorld()
end
local function applyClassInGame(choice)
  local className=Classes.names[choice];assert(className,'Unknown original class')
  assert(not S.worldReload,'上一次整图重载尚未完成，请等待当前房间就绪')
  Classes.select(choice)
  local mode=FindFirstOf('BP_GameModeTutorial_C')
  if valid(mode) then
    local ok,e=pcall(Classes.apply,mode)
    if not ok then log('class apply failed: '..tostring(e)) end
  else
    log('class apply mode unavailable')
  end
  S.abilityPreviewClass=nil;S.abilityEquipped=nil;S.abilityEquippedClass=nil
  S.classSwitchPending={choice=choice,started=os.time()}
  S.uiActualClass=nil;S.uiError=nil
  reloadTrainingWorld()
  return true
end
-- Native loadout apply. The class row is the only writable source: the
-- original initializer builds perks/skills/spells/musics from it. No ability
-- is granted here and no runtime component is written.
local MEMORY_BANKS={
  spell={['Id_Skill_SpellMemory1']=true,['Id_Skill_SpellMemory2']=true,['Id_Skill_Sorcery1']=true,['Id_Skill_Sorcery2']=true},
  music={['Id_Skill_MusicMemory1']=true,['Id_Skill_MusicMemory2']=true},
}
local function mergedMemory(cat,group,slots)
  local out={}
  for i=1,10 do out[i]='' end
  local first=S.abilityEquipped and S.abilityEquipped[cat..'#1']or{}
  local second=S.abilityEquipped and S.abilityEquipped[cat..'#2']or{}
  if group==1 then first=slots elseif group==2 then second=slots end
  for i=1,5 do out[i]=first[i]or'';out[i+5]=second[i]or'' end
  return out
end
local function memoryExpectedSlots(cat,choice,ordered)
  local out={}
  for i=1,10 do out[i]='' end
  local skills=S.abilityEquipped and S.abilityEquipped.skill
  if not skills or #skills==0 then
    local defaults=Abilities.defaults(Classes.keys[choice])
    skills=defaults and defaults.skill or{}
  end
  local banks=MEMORY_BANKS[cat]or{}
  local available={}
  for skillSlot=0,1 do
    local id=skills[skillSlot+1]
    if id and banks[id] then
      for localSlot=0,4 do available[#available+1]=skillSlot*5+localSlot end
    end
  end
  local index=0
  for i=1,10 do
    local id=ordered[i]or''
    if id~='' then
      index=index+1
      local slot=available[index]
      if slot then out[slot+1]=id end
    end
  end
  return out
end
local function refreshCurrentPerks(p,ids,choice)
  local c=p and p.PerkDataComponent
  if not valid(c)then return false,'PerkDataComponent unavailable' end
  if tonumber(p.CharacterKey and p.CharacterKey.CharacterClass)~=choice then return false,'current pawn class mismatch' end
  local arr=c.PerkDataIds
  if not arr or #arr==0 then return false,'current PerkDataIds empty' end
  local n=require('UEHelpers').FindOrAddFName
  for i=1,#arr do
    local id=ids[i] or ''
    if id==''then id='None' end
    local ok,e=pcall(function()arr[i].PrimaryAssetName=n(id)end)
    if not ok then return false,'slot '..i..': '..tostring(e) end
  end
  local ok,e=pcall(function()c:OnRep_PerkDataIds(c.PerkDataIds)end)
  if not ok then return false,'OnRep_PerkDataIds: '..tostring(e) end
  return true
end
local function abilityApply(acat,payload,group)
  assert(not S.worldReload,'上一次整图重载尚未完成，请等待当前房间就绪')
  local _,p=player();assert(p,'No dungeon player')
  local limit=ABILITY_LIMITS[acat];assert(limit,'ability apply: unknown category')
  local text=tostring(payload or'');local slots={};local seen={};local count=0;local start=1
  while true do
    local stop=text:find('|',start,true)
    local id=text:sub(start,stop and stop-1 or #text)
    slots[#slots+1]=id
    if id~=''then
      assert(not seen[id],'同一能力不能放在两个槽位：'..id)
      seen[id]=true;count=count+1
    end
    if not stop then break end
    start=stop+1
  end
  assert(count<=limit,ABILITY_NAMES[acat]..'最多 '..limit..' 个（当前 '..count..'）')
  local choice=Classes.selected()
  if acat=='shift'then
    S.action='变形形态由原版职业行生成：本页不再写入轮盘、技能或形态数据'
    log(S.action)
    return
  end
  if (acat=='spell'or acat=='music')and group==nil then group=1 end
  if acat=='spell'then
    assert(NativeLoadout.spellBankEnabled(choice),'先应用技能页的法术记忆（SpellMemory/Sorcery），原版才会生成法术槽')
  elseif acat=='music'then
    assert(NativeLoadout.musicBankEnabled(choice),'先应用技能页的音乐记忆（MusicMemory），原版才会生成音乐槽')
  end
  S.abilityEquipped=S.abilityEquipped or{}
  S.abilityEquipped[acat..(group and('#'..tostring(group))or'')]=slots
  S.abilityEquippedClass=Classes.keys[choice]
  local nativeSlots,expectedSlots
  if acat=='spell'or acat=='music'then
    nativeSlots=mergedMemory(acat,group,slots)
    expectedSlots=memoryExpectedSlots(acat,choice,nativeSlots)
  else
    nativeSlots={};for _,id in ipairs(slots)do if id~=''then nativeSlots[#nativeSlots+1]=id end end
    expectedSlots=nativeSlots
  end
  NativeLoadout.setCategory(choice,acat,nativeSlots)
  local report=NativeLoadout.apply(choice)
  assert(report and report.applied,'本 build 无法写入原版职业行；不会回退手动授予（UE4SS 数组赋值实测会崩溃）')
  local currentPerk,currentPerkErr=false,nil
  if acat=='perk'then
    currentPerk,currentPerkErr=refreshCurrentPerks(p,nativeSlots,choice)
    log('[ABILITY-PERK] current='..tostring(currentPerk)..' '..tostring(currentPerkErr or''))
  end
  S.abilityPending={class=choice,category=acat,group=group,expected=expectedSlots,started=os.time()}
  S.abilityPreviewClass=nil
  publishModel('panel-ability-slots.tsv',writeAbilitySlots(classIdOf(p),false,true))
  S.action='已写入原版职业行：'..ABILITY_NAMES[acat]..' '..count..' 项；正在整图重载以让原版初始化生效'..(currentPerk and'；当前天赋已刷新'or'')
  log(S.action)
  reloadTrainingWorld()
end

local function parseAbilityValues(text,limit,label)
  local slots={};local seen={};local count=0;local start=1
  while true do
    local stop=text:find('|',start,true)
    local id=text:sub(start,stop and stop-1 or #text)
    slots[#slots+1]=id
    if id~=''then
      assert(not seen[id],'同一能力不能放在两个槽位：'..id)
      seen[id]=true;count=count+1
    end
    if not stop then break end
    start=stop+1
  end
  assert(count<=limit,label..'最多 '..limit..' 个（当前 '..count..'）')
  return slots
end

local function applyCareerLoadout(choice,payload)
  assert(not S.worldReload,'上一次整图重载尚未完成，请等待当前房间就绪')
  assert(Classes.names[choice],'Unknown original class')
  local parsed,groups={},{}
  for part in tostring(payload or''):gmatch('[^;]+')do
    local key,text=part:match('^([%w_]+#?%d*)=(.*)$')
    if key then
      local cat,grp=key:match('^(%a+)#?(%d*)$')
      local limit=cat and ABILITY_LIMITS[cat]
      assert(limit,'未知能力类别：'..tostring(cat or key))
      local slots=parseAbilityValues(text or'',limit,ABILITY_NAMES[cat])
      if cat=='shift'then
        -- Shape memory is generated by the original class row; no native column exists.
      elseif cat=='spell'or cat=='music'then
        local group=tonumber(grp)or 1
        assert(group==1 or group==2,'能力分组无效：'..key)
        groups[cat]=groups[cat]or{}
        groups[cat][group]=slots
      else
        parsed[cat]={slots=slots}
      end
    end
  end
  S.abilityEquipped={};S.abilityEquippedClass=Classes.keys[choice]
  local function nativeList(slots)
    local out={};for _,id in ipairs(slots)do if id~=''then out[#out+1]=id end end
    return out
  end
  for _,cat in ipairs({'skill','perk'})do
    local item=parsed[cat]
    if item then
      local native=nativeList(item.slots)
      S.abilityEquipped[cat]=item.slots
      NativeLoadout.setCategory(choice,cat,native)
    end
  end
  local expected={}
  if parsed.skill then expected.skill=nativeList(parsed.skill.slots)end
  if parsed.perk then expected.perk=nativeList(parsed.perk.slots)end
  for _,cat in ipairs({'spell','music'})do
    local byGroup=groups[cat]
    if byGroup then
      if cat=='spell'then
        assert(NativeLoadout.spellBankEnabled(choice),'先应用技能页的法术记忆（SpellMemory/Sorcery），原版才会生成法术槽')
      else
        assert(NativeLoadout.musicBankEnabled(choice),'先应用技能页的音乐记忆（MusicMemory），原版才会生成音乐槽')
      end
      local first=byGroup[1]or{};local second=byGroup[2]or{}
      S.abilityEquipped[cat..'#1']=first;S.abilityEquipped[cat..'#2']=second
      local merged=mergedMemory(cat,1,first)
      NativeLoadout.setCategory(choice,cat,merged)
      expected[cat]=memoryExpectedSlots(cat,choice,merged)
    end
  end
  Classes.select(choice)
  local mode=FindFirstOf('BP_GameModeTutorial_C')
  if valid(mode)then
    local ok,e=pcall(Classes.apply,mode)
    if not ok then log('class apply failed: '..tostring(e))end
  else
    log('class apply mode unavailable')
  end
  S.abilityPreviewClass=nil
  S.abilityPending={class=choice,categories=expected,started=os.time()}
  S.uiActualClass=nil;S.uiError=nil
  publishModel('panel-ability-slots.tsv',writeAbilitySlots(Classes.keys[choice],false,true))
  S.action='已写入原版职业行：技能、天赋、法术等将随下一次原版初始化生效'
  log(S.action)
  reloadTrainingWorld()
end

local function simpleCommand(raw,state,startGui,switchboard)
  if raw=='panel-hide' then state.panelVisible=false;return true end
  if raw=='panel-show' then
    state.panelVisible=true
    assert(startGui,'Qt training launcher entry unavailable')
    startGui()
    return true
  end
  local spawnMode=raw:match('^spawn%-mode (room)$')or raw:match('^spawn%-mode (current)$')
  if spawnMode then state.sceneMode=spawnMode;return true end
  local scene=raw:match('^scene (current)$')or raw:match('^scene (original)$')
  if scene then
    assert(not(switchboard and switchboard.pending),'Wait for the current selection before changing scene mode')
    state.sceneMode=scene
    state.roomReady=false
    state.action=scene=='current'and'下次在当前场地生成，玩家不传送'or'下次加载对应原版场地'
    return true
  end
  return false
end

local function command(raw)
  if simpleCommand(raw,S,startGui,Switch) then return end
  if raw:find("\n",1,true)then
    for line in raw:gmatch("[^\r\n]+")do
      local ok,e=pcall(command,line)
      if not ok then S.action=tostring(e);log(S.action)end
    end
    return
  end
  raw=raw:gsub('^%s+',''):gsub('%s+$','');log('command='..raw)
  local sp,spv=raw:match('^speed%s+(%a+)%s+([%d%.]+)$')
  if sp then
    local v=tonumber(spv);assert(v and v>0,'Speed must be a positive number')
    if sp=='player'then S.playerSpeed=v elseif sp=='monster'then S.monsterSpeed=v else error('speed player|monster <0.05-2>')end
    applySpeed(true);S.action='速度已设置：'..sp..'='..v;return
  end
  -- 面板一次只能写一条命令（命令队列），所以玩家+怪物合成一条。
  local pv,mv=raw:match('^speed%s+both%s+([%d%.]+)%s+([%d%.]+)$')
  if pv then
    local a,b=tonumber(pv),tonumber(mv);assert(a and b and a>0 and b>0,'Speed must be a positive number')
    S.playerSpeed=a;S.monsterSpeed=b;applySpeed(true);S.action='速度已设置：player='..a..' monster='..b;return
  end
  if raw=='speed' then S.action='当前速度：player='..tostring(S.playerSpeed or 1)..' monster='..tostring(S.monsterSpeed or 1);return end
  if raw=='guard'or raw=='guard on'or raw=='guard off'then
    local _,p=player();assert(p,'No dungeon player')
    local desired=raw=='guard on'or(raw=='guard'and not S.guard)
    if desired then S.guardState=Guard.enable(p,S.guardState)else S.guardState=Guard.disable(p,S.guardState)end
    S.guard=Guard.has(p);S.uiGuardActual=S.guard;assert(S.guard==desired,'Original immunity state did not match request')
    S.action='Original player immunity '..(S.guard and 'enabled' or 'disabled');return
  end
  if raw=='autoheal'or raw=='autoheal on'or raw=='autoheal off'then S.autoHeal=raw=='autoheal on'or(raw=='autoheal'and not S.autoHeal);S.action='Auto heal: '..tostring(S.autoHeal);return end
  if raw=='monster-healthbar on'or raw=='monster-healthbar off'then
    S.monsterHealthBar=raw=='monster-healthbar on'
    if S.monsterHealthBar then S.umgRetryAt=nil else syncUmgBar()end
    S.action=S.monsterHealthBar and'怪物血量条已开启'or'怪物血量条已关闭';return
  end

  local applyCat,applyGroup,applyIds=raw:match("^ability apply (%a+)#?(%d*)%s*(.*)$")
  if applyCat then abilityApply(applyCat,applyIds,tonumber(applyGroup));return end
  if raw=='recover-attack'then recoverAttack();return end
  local cancelTarget=raw:match("^cancel%-skill%s+(.+)$")
  if cancelTarget then Recovery.cancelSkill(cancelTarget);return end
  if raw=='autorecover on'or raw=='autorecover off'then S.autoRecover=raw=='autorecover on';S.abilityRecoveryAutoTick=0;S.action='Auto attack recovery: '..tostring(S.autoRecover);return end
  if raw=='reset-character'then
    local _,p=player();assert(p,'No dungeon player')
    assert(S.characterResetBaseline and S.characterResetBaseline.address==p:GetAddress(),'Character reset baseline unavailable')
    local lib=StaticFindObject('/Script/GameplayAbilities.Default__AbilitySystemBlueprintLibrary')
    local getEffect=StaticFindObject('/Script/GameplayAbilities.AbilitySystemBlueprintLibrary:GetGameplayEffectFromActiveEffectHandle')
    local cancel=StaticFindObject('/Script/GameplayAbilities.GameplayAbility:K2_CancelAbility')
    local clear=StaticFindObject('/Script/DungeonCrawler.DCCharacterBase:RemoveAllLocalStateTags')
    local preserve={}
    if S.guardState then for _,h in ipairs(S.guardState.handles or{})do preserve[h.Handle]=true end end
    local result=CharacterReset.reset(p,S.characterResetBaseline,{
      valid=valid,name=function(o)return o and o:GetFullName()or''end,effect=function(h)return getEffect(lib,h)end,
      cancel=function(instance)return cancel(instance)end,preserveHandles=function()return preserve end,removeLocalState=function(target)return clear(target)end,
    })
    S.action=string.format('Character state reset: abilities=%d owned_effects=%d transient_effects=%d',result.abilities,result.ownedEffects,result.transientEffects)
    log(S.action)
    return
  end
  if raw=='infinite'or raw=='infinite on'or raw=='infinite off'then S.infiniteStackables=raw=='infinite on'or(raw=='infinite'and not S.infiniteStackables);S.action='Infinite consumables: '..tostring(S.infiniteStackables);return end
  if raw=='repeat'or raw=='repeat on'or raw=='repeat off'then
    S.repeatTraining=raw=='repeat on'or(raw=='repeat'and not S.repeatTraining)
    if S.repeatTraining then S.deathFailure=false
    else S.playerDeathHandled=nil end
    S.action='Endless training (player or boss death restarts current room): '..tostring(S.repeatTraining);return
  end
  if raw=='reset' then Switch.refresh();return end
  if raw=='reset-position'then Switch.resetPositions();return end
  local bossRoom=raw:match('^boss%-room%s+(.+)$')
  if bossRoom then enterBossRoom(bossRoom);return end
  local bossMonster=raw:match('^boss%-monster%s+(.+)$')
  if bossMonster then
    local r=Catalog.records[bossMonster]
    assert(r,'Unknown monster: '..bossMonster)
    local module=World.stages.originalModule(r)
    assert(module and module.id,'No corresponding module for '..bossMonster)
    enterBossRoom(module.id,bossMonster)
    return
  end
  local saveName=raw:match('^save%-loadout%s+(.+)$')
  if raw=='save-loadout'or saveName then
    local _,p=player();assert(p,'No dungeon player')
    local name=saveName or '默认配装'
    local count,class=Inventory.savePreset(p,name);S.loadoutCount=count;S.presetPawn=p:GetAddress()
    S.action='Saved '..Classes.names[class]..' preset "'..name..'": '..count..' equipped items';log(S.action);return
  end
  local applyName=raw:match('^apply%-loadout%s+(.+)$')
  if applyName then
    local _,p=player();assert(p,'No dungeon player')
    local applied,class=Inventory.applyPreset(p,applyName)
    S.presetPawn=p:GetAddress();S.loadoutCount=applied;S.characterResetBaselineDirty=true
    S.action='Preset "'..applyName..'" equipped to slots: '..applied..' parts';log(S.action);return
  end
  local loadName=raw:match('^load%-loadout%s+(.+)$')
  if raw=='restore-loadout'or raw=='load-loadout'or loadName then
    local _,p=player();assert(p,'No dungeon player')
    local name=loadName or '默认配装'
    local records,class=Inventory.loadPreset(p,name);assert(records,'Preset not found: '..name)
    Inventory.restore(p,records);S.presetPawn=p:GetAddress();S.loadoutCount=#records
    S.action='Preset "'..name..'" restored to bag: '..#records..' records';log(S.action);return
  end
  local equipSlot,equipItem,equipAffixText=raw:match('^equip%-slot ([%w%-]+) (Id_Item_[%w_]+)%s*(.*)$')
  local clearSlot,clearItem=raw:match('^equip%-slot ([%w%-]+) clear (Id_Item_[%w_]+)$')
  if equipSlot or clearSlot then
    local token=equipSlot or clearSlot
    equipSlot=token=='set2-main' and 12 or token=='set2-off' and 13 or tonumber(token)
    assert(equipSlot and (token=='set2-main'or token=='set2-off'or (equipSlot>=0 and equipSlot<12 and tostring(equipSlot)==token)), 'Unknown equipment slot: '..token)
    local _,p=player();assert(p,'No dungeon player')
    if clearSlot then
      Inventory.unequipSlot(p,equipSlot,clearItem)
      S.lastEquipCommands[tostring(equipSlot)]=nil;S.characterResetBaselineDirty=true
      S.presetPawn=p:GetAddress();S.action='已卸回背包：'..clearItem;log(S.action);return
    end
    local affixes={}
    for part in (equipAffixText or ''):gmatch('[^|]+') do
      local key,value=part:match('^([%w_]+)=(%-?%d+)$')
      if key then affixes[#affixes+1]={key=key,value=tonumber(value)} end
    end
    local id,slot=Inventory.equipSlot(p,equipItem,equipSlot,affixes)
    S.lastEquipCommands[tostring(equipSlot)]=raw;S.characterResetBaselineDirty=true
    S.presetPawn=p:GetAddress();S.action='Equipped original item: '..equipItem..' ('..id..') slot='..tostring(slot);log(S.action);return
  end
  local equip=raw:match('^equip (Id_Item_[%w_]+)$')
  if equip then
    local _,p=player();assert(p,'No dungeon player');local id=Inventory.equip(p,equip)
    S.loadoutCount=Inventory.saveLoadout(p);S.presetPawn=p:GetAddress()
    S.action='Added to bag; equip manually: '..equip..' ('..id..')';log(S.action);return
  end
  local preview=tonumber(raw:match('^class%-preview (%d+)$'))
  if preview then
    local className=Classes.names[preview];assert(className,'Unknown original class')
    S.abilityPreviewClass=preview
    local previewClassId=Classes.keys[preview]
    local actualClass
    local _,p=player()
    if p then actualClass=tonumber(p.CharacterKey and p.CharacterKey.CharacterClass) end
    pcall(function()
      local text=abilityModelByClass[previewClassId]
      if text then publishModel('panel-abilities.tsv',text) end
      publishModel('panel-ability-slots.tsv',writeAbilitySlots(previewClassId,preview~=actualClass,true))
    end)
    S.action='预览职业：'..className
    log(S.action)
    return
  end
  local careerChoice,careerPayload=raw:match('^career loadout (%d+)%s*(.*)$')
  if careerChoice then
    applyCareerLoadout(tonumber(careerChoice),careerPayload)
    return
  end
  local career=tonumber(raw:match('^career apply (%d+)$'))
  if career then
    applyClassInGame(career)
    S.action='训练职业已应用，正在游戏内重载本轮'
    log(S.action)
    return
  end
  local choice=tonumber(raw:match('^class (%d+)$'))
  if choice then
    applyClassInGame(choice)
    S.action='正在应用训练职业：'..(Classes.names[choice]or tostring(choice))
    log(S.action)
    return
  end
  local item=raw:match('^item (Id_Item_[%w_]+)$')
  if item then local _,p=player();assert(p,'No dungeon player');local id=Inventory.add(p,item);S.loadoutCount=Inventory.saveLoadout(p);S.presetPawn=p:GetAddress();S.action='Added to original bag: '..item..' ('..id..')';return end
  if raw=='respawn' then
    assert(not S.worldReload,'上一次整图重载尚未完成，请等待当前房间就绪')
    reloadTrainingWorld()
    S.action='正在重开当前角色（整图重载）'
    log(S.action)
    return
  end
  if raw:match('^room %d+$')then
    S.activeMonster=nil;S.restartMonster=nil;S.replayPending=nil;S.victoryAt=nil;S.observedMonster=nil
    Switch.clear();clearMonsters()
    S.spawnStage=nil;S.monsters={}
    enterBossRoom(DEFAULT_ROOM)
    S.action='Loading original ritual room';return
  end
  if raw=='clear' then S.lastEquipCommands={};Switch.clear();return end
  if raw=='inventory-clear' then
    S.lastEquipCommands={}
    local _,p=player();assert(p,'No dungeon player')
    local keep={}
    for _,record in ipairs(Inventory.snapshot(p))do
      if record.InventoryId==3 then keep[#keep+1]=record end
    end
    Inventory.restore(p,keep)
    S.inventoryCaptured=nil;S.presetPawn=p:GetAddress();S.loadoutCount=0;S.characterResetBaselineDirty=true
    S.action='Initial inventory cleared; primary weapon kept'
    log(S.action)
    return
  end
  local mode,key=raw:match('^switch%-scene (current) (.+)$')
  if not mode then mode,key=raw:match('^switch%-scene (original) (.+)$')end
  if mode then
    S.roomReady=false
    local resolved,record=pcall(Catalog.resolve,key)
    S.selectedMonster=(resolved and record and record.id)or key
    Switch.select(key,{mode=mode});S.sceneMode=mode
    return
  end
  key=raw:match('^spawn (.+)$')or raw:match('^switch (.+)$')
  if key then
    local resolved,record=pcall(Catalog.resolve,key)
    S.selectedMonster=(resolved and record and record.id)or key
    Switch.select(key,{mode=S.sceneMode})
    return
  end
  error('Unsupported panel command: '..raw)
end
local function execute(raw,requestId)
  local receipt=UI.beginCommand(S,raw,requestId)
  local previousAbility,previousClass=S.abilityPending,S.classSwitchPending
  S.executingReceipt=receipt
  local ok,e=pcall(command,raw)
  S.executingReceipt=nil
  if ok then
    if S.abilityPending and S.abilityPending~=previousAbility then S.abilityPending.receipt=receipt end
    if S.classSwitchPending and S.classSwitchPending~=previousClass then S.classSwitchPending.receipt=receipt end
  end
  if ok then S.actionUntil=os.time()+6 end
  UI.finishCommand(S,receipt,ok,e)
  if not ok then S.action=tostring(e);log(S.action)end
  return ok,e
end
local function unwrap(value)
  local ok,inner=pcall(function() return value:get() end)
  if ok and inner~=nil then return inner end
  return value
end
local function assetName(id)
  if id==nil then return '' end
  local ok,name=pcall(function() return id.PrimaryAssetName:ToString() end)
  if ok and name and name~='None' then return name end
  return ''
end
local function nativeAbilitySnapshot(p)
  local out={}
  pcall(function()
    local values={};local arr=p.PerkDataComponent.PerkDataIds
    for i=1,#arr do values[i]=assetName(arr[i]) end
    out.perk=values
  end)
  pcall(function()
    local values={};for i=1,2 do values[i]='' end
    local arr=p.SkillComponent.SkillActors
    for i=1,#arr do
      local actor=unwrap(arr[i])
      if valid(actor) then
        local slot=tonumber(actor.SkillData.SlotIndex)
        local id=assetName(actor.SkillData.SkillId)
        if slot and id~='' then values[slot+1]=id end
      end
    end
    out.skill=values
  end)
  pcall(function()
    local values={};for i=1,10 do values[i]='' end
    local arr=p.SpellComponent.SpellActors
    for i=1,#arr do
      local actor=unwrap(arr[i])
      if valid(actor) then
        local slot=tonumber(actor.SpellData.SlotIndex)
        local id=assetName(actor.SpellData.SpellId)
        if slot and slot>=0 and slot<10 and id~='' then values[slot+1]=id end
      end
    end
    out.spell=values
  end)
  pcall(function()
    local values={};for i=1,10 do values[i]='' end
    local arr=p.MusicComponent.MusicActors
    for i=1,#arr do
      local actor=unwrap(arr[i])
      if valid(actor) then
        local slot=tonumber(actor.MusicData.SlotIndex)
        local id=assetName(actor.MusicData.MusicId)
        if slot and slot>=0 and slot<10 and id~='' then values[slot+1]=id end
      end
    end
    out.music=values
  end)
  return out
end
local function sameSlots(actual,expected)
  if not actual then return false end
  for i=1,#expected do if (actual[i]or'')~=(expected[i]or'') then return false end end
  return true
end
-- Snapshot the dead pawn's complete original ItemData (inventory 2+3) while
-- its UE objects are still valid. Retake only once per pawn death.
local function captureDeathEquipment(p,address)
  if not p or not address or S.deathEquipmentTakenFor==address then return end
  S.deathEquipmentTakenFor=address
  S.deathEquipmentRestorePawn=nil;S.deathEquipmentFallback=nil;S.deathEquipmentAt=os.time()
  if S.deathEquipment then
    log('death equipment retained records='..#S.deathEquipment)
    return
  end
  S.deathEquipmentError=nil
  local ok,records=pcall(Inventory.snapshot,p)
  if S.livingEquipmentPawn==address and S.livingEquipment then
    ok=true;records=S.livingEquipment
  end
  if ok and type(records)=='table' then
    S.deathEquipment=records;S.deathEquipmentAt=os.time()
    log('death equipment snapshot records='..#records)
  else
    local reason=ok and'snapshot returned no record table'or tostring(records)
    S.deathEquipmentError=reason
    log('death equipment snapshot failed: '..reason)
  end
end
-- Snapshot restore has priority over the loadLoadout/lastEquipCommands
-- fallback. A failed restore keeps the snapshot and only clears presetPawn so
-- the existing fallback can run; it is never reported as a snapshot success.
local function restoreDeathEquipment(p,address)
  S.deathEquipmentTakenFor=nil
  if not S.deathEquipment or S.worldReload then return end
  if not(p.AbilitySystemComponent and p.AbilitySystemComponent.bGASInitilized)then return end
  if p.bIsDead then return end
  if os.time()-(S.deathEquipmentAt or 0)<3 then return end
  if not address or S.deathEquipmentRestorePawn==address then return end
  S.deathEquipmentRestorePawn=address
  local records=S.deathEquipment
  local ok,result,count=pcall(Inventory.restore,p,records)
  if ok and result then
    local restored=count or #records
    S.deathEquipment=nil;S.deathEquipmentError=nil;S.deathEquipmentFallback=nil
    S.deathEquipmentRestoredPawn=address
    S.livingEquipmentPawn=nil;S.livingEquipmentRevision=nil
    S.loadoutCount=restored;S.presetPawn=address
    log('death equipment restore '..tostring(restored)..' records')
    return
  end
  local reason=ok and'original inventory restore returned false'or tostring(result)
  S.deathEquipmentError=reason;S.deathEquipmentFallback=true
  S.presetPawn=nil
  log('death equipment restore failed ('..tostring(#records)..' records retained): '..reason)
end

local function tick()
  pcall(applySpeed)
  if S.travelUntil then
    local pc=require('UEHelpers').GetPlayerController()
    local ok,world=pcall(function()return pc and pc:GetWorld()end)
    local moved=ok and valid(world)and(not S.travelWorld or world:GetAddress()~=S.travelWorld)
    if not moved and os.time()<S.travelUntil then syncUmgBar();S.hasPlayer=false;S.sample='Waiting for original room load';return end
    S.travelUntil=nil;S.travelWorld=nil
  end
  local pc,p=player()
  S.hasPlayer=p~=nil
  if S.worldReload then
    local reload=S.worldReload
    local ready=p and p.AbilitySystemComponent and p.AbilitySystemComponent.bGASInitilized and S.hostReady and S.roomReady
    if ready then
      S.worldReload=nil
      if S.classSwitchPending then S.classSwitchPending.started=os.time() end
      if S.abilityPending then S.abilityPending.started=os.time() end
      pcall(clearStaleLoadingScreen)
      log('[RELOAD] ready room='..tostring(reload.room)..' class='..tostring(p.CharacterKey and p.CharacterKey.CharacterClass))
    elseif os.time()-reload.started>=90 then
      S.worldReload=nil
      local pending=S.classSwitchPending or S.abilityPending
      local detail='整图重载超时：未回到训练房间'
      S.classMismatch=true
      S.classSwitchPending=nil;S.abilityPending=nil
      if pending then
        if UI.completeDeferred(S,pending.receipt,false,'整图重载失败',detail) then S.action=detail end
      else
        S.uiError=detail;S.action=detail
        S.uiSequence=(S.uiSequence or 0)+1
        S.uiResult={id=S.uiSequence,kind='respawn',status='error',title='整图重载失败',detail=detail,error=detail}
      end
      log(detail)
    end
  end
  if not p then syncUmgBar();S.sample='Waiting for dungeon player';S.uiHp=0;S.uiMaxHp=0;return end
  if Inventory.writeEquipmentView and p.AbilitySystemComponent.bGASInitilized and S.equipmentViewPawn~=p:GetAddress() then
    if pcall(Inventory.writeEquipmentView,p)then S.equipmentViewPawn=p:GetAddress()end
  end
  if S.classSwitchPending and not S.worldReload and p.AbilitySystemComponent.bGASInitilized then
    local pending=S.classSwitchPending
    local actual=tonumber(p.CharacterKey.CharacterClass)
    S.uiActualClass=actual
    if actual==pending.choice then
      local detail='Selected original '..Classes.names[actual]..' is active'
      S.classSwitchPending=nil
      if UI.completeDeferred(S,pending.receipt,true,'职业已切换',detail) then S.action=detail end
      log(detail)
      S.abilityEquipped=nil;S.abilityEquippedClass=nil
      local classId=Classes.keys[actual]
      pcall(function()local text=abilityModelByClass[classId];if text then publishModel('panel-abilities.tsv',text)end;publishModel('panel-ability-slots.tsv',writeAbilitySlots(classId,false,true))end)
    elseif os.time()-pending.started>=12 then
      local wanted=pending.choice
      local wantedName=Classes.names[wanted]or tostring(wanted)
      local actualName=Classes.names[actual]or tostring(actual)
      local detail='职业切换未生效：所选 '..wantedName..'，游戏角色仍是 '..actualName
      S.classSwitchPending=nil;S.classMismatch=true
      if UI.completeDeferred(S,pending.receipt,false,'职业切换失败',detail) then S.action=detail end
      log(detail)
    end
  elseif p.AbilitySystemComponent.bGASInitilized then
    local actual=tonumber(p.CharacterKey.CharacterClass)
    if S.uiActualClass~=actual then
      S.uiActualClass=actual;S.classMismatch=nil
      if S.abilityEquippedClass and S.abilityEquippedClass~=Classes.keys[actual] then S.abilityEquipped=nil;S.abilityEquippedClass=nil end
      local classId=Classes.keys[actual]
      pcall(function()local text=abilityModelByClass[classId];if text then publishModel('panel-abilities.tsv',text)end;publishModel('panel-ability-slots.tsv',writeAbilitySlots(classId,false,true))end)
    end
  end
  if p.AbilitySystemComponent.bGASInitilized then
   if (S.abilityRecoveryAutoTick or 0)<=0 then
    S.abilityRecoveryAutoTick=1
    pcall(Recovery.unlockBuffSkills)
   else
    S.abilityRecoveryAutoTick=(S.abilityRecoveryAutoTick or 0)-1
   end
  end
  ensureGameInfoFallback(pc:GetWorld())
  local world=pc:GetWorld()
  local reloading=S.worldReload and S.worldReload.oldWorld and valid(world)and world:GetAddress()==S.worldReload.oldWorld
  if not S.hostReady and not reloading and worldHostsTraining(world)then
    local layersReady,layers=ensureHostLayers(pc)
    if layers and not layers.ready then
      local loaded=true
      for _,o in ipairs(layers.levels)do if not valid(o)or not o:IsLevelLoaded()then loaded=false;break end end
      if loaded or os.time()-layers.started>=20 then
        layers.ready=true;layersReady=true
        log('[HOST] layers ready='..tostring(loaded))
      else
        S.action='正在加载船长藏身处场景层'
      end
    end
    if layersReady and S.gameInfoFallbackInstalled and os.time()>=(S.hostRetryAt or 0)then
      local target=S.pendingRoom or DEFAULT_ROOM
      local monster=S.pendingRoomSpawn
      S.executingReceipt=S.pendingRoomReceipt
      local okEnter,enterError=pcall(function()
        if monster then Switch.select(monster,{mode='room',module=target})else Switch.enterRoom(target)end
      end)
      S.executingReceipt=nil
      if okEnter then
        S.hostReady=true;S.pendingRoom=nil;S.pendingRoomSpawn=nil;S.pendingRoomReceipt=nil
        log('[HOST] ready target='..target)
        S.action='仪式间已就绪'
      else
        S.hostRetryAt=os.time()+2
        log('[HOST] enter retry '..tostring(enterError))
      end
    end
  end
  local name=p:GetFullName();local address=p:GetAddress();local hp,max,a=health(p)
  local playerDead=p.bIsDead==true or (hp~=nil and tonumber(hp)<=0)
  if not playerDead and hp and hp>0 and p.AbilitySystemComponent.bGASInitilized and not S.deathEquipment and not S.replayPending then
    local revision=Inventory.revision(p)
    if S.livingEquipmentPawn~=address or S.livingEquipmentRevision~=revision then
      local snapshotOk,records=pcall(Inventory.snapshot,p)
      if snapshotOk then
        S.livingEquipment=records;S.livingEquipmentPawn=address;S.livingEquipmentRevision=revision
      else log('living equipment snapshot failed: '..tostring(records))end
    end
  end
  if playerDead then
    local snapshotOk,snapshotError=pcall(captureDeathEquipment,p,address)
    if not snapshotOk then log('death equipment snapshot tick failed: '..tostring(snapshotError))end
  end
  if playerDead and not S.playerDeathHandled then
    S.presetPawn=nil
    if S.repeatTraining then
      S.playerDeathHandled=true
      S.playerDeathAt=os.time()
      S.deathFailure=false
      S.playerDeathMonster=S.selectedMonster or S.activeMonster
      S.playerDeathRoom=S.bossRoom
      log('[RESET] player death; waiting for original respawn, room='..tostring(S.playerDeathRoom)..' monster='..tostring(S.playerDeathMonster))
    elseif not S.deathFailure then
      S.deathFailure=true
      S.action='Player died; Endless training is off, restart the process';log(S.action)
    end
  end
  if S.playerDeathHandled and not S.replayPending and not playerDead and hp and hp>0 and S.playerDeathAt and os.time()-S.playerDeathAt>=3 then
    S.playerRestartPending=true;S.playerRestartRoom=S.playerDeathRoom;S.playerRestartMonster=S.playerDeathMonster or S.selectedMonster
    S.playerDeathHandled=nil;S.playerDeathAt=nil
    S.restartMonster=nil;S.replayPending=true
    log('[RESET] player revived in place; restarting current room monster='..tostring(S.playerRestartMonster))
  end
  if S.pawnAddress~=address then
    Positions.captureEntry(p,Positions.snapshot(p).world..'|world-entry','observed-world-entry')
    -- Old UE handles belong to the old pawn. Never remove unrelated native effects.
    local previous=S.pawnAddress;S.pawnAddress=address
    if S.guardState and S.guardState.address~=address then S.guardState=nil end
    log('local pawn='..name)
    S.inventoryCaptured=nil;S.presetPawn=nil;S.loadoutCount=0
    if previous and S.repeatTraining then
      local deathRestart=S.playerDeathHandled
      S.victoryAt=nil;S.observedMonster=nil
      clearMonsters();S.monsters={};S.spawnStage=nil
      if deathRestart then
        S.playerRestartPending=true;S.playerRestartRoom=S.playerDeathRoom;S.playerRestartMonster=S.playerDeathMonster or S.selectedMonster
        S.playerDeathHandled=nil;S.playerDeathAt=nil
        S.restartMonster=nil
        log('[RESET] original respawn detected; room='..tostring(S.playerDeathRoom)..' monster='..tostring(S.playerRestartMonster))
      else
        S.restartMonster=S.playerDeathMonster or S.selectedMonster
      end
      S.replayPending=true
    end
  end
  local actualClass=tonumber(p.CharacterKey.CharacterClass)

  if p.AbilitySystemComponent.bGASInitilized and not S.worldReload and actualClass and S.abilityPending and S.abilityPending.class==actualClass then
    local pending=S.abilityPending
    local snapshot=nativeAbilitySnapshot(p)
    local allMatch=true
    if pending.categories then
      for cat,expectedSlots in pairs(pending.categories)do
        if not(snapshot[cat] and sameSlots(snapshot[cat],expectedSlots))then
          allMatch=false
          log('ABILITY-MISMATCH '..cat..' expected='..table.concat(expectedSlots,'|')..' actual='..table.concat(snapshot[cat]or{},'|'))
        end
      end
    else
      allMatch=snapshot[pending.category]~=nil and sameSlots(snapshot[pending.category],pending.expected)
      if not allMatch then
        log('ABILITY-MISMATCH '..tostring(pending.category)..' expected='..table.concat(pending.expected or{},'|')..' actual='..table.concat(snapshot[pending.category]or{},'|'))
      end
    end
    if allMatch and pending.categories then
      S.abilityPending=nil
      pcall(publishModel,'panel-ability-slots.tsv',writeAbilitySlots(Classes.keys[actualClass],false,true))
      local detail='技能、天赋、法术等已按配置由原版初始化生效。'
      if UI.completeDeferred(S,pending.receipt,true,'能力已由原版初始化生成',detail)then S.action=detail end
      log(S.action)
    elseif allMatch then
      S.abilityPending=nil
      if UI.completeDeferred(S,pending.receipt,true,'能力已由原版初始化生成',ABILITY_NAMES[pending.category]..' 槽位与原版职业行一致。') then
        S.action=ABILITY_NAMES[pending.category]..' 已由原版初始化生成（本轮已重载）'
      end
      log(S.action)
    elseif os.time()-pending.started>=20 then
      local detail=pending.categories and'重载后原版未生成预期的技能、天赋或法术槽位；本轮没有做任何手动授予。'or('重载后原版未生成预期的'..ABILITY_NAMES[pending.category]..'槽位；本轮没有做任何手动授予。')
      S.abilityPending=nil
      if UI.completeDeferred(S,pending.receipt,false,'原版初始化未生效',detail) then S.action=detail end
      log(detail)
    end
  end
  if not S.inventoryCaptured and p.AbilitySystemComponent.bGASInitilized and hp and hp>0 then
    local names=Inventory.capture(p);S.inventoryCaptured=true
    publishModel('panel-items.tsv',(UI.writeItems(names)))
    if not Switch.phase or Switch.phase=='idle'or Switch.phase=='adopted'then
      S.action='Original '..Classes.names[p.CharacterKey.CharacterClass]..' ready; '..#p.EquipmentComponentV2:GetEquippedItemInfos()..' equipped items'
    end
    local saved=Inventory.loadLoadout(p)
    if saved then S.loadoutCount=#saved;S.characterResetBaselineDirty=true;if S.repeatTraining then S.replayPending=true end end
  end
  if p.AbilitySystemComponent.bGASInitilized and hp and hp>0 and (S.characterResetBaselineDirty or not S.characterResetBaseline or S.characterResetBaseline.address~=address) then
    S.characterResetBaselineDirty=nil
    captureCharacterResetBaseline(p)
  end
  if S.guard and p.AbilitySystemComponent.bGASInitilized then S.guardState=Guard.enable(p,S.guardState)end
  if S.playerRestartPending and p.AbilitySystemComponent.bGASInitilized and hp and hp>0 and not p.bIsDead then
    local room=S.playerRestartRoom;local monster=S.playerRestartMonster or S.selectedMonster
    S.playerRestartPending=nil
    local current=Switch.current
    if current and current.mode=='current'and room then
      local ok,e=pcall(Switch.enterRoom,room)
      if ok then S.restartNearbyAfterRoom=monster else log('[RESET] current room restart failed '..tostring(e))end
    elseif current and current.record then
      local ok,e=pcall(Switch.refresh)
      if ok then log('[RESET] restarting original encounter '..monster)
      else log('[RESET] current room restart failed '..tostring(e))end
    elseif room then
      local ok,e=pcall(Switch.enterRoom,room)
      if not ok then log('[RESET] current room restart failed '..tostring(e))end
    end
  end
  if S.restartNearbyAfterRoom and S.roomReady and not Switch.pending then
    local monster=S.restartNearbyAfterRoom
    S.restartNearbyAfterRoom=nil
    local ok,e=pcall(Switch.select,monster,{mode='current'})
    if not ok then log('[RESET] nearby restart failed '..tostring(e))end
  end
  if not playerDead and hp and hp>0 and not p.bIsDead then
    local tickOk,tickError=pcall(restoreDeathEquipment,p,address)
    if not tickOk then log('death equipment restore tick failed: '..tostring(tickError))end
  end
  local deathEquipmentPending=S.deathEquipment and not S.deathEquipmentFallback
  if S.replayPending and not deathEquipmentPending and p.AbilitySystemComponent.bGASInitilized and hp and hp>0 and not p.bIsDead then
    -- Restore only this original class's complete, build-pinned record set.
    -- The same pawn retains its bag on reset; a new pawn restores once.
    if S.presetPawn~=address then
      local records=Inventory.loadLoadout(p)
      if records then
        local ok,e=pcall(Inventory.restore,p,records)
        if not ok then S.action='Loadout restore failed: '..tostring(e);S.replayPending=nil;log(S.action);return end
        S.loadoutCount=#records;S.action='Loadout restored: '..#records..' records';log(S.action)
      end
      S.presetPawn=address
      local replayed=0
      for _,raw in pairs(S.lastEquipCommands or {})do
        local ran,ok2,e2=pcall(execute,raw)
        if not ran then e2=ok2;ok2=false end
        if ok2 then replayed=replayed+1 else log('[RESET] replay equip failed: '..tostring(e2))end
      end
      if replayed>0 then
        local n=Inventory.saveLoadout(p)
        S.loadoutCount=n;S.action='Loadout restored + replayed '..replayed..' equipment';log(S.action)
      end
      S.characterResetBaselineDirty=true
    end
    local key=S.restartMonster
    S.replayPending=nil;S.restartMonster=nil
    S.playerDeathHandled=nil;S.playerDeathMonster=nil;S.playerDeathRoom=nil
    if key then
      local spawned,spawnError=pcall(command,'spawn '..key)
      if not spawned then log('[RESET] replay spawn failed: '..tostring(spawnError))end
    elseif os.time()>=(S.actionUntil or 0)then S.action='Original player restored; training choices retained'end
  end
  hp,max=health(p)
  S.sample=string.format('HP %.1f / %.1f | original immune=%s',tonumber(hp)or -1,tonumber(max)or -1,tostring(Guard.has(p)))
  S.uiHp=hp;S.uiMaxHp=max
  if S.infiniteStackables and S.inventoryCaptured then pcall(Inventory.infinite,p) end
  local positionReady,canPosition=pcall(Switch.canResetPositions,p);S.uiCanResetPosition=positionReady and canPosition
  -- Observe original death only. Training orchestration never writes monster HP.
  local m=_G.__NATIVE_TRAINING_MONSTER
  S.uiMonsterHp=nil;S.uiMonsterMaxHp=nil
  local mh,mm
  if valid(m)and valid(m.AbilitySystemComponent)and m.AbilitySystemComponent.bGASInitilized then mh,mm=health(m)end
  syncUmgBar(m,mh,mm)
  if not S.spawnStage and mh and mm and mm>0 then
    S.uiMonsterHp=mh;S.uiMonsterMaxHp=mm
    if mh>0 then S.observedMonster=m:GetAddress()
    elseif S.repeatTraining and S.observedMonster==m:GetAddress() and not S.victoryAt and not S.deathFailure then
      S.victoryAt=os.time()+5;S.action='Original monster defeated; next round in 5 seconds';log(S.action)
    end
  end
  if S.victoryAt and not S.repeatTraining then S.victoryAt=nil end
  if S.victoryAt and os.time()>=S.victoryAt and hp and hp>0 and not p.bIsDead and not S.deathFailure then command('reset')end
end
local function request(raw)ExecuteInGameThread(function()execute(raw);publish()end)end
-- External command bridge only; no gameplay key bindings are installed.
S.dispatch=function(raw)request(raw)end
S.tickHandler=Scheduler.onTick(function()
  local queued=Mailbox.take(S.lastCommandId)
  if not queued then return end
  S.lastCommandId=queued.id
  Mailbox.ack(queued.id,true,'started')
  local ran,ok,e=pcall(execute,queued.text,queued.id)
  if not ran then e=ok;ok=false end
  pcall(Mailbox.ack,queued.id,ok,e)
  pcall(publish)
end)
log('command tick handler installed')
pcall(publish)
-- Gameplay hotkeys are intentionally disabled. Panel/guard/recovery functions
-- remain available through the Qt UI and command bridge.
if S.controlTimer then Scheduler.cancel(S.controlTimer)end
S.controlTimer=Scheduler.loop(1000,function()
  if S.generation~=generation then return true end
  if S.druidLifecycle then
    if S.druidLifecycle.lastStage and S.druidLifecycle.lastStage~=S.druidLifecycleStage then
      S.druidLifecycleStage=S.druidLifecycle.lastStage;log('druid lifecycle stage='..tostring(S.druidLifecycleStage))
    end
    if S.druidLifecycle.lastError and S.druidLifecycle.lastError~=S.druidLifecycleError then
      S.druidLifecycleError=S.druidLifecycle.lastError;log('druid lifecycle error: '..tostring(S.druidLifecycleError))
    end
    if S.druidLifecycle.lastContextError and S.druidLifecycle.lastContextError~=S.druidLifecycleContext then
      S.druidLifecycleContext=S.druidLifecycle.lastContextError;log('druid lifecycle context: '..tostring(S.druidLifecycleContext))
    end
    if S.druidLifecycle.lastObservation and S.druidLifecycle.lastObservation~=S.druidLifecycleObservation then
      S.druidLifecycleObservation=S.druidLifecycle.lastObservation;log('druid lifecycle observe: '..tostring(S.druidLifecycleObservation))
    end
  end
  local ok,e=pcall(tick);if not ok then S.sample=tostring(e)end
  local published,err=pcall(publish);if not published then log('state publish failed: '..tostring(err))end
  return false
end)
if S.autoHealTimer then Scheduler.cancel(S.autoHealTimer)end
S.autoHealTimer=Scheduler.loop(1000,function()
  if S.autoHeal then pcall(autoHeal)end
  return false
end)
-- Wait for the lobby before opening the game's authored test World.
Scheduler.loop(1000,function()
  if S.hostReady or S.worldReload then return S.hostReady end
  local pc=FindFirstOf('PlayerController')
  if not valid(pc)then return false end
  local world=select(2,pcall(function()return pc:GetWorld()end))
  if worldHostsTraining(world)then return true end
  if not worldIsLobby(world)then return false end
  if os.time()<(S.hostLoadAt or 0)then return false end
  S.hostLoadAt=os.time()+10
  log('[HOST] loading '..HOST_PATH)
  pcall(loadHostWorld)
  return false
end)
publish()
local run,e=package.loadlib(OUT..BuildProfile.gui,'darkerlab_training_gui_start')
startGui=run
if run then log('headless training bridge ready; Qt UI only')else log('Qt training launcher load failed: '..tostring(e))end
log('controls loaded; Qt UI only; no gameplay hotkeys; original-only combat')

end
make_Panel()
