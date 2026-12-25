#!/usr/bin/env bash
#
# make-licences.sh — collect the licence of everything the iOS app contains
# into apps/ProtelesApp_iOS/Licences/, one text file per component, which the
# app lists under About ▸ Licences (I10, D-150).
#
#   scripts/make-licences.sh           rewrite the folder
#   scripts/make-licences.sh --check   fail if it is out of date
#
# Needs the SwiftPM checkouts (run `swift build` once first).
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT="$ROOT/apps/ProtelesApp_iOS/Licences"
SPM="$ROOT/.build/checkouts"
NEW=$(mktemp -d)
trap 'rm -rf "$NEW"' EXIT

cp "$ROOT/LICENSE" "$NEW/Proteles.txt"
cp "$ROOT/Sources/CLua/LICENSE.txt" "$NEW/Lua.txt"
# lsqlite3 carries its licence as the comment that opens its source.
sed -n '/^\/\*\**$/,/^\*\**\/$/p' "$ROOT/Sources/CLSQLite3/lsqlite3.c" | sed '/^\*\**\/$/q' \
  | sed -e 's/^[/*]*\*\**[/*]*$//' -e 's/^\* \{0,1\}//' -e 's/ *\*$//' > "$NEW/lsqlite3.txt"
cp "$SPM/GRDB.swift/LICENSE" "$NEW/GRDB.txt"
for package in swift-log swift-collections swift-algorithms swift-numerics; do
  # The checkouts are read-only; a copy would be too.
  cat "$SPM/$package/LICENSE.txt" > "$NEW/$package.txt"
  if [ -f "$SPM/$package/NOTICE.txt" ]; then
    { echo; cat "$SPM/$package/NOTICE.txt"; } >> "$NEW/$package.txt"
  fi
done
cp "$ROOT/Sources/MudCore/Resources/dinv/LICENSE" "$NEW/dinv.txt"
cp "$ROOT/Sources/MudCore/Resources/leveldb/LICENSE" "$NEW/leveldb.txt"
cp "$ROOT/NOTICES.md" "$NEW/Notices.txt"
chmod 644 "$NEW"/*.txt

if [ "${1:-}" = "--check" ]; then
  diff -r "$NEW" "$OUT" || { echo "error: run scripts/make-licences.sh"; exit 1; }
  echo "licences: up to date"
else
  rm -f "$OUT"/*.txt
  cp "$NEW"/*.txt "$OUT/"
  ls "$OUT"
fi
