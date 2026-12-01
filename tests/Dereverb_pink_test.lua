-- Offline runtime test for Dereverb.qplug with the built-in Pink Noise test signal.
-- Covers: fallback names (meter.1, depth), optional bypass controls absent, a missing control that stays
-- in Status after a successful measure, a missing test mute (fault, pink never opened), a missing meter.

Mock.strict = true
Properties = {["Test Signal"] = {Value = "Pink Noise"}, ["Debug Print"] = {Value = false}}

function Build(opts)
  opts = opts or {}
  Hpf = Mock.DefineComponent("Hpf", {"frequency"})                    -- no bypass: must not fault
  local exp = {"threshold", "ratio", "attack", "hold", "depth"}       -- "depth" not "range"
  if not opts.noRelease then exp[#exp + 1] = "release" end
  Exp = Mock.DefineComponent("Exp", exp)
  Meter = Mock.DefineComponent("Meter", opts.noMeter and {"peak"} or {"meter.1"})
  LoopMeter = Mock.DefineComponent("LoopMeter", {"meter.1"})
  OutGain = Mock.DefineComponent("OutGain", {"gain", "mute"})
  TestGain = Mock.DefineComponent("TestGain", opts.noTestMute and {"gain"} or {"gain", "mute"})
  Pink = Mock.DefineComponent("Pink", {"level", "mute"})
end

function Load(opts)
  if Tick then Tick:Stop() end
  Build(opts)
  Controls.MuteMicWhileMeasuring.Boolean = true -- DefaultValue = 1 in Designer
  Mock.LoadScript("../Dereverb.qplug")
end

Build()
dofile("RoomSim.lua")
-- the sim reads TestGain.mute; without one, only Pink.mute gates the sound
TestOn = function()
  local hasMute = pcall(function() return TestGain.mute end)
  if hasMute and TestGain.mute.Boolean then return false end
  return not Pink.mute.Boolean
end
Room.meterName = "meter.1"
Room.rt = 0.5
Room.floor = -65
Room.base = -7
Load()

AssertEq(StatusCode, 0, "fallback names resolve, no bypass needed: " .. Controls.Status.String)
AssertEq(Pink.mute.Boolean, true, "pink muted at start")
AssertEq(TestGain.mute.Boolean, true, "test gain muted at start")

Controls.TestLevel.Value = -18
Controls.Averages.Value = 1
Controls.BurstTime.Value = 2
Mock.Press(Controls.Measure)
Mock.Advance(2)
AssertEq(Pink.mute.Boolean, false, "pink on during burst")
AssertEq(Pink.level.Value, 0, "pink at 0 dB, level set by the test gain")
AssertEq(TestGain.gain.Value, -18, "test gain = Test Level")
Mock.Advance(10)
AssertEq(Pink.mute.Boolean, true, "pink off after")
AssertEq(TestGain.mute.Boolean, true, "test gain off after")
AssertEq(StatusCode, 0, "measure OK: " .. Controls.Status.String)
Assert(math.abs(Controls.RT60.Value - 0.5) < 0.07, "RT60 0.5 (got " .. Controls.RT60.Value .. ")")

Mock.Press(Controls.ReductionSelect[3], true)
AssertEq(Exp.depth.Value, ComputeSettings("Med", Controls.RT60.Value, Controls.NoiseFloor.Value, SpeechRef()).range, "range via 'depth'")
AssertEq(StatusCode, 0, "Med OK")

--*** a missing control stays in Status, even after a good measure ***
Load({noRelease = true})
AssertEq(StatusCode, 1, "missing release -> compromised")
Assert(Controls.Status.String:find("Exp.release not found", 1, true), "names it: " .. Controls.Status.String)
Mock.Press(Controls.Measure)
Mock.Advance(12)
AssertEq(StatusCode, 1, "still compromised after a good measure")
Assert(Controls.Status.String:find("Exp.release not found", 1, true), "still named: " .. Controls.Status.String)

--*** missing test mute: fault, and the test never plays ***
Load({noTestMute = true})
AssertEq(StatusCode, 2, "missing TestGain.mute -> fault")
Assert(Controls.Status.String:find("TestGain.mute not found", 1, true), "names it: " .. Controls.Status.String)
Mock.Press(Controls.Measure)
Mock.Advance(3)
AssertEq(Pink.mute.Boolean, true, "pink never unmuted")
Assert(Controls.Status.String:find("will not play", 1, true), "says will not play: " .. Controls.Status.String)
AssertEq(StatusCode, 2, "still fault")
AssertEq(OutGain.mute.Boolean, false, "mic back on")

--*** missing meter ***
Load({noMeter = true})
AssertEq(StatusCode, 2, "no meter -> fault")
Mock.Press(Controls.Measure)
AssertEq(Controls.Measuring.Boolean, false, "measure refused")
AssertEq(Pink.mute.Boolean, true, "pink stays muted")

Mock.realprint(string.format("Dereverb_pink_test: %d passed, %d failed", Mock.passes, Mock.failures))
