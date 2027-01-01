#!/bin/zsh
# Checks Flutterby's rules engine (ios/BeeKingdom/Flutterby/FlutterbyEngine.swift): the tiles, what may
# go where, the scoring, and whole games between the computer players.
#
#   ios/check-flutterby.sh                    60 random games
#   FLUTTERBY_GAMES=300 ios/check-flutterby.sh  more
set -euo pipefail
cd "${0:A:h}/.."   # the repo root
out=$(mktemp -d "${TMPDIR:-/tmp}/check-flutterby.XXXXXX")
trap 'rm -rf "$out"' EXIT
swiftc -O -o "$out/check" ios/BeeKingdom/Flutterby/FlutterbyEngine.swift ios/checks/flutterby/main.swift
"$out/check"
