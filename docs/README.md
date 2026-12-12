# LiveCue 2 operator guide

[Build the tagged app](../README.md#build-and-run) on macOS 26 or later. Before a show, install any requested English speech assets while online. Save a copy of an existing show before editing it in v2.

## Set up talkback

1. Open **LiveCue → Settings…** with **⌘,** and choose your interface. For Dante, start Dante Virtual Soundcard and confirm the receive subscriptions first.
2. Choose **Configure channels…**. Name each source, map its input number and enable the channels you need, up to six.
3. Disable rules that could fire real cues during setup. Click **Start**, allow microphone access and speak into each mic. Match each meter to its speaker. If the source clips, reduce upstream gain.

![Settings with sample Dante input and bridge selectors](screenshot-network-midi.png)

## Rehearse a cue

Open **Rules → Edit…** in the sidebar. Start with a visual alert. Choose **Add rule…**, enter a distinctive phrase, limit it to the intended channel and set a cooldown. **Test** sends the action immediately, including real MIDI output when configured.

![Cue Rules with test, edit and training controls](screenshot-rules.png)

To train “Front of House”, choose **Train voice…** beside that rule. While stopped or paused, select a training device and mapped input. While listening, the picker offers active channels that match the rule. If a channel is missing, check its mapping and the rule’s channel filter.

![Choosing a training device and input](screenshot-training.png)

Press **Record take**, say the phrase once and press **Finish take**. Repeat until six takes are accepted. Undo all takes to switch inputs. **Save six takes** starts rehearsal mode. Watch **Last heard** and try other speakers before enabling live detection in **Voice settings…**. Transcript rules can still fire during rehearsal. Voice matching is approximate.

## Connect a WING

On the console Mac, connect USB and join the other Mac in Audio MIDI Setup’s Network MIDI session. Leave both Live routings empty and close any separate bridge. Pick the RTP session and WING USB port in Settings. Turn on **MIDI Bridge** in the menu bar’s **↔** menu. Verify both counters with known traffic and check the console response. [Detailed WING checks](TROUBLESHOOTING.md)

## Run the session

![Example rehearsal with four active inputs](screenshot.png)

- **Share** via **Session → Shared Session…**. Name each Mac. Choose **Host as master** on one. Stop local listening on the others, choose **Find a shared session**, enter the eight-digit code and select the host. Allow local network access. Invite trusted viewers only. They receive transcript history and rules, including trained phrase templates.
- **Pause** stops capture and voice cues. **Resume** continues the transcript. Only the master or a standalone Mac controls recording.
- **Save** with **File → Save** on the master to keep a .livecue document. Use **Session → Export Transcript…** for TXT, CSV or SRT.
- **Clear…** asks for confirmation. It stops capture and clears current and archived transcript lines for everyone in the session. Rules and activity remain. Press **Start** to begin again.
