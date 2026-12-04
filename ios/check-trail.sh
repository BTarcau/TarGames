#!/bin/zsh
# Proves the Swift Trail engine (ios/BeeKingdom/Trail/TrailEngine.swift) makes exactly the same
# puzzles as the web one (trail/engine.js): the Daily on many dates, and Easy and Hard from many
# seeds. Prints nothing but a summary when they match; exits non-zero on any difference.
#
#   ios/check-trail.sh [days] [seeds]     default 40 dailies, 12 seeds for each of Easy and Hard
set -euo pipefail
cd "${0:A:h}/.."   # the repo root

days=${1:-40}
seeds=${2:-12}
node=${NODE:-/usr/local/bin/node}
out=$(mktemp -d "${TMPDIR:-/tmp}/check-trail.XXXXXX")
trap 'rm -rf "$out"' EXIT

"$node" ios/checks/trail/dump.js "$days" "$seeds" > "$out/js.txt"
swiftc -O -o "$out/trail-check" ios/BeeKingdom/Trail/TrailEngine.swift ios/checks/trail/main.swift
"$out/trail-check" "$days" "$seeds" > "$out/swift.txt"

if diff "$out/js.txt" "$out/swift.txt" > "$out/diff.txt"; then
    print "Trail engine: Swift matches JS on $(wc -l < "$out/js.txt" | tr -d ' ') lines ($days dailies, $seeds easy, $seeds hard)."
else
    print "Trail engine: Swift and JS differ (< JS, > Swift):"
    head -40 "$out/diff.txt"
    exit 1
fi
