#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
sources=()
for source in Sources/Talkback/*.swift; do
    [[ "$source" == */main.swift ]] || sources+=("$source")
done
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
binary="$work/LiveCueSharingCheck"
swiftc -swift-version 6 -parse-as-library "${sources[@]}" Tests/SharedSessionChecks.swift -o "$binary"
if [[ "${1:-}" == "--network" ]]; then
    pids=()
    for role in master first second; do
        "$binary" "$role" "$work" > "$work/$role.log" 2>&1 &
        pids+=("$!")
    done
    result=0
    for pid in "${pids[@]}"; do wait "$pid" || result=1; done
    cat "$work/"*.log
    exit "$result"
fi
"$binary"
