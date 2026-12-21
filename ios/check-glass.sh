#!/bin/zsh
# Checks Glass Points' rules engine (ios/BeeKingdom/Glass/GlassEngine.swift): the 21 pieces,
# the corner rules, and random games between the computer players, replayed move by move.
#
#   ios/check-glass.sh                  60 random games
#   GLASS_GAMES=300 ios/check-glass.sh  more
set -euo pipefail
cd "${0:A:h}/.."   # the repo root
out=$(mktemp -d "${TMPDIR:-/tmp}/check-glass.XXXXXX")
trap 'rm -rf "$out"' EXIT
swiftc -O -o "$out/check" ios/BeeKingdom/Glass/GlassEngine.swift ios/BeeKingdom/Glass/GlassOnlineMatch.swift ios/checks/glass/main.swift
"$out/check"
