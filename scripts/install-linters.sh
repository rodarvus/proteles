#!/usr/bin/env bash
# Install the SwiftLint and SwiftFormat versions CI pins, so the local gate
# (`swiftformat --lint .`, `swiftlint --strict`) runs exactly what CI runs.
# A Homebrew linter one release ahead of CI's pin fails files CI passes.
#
# The versions are read from .github/workflows/ci.yml (SWIFTLINT_VERSION,
# SWIFTFORMAT_VERSION), so the pin lives in one place. The binaries are the
# same release downloads CI uses. They go to ~/.local/bin by default (override
# with LINTER_DIR); put that ahead of /opt/homebrew/bin on PATH and they shadow
# Homebrew's copies without uninstalling anything.
#
#   scripts/install-linters.sh

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CI="$ROOT/.github/workflows/ci.yml"
DEST="${LINTER_DIR:-$HOME/.local/bin}"

pin() {
    sed -n "s/^ *$1: \"\\([0-9.]*\\)\"$/\\1/p" "$CI" | head -1
}
SWIFTLINT_VERSION="$(pin SWIFTLINT_VERSION)"
SWIFTFORMAT_VERSION="$(pin SWIFTFORMAT_VERSION)"
[[ -n "$SWIFTLINT_VERSION" && -n "$SWIFTFORMAT_VERSION" ]] \
    || { echo "could not read the pinned versions from $CI" >&2; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$DEST"

curl -fsSL -o "$WORK/swiftlint.zip" \
    "https://github.com/realm/SwiftLint/releases/download/${SWIFTLINT_VERSION}/portable_swiftlint.zip"
unzip -o -q "$WORK/swiftlint.zip" -d "$WORK/swiftlint"
install -m 0755 "$WORK/swiftlint/swiftlint" "$DEST/swiftlint"

curl -fsSL -o "$WORK/swiftformat.zip" \
    "https://github.com/nicklockwood/SwiftFormat/releases/download/${SWIFTFORMAT_VERSION}/swiftformat.zip"
unzip -o -q "$WORK/swiftformat.zip" -d "$WORK/swiftformat"
install -m 0755 "$WORK/swiftformat/swiftformat" "$DEST/swiftformat"

echo "installed to $DEST: swiftlint $("$DEST/swiftlint" --version), swiftformat $("$DEST/swiftformat" --version)"
for tool in swiftlint swiftformat; do
    found="$(command -v "$tool" || true)"
    if [[ "$found" != "$DEST/$tool" ]]; then
        echo "note: '$tool' on your PATH is $found, not $DEST/$tool; put $DEST first on PATH" >&2
    fi
done
