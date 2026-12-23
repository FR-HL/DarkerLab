-- In-process bridge to gui.dll. No command/state files.
local ROOT = assert(os.getenv("DARKERLAB_ROOT"), "DARKERLAB_ROOT is not set")
local GUI_DLL = ROOT .. "/src/build/output/native/gui.dll"
local M = { runtime = ROOT .. "/runtime/" }

local function bind(dll, name)
  local fn, err = package.loadlib(dll, name)
  if not fn then error("bridge export " .. name .. ": " .. tostring(err)) end
  return fn
end

local takeRaw = bind(GUI_DLL, "darkerlab_bridge_take_command")
local ackRaw = bind(GUI_DLL, "darkerlab_bridge_ack")
local publishStateRaw = bind(GUI_DLL, "darkerlab_bridge_publish_state")
local publishModelRaw = bind(GUI_DLL, "darkerlab_bridge_publish_model")
local lastAckRaw = bind(GUI_DLL, "darkerlab_bridge_last_ack")

function M.readAck() return tonumber(lastAckRaw()) or 0 end

function M.take(lastId)
  local id, text = takeRaw()
  id = tonumber(id)
  if not id or not text then return nil end
  if id <= (lastId or 0) then return nil end
  return { id = id, text = text }
end

function M.ack(id, ok, err)
  ackRaw(id, ok and "ok" or "error", err or "")
end

function M.publishState(values)
  publishStateRaw(values)
end

function M.publishModel(name, text)
  publishModelRaw(name, text)
end


return M
