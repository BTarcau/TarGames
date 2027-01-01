#!/bin/zsh
# Checks Beeline's rules engine (ios/BeeKingdom/Beeline/BeelineEngine.swift): the tiles, what may
# go where, the scoring, and whole games between the computer players.
#
#   ios/check-beeline.sh                    60 random games
#   BEELINE_GAMES=300 ios/check-beeline.sh  more
set -euo pipefail
cd "${0:A:h}/.."   # the repo root
out=$(mktemp -d "${TMPDIR:-/tmp}/check-beeline.XXXXXX")
trap 'rm -rf "$out"' EXIT
swiftc -O -o "$out/check" ios/BeeKingdom/Beeline/BeelineEngine.swift ios/checks/beeline/main.swift
"$out/check"
