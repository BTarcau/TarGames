#!/bin/zsh
# Sits computer players down at a Flutterby game on the Apple TV, or its simulator, from this Mac.
#
#   ios/flutterby-tv-peer.sh <code on the TV> Ana [Dan ...]
#   FLUTTERBY_PEER_START=3 …   if Ana is the host, she starts when 3 are in
#   FLUTTERBY_PEER_PORT=5577 … straight to a simulator started with -flutterby-tv-port 5577
#   FLUTTERBY_PEER_SLOW=4 …    seconds they take for a turn (1.5 if not given)
set -euo pipefail
cd "${0:A:h}/.."
out=$(mktemp -d "${TMPDIR:-/tmp}/flutterby-tv-peer.XXXXXX")
trap 'rm -rf "$out"' EXIT
f=ios/BeeKingdom/Flutterby
swiftc -O -swift-version 6 -o "$out/peer" $f/FlutterbyEngine.swift $f/FlutterbyOnlineMatch.swift $f/FlutterbyTVTable.swift $f/FlutterbyWire.swift ios/checks/flutterby-tv-peer/main.swift
"$out/peer" "$@"
