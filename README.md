# Vivo~Dereverb 1.1.0.0

Q-SYS plugin. It measures the room's RT60 with a test signal and the room mic, then cuts the reverb tail on
the mic with **None / Low / Med / High**, using settings worked out from the measurement and the live speech level.

This is reverb **tail** reduction: a downward expander pushes down the decay between words and syllables. It cannot
remove reverb inside a word. Q-SYS has no embeddable dereverb block, and Lua cannot process audio samples.
Agree with the customer that this is what they are getting.

## Pins
| Pin | Dir | Wire to |
|---|---|---|
| Mic In | in | the room mic (after preamp/AEC, before the mixer) |
| Mic Out | out | processed mic (post reverb reduction) |
| Test Signal Out | out | a room speaker, **through a mixer crosspoint or gain that is OFF by default** |

**Why the crosspoint:** the plugin mutes the test signal from its script. Before the script starts (deploy or boot), or
if it faults, an embedded block could pass audio. In Pink Noise mode that is full-band noise into the room.

## Signal flow (embedded blocks)
```
Mic In -> Hpf -> Exp -> OutGain -> Mic Out
             \-> Meter            (mic level, post-HPF: floor, decay, speech)
Player|Pink -> TestGain -> Test Signal Out
                      \-> LoopMeter  (the test signal itself: the meter's own decay)
```

## Properties
- **Test Signal**: `Audio File` (embedded 1-track player, file under `Audio/`, at least Burst Time long; it only plays
  when the script triggers it) or `Pink Noise` (built-in generator, no file).
- **Debug Print**: per-burst RT60 in the debug window.

## Controls (built in, no Text Controller controls to create)
| Control | Type | Notes |
|---|---|---|
| Reduction | Text (combo) | None / Low / Med / High |
| ReductionSelect 1-4 | Button Toggle | same, as radio buttons for a UCI |
| Measure / Cancel | Button Trigger | |
| Measuring | LED | |
| RT60 | Knob s, read-only | median of the bursts |
| MeterLimit | Knob s, read-only | how fast the meter itself can fall (loop meter); RT60 below 1.5x this is flagged as an upper bound |
| NoiseFloor | Knob dB, read-only | median over 1.5 s, post-HPF |
| TestAtMic | Knob dB, read-only | steady test level at the mic |
| SpeechLevel | Knob dB, read-only | 90th percentile of the mic above floor +15 dB, last 20 s, smoothed |
| MicLevel | Meter | |
| TestFile, TestLevel, BurstTime, Averages | setup | Test Level sets the test gain |
| MuteMicWhileMeasuring | Button Toggle (default on) | mutes Mic Out during a measure so the far end and PA do not get the noise |
| Applied | Text | the exact settings in use |
| Status | Status | 0 OK, 1 compromised (default values, failed/cancelled measure, meter-limited, a missing or rejected control), 2 fault (mic meter, test mute or player missing) |

## Reduction settings
| | Ratio | Depth* | Threshold** | Release | HPF*** |
|---|---|---|---|---|---|
| None | 1:1, bypassed where the block has a bypass control | 0 | - | - | 20 Hz |
| Low | 1.5:1 | 6 dB | speech -30 | RT60 x 0.5 | 70 Hz |
| Med | 2.5:1 | 12 dB | speech -22 | RT60 x 0.35 | 90 Hz |
| High | 4:1 | 20 dB | speech -15 | RT60 x 0.2 | 110 Hz |

\* depth x (RT60 / 0.6 s), held to 3-30 dB. \** never below floor +6 dB, never above speech -6 dB. Before speech has been
heard the reference is Test At Mic -10 dB, then -35 dB. \*** +20 Hz when RT60 > 1.2 s. Release held to 20-500 ms.

## Check on the first run in Designer (cannot be checked offline)
1. **Control names.** Pins (`Input`/`Output`), Pink `level`/`mute` and player `filename`/`root`/`play`/`stop` are confirmed.
   The names on the expander, high-pass, level meter and gain blocks are not. The plugin tries the names in `DspNames`
   (near the top of the runtime block) and lists any it cannot find, or any that did not accept a value ("rejected"),
   in Status until they are fixed. Compare with Tools > View Component Controls Info.
2. **Units.** Expander attack/hold/release are written in seconds. If they show up as ms (a 0.18 s release appearing as
   0.18 ms), Status shows "rejected" or the Applied text will not match the block. Then scale them in `ApplyReduction`.
3. **Meter speed.** Wire Test Signal Out straight to Mic In and run Measure. RT60 should read about the same as Meter
   Limit (the loop has no room), and Meter Limit should be well under the room's RT60.
4. **Listening test** of Low / Med / High on real speech.

## Redeploy
RT60, NoiseFloor and SpeechLevel go back to the values saved in the design when it is redeployed. After commissioning,
measure, then save the design (Designer keeps the measured values), or run Measure again after every redeploy.

## Install
Copy `Dereverb.qplug` to both Designer plugin folders (`OneDrive - Vivo Technologies\QSC\Q-Sys Designer\Plugins\Dereverb\`
and `...\Documents\QSC\Q-Sys Designer\Plugins\Dereverb\`), then restart Designer.

## Emulate test steps
1. Drop the plugin into a new design version. Wire a mic to Mic In and a speaker to Test Signal Out through an OFF crosspoint.
2. Status: fix any name it lists in `DspNames`.
3. Select None / Low / Med / High: Applied and the Exp/Hpf block values change; None bypasses them.
4. Set Test File (or Pink Noise), press Measure: Measuring lights, Mic Out mutes, bursts play. Press Cancel: everything stops at once.
5. On a Core: the loopback check above, then Measure in the quiet room, pick Med and listen to Mic Out.

## Deploy danger
MEDIUM once the Designer checks pass: two-way door, one room, sits in the mic path. HIGH until the control names are confirmed.

## Tests
```
cd tests
py <KIT>/tools/run_test.py Dereverb_test.lua        # 105 checks, simulated room with meter ballistics
py <KIT>/tools/run_test.py Dereverb_pink_test.lua   # 25 checks, fallbacks and safety faults
```
