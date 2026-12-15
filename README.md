# LiveCue 2

[**Visit the LiveCue website**](https://shanetabr.github.io/LiveCue/) · [**Download for Mac**](https://github.com/Shanetabr/LiveCue/releases/download/v2/LiveCue-v2-macOS-arm64.zip) · [**Watch the 60-second demo**](https://shanetabr.github.io/LiveCue/#demo)

**Say a word on comms, fire a cue.** LiveCue is a macOS app that transcribes
live talkback audio on the device and turns spoken keywords into MIDI show
control: QLab cues, MIDI Show Control for lighting desks, or console macros.

Free and open source under the [MIT license](LICENSE). Speech recognition runs on your Mac. With speech assets installed, you can work offline. Optional session sharing sends transcripts and rules to invited Macs on the local network.

For church production teams, LiveCue gives volunteers a way to catch a missed standby call and lets directors rehearse a spoken cue with a visual alert before connecting show outputs.

The ZIP requires Apple silicon and macOS 26 or later. See the [release notes and checksum](https://github.com/Shanetabr/LiveCue/releases/tag/v2). It is ad hoc signed and has not been notarized by Apple. If macOS blocks the app, you can [build from source](#build-and-run).

[![Watch the LiveCue demo with sample rehearsal data](docs/screenshot.png)](https://github.com/Shanetabr/LiveCue/releases/download/v2/LiveCue-v2.mp4)

*The images show LiveCue’s SwiftUI views with sample rehearsal data.*

[Operator guide](docs/README.md) · [Build v2](#build-and-run) · [Troubleshooting](docs/TROUBLESHOOTING.md) · [Changes](CHANGELOG.md)

[Maintainer handoff for Claude on Shane’s Mac · Publish GitHub Pages](docs/dev-notes/CLAUDE_V2_PAGES_HANDOFF.md)

## What it does

- [Train a phrase](#train-a-personal-cue-phrase) with six takes and rehearse before enabling voice triggers.
- [Share the session](#share-one-session-across-macs) with read-only viewers. The master controls recording and cues.
- [Pause, resume or clear](#pause-or-clear-a-transcript) from the session header.

```
 comms mic ─► audio interface / Dante ─► LiveCue ─► transcript on screen
                                            │
                     "Front of House" ──────┴─► MIDI ─► QLab · Eos · grandMA · WING
```

- **Live transcript of up to 6 comms channels at once.** One CoreAudio tap
  feeds a separate speech transcriber per channel. The transcript is
  timestamped, with colored speaker names, compact vertical meters in the header and a collapsible Rules sidebar.
- **Keyword rules → show control.** Contains, exact or prefix matching, an
  optional per-channel scope, and a per-rule cooldown so recognition jitter
  can't double-fire a cue. Matching is whole-word ("cue 1" never fires on
  "cue 10") and ignores punctuation the speech engine adds. Actions:
  - MIDI Note On/Off, Control Change, Program Change
  - **MIDI Show Control** (RP-002 SysEx: GO / STOP / RESUME / GO OFF with cue and list, FIRE with a macro number)
  - a visual alert that flashes the screen border
- **Network MIDI (RTP-MIDI)** through real CoreMIDI network endpoints, plus
  Bonjour discovery of `_apple-midi._udp` hosts, direct USB output, and an
  optional bidirectional WING bridge.
- **Pro audio inputs**: any CoreAudio device, including Dante Virtual
  Soundcard, AVB and USB interfaces, with per-input channel mapping.
- **Test Connection and a Status window** (Connection menu). Test Connection checks each hop to the console:
  this Mac's network session, the audio Mac on the network, the WING Lamp
  Bridge, the WING, and finally the lamp. It explains each problem in plain
  words. The Status window shows what's working right now. LiveCue checks
  the bridge every 10 seconds, and the Status window reports replies.
- **Input gain per channel** (−24 to +24 dB, adjustable while listening), with
  true-dBFS level meters, a **CLIP** badge, and an **INPUT CLIPPING** warning
  when the signal is already distorted before it reaches LiveCue.
- **Adjustable WING lamp flash**: presets (Quick blink, Pulse, Slow blink,
  Long flash) or your own time on, time off, number of flashes and
  brightness, with a preview of the pattern. It's used by the Front of House
  rule and its Test button, and always ends with the lamp off.
- **Show files**: `.livecue` session documents with Save / Save As / Open
  Recent, holding transcript, channels, rules and the trigger log.
- **Export** the transcript as TXT, CSV or SRT subtitles.
- **Built for long shows**: audio queues are bounded, older transcript lines
  are archived to disk, and a regression test covers a 20,000-line session.

| Cue rules | Audio and MIDI settings |
| --- | --- |
| ![Keyword and show control rules](docs/screenshot-rules.png) | ![Audio input and WING bridge routing](docs/screenshot-network-midi.png) |

## How it works

```
┌──────────────────────────────────────────────┐
│ Audio device (interface, mic, Dante DVS)     │
└──────────────────────┬───────────────────────┘
                       │  one AVAudioEngine input tap
        ┌──────────────┼──────────────┐
  ChannelFeeder  ChannelFeeder  ChannelFeeder     pick one input, downmix, resample
        │              │              │
   Transcriber    Transcriber    Transcriber      SpeechAnalyzer + SpeechTranscriber
        └──────────────┼──────────────┘           (volatile partials + settled lines)
                       ▼
                     Model ─────────────► SwiftUI (transcript, meters, rules, log)
                       │
                KeywordMatcher               match mode, channel scope, cooldown
                       │
                   MIDIEngine                CoreMIDI: network, USB, MSC SysEx
```

| File | Role |
| --- | --- |
| [`AudioCapture.swift`](Sources/Talkback/AudioCapture.swift) | Multi-channel tap, per-channel feeders, bounded queues |
| [`Transcriber.swift`](Sources/Talkback/Transcriber.swift) | Wraps `SpeechAnalyzer` / `SpeechTranscriber` |
| [`KeywordMatcher.swift`](Sources/Talkback/KeywordMatcher.swift) | Rule matching and cooldowns |
| [`MIDIEngine.swift`](Sources/Talkback/MIDIEngine.swift), [`MIDIWire.swift`](Sources/Talkback/MIDIWire.swift) | Endpoint selection, MIDI 1.0 bytes, MSC, bridge |
| [`Model.swift`](Sources/Talkback/Model.swift) | Orchestrates capture, transcription, rules and sessions |
| [`TranscriptArchive.swift`](Sources/Talkback/TranscriptArchive.swift) | Moves older lines to disk in atomic batches |

It is Swift 6 with complete strict concurrency, Swift Package Manager, and
**no third-party dependencies**: Apple frameworks including AVFoundation, Speech, CoreAudio, CoreMIDI, MultipeerConnectivity and SwiftUI.

## Requirements

- macOS 26 (Tahoe) or later. The `SpeechTranscriber` API is new in macOS 26.
- Apple Silicon recommended.
- To build: Xcode 26 command-line tools (Swift 6).

## Build and run

To build the tagged source locally, run these commands.

```sh
git clone --branch v2 --depth 1 https://github.com/Shanetabr/LiveCue.git
cd LiveCue
./build.sh
open dist/LiveCue.app
```

For development, run these commands from the repository root.

```sh
swift build -Xswiftc -strict-concurrency=complete   # debug build
swift run LiveCue                                   # run it

```

Transcribe a file without any audio hardware:

```sh
swift run LiveCue --file speech.wav        # first channel
swift run LiveCue --file multitrack.wav 2  # channel 2
```

## Tests

```sh
scripts/test-training.sh           # six synthetic takes and a fresh match
scripts/test-sharing.sh             # offline session checks
scripts/test-sharing.sh --network   # local master and two viewers
sh scripts/test-memory.sh   # 20,000-line round trip, archive failure, audio overload, buffer ownership

# virtual CoreMIDI send/receive, endpoint renames, missing outputs
swiftc -parse-as-library -swift-version 6 -strict-concurrency=complete \
  Sources/Talkback/MIDIEngine.swift Sources/Talkback/MIDIWire.swift \
  scripts/NetworkMIDITest.swift -o /tmp/livecue-network-test && /tmp/livecue-network-test
```

None of these need a microphone or a speech-model download.

## Train a personal cue phrase

![Voice training for Front of House](docs/screenshot-training.png)

Open **Rules → Edit… → Train voice** and select the talkback input. While stopped or paused, choose a training device and a configured channel. Only Record take opens the mic, without starting transcription or changing session routing. While listening, choose an active channel. The rule’s channel filter applies in both cases. Record the phrase by itself six times, finishing each take just after the last word. Use your normal mic, gain and speaking distance. Undo a take if another person spoke over it. **Save six takes** starts rehearsal mode. Watch **Last heard** on the rule while the existing transcript rule operates as usual.

In **Voice settings**, enable **Use voice detection to fire this rule** after rehearsing with music, other talkers and quiet cues. Live mode compares the incoming sound to the six acoustic templates and can trigger even if the transcript misses the words. It listens for the sound anywhere on the rule’s eligible channels and observes its cooldown. A similar voice can also match. Removing training restores transcript matching. Templates are saved with the rule in local settings and exported sessions. Raw training recordings are discarded.

## Quickstart: fire a QLab cue by voice

1. On both Macs, open **Audio MIDI Setup → MIDI Studio → Network**, enable a
   session, and connect the other Mac as a participant.
2. In **LiveCue → Settings → Cue outputs and lamp settings…**, pick that session as the network output.
3. In **Session → Edit Cue Rules…**, add a rule: keyword `go`, action **MIDI Note On**,
   channel 1, note 60, velocity 127. Press **Test** to fire it without
   speaking.
4. In QLab, give the cue a MIDI trigger of note 60 on channel 1.
5. Start transcription and say "go".

**Lighting desks (ETC Eos, grandMA)**: use a **MIDI Show Control** action,
for example device 1, `GO`, cue 101. LiveCue sends
`F0 7F 01 02 01 01 31 30 31 F7`.

**Behringer WING**: the **WING FOH PRESET** button in Rules adds a
"Front of House" rule that flashes the console lamp (channel 6, CC 16) for
three seconds. Console and receiving-Mac setup is in
[docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) and
[`tools/WINGLampReceiver`](tools/WINGLampReceiver/README.md).

## Built-in two-way WING bridge

On the Mac plugged into the WING, open **LiveCue → Settings…** (⌘,) and select the RTP-MIDI session and the console USB port (typically WING Port 4). Connect the RTP participant in Audio MIDI Setup. Turn off the standalone Bridge Connector and clear both Network MIDI Live routings to avoid duplicate paths. Open **↔** on the right of the macOS menu bar and turn **MIDI Bridge** on. The menu shows the active pair, waiting states and packet counts in each direction. Closing the session window keeps an enabled bridge running. Quit stops it. The bridge is off on launch.

## Pause or clear a transcript

In a standalone session or on the master, **Pause** stops audio capture and voice cues while keeping completed lines. **Resume** continues the same transcript. **Clear…** asks for confirmation, stops listening and removes all transcript lines, including archived history, from the current session and its viewers. The rules and activity log remain available. Press **Start** when ready to record again.

## Share one session across Macs

Open **Session → Shared Session…** on the master, enter its device name, and choose **Host as master**. On each other Mac running this version of LiveCue, stop local listening, enter its device name, choose **Find a shared session**, enter the master’s eight-digit code and select the master. Allow local-network access. Session sharing runs independently of RTP-MIDI.

The master edits channel names and rules, records the transcript and fires cues. Viewers receive the device roster, input name, rules, partials, meter levels, transcript history and activity. They can export the received transcript. A disconnected viewer keeps its last received history and can rejoin to catch up. Leaving restores its private session. Use **File → Save** on the master for a persistent session document.

## Status

LiveCue is a working prototype that has been tested on real show hardware.

**Earlier hardware checks (before v2)**
- Network MIDI from the stage Mac reaches a second Mac and flashes a WING
  console lamp through a small CoreMIDI bridge
  ([findings](docs/dev-notes/NETWORK_MIDI_FINDINGS.md)).
- Direct USB to the WING from the stage Mac.
- The no-window WING Lamp Bridge on the console-side Mac: a network flash
  from the stage Mac lit the lamp (Nov 21).
- **The full spoken path:** saying "Front of House" on talkback (Dante input
  1) fired the rule and flashed the WING lamp through the bridge (Nov 21).
  Test Connection passed every step on the same setup.
- Dante Virtual Soundcard capture with 16 inputs (48 kHz, signal on input 1).

**Check before using v2 on a show**
- Rehearse with your actual talkback mic, confirm the built-in bridge in both directions and check sharing on separate Macs.
- macOS's own Audio MIDI Setup "Live routing" didn't forward to the WING on
  a 2016 MacBook running Monterey. The bridge works around it.

**Known limits**
- English only (`en-US`).
- The built-in bridge forwards every message it receives. The standalone
  WING helper forwards only the lamp control.
- One send is capped at 256 bytes, so very large SysEx is rejected.
- Opening, saving or exporting a very long session loads its whole
  transcript into memory.

## Repository layout

```
Sources/Talkback/      the app (target: LiveCue)
Tests/                 voice, sharing and long-session checks
scripts/               test runners and hardware diagnostics
tools/WINGLampReceiver standalone macOS 11+ bridge for the console-side Mac
tools/WINGLampBridge   the same bridge with no window, starts at login (separate install)
docs/                  troubleshooting, MIDI/MSC protocol reference, ProdCom feature analysis
docs/dev-notes/        handoff and findings notes from development
plans/                 runbooks for upcoming hardware tests
```

## How it was built

LiveCue was built with AI coding agents, Claude among them. The handoff notes
the agents wrote between sessions, including the hardware debugging log, are
in [`docs/dev-notes`](docs/dev-notes/README.md).

## License

MIT. See [LICENSE](LICENSE).
