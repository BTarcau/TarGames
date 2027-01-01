#!/bin/zsh
# Runs the checks that fit what changed, by risk.
#
#   ios/test.sh          pick from what changed since origin/main (commits not pushed, edits, new files)
#   ios/test.sh full     every test, every random game (~4 min)
#   ios/test.sh quick    every test, a tenth of the random games (~1 min)
#   ios/test.sh app      build the app only
#
# The risk paths:
#   full   the rules: Engine, Powers, GameState, Actions, Solo, Online, SeededRandom,
#          bees/cards.json or Package.swift. A slip here can break games far from the edit,
#          which only the big random-game runs catch.
#   quick  the rest of BeeKingdomCore (Cards, Record, the tests themselves). The unit tests
#          all run; the random games run as a smoke test.
#   app    only the iPhone app (ios/BeeKingdom). The rules didn't change, so build it.
#   none   nothing in Bee Kingdom changed.
set -euo pipefail
cd "${0:A:h}/.."   # the repo root

mode=${1:-auto}
if [[ $mode == auto ]]; then
    base=$(git rev-parse --verify -q origin/main || git rev-parse HEAD)
    changed=$( { git diff --name-only "$base"; git ls-files --others --exclude-standard; } | sort -u)
    core=ios/BeeKingdomCore
    rules="^($core/Sources/BeeKingdomCore/(Engine|Powers|GameState|Actions|Solo|Online|SeededRandom)\.swift|$core/Package\.swift|bees/cards\.json)$"
    if print -r -- "$changed" | grep -qE "$rules"; then mode=full
    elif print -r -- "$changed" | grep -q "^$core/"; then mode=quick
    elif print -r -- "$changed" | grep -qE "^ios/(BeeKingdom/|BeeKingdom\.xcodeproj/|FlutterbyTV/|BeeKingdom-Info)"; then mode=app
    else mode=none
    fi
    echo "Changed since ${base:0:7}:"
    print -r -- "$changed" | grep -E "^(ios|bees)/" | sed 's/^/  /' || echo "  (nothing in Bee Kingdom)"
    echo "Risk path: $mode"
fi

# Optimized: the random games run about 4x faster than in a debug build. -enable-testing keeps
# @testable imports working.
core_tests() { (cd ios/BeeKingdomCore && swift test -c release -Xswiftc -enable-testing) }

build_app() {
    echo "== Building the app"
    xcodebuild -project ios/BeeKingdom.xcodeproj -scheme BeeKingdom \
        -destination 'generic/platform=iOS Simulator' -quiet build
    xcodebuild -project ios/BeeKingdom.xcodeproj -scheme FlutterbyTV \
        -destination 'generic/platform=tvOS Simulator' -quiet build
    echo "Apps build."
}

case $mode in
    full)  build_app; echo "== Core tests, full";  core_tests ;;
    quick) build_app; echo "== Core tests, quick"; BEE_TESTS=quick core_tests ;;
    app)   build_app ;;
    none)  echo "Nothing to check." ;;
    *)     echo "Usage: ios/test.sh [full|quick|app]" >&2; exit 2 ;;
esac
