-- Simulated room for the Dereverb tests (loaded with dofile before the plugin).
-- Energy model: while the test plays, the room sits at Base + TestGain dB; after the cut it decays
-- exponentially (RT60). The mic meter and the loop meter smooth power with time constant Tau and only
-- publish a new value every Update seconds, like a real meter control.

Room = {rt = 0.9, floor = -70, base = -18, tau = 0.02, update = 0.03, talk = nil, meterName = "rms.1"}
local E = 0          -- room energy from the test (linear power)
local M, LM = 0, 0   -- smoothed meter power (mic, loop)
local lastPub = -1
local DT = 0.005

local function P(db) return 10 ^ (db / 10) end
local function Db(p) return 10 * math.log(math.max(p, 1e-20), 10) end

function TestOn()
  return not TestGain.mute.Boolean and (Room.sourceOn == nil or Room.sourceOn())
end

RoomTimer = Timer.New()
RoomTimer.EventHandler = function()
  local on = TestOn()
  local src = on and P(Room.base + TestGain.gain.Value) or 0
  if on then
    E = src
  else
    E = E * math.exp(-13.82 * DT / Room.rt)
  end
  local mic = E + P(Room.floor) + (Room.talk and P(Room.talk) or 0)
  local a = 1 - math.exp(-DT / Room.tau)
  M = M + a * (mic - M)
  LM = LM + a * ((on and P(TestGain.gain.Value) or 0) - LM)
  if Mock.clock - lastPub >= Room.update - 1e-9 then
    lastPub = Mock.clock
    Meter[Room.meterName].Value = Db(M)
    if LoopMeter then
      LoopMeter[Room.meterName].Value = Db(LM)
    end
  end
end
RoomTimer:Start(DT)

-- real Q-SYS: Controls["Block.name"] is nil when the embedded control does not exist (the mock would invent it)
do
  local mt = getmetatable(Controls)
  local old = mt.__index
  mt.__index = function(t, k)
    if type(k) == "string" and k:find(".", 1, true) then
      return nil
    end
    return old(t, k)
  end
end
