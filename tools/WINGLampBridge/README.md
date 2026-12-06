# Bridge Connector

Formerly WING Lamp Bridge. Version 1.0.1 ships with LiveCue 1.5.1.

For the **audio MacBook** (the one plugged into the WING by USB). It listens on
the network MIDI session from the stage Mac and forwards **only** channel 6
CC16 (the lamp, `B5 10 xx`) to **WING Port 4**. If the WING is unplugged or
the network session drops, it waits and reconnects by itself. When it stops,
it sends lamp OFF.

It comes as a menu bar app, **Bridge Connector.app** (dark icon with a green
bridge arch). Its menu bar icon is the same bridge-and-Wi-Fi mark with a dot:

- **Green dot**: on, hearing the stage Mac (in the last 30 s; LiveCue checks in
  every 10 s) and WING Port 4 is connected. The lamp will follow cues.
- **Amber dot**: on, but the stage Mac isn't connected (or LiveCue is closed),
  or the WING is unplugged. Click it to see which.
- **Slashed**: off.

Click the icon to see the switch, **Stage Mac connected / not connected**, the
WING, the last lamp cue, **Flash lamp for 3 seconds**, **Open Audio MIDI
Setup…** and **Open log…**. Opening the app (again) drops this menu down.

**If it says "Stage Mac not connected":** on the stage Mac, open Audio MIDI
Setup → Window → Show MIDI Studio → Network, select the audio MacBook under
**Directory** and click **Connect**, then open LiveCue. The connection between
two Macs can drop after either one sleeps, restarts or changes network, and it
doesn't always come back by itself.

**Always on.** The bridge starts at every login and restarts itself if it
stops. Switching it off is for diagnosis: it sends lamp OFF and stops, and it
comes back on at the next login (or when you switch it on again or reopen the
app). Quitting the menu leaves the bridge running.

**Separate from LiveCue.** The bridge doesn't need LiveCue, Swift or Xcode on
the audio MacBook. It's a small C program (`bridge.c`, Apple's CoreMIDI only)
plus a small AppKit app (`app/main.m`), and this folder builds on its own.
Works on macOS 11 and later, Intel and Apple Silicon.

## Install on the audio MacBook

1. Unzip `BridgeConnector.zip`.
2. Drag **Bridge Connector.app** into **Applications**.
3. In Applications, right-click it and choose **Open**. If macOS asks
   whether you're sure, click **Open** again. This happens only the first time.
4. The lamp icon appears in the menu bar. That's it. Opening the app installed
   the bridge, replaced any older WING Lamp Bridge (1.0 or 1.1) and started it. From now on
   both open by themselves at login.
5. In Audio MIDI Setup → Network, set **both** Live routings to blank.
   Otherwise the lamp could be sent twice.

If the app says to move it to Applications first, it was opened straight from
the Downloads folder. Move it and open it again.

## So it starts on boot with nobody there

A background helper like this one starts when a user logs in. To make it start
when the Mac powers on, turn on automatic login for that user in System
Preferences → Users & Groups → Login Options → Automatic login. FileVault must
be off for automatic login to be available. The menu shows **Automatic login is
off** while it isn't on. Click that line to open Users & Groups.

## Getting the zip there

**Download:** [BridgeConnector.zip](https://github.com/Shanetabr/LiveCue/releases/latest/download/BridgeConnector.zip)
([latest release](https://github.com/Shanetabr/LiveCue/releases/latest)). The quickest way
is one line in Terminal on the audio MacBook. It downloads the zip, puts the app in
Applications and opens it, and macOS doesn't ask about it:

    curl -L -o ~/Desktop/BridgeConnector.zip https://github.com/Shanetabr/LiveCue/releases/latest/download/BridgeConnector.zip && cd ~/Desktop && unzip -o BridgeConnector.zip && { pkill -f "Bridge Connector.app/Contents/MacOS"; true; } && rm -rf "/Applications/Bridge Connector.app" && mv "BridgeConnector/Bridge Connector.app" /Applications/ && open "/Applications/Bridge Connector.app"

Or build it on any Mac with Xcode's command line tools:

    sh tools/WINGLampBridge/build.sh     # -> tools/WINGLampBridge/dist/BridgeConnector.zip

LiveCue also carries it: **Connection → Get Bridge Installer for the Audio
MacBook** saves the zip to Downloads (after LiveCue is rebuilt with `build.sh`).

Copy it with a USB stick, AirDrop, email, or over the Ethernet cable:

    # stage Mac
    python3 -m http.server 8765 --bind <stage-mac-ip> --directory tools/WINGLampBridge/dist
    # audio MacBook (Terminal)
    curl -o ~/Desktop/BridgeConnector.zip http://<stage-mac-ip>:8765/BridgeConnector.zip

`curl` doesn't mark the file as downloaded, so macOS won't ask about it.

The older WING Lamp Bridge 1.1 (installed with a `.command` script) is still on its
[release page](https://github.com/Shanetabr/LiveCue/releases/tag/wing-lamp-bridge-v1.1.0).
Opening Bridge Connector replaces it.

## Connection test

LiveCue's **Test Connection** button and Status window ask the bridge "are you
there?" over the network. The bridge answers with whether it can see WING
Port 4 and its version. The question is never sent to the WING.

## Check it

- The menu's lights and **Flash lamp for 3 seconds**.
- **Test Lamp Flash.command** (in the zip): lists the MIDI ports, then
  flashes the lamp for 3 s straight over USB, with no app needed.
- Log: `~/Library/Logs/WINGLampBridge.log`. It shows which ports it is using,
  every lamp ON/OFF it forwards, and an hourly count.
- Status: `~/Library/Application Support/WINGLampBridge/status.json`, rewritten
  every 2 s while the bridge runs and removed when it stops.
- Is it running: `launchctl list | grep winglampbridge`

## Remove

Click the menu icon → **Uninstall…**, then drag the app to the Trash.

## How it's put together

- `com.livecue.winglampbridge`: LaunchAgent running the bridge
  (`~/Library/Application Support/WINGLampBridge/wing-lamp-bridge`), RunAtLoad
  and KeepAlive.
- `com.livecue.winglampbridge.menu`: LaunchAgent that opens the app at login.
- The switch runs `launchctl bootstrap` (on) or `launchctl bootout` (off).
- Each time the app opens, it copies its bundled bridge into place if it differs
  and restarts the agent, so updating means replacing the app and opening it.

## Options

The defaults match "Network Session 1" and "WING Port 4". The bridge takes
`--source TEXT` (part of the network input name), `--dest A,B` (every part must
appear in the output name) and `--status PATH`. The app writes the
LaunchAgent each time it opens, so to change these, edit `setUpPaths` in
`app/main.m` and rebuild.

## Test

With virtual MIDI ports (no console needed):

    sh tools/WINGLampBridge/test.sh

To try the app without touching a real install, run it with a scratch folder.
It uses `.test` labels and virtual port names, prints its menu and quits:

    WLB_TEST_ROOT=/tmp/wlb "tools/WINGLampBridge/dist/BridgeConnector/Bridge Connector.app/Contents/MacOS/Bridge Connector" --dump-menu
    launchctl bootout gui/$UID/com.livecue.winglampbridge.test   # afterwards
