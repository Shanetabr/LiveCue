#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
for rate in 150 154 158 160 162 166 170; do
    say -v Samantha -r "$rate" -o "$work/$rate.aiff" "Front of House"
done
say -v Samantha -o "$work/other.aiff" "Stand by for the next cue"
swiftc -swift-version 6 -parse-as-library Sources/Talkback/{AudioCapture,Transcriber,ConfigManager,MIDIEngine,MIDIWire,KeywordRule,PhraseVoice,PhraseCoach}.swift Tests/VoiceTrainingChecks.swift -o "$work/check"
"$work/check" "$work"
