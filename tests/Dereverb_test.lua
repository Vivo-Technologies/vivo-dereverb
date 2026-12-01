-- Offline runtime test for Dereverb.qplug 2.x with a simulated room (mode at 160 Hz, long 250 Hz band,
-- speech RT60 0.5 s) whose meters have ballistics and a slow update rate.
-- Covers: design time, pure functions, Calibrate prompt + gain check, Launch Test gating, the full test
-- (sweep + tones), results, grade, EQ cuts, Low/Medium/High, Bypass, cancel, speech tracking.

Mock.strict = true
Properties = {["Debug Print"] = {Value = false}}
dofile("RoomSim.lua")
DefineBlocks()
ApplyDefaults("../Dereverb.qplug")   -- TestLevel -20, Passes 2, MuteMicWhileMeasuring on, SpeechLevel -100...
Mock.LoadScript("../Dereverb.qplug")

local function Near(got, want, tol, msg)
  Assert(got ~= nil and math.abs(got - want) <= tol, string.format("%s (got %s, want %s +- %s)", msg, tostring(got), want, tol))
end

--*** design time ***
local props = {["Debug Print"] = {Value = false}}
AssertEq(#GetPins(props), 3, "three pins")
AssertEq(#GetComponents(props), 29, "29 embedded blocks (11 + 6 band stages of 3)")
local function Row(src)
  for _, r in ipairs(GetWiring(props)) do
    if r[1] == src then return r end
  end
end
AssertEq(Row("Mic In")[3], "Abp Input", "analysis band-pass on the raw mic")
AssertEq(Row("Hpf Output")[2], "Peq Input", "hpf -> peq")
AssertEq(Row("Peq Output")[2], "BandBP1 Input", "peq -> band stage 1")
AssertEq(Row("Peq Output")[3], "BandMix1 Input 1", "peq -> stage 1 dry input")
AssertEq(Row("BandBP3 Output")[2], "BandExp3 Input", "band-pass -> expander")
AssertEq(Row("BandBP3 Output")[3], "BandMix3 Input 2", "band-pass -> inverted mixer input")
AssertEq(Row("BandExp3 Output")[2], "BandMix3 Input 3", "expanded band -> mixer")
AssertEq(Row("BandMix3 Output 1")[2], "BandBP4 Input", "stages in series")
AssertEq(Row("BandMix6 Output 1")[2], "OutGain Input", "last stage -> output gain")
AssertEq(Row("OutGain Output")[2], "Mic Out", "mic out")
AssertEq(Row("Sine Output")[2], "TestGain Input", "sine through test gain")
AssertEq(Row("TestGain Output")[2], "Test Signal Out", "test signal out")
local names = {}
for _, c in ipairs(GetControls(props)) do names[c.Name] = c end
AssertEq(names.ReductionSelect, nil, "no reduction buttons")
Assert(names.Bypass ~= nil and names.Bypass.ButtonType == "Toggle", "bypass toggle")
-- two pages: Main (processing + grade) and Setup (test + results); every control is on at least one
AssertEq(#GetPages(props), 2, "two pages")
AssertEq(GetPages(props)[1].name, "Main", "page 1 Main")
AssertEq(GetPages(props)[2].name, "Setup", "page 2 Setup")
props.page_index = {Value = 1}
local main = GetControlLayout(props)
props.page_index = {Value = 2}
local setup = GetControlLayout(props)
props.page_index = nil
AssertEq(Row("RtaSel Output 1")[2], "RtaBP Input", "RTA fed by its selector")
AssertEq(Row("Mic In")[4], "RtaSel Input 1", "RTA Pre = Mic In")
AssertEq(Row("OutGain Output")[3], "RtaSel Input 2", "RTA Post = processed mic")
for _, n in ipairs({"Reduction", "Bypass", "Grade", "Applied", "Message", "Graph", "Rta", "RtaPost"}) do
  Assert(main[n] ~= nil, "Main has " .. n)
end
AssertEq(main.Status, nil, "orange Status box not drawn")
AssertEq(setup.Status.Style, "None", "orange Status box not drawn on Setup (hidden, keeps its pin)")
for _, n in ipairs({"Calibrate", "LaunchTest", "TestLevel", "BandRT 1", "RT60", "Message"}) do
  Assert(setup[n] ~= nil, "Setup has " .. n)
end
AssertEq(main.LaunchTest, nil, "no test controls on Main")
AssertEq(setup.Reduction, nil, "no Reduction on Setup")
local layout = {}
for k, v in pairs(main) do layout[k] = v end
for k, v in pairs(setup) do layout[k] = v end
for n, c in pairs(names) do
  if (c.Count or 1) > 1 then
    for i = 1, c.Count do Assert(layout[n .. " " .. i] ~= nil, "layout " .. n .. " " .. i) end
  else
    Assert(layout[n] ~= nil, "layout " .. n)
  end
end
AssertEq(layout.Reduction.Style, "ComboBox", "reduction is a drop-down")

--*** init ***
AssertEq(Controls.Reduction.String, "Medium", "default Medium")
AssertEq(#Controls.Reduction.Choices, 3, "Low/Medium/High only")
AssertEq(Controls.Reduction.Choices[1], "Low", "choice 1")
AssertEq(Controls.PromptText.IsInvisible, true, "prompt hidden")
AssertEq(Controls.PromptYes.IsInvisible, true, "yes hidden")
AssertEq(Controls.GainOk.Boolean, false, "gain not checked")
AssertEq(TestGain.mute.Boolean, true, "test muted at start")
AssertEq(Controls.TestLevel.Value, -20, "default test gain")
AssertEq(BandExp3["threshold.level"].Value, AppliedSettings.bands[3].threshold, "band threshold written")
AssertEq(BandMix2["input.2.invert"].Boolean, true, "stage mixer: band input inverted")
AssertEq(BandMix2["input.1.invert"].Boolean, false, "stage mixer: dry not inverted")
AssertEq(BandMix2["input.3.mute"].Boolean, false, "stage mixer: expanded band open")
AssertEq(BandBP4.frequency.Value, 1000, "band 4 centred on 1 kHz")
AssertEq(BandBP4.bandwidth.Value, BandBw, "octave-wide band")
AssertEq(StatusCode, 1, "default values until tested: " .. Controls.Status.String)

--*** graph + readout ***
AssertEq(Controls.Message.String, Controls.Status.String, "Message mirrors the status text")
AssertEq(RtaSel["input.1.mute"].Boolean, false, "RTA Pre: mic in open")
AssertEq(RtaSel["input.2.mute"].Boolean, true, "RTA Pre: processed muted")
Mock.Advance(0.3)
local svg = Controls.Graph.Legend
Assert(svg:find("<svg", 1, true) ~= nil, "graph drawn")
Assert(svg:find("RTA PRE", 1, true) ~= nil, "RTA on by default")
AssertEq(GraphNote, nil, "no graph problem")
Mock.Press(Controls.RtaPost, true)
AssertEq(RtaSel["input.1.mute"].Boolean, true, "RTA Post: mic in muted")
AssertEq(RtaSel["input.2.mute"].Boolean, false, "RTA Post: processed open")
Mock.Advance(0.3)
Assert(Controls.Graph.Legend:find("RTA POST", 1, true) ~= nil, "Post label")
Mock.Press(Controls.RtaPost, false)
Mock.Press(Controls.Rta, false)
Mock.Advance(0.3)
AssertEq(Controls.Graph.Legend:find("RTA PRE", 1, true), nil, "RTA off: not drawn")
Mock.Press(Controls.Rta, true)
Near(CurveDb({active = true, hpf = 80, eq = {}}, 80), -3, 0.1, "HPF -3 dB at its corner")
Near(CurveDb({active = true, hpf = 20, eq = {{f = 1000, gain = -6, bw = 0.33}}}, 1000), -6, 0.2, "bell depth at centre")
AssertEq(CurveDb({active = false}, 100), 0, "bypass draws flat")
BandExp2["applied.gain"].Value = -9
Mock.Advance(0.3)
AssertEq(BandCut[2], -9, "band 2 live cut read from its expander")
Assert(Controls.Graph.Legend:find("#E06A5A", 1, true) ~= nil, "live band cut drawn")
BandExp2["applied.gain"].Value = 0
Mock.Advance(0.3)
AssertEq(BandCut[2], 0, "cut released")

--*** pure functions ***
local ok, text, d = GainVerdict(40, -30, -20)
AssertEq(ok, true, "40 dB headroom OK")
Assert(text:find("Gain set within threshold", 1, true), "threshold text")
ok, text, d = GainVerdict(20, -50, -30)
AssertEq(ok, false, "20 dB too quiet")
AssertEq(d, 25, "raise by 25")
Assert(text:find("raise Test Output Gain by 25 dB, to -5 dB", 1, true), "raise text: " .. text)
ok, text, d = GainVerdict(20, -50, -10)
Assert(text:find("amplifier", 1, true), "past full gain -> amplifier: " .. text)
ok, text, d = GainVerdict(70, -20, -10)
AssertEq(d, -25, "lower by 25")
Assert(text:find("lower Test Output Gain by 25 dB", 1, true), "lower text: " .. text)
ok, text, d = GainVerdict(50, -2, -10)
AssertEq(ok, false, "hot mic")
Assert(text:find("Too hot", 1, true), "hot text")
AssertEq(SpeechRt({0.5, 1.0, 0.68, 4.62, 1.12, 1.43}), 1.12, "speech RT60 is the median: one bad band can't set it")
local sus = SuspectBands({0.55, 1.01, 0.78, 6.29, 1.14, 1.12})
AssertEq(#sus, 1, "one suspect band")
AssertEq(sus[1], 4, "1 kHz is the suspect")
AssertEq(#SuspectBands({0.7, 1.1, 0.55, 0.5, 0.45, 0.4}), 0, "normal room: no suspect band")
AssertEq(GradeFor(0.35), "Excellent", "grade excellent")
AssertEq(GradeFor(0.6), "Good", "grade good at limit")
AssertEq(GradeFor(0.75), "Fair", "grade fair")
AssertEq(GradeFor(1.2), "Poor", "grade poor")
AssertEq(GradeFor(0), "Not measured", "grade unmeasured")
Near(SweepFreq(0, "up"), 100, 0.01, "sweep starts low")
Near(SweepFreq(SweepTime, "up"), 5000, 0.01, "sweep ends high")
Near(SweepFreq(0, "down"), 5000, 0.01, "down sweep starts high")
local resp = {}
for k = 1, GridSize() do resp[k] = 0 end
resp[GridIndex(800)] = 7
local probs = FindProblems(resp, {0.5, 0.5, 0.5, 0.5, 0.5, 0.5})
AssertEq(#probs, 1, "one peak found")
Near(probs[1].f, 800, 30, "peak at 800")
probs = FindProblems(resp, {0.5, 1.0, 0.5, 0.5, 0.5, 0.5})
AssertEq(#probs, 2, "peak + long band")
Near(probs[1].f, 250, 1, "long band 250 first by frequency")
local enc = EncodeProblems(probs)
local dec = DecodeProblems(enc)
AssertEq(#dec, 2, "decode count")
Near(dec[2].f, probs[2].f, 0.1, "decode freq")
local lo = ComputeSettings("Low", false, 0.5, -70, -25, probs)
local hi = ComputeSettings("High", false, 0.5, -70, -25, probs)
Assert(hi.eq[1].gain < lo.eq[1].gain, "High cuts deeper than Low")
Assert(lo.eq[1].gain < 0, "cuts are negative")
AssertEq(hi.threshold, -40, "High threshold 15 below speech")
local by = ComputeSettings("High", true, 0.5, -70, -25, probs)
AssertEq(by.active, false, "bypass inactive")
AssertEq(#by.eq, 0, "bypass no EQ")
AssertEq(FreqText(160), "160 Hz", "freq text Hz")
AssertEq(FreqText(2000), "2 kHz", "freq text kHz")

--*** Launch before calibration ***
AssertEq(Controls.LaunchTest.IsDisabled, true, "Launch Test disabled at start")
AssertEq(Controls.Calibrate.IsDisabled, false, "Calibrate enabled at start")
Mock.Press(Controls.LaunchTest)
AssertEq(Controls.Measuring.Boolean, false, "launch refused before calibration")
Assert(Controls.Status.String:find("Calibrate first", 1, true), "says calibrate first")

--*** Calibrate prompt: cancel ***
Mock.Press(Controls.Calibrate)
AssertEq(Controls.PromptText.IsInvisible, false, "prompt shown")
Assert(Controls.PromptText.String:find("a bit loud", 1, true), "prompt text")
AssertEq(TestGain.mute.Boolean, true, "nothing plays before Yes")
Mock.Press(Controls.PromptCancel)
AssertEq(Controls.PromptText.IsInvisible, true, "prompt hidden after cancel")
Mock.Advance(3)
AssertEq(Controls.Measuring.Boolean, false, "cancel started nothing")
Assert(Controls.Status.String:find("default room values", 1, true), "cancel restores the normal status: " .. Controls.Status.String)

--*** Calibrate: too quiet ***
Controls.TestLevel.Value = -45
Mock.Press(Controls.Calibrate)
Mock.Press(Controls.PromptYes)
AssertEq(Controls.PromptYes.IsInvisible, true, "prompt hidden after yes")
AssertEq(Controls.Measuring.Boolean, true, "calibrating")
AssertEq(Controls.Calibrate.IsDisabled, true, "Calibrate disabled while calibrating")
AssertEq(Controls.LaunchTest.IsDisabled, true, "Launch Test disabled while calibrating")
Mock.Advance(1)
AssertEq(Sine.frequency.Value, 1000, "1 kHz calibration tone")
AssertEq(Abp.frequency.Value, 1000, "band-pass on 1 kHz")
Mock.Advance(5)
AssertEq(Controls.Measuring.Boolean, false, "calibration done")
AssertEq(Controls.GainOk.Boolean, false, "too quiet -> not OK")
Assert(Controls.GainCheck.String:find("raise Test Output Gain by", 1, true), "tells the tech to raise: " .. Controls.GainCheck.String)
AssertEq(TestGain.mute.Boolean, true, "muted after calibration")
AssertEq(Controls.LaunchTest.IsDisabled, true, "Launch Test still disabled after a failed calibration")
Mock.Press(Controls.LaunchTest)
AssertEq(Controls.Measuring.Boolean, false, "launch refused after a failed calibration")

--*** Calibrate: OK ***
Controls.TestLevel.Value = -20
Mock.Press(Controls.Calibrate)
Mock.Press(Controls.PromptYes)
Mock.Advance(6)
AssertEq(Controls.GainOk.Boolean, true, "gain OK: " .. Controls.GainCheck.String)
AssertEq(Controls.LaunchTest.IsDisabled, false, "Launch Test enabled after a passing calibration")
AssertEq(Controls.Calibrate.IsDisabled, false, "Calibrate enabled again")
Assert(Controls.GainCheck.String:find("Gain set within threshold", 1, true), "within threshold text")
Near(Controls.NoiseFloor.Value, -70, 1, "broadband noise floor")

--*** changing the gain after calibration needs a new calibration ***
Mock.Press(Controls.TestLevel, -15)
AssertEq(Controls.GainOk.Boolean, false, "gain change clears OK")
AssertEq(Controls.LaunchTest.IsDisabled, true, "gain change disables Launch Test")
Mock.Press(Controls.LaunchTest)
AssertEq(Controls.Measuring.Boolean, false, "launch refused after a gain change")
Mock.Press(Controls.TestLevel, -20)
Mock.Press(Controls.Calibrate)
Mock.Press(Controls.PromptYes)
Mock.Advance(6)
AssertEq(Controls.GainOk.Boolean, true, "recalibrated")

--*** full test ***
Mock.Press(Controls.LaunchTest)
AssertEq(Controls.Measuring.Boolean, true, "testing")
AssertEq(Controls.LaunchTest.IsDisabled, true, "Launch Test disabled while testing")
AssertEq(Controls.Calibrate.IsDisabled, true, "Calibrate disabled while testing")
AssertEq(OutGain.mute.Boolean, true, "mic out muted while testing")
Mock.Advance(#Bands * FloorTime + 1.5) -- into the first sweep
local f1 = Sine.frequency.Value
Mock.Advance(1)
local f2 = Sine.frequency.Value
Assert(f2 > f1 and f1 >= 100 and f2 <= 5000, string.format("sweep rising (%.0f -> %.0f)", f1, f2))
AssertEq(Abp.frequency.Value, f2, "band-pass follows the sweep")
AssertEq(TestGain.mute.Boolean, false, "sine playing")
Mock.Advance(60)
AssertEq(Controls.Measuring.Boolean, false, "test finished")
AssertEq(Controls.LaunchTest.IsDisabled, true, "a finished test disables Launch Test")
Mock.Advance(0.3)
Assert(Controls.Graph.Legend:find("0.50s", 1, true) ~= nil or Controls.Graph.Legend:find("s</text>", 1, true) ~= nil,
  "band RT60 drawn on the graph")
AssertEq(Controls.LaunchTest.Legend, "Calibrate First", "legend says why it is off")
AssertEq(Controls.GainOk.Boolean, false, "a finished test clears Gain OK")
Assert(Controls.GainCheck.String:find("Calibrate before the next test", 1, true), "asks for a new calibration")
AssertEq(Controls.Calibrate.IsDisabled, false, "Calibrate enabled after the test")
AssertEq(StatusCode, 0, "status OK: " .. Controls.Status.String)
for i, f in ipairs(Bands) do
  Near(Controls.BandRT[i].Value, Room.rt[f], Room.rt[f] * 0.15, "RT60 " .. f .. " Hz")
end
Near(Controls.RT60.Value, 0.5, 0.06, "speech RT60")
Assert(AppliedSettings.bands[2].depth > AppliedSettings.bands[6].depth, "long 250 Hz band gets more depth than 4 kHz")
Assert(AppliedSettings.bands[2].release > AppliedSettings.bands[6].release, "long band gets a longer release")
Assert(Controls.Applied.String:find("6-band expander", 1, true), "applied text names the bands: " .. Controls.Applied.String)
Mock.Press(Controls.LaunchTest)
AssertEq(Controls.Measuring.Boolean, false, "second launch refused without a new calibration")
AssertEq(Controls.Grade.String, "Good", "grade Good")
Assert(Controls.MeterLimit.Value < 0.3, "meter limit small (got " .. Controls.MeterLimit.Value .. ")")
local found160, found250 = false, false
for _, p in ipairs(Analysis.problems) do
  if math.abs(math.log(p.f / 160, 2)) < 0.17 then found160 = true end
  if math.abs(math.log(p.f / 250, 2)) < 0.25 then found250 = true end
end
Assert(found160, "room mode near 160 Hz found: " .. Controls.Problems.String)
Assert(found250, "long 250 Hz band found: " .. Controls.Problems.String)
Assert(#Analysis.problems <= 4, "at most 4 cuts")
AssertEq(TestGain.mute.Boolean, true, "test muted after")
AssertEq(OutGain.mute.Boolean, false, "mic out back on")
Assert(Controls.AnalysisData.String ~= "", "analysis saved for redeploy")

--*** EQ applied, Low / Medium / High ***
local p1 = Analysis.problems[1]
Near(Peq["frequency.1"].Value, p1.f, 0.01, "EQ band 1 frequency")
Assert(Peq["gain.1"].Value < 0, "EQ band 1 cut")
AssertEq(Peq["bypass.1"].Boolean, false, "EQ band 1 on")
local medCut = Peq["gain.1"].Value
Mock.Press(Controls.Reduction, "High")
Assert(Peq["gain.1"].Value < medCut, "High cuts deeper")
AssertEq(BandExp1.ratio.Value, 4, "High ratio on every band")
AssertEq(BandExp6.ratio.Value, 4, "High ratio band 6")
Mock.Press(Controls.Reduction, "Low")
Assert(Peq["gain.1"].Value > medCut, "Low cuts less")
AssertEq(Hpf.frequency.Value, 60, "Low HPF")
if #Analysis.problems < 4 then
  AssertEq(Peq["bypass.4"].Boolean, true, "unused EQ band bypassed")
end
Assert(Controls.Applied.String:find("^Low: HPF 60 Hz | EQ"), "applied text: " .. Controls.Applied.String)

--*** Bypass ***
Mock.Press(Controls.Bypass, true)
AssertEq(BandExp1.bypass.Boolean, true, "bypass: band expanders off")
AssertEq(BandMix1["input.2.mute"].Boolean, true, "bypass: band path closed")
AssertEq(BandMix1["input.3.mute"].Boolean, true, "bypass: expanded band closed")
AssertEq(BandMix1["input.1.mute"].Boolean, false, "bypass: dry open")
AssertEq(Peq.bypass.Boolean, true, "bypass: EQ off")
AssertEq(Hpf.bypass.Boolean, true, "bypass: HPF off")
AssertEq(Peq["gain.1"].Value, 0, "bypass: EQ gains flat")
AssertEq(Controls.Reduction.String, "Low", "bypass keeps the selection")
Assert(Controls.Applied.String:find("^Bypass"), "applied says bypass")
Mock.Press(Controls.Bypass, false)
AssertEq(BandExp1.bypass.Boolean, false, "unbypass: band expanders on")
AssertEq(BandMix1["input.3.mute"].Boolean, false, "unbypass: expanded band open")
Assert(Peq["gain.1"].Value < 0, "unbypass: cuts back")

--*** speech tracking ***
Mock.Press(Controls.Reduction, "High")
Room.talk = -22
Mock.Advance(30)
Near(Controls.SpeechLevel.Value, -22, 1.5, "speech level follows the talker")
Near(BandSpeech[3] or -999, Controls.SpeechLevel.Value - 8, 2, "band speech level tracked from the detector")
Near(BandExp3["threshold.level"].Value, BandSpeech[3] - 15, 1.01, "High band threshold 15 below that band's speech")
Room.talk = nil

local function Recal()
  Mock.Press(Controls.Calibrate)
  Mock.Press(Controls.PromptYes)
  Mock.Advance(6)
  AssertEq(Controls.LaunchTest.IsDisabled, false, "recalibrated: Launch Test enabled")
end

--*** cancel mid-test keeps the calibration ***
local rt250 = Controls.BandRT[2].Value
Recal()
Mock.Press(Controls.LaunchTest)
Mock.Advance(6)
Mock.Press(Controls.Cancel)
AssertEq(Controls.Measuring.Boolean, false, "cancel stops")
AssertEq(TestGain.mute.Boolean, true, "cancel mutes test")
AssertEq(OutGain.mute.Boolean, false, "cancel unmutes mic")
Assert(Controls.Status.String:find("cancelled", 1, true), "cancel text")
AssertEq(Controls.BandRT[2].Value, rt250, "cancel keeps results")
AssertEq(Controls.LaunchTest.IsDisabled, false, "a cancelled test keeps the calibration")

--*** a poor room ***
for f, _ in pairs(Room.rt) do Room.rt[f] = 1.4 end
Mock.Press(Controls.LaunchTest)
Mock.Advance(90)
AssertEq(Controls.Grade.String, "Poor", "long room grades Poor (RT60 " .. Controls.RT60.Value .. ")")

--*** too hot at the mic ***
Room.base = 10
Mock.Press(Controls.Calibrate)
Mock.Press(Controls.PromptYes)
Mock.Advance(6)
AssertEq(Controls.GainOk.Boolean, false, "too hot -> not OK")
Assert(Controls.GainCheck.String:find("lower Test Output Gain", 1, true), "tells the tech to lower: " .. Controls.GainCheck.String)

Mock.realprint(string.format("Dereverb_test: %d passed, %d failed", Mock.passes, Mock.failures))
