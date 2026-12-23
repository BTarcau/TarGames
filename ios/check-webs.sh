#!/bin/zsh
# Checks Webs: every board in ios/BeeKingdom/Webs/webs.json keeps the rules and can be finished, the
# spelling, and the scoring and hints in WebsEngine.swift.
#
#   ios/check-webs.sh
set -euo pipefail
cd "${0:A:h}/.."   # the repo root
out=$(mktemp -d "${TMPDIR:-/tmp}/check-webs.XXXXXX")
trap 'rm -rf "$out"' EXIT
swiftc -O -o "$out/check" ios/BeeKingdom/Webs/WebsEngine.swift ios/checks/webs/main.swift
"$out/check" ios/BeeKingdom/Webs/webs.json design/webs/known-words.txt
