# Vivo~Dereverb 3.0.0.0

Q-SYS plugin for mic room tuning. A sine test played in the room finds the **reverberant frequencies** and the
**reverb time per band**, grades the room's acoustics (**Poor / Fair / Good / Excellent**), and processes the mic
so the echo is less noticeable: EQ cuts at the problem frequencies plus reverb tail reduction, at **Low / Medium / High**.

Q-SYS Lua cannot read audio samples, so all analysis uses meters on embedded filters. It does not do FFT or
deconvolution. The processing reduces the reverb heard between words and at the ringing frequencies. It cannot
remove reverb from inside a word.

## Tech workflow
1. Wire it up (see Pins). Route **Test Signal Out through a crosspoint that is off by default** to a room speaker.
2. Press **Calibrate**. A prompt asks: *"This will be a bit loud. Are you sure?"* Press **Yes** or **Cancel**.
3. A 1 kHz tone plays and the plugin checks it at the mic against the noise floor. **Gain Check** then shows one of:
   - "Raise Test Output Gain by X dB, to Y dB"
   - "Lower Test Output Gain by X dB" (or "Too hot at the mic")
   - "Too quiet even at full Test Output Gain: raise the amplifier/speaker level"
   - **"Gain set within threshold"** (the Gain OK LED lights)
   Adjust **Test Output Gain** and calibrate again until it passes.
4. Press **Launch Test**. It stays disabled until a calibration passes at the current Test Output Gain, and a finished test needs a new calibration before the next one. It takes about
   35 s with 2 passes. Mic Out is muted during the test (the Mute Mic While Testing toggle, on by default).
5. Read **Room Acoustics**: Grade, Speech RT60, RT60 per band, Problem Frequencies.
6. Choose **Reduction** (drop-down Low / Medium / High). Use **Bypass** to compare with the dry mic.

## What the test does
- Noise floor through the analysis band-pass at each octave (0.6 s each).
- Each pass:
  1. A 3 s log sine sweep from 100 Hz to 5 kHz. A band-pass on the mic follows the tone, which gives the response
     curve on a 1/12-octave grid. Passes alternate up and down so the meter's lag cancels out.
  2. A 1 s tone at each octave (125, 250, 500, 1k, 2k, 4k), cut off hard, and the decay timed (T20, shorter in noisy
     rooms) for the RT60 per band.
- **Results:** median per band over the passes. **Speech RT60** = median of 500 Hz, 1 kHz and 2 kHz.
  **Grade:** Excellent up to 0.4 s, Good up to 0.6 s, Fair up to 0.9 s, otherwise Poor.
- **Problem frequencies** (up to 4):
  - response peaks at least 3 dB above the 1-octave average, scored higher where that band also rings long
  - any octave whose RT60 is at least 1.25x the median of the bands
  - kept at least 1/3 octave apart
- **Meter Limit:** a loop meter on the test signal measures the meter's own decay. If the speech RT60 is under 1.5x
  that, Status says the values are upper bounds.

## Processing
`Mic In -> High-Pass -> Parametric EQ (4 bands) -> Expander -> Output Gain -> Mic Out`

| | EQ cut* | Expander ratio / depth** | Threshold | Release | HPF |
|---|---|---|---|---|---|
| Low | x0.5 | 1.5:1 / 6 dB | speech -30 dB | RT60 x 0.5 | 60 Hz |
| Medium | x1 | 2.5:1 / 12 dB | speech -22 dB | RT60 x 0.35 | 80 Hz |
| High | x1.5 | 4:1 / 20 dB | speech -15 dB | RT60 x 0.2 | 100 Hz |

\* base cut = 0.7 x peak excess + 6 x (band RT ratio - 1), held to 2-8 dB, then scaled and held to 1-12 dB. Peaks get
1/3-octave cuts, long bands 1-octave cuts. \** depth x (RT60 / 0.6 s), held to 3-30 dB. The threshold follows the live
speech level (90th percentile over 20 s), and stays between the noise floor +6 dB and speech -6 dB.
**Bypass** sets the high-pass, EQ and expander flat (and bypasses each block where it has a bypass control). The
Reduction choice is kept.

## Pins
| Pin | Dir | Wire to |
|---|---|---|
| Mic In | in | room mic (after preamp/AEC, before the mixer) |
| Mic Out | out | processed mic |
| Test Signal Out | out | room speaker through an off-by-default crosspoint |

## Controls (built in)
Reduction (drop-down), Bypass, Calibrate, PromptText/PromptYes/PromptCancel (shown only while asking), GainCheck,
GainOk, LaunchTest, Cancel, Measuring, TestLevel ("Test Output Gain", -60 to 0 dB, default -20), Passes (1-3, default 2),
MuteMicWhileMeasuring, Grade, RT60 (speech), BandRT 1-6, Problems, NoiseFloor, MeterLimit, SpeechLevel, MicLevel,
Applied, AnalysisData (hidden; keeps the problem list for a redeploy), Status.

Status codes:
- **0** OK
- **1** compromised: default values, a failed or cancelled test, meter-limited, or a missing or rejected control
- **2** fault: the analysis meter, band-pass, sine or test-gain mute is missing (testing is blocked)

## 3.0.0.0: multiband expander
The single broadband expander is replaced by **six octave-band expanders** (125 Hz - 4 kHz), in series stages built
the way Vivo~Dynamic EQ builds its bands. Each stage is `in - BP(in) + Exp(BP(in))` through a 3x1 mixer with input 2
inverted. With the expander open the stage is flat. Below threshold, that octave is turned down by up to the depth.

**What the test sets, once:**
- Per band, from that band's RT60: depth = profile depth x (RT60 / 0.6 s), held to 3-30 dB, and release = RT60 x
  the profile's release factor, held to 20-500 ms.
- A long, boomy band gets cut deeper and held longer than a dry band.

**What runs constantly:**
- The six expanders, in DSP, sample by sample.
- In Lua every 2 s: each band's threshold follows that band's speech level. This is the 90th percentile of the
  expander's own `detector.level` while the broadband mic shows speech. The threshold sits at band speech minus the
  profile margin, at least band floor +6 dB, at most band speech -6 dB, within -60..0 dB.
- Until a band has 20 speech samples, it assumes the broadband level -8 dB.

**Graph:** red bars show each band's live cut (from the expanders' `applied.gain`).

**Bypass:** each stage passes only its dry input, and the band expanders are bypassed.

New embedded blocks: `BandBP1-6` (filter_bandpass, 1 octave), `BandExp1-6` (expander), `BandMix1-6` (mixer 3x1).
The `Exp` block is gone. Drop in a fresh copy: the components changed.

## 2.5.0.0 changes
- **Graph on Main** (the same approach as Vivo~Dynamic EQ: SVG text in a button legend):
  - a live RTA in 1/6 octave, with Pre (Mic In) or Post (processed) chosen by the **RTA** and **Post** buttons
  - the processing curve (HPF + EQ cuts), with each cut marked and labelled
  - the measured RT60 per octave along the top, coloured by grade
  - while running, an orange marker at the test tone and CALIBRATING / TESTING; otherwise BYPASSED when bypassed
- Cost per frame, measured offline: 43k Lua instructions for a full rebuild and 17k for an RTA-only frame (Dynamic
  EQ failed at about 255k).
- **Message** (a neutral text box) replaces the orange Status box on both pages. Status still exists with its pin and
  code for monitoring. It is just not drawn.
- New embedded blocks: `RtaSel` (2x1 mixer) and `RtaBP` (rta_bandpass, 61 bands). Their names are the ones
  Designer 10.5 showed for Dynamic EQ.

## 2.4.0.0 changes (code review)
- Start-up sets the button state and hides the prompt **first**, then runs each probe step guarded, so an error can no
  longer leave Launch Test enabled. Debug Output prints `LaunchTest disabled = true` at start.
- The Launch Test legend reads **Calibrate First** while it is disabled, and "Testing..." during a run.
- A run keeps the Test Output Gain it started with: calibration records the gain it actually played at.
- A run-time error during a run stops it safely: the tone goes off, the mic comes back, and Status says so.
- A value clamped far outside a control's range is printed (a wrong sign or units can no longer pass silently).
- RT60 results are held to 0-10 s, the knob range. Cancelling the prompt restores the normal status text.

## 2.3.0.0 changes
- **Launch Test is disabled** until a calibration passes at the current Test Output Gain. Changing the gain disables
  it again.
- A test that runs to the end **uses up the calibration**: Gain OK goes off, Gain Check says "Test finished:
  Calibrate before the next test", and Launch Test is disabled again. A cancelled or faulted test keeps the
  calibration.
- Calibrate and Launch Test are both disabled while a calibration or test is running.
- Expander threshold is held to -60..0 dB (the 10.5 block's range is -60..20), and Bypass writes -60. This stops
  the "outside -60..20" debug lines.

## 2.2.0.0 changes (from the first Designer 10.5 test of 2.1)
- Two pages. **Main**: Reduction, Bypass, Room grade, Speech level, Mic meter, Applied, Status. **Setup**: Calibrate,
  Launch Test, Gain check, Test Output Gain, Passes, Mute Mic While Testing, and all the Room Acoustics results.
- Expander names confirmed: `threshold.level`, `ratio`, `attack` (0.005-0.1 s), `release`, `depth`, `soft.knee`,
  `detector.level`, `bypass`. It has **no hold** control, so hold is optional now. Before, "Exp.hold not found" kept
  Status at Compromised. Attack is written as 5 ms, the block's fastest.
- Meters: `response.time` exists on the level meters, and setting it fixed the meter limit (RT60s went from about
  4.2 s on every band to 0.5-1.4 s).
- **Speech RT60** is now the median of 500 Hz, 1 kHz and 2 kHz, not the mean. In that test 1 kHz read 4.6 and 8.0 s
  while the other bands read 0.5-1.4 s, and the mean (2.74 s) set the grade by itself.
- A band that rings more than 2.5x the median of the other bands is named in Status, with each pass's value, as a
  likely feedback path from the mic to the speakers or a steady noise. Status stays Compromised until a clean test.
- The control dump lists only the block's own controls (10.5 returned the whole plugin for a component handle).

## 2.1.0.0 changes
- Layout uses the native light Q-SYS look: Designer ignored the dark panel fill and label colours (black text on
  light grey, Header titles nearly invisible). Sections are now titled group boxes on a 500 px grid, the mic meter has
  no number box, and the Status box is 40 px tall instead of 76.
- RT60, band RT60 and Meter Limit use the Float unit: "Seconds" showed as 00:00:04.
- Control names: when no name in `DspNames` exists, the block's own control list is searched by whole word
  (`Keywords`, so "hold" never matches "threshold"). Debug Output then prints `Exp.hold: using control '...'`, and
  for anything still missing a `<Block> controls: ...` line. Put the real names into `DspNames`.
- A value outside the block's own range (MinValue..MaxValue) is clamped instead of reported as "rejected value".
  A value that is in range but doesn't read back still prints wrote/read/range to Debug Output (units mismatch).
- The meters' response time (`rms.response.time` and similar) is set to 10 ms at start. First Designer test of 1.1:
  the meter itself decayed in about 4.1 s, so every RT60 came out as about 4.2 s (meter-limited). If the meter
  has no such control, Status says so and Debug Output prints the `AMeter controls` line to send back.

## Check on the first run in Designer (cannot be checked offline)
1. **Control names.** The embedded block control names are not confirmed: sine `frequency`, band-pass `frequency`,
   EQ `frequency.N` / `gain.N` / `bandwidth.N` / `bypass.N`, the expander, the meters and the gains. The plugin tries
   the names in `DspNames` (top of the runtime block). Status lists any it cannot find, or any that did not accept a
   value, until they are fixed. Compare with Tools > View Component Controls Info.
2. **Units.** Expander times are written in seconds and EQ bandwidth in octaves. A "rejected value" in Status points
   to a units mismatch.
3. **Band-pass width.** The analysis filter uses the block's default width. It should be about 1/3 octave or narrower.
4. **Loopback.** Wire Test Signal Out straight to Mic In and run the test. Every band should read about the same as
   Meter Limit.
5. **Listening test** of Low / Medium / High and Bypass on real speech.

## Redeploy
Results are control values. They go back to what is saved in the design on redeploy, so save the design after
commissioning or run the test again.

## Install
Copy `Dereverb.qplug` to both Designer plugin folders (`OneDrive - Vivo Technologies\QSC\Q-Sys Designer\Plugins\Dereverb\`
and `...\Documents\QSC\Q-Sys Designer\Plugins\Dereverb\`), then restart Designer. 2.0 replaces 1.x: the controls
changed, so drop in a fresh copy instead of upgrading one in a design.

## Deploy danger
HIGH until the Designer checks pass (unconfirmed control names, and it plays tones into the room). After that it is
MEDIUM (two-way door, one room, in the mic path).

## Tests
```
cd tests
py <KIT>/tools/run_test.py Dereverb_test.lua          # 241 checks, simulated room (160 Hz mode, long 250 Hz band)
py <KIT>/tools/run_test.py Dereverb_draw_cost.lua     # graph cost per frame (Core execution limit)
py <KIT>/tools/run_test.py Dereverb_safety_test.lua   # 41 checks: RTA missing, run error, real 10.5 expander names, dump filter, missing names, keyword search, range clamp, fast meters, safety faults
```
