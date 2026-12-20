#!/usr/bin/env bash
# Sync the Core + Tests sources into the verification package and run
# the unit tests with the Swift toolchain. Re-run before every delivery
# so the copies never drift.
set -euo pipefail

# Resolve paths relative to this script (tools/verify-linux -> project root)
HERE="$(cd "$(dirname "$0")" && pwd)"
PROJ="$(cd "$HERE/../.." && pwd)"
PKG="$HERE"
SWIFT=${SWIFT_TOOLCHAIN:-/usr/local/swift/usr/bin}  # override with your toolchain bin dir
export PATH=$SWIFT:$PATH

rm -rf "$PKG/Sources/CredenceCore" "$PKG/Tests/CredenceCoreTests"
mkdir -p "$PKG/Sources" "$PKG/Tests"
cp -R "$PROJ/Core" "$PKG/Sources/CredenceCore"
cp -R "$PROJ/Tests" "$PKG/Tests/CredenceCoreTests"

cd "$PKG"
swift test
