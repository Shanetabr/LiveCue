# Update log

## 2.0.0 (Dec 12, 2026) · v2

- Replaced the tabbed workspace with a transcript, compact meters and a collapsible Rules sidebar. Audio and MIDI setup now live in Settings.
- Added six-take phrase training, rehearsal detection and opt-in live triggering. Training can open a mic while stopped or paused. Fixed an empty input picker and first-buffer interruptions.
- Added a two-way RTP-MIDI to WING USB bridge with a menu bar switch and traffic counters.
- Added local session sharing with a master and read-only viewers. Pause keeps completed lines. Confirming Clear resets shared transcript history while preserving rules and activity.
- Added [illustrated setup instructions](docs/README.md) and regression checks for training and sharing.

## 1.5.1 (Dec 6, 2026)

**Bridge Connector 1.0.1** (audio MacBook).
- **Tells you when the stage Mac isn't connected.** The menu bar dot is green only when the bridge is hearing the stage Mac and the WING is connected. When nothing has arrived for 30 seconds it turns amber and the menu says **Stage Mac not connected**, with what to do on the stage Mac. Before, it looked fine while nothing was arriving.
- **New icon:** a dark tile with a green bridge arch and Wi-Fi arcs. The menu bar shows the same mark with a green, amber or slashed status.
- **Opening the app shows its menu**, so it no longer looks like nothing happened. It has no window or Dock icon.
- **Open Audio MIDI Setup…** in the menu.
- Download links now always point at the newest release.

## 1.5.0 (Dec 6, 2026)

**Bridge Connector 1.0.0 for the audio MacBook** (replaces WING Lamp Bridge).
- A menu bar app with an on/off switch. The lamp icon shows the state: filled when on and working, a warning when the stage Mac or the WING is missing, and a slashed bulb when off.
- The menu shows a light for the stage Mac (heard in the last 30 s) and one for WING Port 4, the last lamp cue, **Flash lamp for 3 seconds**, **Open log**, and **Uninstall**.
- Always on: the bridge starts at every login and restarts itself if it stops. Switching it off sends lamp OFF, and it comes back on at the next login.
- Warns when automatic login is off, since the bridge can only start on boot with nobody there if it's on.
- Install by opening the app once. It replaces WING Lamp Bridge 1.0 or 1.1. The `.command` installer is gone.

**LiveCue**
- Connection → **Get Bridge Connector for the Audio MacBook** saves `BridgeConnector.zip`. The Test Connection and Status window messages use the new name.

## 1.4.2 (Nov 21, 2026)

**Input gain per channel.**
- A **GAIN** slider on every channel in the Channels tab, from −24 dB to +24 dB with a **0** reset button. Turn it down when a mic is too hot, or up when it's too quiet. It works while LiveCue is listening and is saved with the channel.
- The gain changes what the speech engine hears, and the level meters show the level after gain.

**Honest level meters.**
- The meters used to add +12 dB on purpose, so normal speech at −12 dB already showed red. They now show the real level: green for normal, amber from −12 dB, red only above −3 dB.
- A red **CLIP** badge appears when the level after gain hits full scale. Turn the gain down.
- A red **INPUT CLIPPING** badge appears when the signal is already clipped before it reaches LiveCue. Turn it down at the source, on the WING or Dante send. LiveCue's gain can't undo distortion that happened earlier.
- The transcript screen's channel strip shows the CLIP badge and the gain setting too.

## 1.4.1 (Nov 21, 2026)

- **Adjustable WING lamp flash:** presets (Quick blink, Pulse, Slow blink, Long flash), or your own time on, time off, number of flashes (1–20) and brightness, with a preview. Used by the Front of House rule, the FLASH button and Test Connection. The lamp always ends off.
- **Cleaner Network MIDI tab:** "Send to" and "WING Lamp" up front, the technical settings under **Advanced**.

## 1.3.0 (Nov 21, 2026)

- **Test Connection** checks every step from this Mac to the WING lamp and explains each problem in plain words.
- **Status window** showing what's working right now, plus a **BRIDGE ONLINE** light in the status bar.
- **WING Lamp Bridge 1.1** answers LiveCue's connection check. Its installer is built into the app.
- **Fixes:**
  - Whole-word keyword matching ("cue 1" no longer fires on "cue 10").
  - An honest "nothing was sent" banner when a cue fails.
  - The last words before Stop are no longer lost.
  - The audio device is remembered.
  - A save prompt on quit, new session and open.
  - The MSC FIRE command is fixed.

## WING Lamp Bridge 1.1.0 (Nov 21, 2026)

- Answers LiveCue 1.3+'s connection check. Forwards only the lamp control, starts at login, and has no window.

## Earlier

See the [releases page](https://github.com/Shanetabr/LiveCue/releases) for 1.2.0 and before.
