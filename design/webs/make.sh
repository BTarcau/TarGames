#!/bin/zsh
# Lays out every theme in design/webs/themes.txt as a board and writes ios/BeeKingdom/Webs/webs.json,
# then checks the result (ios/check-webs.sh).
set -euo pipefail
cd "${0:A:h}/../.."   # the repo root
out=$(mktemp -d "${TMPDIR:-/tmp}/make-webs.XXXXXX")
trap 'rm -rf "$out"' EXIT
cp design/webs/make-main.swift "$out/main.swift"   # Swift wants top-level code in a main.swift
swiftc -swift-version 5 -Ounchecked -o "$out/make" ios/BeeKingdom/Webs/WebsEngine.swift "$out/main.swift"
"$out/make" design/webs/themes.txt ios/BeeKingdom/Webs/webs.json
ios/check-webs.sh
