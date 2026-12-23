local ROOT=assert(os.getenv('DARKERLAB_ROOT'),'DARKERLAB_ROOT is not set')
local function scriptsDir()
  local game=os.getenv('DARKERLAB_GAME_PATH')
  assert(game and game~='','DARKERLAB_GAME_PATH is required when __DARKERLAB_MOD_DIR is not set')
  return (game:gsub('\\','/'):gsub('/+$',''))..'/DungeonCrawler/Binaries/Win64/ue4ss/Mods/TrainingCamp/scripts/'
end
local MOD_DIR=assert(_G.__DARKERLAB_MOD_DIR or scriptsDir())
local Runtime=dofile(MOD_DIR..'runtime.lua')
_G.__DARKERLAB_GAME_ROOT=Runtime.gameRoot
_G.__DARKERLAB_MOD_DIR=MOD_DIR
local Scheduler=dofile(MOD_DIR..'scheduler.lua')
local LoopAsync=Scheduler.loop
local ExecuteInGameThread=Scheduler.dispatch
do
  local ok,err=pcall(function()
    local Mods=dofile(MOD_DIR..'mods.lua')
    Mods.install({mode='training',root=Runtime.root,modDir=MOD_DIR,scheduler=Scheduler,runtime=Runtime,gameVersion=Runtime.gameVersion,log=print})
  end)
  if not ok then print('[MODS] loader unavailable: '..tostring(err)) end
end
local PATHS=assert(Runtime.adapt and Runtime.adapt.paths,'adapt/profile.lua paths missing')
local GM='?game='..PATHS.tutorialGameMode
local function P(s) print('[CAMP] '..s) end
_G.__AI_PAUSED=true

local function loadMapPath(path)
  _G.__LAST_MAP=path:match('([^/]+)$')
  ExecuteInGameThread(function()
    pcall(function()
      local pc=FindFirstOf('PlayerController')
      if pc then
        pc:SwitchLevel(path..'?Name=Player?AccountId=1'..GM)
        P('loadMap '..path)
      end
    end)
  end)
end

_G.P=P
_G.loadMapPath=loadMapPath
_G.LoopAsync=LoopAsync
_G.ExecuteInGameThread=ExecuteInGameThread

local started,fixed,switched=os.clock(),false,false
LoopAsync(250,function()
  local ok,err=pcall(function()
    if not fixed then
      for _,object in ipairs(FindAllOf('LoginWidget') or{}) do
        local okValue,value=pcall(function() return object.LoginState end)
        if okValue and value==2 then
          pcall(function() object.LoginState=17 end)
          P('login fix 2->17')
          fixed=true
          break
        end
      end
    end
    if fixed and not switched and os.clock()-started>5 then
      local pc=FindFirstOf('PlayerController')
      local inLogin=false
      pcall(function()
        local world=FindFirstOf('World')
        if world then inLogin=tostring(world:GetFullName()):find('Login',1,true)~=nil end
      end)
      if pc and inLogin then
        local okSwitch,result=pcall(function()
          pc:SwitchLevel(PATHS.lobbyMap..'?Name=Player?AccountId=1')
        end)
        P('lobby switch: '..tostring(okSwitch)..' '..tostring(result))
        switched=true
      end
    end
  end)
  if not ok then P('loop err: '..tostring(err)) end
  return switched or (os.clock()-started>60)
end)

local function bootPanel()
  local pc=FindFirstOf('PlayerController')
  if not pc or not pc.Pawn then LoopAsync(1000,bootPanel);return end
  local built,result=pcall(function() return Runtime.load('runtime_data').build() end)
  if not built then P('runtime asset build failed: '..tostring(result));return true end
  local panelOK,panelError=pcall(Runtime.load,'panel')
  if not panelOK then P('native training panel load error: '..tostring(panelError))end
  return true
end
LoopAsync(1000,bootPanel)
P('TrainingCamp v3 loaded')
