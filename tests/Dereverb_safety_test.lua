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

--*** missing analysis meter ***
Load({noAMeter = true})
AssertEq(StatusCode, 2, "no analysis meter -> fault")
Mock.Press(Controls.Calibrate)
Mock.Press(Controls.PromptYes)
AssertEq(Controls.Measuring.Boolean, false, "calibration refused")
AssertEq(TestGain.mute.Boolean, true, "test stays muted")

Mock.realprint(string.format("Dereverb_safety_test: %d passed, %d failed", Mock.passes, Mock.failures))
