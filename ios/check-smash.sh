#!/bin/zsh
# Plays every Brick Smash level and many Dailies headless with an autopilot
# (ios/checks/smash/main.swift), to prove each board can be cleared, then every level again with
# each special ball and each of the newer paddles (rubber, rockets, magnet,
# side cannons) held the whole time. Exits non-zero if a board can't be cleared.
#
#   ios/check-smash.sh [days]     default 60 dailies from 2026-12-01
set -euo pipefail
cd "${0:A:h}/.."   # the repo root

out=$(mktemp -d "${TMPDIR:-/tmp}/check-smash.XXXXXX")
trap 'rm -rf "$out"' EXIT
swiftc -O -o "$out/smash-check" ios/BeeKingdom/Smash/SmashEngine.swift ios/BeeKingdom/Smash/SmashLevels.swift ios/BeeKingdom/Smash/SmashLevelsMore.swift ios/BeeKingdom/Smash/SmashBalls.swift ios/checks/smash/main.swift
"$out/smash-check" "${1:-60}"
