#!/bin/zsh
# Checks that the app's Sudoku engine (ios/BeeKingdom/Sudoku/SudokuEngine.swift) still makes
# the puzzles in ios/checks/sudoku/expected.txt, which the web version's engine made: the Daily
# for 77 dates, seeded puzzles on every level, and the hash, random numbers, grader and solution counter on their own.
# The Daily has to match, since the family leaderboard compares times on the same puzzle.
#
#   ios/check-sudoku.sh        exits 0 when every line matches
set -euo pipefail
cd "${0:A:h}/.."   # the repo root

out=$(mktemp -d "${TMPDIR:-/tmp}/check-sudoku.XXXXXX")
trap 'rm -rf "$out"' EXIT

want=ios/checks/sudoku/expected.txt
swiftc -O -o "$out/cases" ios/BeeKingdom/Sudoku/SudokuEngine.swift ios/checks/sudoku/main.swift
"$out/cases" > "$out/swift.txt"

lines=$(wc -l < "$want" | tr -d ' ')
if diff "$want" "$out/swift.txt" > "$out/diff.txt"; then
    print "Sudoku engine: all $lines lines match."
else
    print "Sudoku engine: puzzles differ (< expected, > app):"
    head -40 "$out/diff.txt"
    exit 1
fi
