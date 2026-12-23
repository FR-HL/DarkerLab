-- TrainingCamp owns one Lua state: keep callbacks and Unreal access on its game thread.
-- There is no polling pump: every callback is a one-shot engine event scheduled
-- for the next due time and rescheduled only by that event.
local existing=rawget(_G,'__DARKERLAB_SCHEDULER')
if existing then return existing end
assert(type(ExecuteInGameThreadWithDelay)=='function','Game-thread one-shot timer API unavailable')
assert(type(IsInGameThread)=='function','Game-thread check API unavailable')
local originalDispatch=ExecuteInGameThread
local Q={active={}}
function Q.dispatch(fn)
 assert(type(fn)=='function','Expected callback')
 if IsInGameThread() then return fn() end
 return originalDispatch(fn)
end
local tickers={}
local tickHandlers={}
local function runTickHandlers()
 local handlers={}
 for fn in pairs(tickHandlers)do handlers[#handlers+1]=fn end
 for _,fn in ipairs(handlers)do
  local ok,err=pcall(fn)
  if not ok then print('[TRAINING-SCHEDULER] tick handler failed: '..tostring(err)) end
 end
end
local scheduleTimer
scheduleTimer=function(handle,state)
 state.token=(state.token or 0)+1
 local token=state.token
 ExecuteInGameThreadWithDelay(state.delay,function()
  if not state.active or state.token~=token or tickers[handle]~=state then return end
  local ok,finished=pcall(state.fn)
  if not ok then
   print('[TRAINING-SCHEDULER] stopped timer '..tostring(handle)..': '..tostring(finished))
   state.active=false;tickers[handle]=nil;Q.active[handle]=nil
  elseif finished==true then
   state.active=false;tickers[handle]=nil;Q.active[handle]=nil
  elseif state.active and tickers[handle]==state then
   scheduleTimer(handle,state)
  end
  pcall(runTickHandlers)
 end)
end
function Q.cancel(handle)
 if not Q.active[handle] then return false end
 Q.active[handle]=nil
 local state=tickers[handle]
 if state then
  state.active=false;state.token=(state.token or 0)+1;tickers[handle]=nil
  return true
 end
 if type(CancelDelayedAction)=='function' then return CancelDelayedAction(handle) end
 return false
end
function Q.onTick(fn)
 assert(type(fn)=='function','Expected tick callback')
 tickHandlers[fn]=true
 return fn
end
function Q.loop(delay,fn)
 assert(type(delay)=='number' and delay>=1 and type(fn)=='function','Invalid training timer')
 local handle={}
 local state={fn=fn,delay=delay,active=true}
 tickers[handle]=state;Q.active[handle]=true
 scheduleTimer(handle,state)
 return handle
end
-- This mod has its own Lua environment. Existing probes use these same entrypoints.
_G.__DARKERLAB_SCHEDULER=Q
_G.LoopAsync=Q.loop
_G.ExecuteInGameThread=Q.dispatch
print('[TRAINING-SCHEDULER] one-shot game-thread timers installed')
return Q
