#!/bin/zsh
# Plays the other seats of Glass Points online games started in the simulator with
# -localOnline (see ios/checks/glass-peer/main.swift). Stop with Ctrl-C.
set -euo pipefail
cd "${0:A:h}/.."   # the repo root
out=$(mktemp -d "${TMPDIR:-/tmp}/glass-peer.XXXXXX")
trap 'rm -rf "$out"' EXIT
swiftc -O -o "$out/peer" ios/BeeKingdom/Glass/GlassEngine.swift ios/BeeKingdom/Glass/GlassOnlineMatch.swift ios/checks/glass-peer/main.swift
"$out/peer"
