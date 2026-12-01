-- Lua instruction count of one graph frame (what the Core's execution-limit watchdog counts).
-- Dynamic EQ: ~255k per frame failed, ~22-85k per frame was fine.
-- Run from tests/: py <KIT>/tools/run_test.py Dereverb_draw_cost.lua

Mock.strict = true
Properties = {["Debug Print"] = {Value = false}}
dofile("RoomSim.lua")
DefineBlocks()
ApplyDefaults("../Dereverb.qplug")
Mock.LoadScript("../Dereverb.qplug")

-- worst case: a full result (4 cuts, 6 RT60 labels) so the static layer has everything
for b = 1, #Bands do Controls.BandRT[b].Value = 0.4 + b * 0.1 end
Analysis.problems = {
  {f = 160, excess = 6, ratio = 1.3, bw = 0.33}, {f = 250, excess = 0, ratio = 1.6, bw = 1.0},
  {f = 800, excess = 4, ratio = 1.1, bw = 0.33}, {f = 3600, excess = 3, ratio = 1.0, bw = 0.33},
}
ApplyProcessing(true)
UpdateRta()

local function Cost(fn)
  local n = 0
  debug.sethook(function() n = n + 1 end, "", 1)
  fn()
  debug.sethook()
  return n
end

Dirty = true
local full = Cost(Draw)
local steady = Cost(function() UpdateRta(); Draw() end)
Mock.realprint(string.format("Graph frame: rebuild %d, RTA-only %d Lua instructions, legend %d bytes",
  full, steady, #Controls.Graph.Legend))
Assert(full < 120000, "rebuild frame under 120k instructions (got " .. full .. ")")
Assert(steady < 60000, "RTA-only frame under 60k instructions (got " .. steady .. ")")
Mock.realprint(string.format("Dereverb_draw_cost: %d passed, %d failed", Mock.passes, Mock.failures))
