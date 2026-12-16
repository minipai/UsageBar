#!/bin/zsh
set -eu
cd "${0:A:h}"
tmp=$(mktemp -d)
trap 'unlink "$tmp/tests" 2>/dev/null || true; rmdir "$tmp"' EXIT
swiftc -swift-version 5 Sources/{Usage,Reset,Codex,Claude,OpenCodeGo}.swift Tests/*.swift -o "$tmp/tests"
"$tmp/tests"
