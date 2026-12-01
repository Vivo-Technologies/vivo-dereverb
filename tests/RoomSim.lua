Crypto = Crypto or {Base64Encode = function(s) return s end}   -- identity: the SVG stays searchable
-- Simulated room for the Dereverb tests (dofile it after defining the embedded components, before the plugin).
-- The room has a frequency response (mode bumps) and a reverb time per frequency. The sine plays through
-- TestGain into the room; the analysis band-pass (Abp) on the mic passes the tone with -24 dB per octave of
-- detuning. Meters smooth power with time constant tau and publish only every `update` seconds.

Room = {
  base = -18,                  -- dB at the mic for a 0 dB test signal
  floor = -70,                 -- broadband noise
  bandFloor = -75,             -- noise through the analysis band-pass
  modes = {{f = 160, gain = 8, bw = 0.12}},
  rt = {[125] = 0.7, [250] = 1.1, [500] = 0.55, [1000] = 0.5, [2000] = 0.45, [4000] = 0.4},
  tau = 0.02, update = 0.03, talk = nil, meterName = "rms.1",
}
local Bands = {125, 250, 500, 1000, 2000, 4000}
local E = 0          -- room energy from the test (linear power)
local fCut = 1000    -- frequency that is decaying
local M, AM, LM = 0, 0, 0
local lastPub = -1
local DT = 0.005

local function P(db) return 10 ^ (db / 10) end
local function Db(p) return 10 * math.log(math.max(p, 1e-20), 10) end
local function L2(x) return math.log(x, 2) end

function RoomResp(f)
  local r = 0
  for _, m in ipairs(Room.modes) do
    local d = L2(f / m.f) / m.bw
    r = r + m.gain * math.exp(-d * d)
  end
  return r
end

function RoomRt(f)
  local x = L2(f / 125)
  local i = math.floor(x) + 1
  if i < 1 then return Room.rt[125] end
  if i >= 6 then return Room.rt[4000] end
  local a, b = Room.rt[Bands[i]], Room.rt[Bands[i + 1]]
  return a + (b - a) * (x - (i - 1))
end

function TestOnNow()
  return not TestGain.mute.Boolean
end

RoomTimer = Timer.New()
RoomTimer.EventHandler = function()
  local fs = Sine.frequency.Value
  if fs <= 0 then fs = 1000 end
  local on = TestOnNow()
  if on then
    E = P(Room.base + TestGain.gain.Value + RoomResp(fs))
    fCut = fs
  else
    E = E * math.exp(-13.82 * DT / RoomRt(fCut))
  end
  local fc = Abp.frequency.Value
  if fc <= 0 then fc = 1000 end
  local g = P(-24 * math.abs(L2(fCut / fc)))
  local a = 1 - math.exp(-DT / Room.tau)
  M = M + a * ((E + P(Room.floor) + (Room.talk and P(Room.talk) or 0)) - M)
  AM = AM + a * ((E * g + P(Room.bandFloor)) - AM)
  LM = LM + a * ((on and P(TestGain.gain.Value) or 0) - LM)
  if Mock.clock - lastPub >= Room.update - 1e-9 then
    lastPub = Mock.clock
    Meter[Room.meterName].Value = Db(M)
    AMeter[Room.meterName].Value = Db(AM)
    LoopMeter[Room.meterName].Value = Db(LM)
    -- each band's expander detector sees about 8 dB less than the broadband mic
    for b = 1, 6 do
      local det = rawget(_G["BandExp" .. b], "detector.level")
      if det then det.Value = Db(M) - 8 end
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

-- components every test defines the same way
function DefineBlocks(opts)
  opts = opts or {}
  Hpf = Mock.DefineComponent("Hpf", {"frequency", "bypass"})
  local peq = {"bypass"}
  for i = 1, 4 do
    for _, n in ipairs({"frequency", "gain", "bandwidth", "bypass"}) do peq[#peq + 1] = n .. "." .. i end
  end
  Peq = Mock.DefineComponent("Peq", peq)
  -- six band stages: band-pass, expander (Designer 10.5 names by default), 3x1 mixer
  local mix = {"output.1.gain", "output.1.mute"}
  for i = 1, 3 do
    for _, k in ipairs({"mute", "gain", "invert", "output.1.mute", "output.1.gain"}) do mix[#mix + 1] = "input." .. i .. "." .. k end
  end
  for b = 1, 6 do
    local exp = {}
    for _, n in ipairs(opts.expNames or {"threshold.level", "ratio", "attack", "release", "depth", "soft.knee",
        "detector.level", "applied.gain", "bypass"}) do
      if not (opts.noRelease and b == 1 and n == "release") then exp[#exp + 1] = n end
    end
    _G["BandBP" .. b] = Mock.DefineComponent("BandBP" .. b, {"frequency", "bandwidth", "gain"})
    _G["BandExp" .. b] = Mock.DefineComponent("BandExp" .. b, exp)
    _G["BandMix" .. b] = Mock.DefineComponent("BandMix" .. b, mix)
  end
  local mn = opts.meterName or "rms.1"
  local function M(list)
    if opts.meterTime then list[#list + 1] = opts.meterTime end
    return list
  end
  Meter = Mock.DefineComponent("Meter", M({mn}))
  AMeter = Mock.DefineComponent("AMeter", M(opts.noAMeter and {"peak"} or {mn}))
  LoopMeter = Mock.DefineComponent("LoopMeter", M({mn}))
  if opts.ranges then
    for name, r in pairs(opts.ranges) do
      local b, c = name:match("^(%w+)%.(.+)$")
      rawset(_G[b][c], "MinValue", r[1])
      rawset(_G[b][c], "MaxValue", r[2])
    end
  end
  Abp = Mock.DefineComponent("Abp", {"frequency"})
  OutGain = Mock.DefineComponent("OutGain", {"gain", "mute"})
  TestGain = Mock.DefineComponent("TestGain", opts.noTestMute and {"gain", "mute_missing"} or {"gain", "mute"})
  Sine = Mock.DefineComponent("Sine", {"frequency", "level", "mute"})
  local sel = {"output.1.gain", "output.1.mute"}
  for i = 1, 2 do
    for _, k in ipairs({"mute", "gain", "output.1.mute", "output.1.gain"}) do sel[#sel + 1] = "input." .. i .. "." .. k end
  end
  RtaSel = Mock.DefineComponent("RtaSel", sel)
  RtaBP = Mock.DefineComponent("RtaBP", opts.noRta and {"other"} or {"rms", "frequency"})
  if not opts.noRta then
    local vals = {}
    for i = 1, 61 do vals[i] = -60 + (i % 9) end
    rawset(RtaBP.rms, "Values", vals)
  end
  if opts.noTestMute then
    TestGain.mute_missing.Boolean = true
    rawset(TestGain, "mute", nil)
  end
end

-- apply each control's DefaultValue from the plugin's GetControls, as Designer does on drop-in
-- (the mock starts every control at 0)
function ApplyDefaults(path)
  local fh = assert(io.open(path, "r"))
  local src = fh:read("a")
  fh:close()
  local saved = Controls
  Controls = nil
  assert(load(src, "@" .. path))()
  local list = GetControls(Properties)
  Controls = saved
  for _, c in ipairs(list) do
    if c.DefaultValue ~= nil then
      local n = c.Count or 1
      for i = 1, n do
        local ctl = n > 1 and Controls[c.Name][i] or Controls[c.Name]
        ctl.Value = c.DefaultValue
      end
    end
  end
end
