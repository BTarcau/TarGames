#!/bin/zsh
# Checks Flutterby's rules engine (ios/BeeKingdom/Flutterby/FlutterbyEngine.swift): the tiles, what may
# go where, the scoring, whole games between the computer players, online games between pretend
# phones, and the table on the Apple TV.
#
#   ios/check-flutterby.sh                    60 random games
#   FLUTTERBY_GAMES=300 ios/check-flutterby.sh  more
set -euo pipefail
cd "${0:A:h}/.."   # the repo root
out=$(mktemp -d "${TMPDIR:-/tmp}/check-flutterby.XXXXXX")
trap 'rm -rf "$out"' EXIT
swiftc -O -o "$out/check" ios/BeeKingdom/Flutterby/FlutterbyEngine.swift ios/BeeKingdom/Flutterby/FlutterbyOnlineMatch.swift ios/BeeKingdom/Flutterby/FlutterbyTVTable.swift ios/BeeKingdom/Glass/GlassEngine.swift ios/BeeKingdom/Glass/GlassOnlineMatch.swift ios/checks/flutterby/main.swift
# the games in four parts side by side, and the online games in a fifth
pids=()
for part in 0 1 2 3 online; do
  FLUTTERBY_PART=$part "$out/check" & pids+=($!)
done
bad=0
for p in $pids; do wait $p || bad=1; done
[[ $bad == 0 ]] && echo "Flutterby's rules check out." || { echo "Flutterby's checks FAILED."; exit 1; }
