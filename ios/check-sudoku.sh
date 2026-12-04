#!/bin/zsh
# Checks that the app's Sudoku engine (ios/BeeKingdom/Sudoku/SudokuEngine.swift) makes exactly the
# puzzles the web one does (sudoku/engine.js): the Daily for 77 dates, seeded puzzles on every
# level, and the hash, random numbers, grader and solution counter on their own.
# The Daily has to match, since the family leaderboard compares times on the same puzzle.
#
#   ios/check-sudoku.sh        exits 0 when every line matches
set -euo pipefail
cd "${0:A:h}/.."   # the repo root

node=${NODE:-/usr/local/bin/node}
[[ -x $node ]] || node=$(command -v node)
out=$(mktemp -d "${TMPDIR:-/tmp}/check-sudoku.XXXXXX")
trap 'rm -rf "$out"' EXIT

"$node" ios/checks/sudoku/cases.js "$PWD/sudoku/engine.js" > "$out/js.txt"
swiftc -O -o "$out/cases" ios/BeeKingdom/Sudoku/SudokuEngine.swift ios/checks/sudoku/main.swift
"$out/cases" > "$out/swift.txt"

lines=$(wc -l < "$out/js.txt" | tr -d ' ')
if diff "$out/js.txt" "$out/swift.txt" > "$out/diff.txt"; then
    print "Sudoku engine: Swift matches JavaScript on all $lines lines."
else
    print "Sudoku engine: Swift and JavaScript differ (< web, > app):"
    head -40 "$out/diff.txt"
    exit 1
fi
