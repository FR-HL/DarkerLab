-- Presentation only: no Unreal calls, gameplay writes or encounter selection.
local U={}
local data=_G.__DARKERLAB_RUNTIME_DATA and _G.__DARKERLAB_RUNTIME_DATA.ui or{classes={},items={},monsters={},property_pools={}}
U.data=data
local function clean(value)return tostring(value or''):gsub('[\t\r\n]',' ')end
local terms=U.data.terms or{}
local short={["次级首领怪物"]="次级首领",["首领怪物"]="首领",["普通怪物"]="普通",["普通级别"]="普通",["精锐级别"]="精英",["梦魇级别"]="噩梦",["Type.Monster.Class.Boss"]="首领",["Type.Monster.Class.SubBoss"]="次级首领",["Type.Monster.Class.Normal"]="普通",["Type.Monster.Grade.Common"]="普通",["Type.Monster.Grade.Elite"]="精英",["Type.Monster.Grade.Nightmare"]="噩梦"}
local function term(value)
 local text=terms[value]or value
 return short[text]or text
end
function U.monsterType(value)
 value=tostring(value or'');return value,term(value)
end
function U.grade(value)
 value=tostring(value or'');return value,term(value)
end
function U.writeMonsters(catalog)
 local ids={};for id in pairs(catalog.records)do ids[#ids+1]=id end;table.sort(ids)
 local out={'DARKERLAB_MONSTERS_V2'}
 for _,id in ipairs(ids)do
  local r=catalog.records[id];local native=U.data.monsters and U.data.monsters[id];local name=native and native.name or r.name;local _,kind=U.monsterType(r.class_type);local _,grade=U.grade(r.grade)
  local scene=r.modules and r.modules[1]and catalog.modules[r.modules[1]]
  local sceneName=scene and tostring(scene.name):gsub('（Text_.-）$','')or''
  out[#out+1]=table.concat({clean(id),clean(name),kind,grade,scene and'1'or'0',clean(sceneName),name~=id and'1'or'0'},'\t')
 end
 return table.concat(out,'\n')..'\n',#ids
end
local function rowsText(header,rows)
 local out={header}
 for _,row in ipairs(rows)do local values={};for i,v in ipairs(row)do values[i]=clean(v)end;out[#out+1]=table.concat(values,'\t')end
 return table.concat(out,'\n')..'\n',#rows
end
function U.writeClasses(ids)
 local rows={};for i,id in ipairs(ids or{})do local r=U.data.classes[id];rows[#rows+1]={id,r and r.name or id,tostring(i),r and r.name~=id and'1'or'0'}end
 return rowsText('DARKERLAB_CLASSES_V2',rows)
end
function U.writeItems(names)
 local ids,seen={},{};for id in pairs(U.data.items or{})do ids[#ids+1]=id;seen[id]=true end
 for _,id in ipairs(names or{})do if not seen[id]then ids[#ids+1]=id end end
 table.sort(ids,function(a,b)local ar=U.data.items[a]or{};local br=U.data.items[b]or{};if tostring(ar.name)~=tostring(br.name)then return tostring(ar.name)<tostring(br.name)end;if tostring(ar.rarity)~=tostring(br.rarity)then return tostring(ar.rarity)<tostring(br.rarity)end;return a<b end)
 local rows={};for _,id in ipairs(ids)do local r=U.data.items[id];local rarity=r and r.rarity or'';rows[#rows+1]={id,r and r.name or id,r and r.properties and r.properties.ItemType or'',r and r.name~=id and'1'or'0',rarity,r and r.variant_family or id,tostring(r and r.secondary_pool_count or 0),U.data.rarity_names and U.data.rarity_names[rarity]or rarity,r and r.slot_type or'',table.concat(r and r.secondary_pool_ids or{},'|')}end
 return rowsText('DARKERLAB_ITEMS_V2',rows)
end
function U.writePropertyPools()
 local ids={};for id in pairs(U.data.property_pools or{})do ids[#ids+1]=id end;table.sort(ids)
 local rows={}
 for _,id in ipairs(ids)do local pool=U.data.property_pools[id]
  for _,entry in ipairs(pool.entries or{})do local p=entry.property or{}
   rows[#rows+1]={id,p.property_id or'',p.name_cn or'',p.minimum_raw or'',p.maximum_raw or''}
  end
 end
 return rowsText('DARKERLAB_POOLS_V2',rows)
end
function U.friendlyError(raw)
 raw=tostring(raw or'')
 local rules={
  {'No walkable','附近没有合适落点','请稍微移动到开阔位置后重试；不会自动传送。'},
  {'navigation','场地导航尚未准备好','本轮没有完成切换，具体原因见「运行日志」。'},
  {'Navigation','场地导航尚未准备好','本轮没有完成切换，具体原因见「运行日志」。'},
  {'not mapped','暂无对应原版场地','请选择“原地刷新怪物”进行训练。'},
  {'already in progress','正在准备上一轮','请等待当前操作完成。'},
  {'World changed','房间已变化','上一次准备已取消，请重新选择训练。'},
  {'GameInfo','会话依赖尚未就绪','请等待训练房间加载完成。'},
  {'death failure','需要重新启动','上次原版死亡流程异常，请保留日志并重新启动离线副本。'},
  {'loadout','配装暂不可恢复','请先为当前职业保存一套配装。'},
  {'before refresh','尚无可重开的训练','先选择目标并点击开始训练。'},
  {'双手武器不能和副手同时装备','双手武器与副手冲突','请先卸下副手，或改用单手主手。'},
  {'当前主手是双手武器','当前主手是双手武器','不能装备副手；请先换单手主手再试。'},
  {'无法把角色或怪物移回原位','位置重置失败','角色或怪物可能被挡住了，请走开一点或重新进入训练场后再试。'},
  {'角色或怪物没有回到记录的位置','位置重置失败','没有回到记录的位置，请重新进入训练场后再试。'},
 }
 for _,r in ipairs(rules)do if raw:find(r[1],1,true)then return r[2],r[3]end end
 return'操作未完成','具体原因见「运行日志」。'
end
local sceneKinds={room='room',['boss-room']='room',['boss-monster']='encounter',['switch-scene']='encounter',spawn='encounter',switch='encounter',reset='encounter'}
local function currentReceipt(state,r)
 if not r then return false end
 if r.requestId~=nil then return state.uiReceipt==r end
 return state.uiResult==r
end
local function scenePending(r)
 r.status='pending'
 if sceneKinds[r.kind]=='room'then
  r.title='正在载入训练房间';r.detail='请等待角色与房间准备完成。'
 else
  r.title='正在准备训练';r.detail='请等待训练对象准备完成。'
 end
end
function U.beginCommand(state,raw,requestId)
 state.uiSequence=(state.uiSequence or 0)+1;state.uiError=nil
 local kind=raw:match('^(%S+)')or raw
 local r={id=state.uiSequence,requestId=requestId,kind=kind,status='running',raw=raw}
 state.uiResult=r
 if requestId~=nil then state.uiReceipt=r end
 return r
end
function U.completeDeferred(state,r,ok,title,detail,rawError)
 if not currentReceipt(state,r)or r.status~='pending'then return false end
 r.status=ok and'ok'or'error';r.title=title;r.detail=detail;r.error=not ok and(rawError or detail)or nil
 if state.uiResult==r then state.uiError=r.error end
 return true
end
local function settleScene(state,r,phase,raw,generation)
 if not r or r.status~='pending'or not r.generation then return end
 if phase=='idle'and generation>r.generation then
  U.completeDeferred(state,r,false,'训练准备已取消','房间已变化，请重新选择训练。',raw)
 elseif generation==r.generation then
  if phase=='blocked'or phase=='error'then
   local why,detail=U.friendlyError(raw)
   U.completeDeferred(state,r,false,'训练未开始',why..'。'..detail,raw)
  elseif phase=='room_ready'and sceneKinds[r.kind]=='room'then
   if r.kind=='boss-room'then
    U.completeDeferred(state,r,true,'首领房已载入','房间里还没有生成首领；选好怪物后逐只生成。')
   else
    U.completeDeferred(state,r,true,'训练房间已载入','角色已准备完成。')
   end
  elseif sceneKinds[r.kind]=='encounter'then
   if phase=='ready'then
    U.completeDeferred(state,r,true,'训练对象已生成','重置位置可让玩家与当前训练怪回到初始位置。')
   elseif phase=='ready_with_warning'then
    U.completeDeferred(state,r,true,'训练对象已生成，但后续清理有异常',raw)
   end
  end
 end
end
function U.trainingPhase(state,phase,raw,generation,owner)
 -- Only a fresh start can bind a receipt; terminal events cannot claim ownership.
 local latest=state.uiSceneGeneration
 if phase=='loading_scene'then
  if latest and generation<=latest then return end
  state.uiSceneGeneration=generation
  if currentReceipt(state,owner)and sceneKinds[owner.kind]and not owner.generation and(owner.status=='running'or owner.status=='pending')then
   owner.generation=generation;scenePending(owner)
  end
 elseif phase=='idle'and(not latest or generation>latest)then
  state.uiSceneGeneration=generation
 end
 if not latest or generation>=latest then state.uiTrainingPhase=phase;state.uiTrainingRaw=raw end
 if phase=='loading_scene'then return end
 local receipt,result=state.uiReceipt,state.uiResult
 settleScene(state,receipt,phase,raw,generation)
 if result~=receipt then settleScene(state,result,phase,raw,generation)end
end
function U.finishCommand(state,r,ok,error)
 if not currentReceipt(state,r)or(r.status~='running'and r.status~='pending')then return end
 if not ok then
  r.status='error';r.error=tostring(error);r.title,r.detail=U.friendlyError(error)
  if state.uiResult==r then state.uiError=r.error end
  return
 end
 local ability=state.abilityPending and state.abilityPending.receipt==r
 local career=state.classSwitchPending and state.classSwitchPending.receipt==r
 if ability or career then
  r.status='pending';r.title=ability and'正在等待能力加载'or'正在等待职业切换';r.detail=state.action;return
 end
 if sceneKinds[r.kind]then
  if r.status=='running'then scenePending(r)end
  return
 end
 r.status='ok'
 if r.kind=='speed'then
  local who,pv,mv=r.raw:match('^speed%s+(%a+)%s+([%d%.]+)%s*([%d%.]*)$')
  r.title='速度已设置'
  if who=='both'and mv~=''then r.detail='玩家 '..pv..'，怪物 '..mv..'（1.0 为正常速度）。'
  else r.detail=r.raw:gsub('^speed%s*','')..'（1.0 为正常速度）。'end
 elseif r.kind=='ability'then r.title='能力已处理';r.detail=state.action or r.raw
 elseif r.kind=='guard'then r.title=state.guard and'无敌免伤已开启'or'无敌免伤已关闭';r.detail='已核对原版免伤状态。'
 elseif r.kind=='autoheal'then r.title=state.autoHeal and'自动回复已开启'or'自动回复已关闭';r.detail='开启后每秒恢复 50 点生命。'
 elseif r.kind=='autorecover'then r.title=state.autoRecover and'自动恢复攻击已开启'or'自动恢复攻击已关闭';r.detail='只在攻击卡住时自动尝试恢复，不会跳过技能冷却。'
 elseif r.kind=='monster-healthbar'then r.title=state.monsterHealthBar and'怪物血量条已开启'or'怪物血量条已关闭';r.detail='只改变游戏内怪物名字、血量、血条和外框的显示，不改变战斗血量。'
 elseif r.kind=='clear'then r.title='训练怪与尸体已清理';r.detail='玩家背包保留。请选择目标后点击开始训练。'
 elseif r.kind=='reset-position'then r.title='位置已重置';r.detail=string.format('玩家与本组 %d 只训练怪已回位；血量和装备不变。',state.uiPositionReset and state.uiPositionReset.monsters or 0)
 elseif r.kind=='save-loadout'then r.title='配装已保存';r.detail='已保存当前职业的配装。'
 elseif r.kind=='apply-loadout'or r.kind=='load-loadout'then r.title='配装已穿戴';r.detail='已经换上这套配装。'
 elseif r.kind=='restore-loadout'then r.title='配装已放入背包';r.detail='已把保存记录中的缺失物品放入背包。'
 elseif r.kind=='reset-character'then r.title='角色状态已重置';r.detail='已清除临时技能、效果、冷却和动作锁；职业、装备、位置与怪物不变。'
 elseif r.kind=='recover-attack'then r.title='攻击状态已恢复';r.detail='已尝试结束卡住的攻击动作，没有跳过技能冷却。'
 elseif r.kind=='inventory-clear'then r.title='背包已清空';r.detail='已清除初始背包物品，主武器保留。'
 elseif r.kind=='equip-slot'then r.title='装备已穿戴';r.detail='已经换好所选装备。'
 elseif r.kind=='equip'then r.title='已放入背包';r.detail='请到原版背包手动穿戴。'
 elseif r.kind=='item'then r.title='物品已加入背包';r.detail='已添加到背包。'
 elseif r.kind=='repeat'then r.title=state.repeatTraining and'无限训练模式已开启'or'无限训练模式已关闭';r.detail=''
 elseif r.kind=='infinite'then r.title=state.infiniteStackables and'无限消耗品已开启'or'无限消耗品已关闭';r.detail='开启后消耗品数量不会减少。'
 elseif r.kind=='snapshot'then r.title='诊断快照已保存';r.detail='快照保存在本地输出目录。'
 elseif r.kind=='scene'then r.title='下次训练的场地已选择';r.detail=state.sceneMode=='original'and'开始训练时准备对应的首领房间。'or'开始训练时在原地刷新怪物。'
 else r.title='操作已完成';r.detail=''
 end
 if r.detail==''then r.detail=state.action or''end
end
function U.present(state,board)
 board=board or{};local phase=board.phase or'idle'
 local result=state.uiResult
 local receipt=state.uiReceipt
 local busy=board.pending~=nil or(result and result.status=='pending')or(receipt and receipt.status=='pending')or false
 local p={phase=phase,busy=busy,title='请选择训练目标',detail='选择怪物与场地后，点击开始训练。'}
 if not state.hasPlayer then p.title='训练状态';p.detail='选择目标后点击“进入训练房间”。'
 elseif state.deathFailure then p.title='需要重新启动';p.detail='上次原版死亡流程异常，当前训练已停止。'
 elseif state.uiError then p.title,p.detail=U.friendlyError(state.uiError)
 elseif phase=='blocked'then p.title,p.detail=U.friendlyError(state.action)
 elseif busy then
  local titles={loading_scene='正在准备场地',preparing_scene='正在准备原版运行环境',initializing='正在准备原版怪物'}
  p.title=titles[phase]or'正在准备训练';p.detail='请稍候，准备完成后会显示可训练状态。'
 elseif phase=='ready'or phase=='ready_with_warning'or(phase=='adopted'and board.current)then p.title='可以开始训练';p.detail='训练对象已准备好；具体机制仍以实测为准。'
 end
 if not busy and not state.uiError and phase~='blocked'then
  local raw=tostring(state.action or'')
  local confirmations={{'Saved original','当前职业配装已保存。'},{'Added to bag','已放入背包，请手动穿戴。'},{'Added to original bag','所选物品已添加到背包。'},{'Debug snapshot saved','诊断快照已保存。'},{'Heal:','生命已恢复。'},{'loadout restored','已把保存的配装放入背包。'},{'already matches','当前配装与保存记录一致。'}}
  for _,r in ipairs(confirmations)do if raw:find(r[1],1,true)then p.detail=r[2];break end end
  if p.detail==''and raw:find('^Auto heal:')then p.detail='已自动使用原版治疗效果。'end
 end
 if result and result.status=='ok'and result.title then p.title=result.title;p.detail=result.detail or'';if board.pending then p.detail=p.detail..' 训练仍在准备中。'end
 elseif result and result.status=='error'then p.title=result.title or'操作未完成';p.detail=result.detail or select(2,U.friendlyError(result.error))end
 p.canStart=state.hasPlayer==true and not busy and not state.deathFailure and state.gameInfoFallbackInstalled==true and (state.sceneMode~='room'or state.roomReady==true)
 p.canReset=p.canStart and board.current~=nil and board.current.record~=nil
 p.canClear=state.hasPlayer==true and(board.current~=nil or board.pending~=nil or #(board.retainedCorpses or{})>0)
 p.canResetPosition=state.hasPlayer==true and not busy and state.uiCanResetPosition==true
 p.hp=tonumber(state.uiHp)or 0;p.maxHp=tonumber(state.uiMaxHp)or 0
 p.monsterHp=tonumber(state.uiMonsterHp)or 0;p.monsterMaxHp=tonumber(state.uiMonsterMaxHp)or 0
 return p
end
function U.stateTable(state,board,record,classIndex,classKey)
 local p=U.present(state,board)
 local current=board and board.current
 local receipt=state.uiReceipt
 local active=current and current.record;local native=active and U.data.monsters and U.data.monsters[active.id]
 local adapt=(_G.__DARKERLAB_RUNTIME and _G.__DARKERLAB_RUNTIME.adapt)or{}
 local defaults=adapt.defaults or{}
 local classKeys=adapt.classKeys or{}
 local shownClass=tonumber(state.uiActualClass)or tonumber(classIndex)or tonumber(defaults.classId)or 0
 local shownClassKey=tostring(classKey or classKeys[shownClass]or shownClass)
 local classRecord=U.data.classes[shownClassKey]
 local values={schema='2',visible=state.visible and'1'or'0',has_player=state.hasPlayer and'1'or'0',busy=p.busy and'1'or'0',can_start=p.canStart and'1'or'0',
  status_title=p.title,status_detail=p.detail,can_reset=p.canReset and'1'or'0',can_reset_position=p.canResetPosition and'1'or'0',can_clear=p.canClear and'1'or'0',command_id=state.uiResult and tostring(state.uiResult.id)or'0',command_status=state.uiResult and state.uiResult.status or'',command_kind=state.uiResult and state.uiResult.kind or'',hp=string.format('%.1f',p.hp),max_hp=string.format('%.1f',p.maxHp),monster_hp=string.format('%.1f',p.monsterHp),monster_max_hp=string.format('%.1f',p.monsterMaxHp),guard=state.guard and'1'or'0',repeat_training=state.repeatTraining and'1'or'0',auto_heal=state.autoHeal and'1'or'0',auto_recover=state.autoRecover and'1'or'0',infinite_stackables=state.infiniteStackables and'1'or'0',room_ready=state.roomReady and'1'or'0',
  command_error=state.uiResult and state.uiResult.error or'',
  command_request_id=receipt and tostring(receipt.requestId)or'0',
  command_effect_status=receipt and receipt.status or'',
  command_effect_error=receipt and receipt.error or'',
  command_effect_kind=receipt and receipt.kind or'',
  command_effect_detail=receipt and receipt.detail or'',
  class_index=tostring(shownClass),class_name=classRecord and classRecord.name or shownClassKey,scene_mode=state.sceneMode or'current',boss_room=state.bossRoom or'',monster_id=state.selectedMonster or'',selected_monster=state.selectedMonster or'',
  active_name=native and native.name or(active and active.name)or'尚未开始',active_mode=current and current.mode or'',saved_items=tostring(state.loadoutCount or 0),
  monster_healthbar=state.monsterHealthBar and'1'or'0',
  panel_visible=state.panelVisible and'1'or'0',panel_request=tostring(state.panelRequest or 0),
  phase=p.phase,raw_action=state.action or'',raw_training=state.uiTrainingRaw or'',guard_actual=state.uiGuardActual==nil and'unknown'or(state.uiGuardActual and'1'or'0'),raw_sample=state.sample or'',gameinfo=state.gameInfoFallbackInstalled and'1'or'0',death_failure=state.deathFailure and'1'or'0',player_speed=string.format('%.1f',tonumber(state.playerSpeed)or 1),monster_speed=string.format('%.1f',tonumber(state.monsterSpeed)or 1),presets=state.uiPresets or''}
 return values,p
end
return U
