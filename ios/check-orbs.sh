#!/bin/zsh
# Checks Orbs' rules engine (ios/BeeKingdom/Orbs/OrbsEngine.swift): the 224 lines of three, the
# scoring, and whole games played by the computer player.
#
#   ios/check-orbs.sh                 60 games
#   ORBS_GAMES=300 ios/check-orbs.sh  more
set -euo pipefail
cd "${0:A:h}/.."   # the repo root
out=$(mktemp -d "${TMPDIR:-/tmp}/check-orbs.XXXXXX")
trap 'rm -rf "$out"' EXIT
swiftc -O -o "$out/check" ios/BeeKingdom/Orbs/OrbsEngine.swift ios/checks/orbs/main.swift
"$out/check"
