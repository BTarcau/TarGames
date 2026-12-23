#!/bin/zsh
# Proves the Swift Trail engine (ios/BeeKingdom/Trail/TrailEngine.swift) still makes the
# puzzles in ios/checks/trail/expected.txt, which the web version's engine made: the Daily on 40
# dates, and Easy and Hard from 12 seeds each. Prints only a summary
# when they match; exits non-zero on any difference.
#
#   ios/check-trail.sh
set -euo pipefail
cd "${0:A:h}/.."   # the repo root

out=$(mktemp -d "${TMPDIR:-/tmp}/check-trail.XXXXXX")
trap 'rm -rf "$out"' EXIT

want=ios/checks/trail/expected.txt
swiftc -O -o "$out/trail-check" ios/BeeKingdom/Trail/TrailEngine.swift ios/checks/trail/main.swift
"$out/trail-check" > "$out/swift.txt"

if diff "$want" "$out/swift.txt" > "$out/diff.txt"; then
    print "Trail engine: all $(wc -l < "$want" | tr -d ' ') lines match."
else
    print "Trail engine: puzzles differ (< expected, > app):"
    head -40 "$out/diff.txt"
    exit 1
fi
