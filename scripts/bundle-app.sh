#!/usr/bin/env bash
# Builds Photoship in release mode and wraps it in build/Photoship.app (ad-hoc signed).
# Usage: scripts/bundle-app.sh [--no-sandbox]
set -euo pipefail

cd "$(dirname "$0")/.."

SANDBOX=1
for arg in "$@"; do
  case "$arg" in
    --no-sandbox) SANDBOX=0 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

swift build -c release --product Photoship
BIN_DIR="$(swift build -c release --show-bin-path)"

APP="build/Photoship.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN_DIR/Photoship" "$APP/Contents/MacOS/Photoship"
cp Support/Info.plist "$APP/Contents/Info.plist"

shopt -s nullglob
for bundle in "$BIN_DIR"/*.bundle; do
  cp -R "$bundle" "$APP/Contents/Resources/"
done
shopt -u nullglob

if [[ "$SANDBOX" == 1 ]]; then
  codesign --force --sign - --entitlements Support/Photoship.entitlements --timestamp=none "$APP"
else
  codesign --force --sign - --timestamp=none "$APP"
fi

echo "Built $APP (sandbox: $([[ $SANDBOX == 1 ]] && echo on || echo off))"
