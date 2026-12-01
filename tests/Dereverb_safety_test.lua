-- Offline safety test for Dereverb.qplug 2.x: fallback meter name, a missing control that stays in Status
-- through calibrate + test, a missing test mute (fault, nothing plays), a missing analysis meter.

Mock.strict = true
Properties = {["Debug Print"] = {Value = false}}

function Load(opts)
  if Tick then Tick:Stop() end
  DefineBlocks(opts)
  Room.meterName = (opts and opts.meterName) or "rms.1"
  ApplyDefaults("../Dereverb.qplug")
  Mock.LoadScript("../Dereverb.qplug")
end

dofile("RoomSim.lua")
-- without a TestGain mute, nothing can open the test signal
TestOnNow = function()
  local ok, m = pcall(function() return TestGain.mute end)
  return ok and m ~= nil and not m.Boolean
end

--*** fallback meter name + missing expander release ***
Load({meterName = "meter.1", noRelease = true})
AssertEq(StatusCode, 1, "missing release -> compromised")
Assert(Controls.Status.String:find("Exp.release not found", 1, true), "names it: " .. Controls.Status.String)
Mock.Press(Controls.Calibrate)
Mock.Press(Controls.PromptYes)
Mock.Advance(6)
AssertEq(Controls.GainOk.Boolean, true, "calibration works with meter.1: " .. Controls.GainCheck.String)
Controls.Passes.Value = 1
Mock.Press(Controls.LaunchTest)
Mock.Advance(40)
AssertEq(Controls.Grade.String, "Good", "test works: " .. Controls.Status.String)
AssertEq(StatusCode, 1, "still compromised after a good test")
Assert(Controls.Status.String:find("Exp.release not found", 1, true), "still named: " .. Controls.Status.String)

--*** missing test mute: fault, nothing plays ***
Load({noTestMute = true})
AssertEq(StatusCode, 2, "missing TestGain.mute -> fault")
Assert(Controls.Status.String:find("TestGain.mute not found", 1, true), "names it")
Mock.Press(Controls.Calibrate)
Mock.Press(Controls.PromptYes)
Mock.Advance(3)
AssertEq(Sine.mute.Boolean, true, "sine never unmuted")
AssertEq(Controls.Measuring.Boolean, false, "stopped")
Assert(Controls.Status.String:find("will not play", 1, true), "says will not play: " .. Controls.Status.String)
AssertEq(StatusCode, 2, "still fault")
AssertEq(OutGain.mute.Boolean, false, "mic back on")

--*** no RTA levels: graph says so, processing unaffected ***
Load({noRta = true})
Mock.Advance(0.3)
Assert(GraphNote ~= nil and GraphNote:find("RTA levels not found", 1, true), "graph note: " .. tostring(GraphNote))
Assert(not Controls.Status.String:find("RtaBP", 1, true), "RTA is not a status fault")

--*** run-time error during a run: tone off, mic back ***
Load({})
Mock.Press(Controls.Calibrate)
Mock.Press(Controls.PromptYes)
Mock.Advance(1)
local real = StepTick
StepTick = function() error("boom") end
Mock.Advance(0.1)
StepTick = real
AssertEq(Controls.Measuring.Boolean, false, "run stopped")
AssertEq(TestGain.mute.Boolean, true, "tone off after an error")
AssertEq(OutGain.mute.Boolean, false, "mic back after an error")
Assert(Controls.Status.String:find("Internal error", 1, true), "says so: " .. Controls.Status.String)

--*** missing analysis meter ***
Load({noAMeter = true})
AssertEq(StatusCode, 2, "no analysis meter -> fault")
Mock.Press(Controls.Calibrate)
Mock.Press(Controls.PromptYes)
AssertEq(Controls.Measuring.Boolean, false, "calibration refused")
AssertEq(TestGain.mute.Boolean, true, "test stays muted")

--*** 2.1: unknown expander names found by keyword, "hold" never matches "threshold" ***
Load({expNames = {"detector.threshold", "ratio", "attack", "gate.hold", "release", "range", "bypass"}})
AssertEq(StatusCode, 1, "default values only: " .. Controls.Status.String)
Assert(not Controls.Status.String:find("not found", 1, true), "keyword search found them: " .. Controls.Status.String)
AssertEq(Exp["detector.threshold"].Value, DefaultSpeech - 22, "threshold written to detector.threshold")
Assert(Exp["gate.hold"].Value > 0, "hold written to gate.hold")
Assert(math.abs(Exp["detector.threshold"].Value - Exp["gate.hold"].Value) > 1, "hold did not land on threshold")

--*** 2.2: the real Designer 10.5 expander (threshold.level, depth, no hold): not compromised, and the hold
-- search never lands on threshold.level ***
Load({expNames = {"threshold.level", "ratio", "attack", "release", "depth", "soft.knee", "detector.level", "bypass"}})
Assert(not Controls.Status.String:find("Check DspNames", 1, true), "nothing missing: " .. Controls.Status.String)
AssertEq(Exp["threshold.level"].Value, DefaultSpeech - 22, "threshold untouched by the hold search")
Assert(Exp.depth.Value >= 3, "depth written")

--*** 2.2: the dump keeps only the block's own names (10.5 returned the whole plugin) ***
AssertEq(ForeignName("AMeter.rms.1"), true, "other block dropped")
AssertEq(ForeignName("LaunchTest"), true, "plugin control dropped")
AssertEq(ForeignName("BandRT 3"), true, "plugin array control dropped")
AssertEq(ForeignName("script.status"), true, "script control dropped")
AssertEq(ForeignName("threshold.level"), false, "expander name kept")

--*** 2.1: value outside the block's range is clamped, not "rejected" ***
Load({ranges = {["Exp.attack"] = {0.005, 0.2}, ["Exp.threshold"] = {-80, 0}}})
Assert(not Controls.Status.String:find("rejected", 1, true), "no rejected value: " .. Controls.Status.String)
AssertEq(Exp.attack.Value, 0.005, "attack clamped to the block minimum")

--*** 2.1: meters set to their fastest response ***
Load({meterTime = "rms.response.time"})
AssertEq(AMeter["rms.response.time"].Value, MeterResponse, "analysis meter fast")
AssertEq(LoopMeter["rms.response.time"].Value, MeterResponse, "loop meter fast")
AssertEq(#SlowMeters, 0, "no slow meters")
Load({})
AssertEq(#SlowMeters, 3, "no response control -> all reported")
Assert(MeterHint():find("AMeter controls", 1, true), "hint names the dump line")

Mock.realprint(string.format("Dereverb_safety_test: %d passed, %d failed", Mock.passes, Mock.failures))
