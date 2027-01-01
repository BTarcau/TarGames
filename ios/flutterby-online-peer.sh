#!/bin/zsh
# Plays the other seats of Flutterby online games started in the simulator with
# -localOnline (see ios/checks/flutterby-peer/main.swift). Stop with Ctrl-C.
set -euo pipefail
cd "${0:A:h}/.."   # the repo root
out=$(mktemp -d "${TMPDIR:-/tmp}/flutterby-peer.XXXXXX")
trap 'rm -rf "$out"' EXIT
swiftc -O -o "$out/peer" ios/BeeKingdom/Flutterby/FlutterbyEngine.swift ios/BeeKingdom/Flutterby/FlutterbyOnlineMatch.swift ios/checks/flutterby-peer/main.swift
"$out/peer"
