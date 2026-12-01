-- Offline runtime test for Dereverb.qplug (Audio File test signal), with a simulated room whose meters
-- have ballistics and a slow update rate. Covers design time, pure functions, a full measure, the meter
-- limit flag, mic mute while measuring, Test Level, BurstTime changed mid-run, cancel, speech tracking.

Mock.strict = true
Properties = {["Test Signal"] = {Value = "Audio File"}, ["Debug Print"] = {Value = false}}

Hpf = Mock.DefineComponent("Hpf", {"frequency", "bypass"})
Exp = Mock.DefineComponent("Exp", {"threshold", "ratio", "attack", "hold", "release", "range", "bypass"})
Meter = Mock.DefineComponent("Meter", {"rms.1"})
LoopMeter = Mock.DefineComponent("LoopMeter", {"rms.1"})
OutGain = Mock.DefineComponent("OutGain", {"gain", "mute"})
TestGain = Mock.DefineComponent("TestGain", {"gain", "mute"})
Player = Mock.DefineComponent("Player", {"root", "filename", "play", "stop", "gain"})
Playing = false
Player.play.EventHandler = function() Playing = true end
Player.stop.EventHandler = function() Playing = false end
dofile("RoomSim.lua")
Room.sourceOn = function() return Playing end
Controls.MuteMicWhileMeasuring.Boolean = true -- DefaultValue = 1 in Designer; the mock does not apply defaults

Mock.LoadScript("../Dereverb.qplug")

--*** design time ***
local fileProps = {["Test Signal"] = {Value = "Audio File"}, ["Debug Print"] = {Value = false}}
local pinkProps = {["Test Signal"] = {Value = "Pink Noise"}, ["Debug Print"] = {Value = false}}
AssertEq(#GetPins(fileProps), 3, "three pins")
AssertEq(#GetComponents(fileProps), 7, "file mode components")
AssertEq(#GetComponents(pinkProps), 7, "pink mode components")
local function Row(w, src)
  for _, r in ipairs(w) do
    if r[1] == src then return r end
  end
end
local w = GetWiring(fileProps)
AssertEq(Row(w, "Mic In")[2], "Hpf Input", "mic in -> hpf")
AssertEq(Row(w, "Hpf Output")[3], "Meter Input", "meter is post-HPF")
AssertEq(Row(w, "OutGain Output")[2], "Mic Out", "out gain -> mic out")
AssertEq(Row(w, "TestGain Output")[3], "LoopMeter Input", "loop meter on the test signal")
AssertEq(Row(w, "Player Track 1")[2], "TestGain Input", "player through test gain")
AssertEq(Row(GetWiring(pinkProps), "Pink Output")[2], "TestGain Input", "pink through test gain")
local names = {}
for _, c in ipairs(GetControls(fileProps)) do names[c.Name] = c end
local layout = GetControlLayout(fileProps)
for n, c in pairs(names) do
  if (c.Count or 1) > 1 then
    for i = 1, c.Count do Assert(layout[n .. " " .. i] ~= nil, "layout " .. n .. " " .. i) end
  else
    Assert(layout[n] ~= nil, "layout " .. n)
  end
end

--*** init ***
AssertEq(StatusCode, 0, "init OK: " .. Controls.Status.String)
AssertEq(Controls.Reduction.String, "None", "starts None")
AssertEq(Exp.bypass.Boolean, true, "None: expander bypassed")
AssertEq(TestGain.mute.Boolean, true, "test signal muted at start")
AssertEq(OutGain.mute.Boolean, false, "mic out live at start")
AssertEq(Tick.period, 0.1, "idle tick is slow")

--*** pure functions ***
local s = {}
for i = 0, 200 do s[#s + 1] = {t = i * 0.01, db = -30 - 60 * (i * 0.01) / 0.8} end
local rt, m = FitRT60(s, -30, -90)
Assert(rt and math.abs(rt - 0.8) < 0.01, "exact decay 0.8 s")
AssertEq(m, "T20", "T20")
rt, m = FitRT60(s, -30, -58)
AssertEq(m, "T13", "shortened range in a noisy room")
local _, _, code = FitRT60(s, -30, -45)
AssertEq(code, "quiet", "too quiet")
_, _, code = FitRT60({{t = 0, db = -30}, {t = 0.01, db = -90}}, -30, -90)
AssertEq(code, "fast", "too fast")
AssertEq(Median({3, 1, 2}), 2, "median odd")
AssertEq(Median({4, 1, 2, 3}), 2.5, "median even")
Assert(math.abs(Percentile({1, 2, 3, 4, 5}, 0.9) - 4.6) < 1e-9, "p90")
local list = {}
AddSample(list, 0, -30); AddSample(list, 0.01, -30); AddSample(list, 0.02, -31)
AssertEq(#list, 2, "repeated meter values dropped")

local lo = ComputeSettings("Low", 0.9, -70, -25)
local md = ComputeSettings("Med", 0.9, -70, -25)
local hi = ComputeSettings("High", 0.9, -70, -25)
Assert(lo.range < md.range and md.range < hi.range, "depth grows")
Assert(lo.release > md.release and md.release > hi.release, "release shortens")
AssertEq(hi.threshold, -40, "High: speech -25 minus 15")
AssertEq(lo.threshold, -55, "Low: speech -25 minus 30")
AssertEq(md.threshold, -47, "Med: speech -25 minus 22")
AssertEq(ComputeSettings("Low", 0.9, -60, -25).threshold, -54, "noise floor +6 is the lower bound")
AssertEq(ComputeSettings("Low", 0.9, -28, -25).threshold, -31, "never closer than 6 dB to speech (noisy room)")
Assert(ComputeSettings("Low", 2.0, -70, -25).range > lo.range, "livelier room -> deeper")
AssertEq(ComputeSettings("High", 5.0, -70, -25).range, 30, "depth capped")
AssertEq(ComputeSettings("None", 0.9, -70, -25).active, false, "None inactive")
AssertEq(ComputeSettings("High", nil, nil, nil).threshold, DefaultSpeech - 15, "defaults without measurement")

--*** missing test file ***
Controls.TestFile.String = " "
Mock.Press(Controls.Measure)
AssertEq(OutGain.mute.Boolean, true, "mic out muted while measuring")
Mock.Advance(2)
AssertEq(StatusCode, 1, "no test file -> compromised (processing still works)")
Assert(Controls.Status.String:find("Test File", 1, true), "says set Test File")
AssertEq(Controls.Measuring.Boolean, false, "stopped")
AssertEq(OutGain.mute.Boolean, false, "mic out back on after a failed measure")
AssertEq(TestGain.mute.Boolean, true, "test still muted")

--*** full measurement, BurstTime changed mid-burst ***
Controls.TestFile.String = "pink_noise.wav"
Controls.TestLevel.Value = -12
Controls.BurstTime.Value = 3
Controls.Averages.Value = 3
Mock.Press(Controls.Measure)
AssertEq(Tick.period, 0.01, "fast tick while measuring")
Mock.Advance(2.5)
AssertEq(Playing, true, "burst playing")
AssertEq(TestGain.mute.Boolean, false, "test gain open")
AssertEq(TestGain.gain.Value, -12, "test level applied")
AssertEq(Player.filename.String, "pink_noise.wav", "filename via .String")
AssertEq(Player.root.String, "Audio/", "root")
Controls.BurstTime.Value = 1 -- mid-burst change applies from the next burst only
Mock.Press(Controls.Measure) -- ignored while measuring
Mock.Advance(20)
AssertEq(Controls.Measuring.Boolean, false, "finished")
AssertEq(StatusCode, 0, "status OK: " .. Controls.Status.String)
Assert(math.abs(Controls.RT60.Value - 0.9) < 0.11, "RT60 0.9 within 12% with meter ballistics (got " .. Controls.RT60.Value .. ")")
Assert(Controls.MeterLimit.Value < 0.6, "meter limit small (got " .. Controls.MeterLimit.Value .. ")")
Assert(math.abs(Controls.NoiseFloor.Value + 70) < 1, "noise floor -70")
Assert(math.abs(Controls.TestAtMic.Value + 30) < 1, "test at mic = base -18 + level -12 (got " .. Controls.TestAtMic.Value .. ")")
AssertEq(OutGain.mute.Boolean, false, "mic out back on")
AssertEq(TestGain.mute.Boolean, true, "test muted after")
AssertEq(Tick.period, 0.1, "back to idle tick")
Assert(Controls.Status.String:find("3 of 3", 1, true), "three bursts")

--*** reduction select ***
Mock.Press(Controls.ReductionSelect[4], true)
AssertEq(Controls.Reduction.String, "High", "High")
AssertEq(Controls.ReductionSelect[1].Boolean, false, "None off")
local want = ComputeSettings("High", Controls.RT60.Value, Controls.NoiseFloor.Value, SpeechRef())
AssertEq(Exp.ratio.Value, 4, "High ratio")
AssertEq(Exp.threshold.Value, want.threshold, "High threshold")
AssertEq(Exp.range.Value, want.range, "High range")
AssertEq(Hpf.frequency.Value, 110, "High HPF")
AssertEq(Exp.bypass.Boolean, false, "expander active")
Mock.Press(Controls.Reduction, "Low")
AssertEq(Controls.ReductionSelect[2].Boolean, true, "combo -> Low button")
Mock.Press(Controls.Reduction, "bogus")
AssertEq(Controls.Reduction.String, "None", "unknown -> None")
AssertEq(Hpf.frequency.Value, 20, "None HPF 20")
AssertEq(Hpf.bypass.Boolean, true, "None HPF bypassed")

--*** speech tracking moves the threshold ***
Mock.Press(Controls.ReductionSelect[4], true)
Room.talk = -22
Mock.Advance(30)
Assert(math.abs(Controls.SpeechLevel.Value + 22) < 1.5, "speech level follows the talker (got " .. Controls.SpeechLevel.Value .. ")")
Assert(math.abs(Exp.threshold.Value - (Controls.SpeechLevel.Value - 15)) < 1.01, "High threshold 15 below speech (got " .. Exp.threshold.Value .. ")")
Room.talk = nil

--*** cancel mid-run ***
local rtBefore = Controls.RT60.Value
Mock.Press(Controls.Measure)
Mock.Advance(2.5)
AssertEq(OutGain.mute.Boolean, true, "mic muted mid-run")
Mock.Press(Controls.Cancel)
AssertEq(TestGain.mute.Boolean, true, "cancel mutes test")
AssertEq(Playing, false, "cancel stops player")
AssertEq(OutGain.mute.Boolean, false, "cancel unmutes mic")
AssertEq(StatusCode, 1, "cancel status code")
Assert(Controls.Status.String:find("cancelled", 1, true), "cancel text stays: " .. Controls.Status.String)
AssertEq(Controls.RT60.Value, rtBefore, "cancel keeps RT60")

--*** mic mute optional ***
Controls.MuteMicWhileMeasuring.Boolean = false
Mock.Press(Controls.Measure)
Mock.Advance(0.5)
AssertEq(OutGain.mute.Boolean, false, "mic not muted when the option is off")
Mock.Press(Controls.Cancel)
Controls.MuteMicWhileMeasuring.Boolean = true

--*** room faster than a slow meter -> flagged ***
Room.rt = 0.4
Room.tau = 0.1
Controls.BurstTime.Value = 3
Mock.Press(Controls.Measure)
Mock.Advance(20)
AssertEq(StatusCode, 1, "meter-limited -> compromised: " .. Controls.Status.String)
Assert(Controls.Status.String:find("upper bound", 1, true), "says upper bound")
Assert(Controls.MeterLimit.Value > 1, "meter limit seen (got " .. Controls.MeterLimit.Value .. ")")
Mock.Press(Controls.ReductionSelect[3], true)
Assert(Controls.Status.String:find("upper bound", 1, true), "flag stays on reduction change")
Room.rt = 0.9
Room.tau = 0.02

--*** too quiet ***
Room.base = -45
Mock.Press(Controls.Measure)
Mock.Advance(20)
AssertEq(StatusCode, 1, "too quiet -> compromised")
Assert(Controls.Status.String:find("Raise Test Level", 1, true), "too quiet message")
Room.base = -18

Mock.realprint(string.format("Dereverb_test: %d passed, %d failed", Mock.passes, Mock.failures))
