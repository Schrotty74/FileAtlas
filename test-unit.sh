#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
TEST_ROOT="$(mktemp -d "$PROJECT_DIR/.build/fileatlas-tests.XXXXXX")"
PRODUCTS_DIR="$TEST_ROOT/products"
RESULT_BUNDLE="$TEST_ROOT/FileAtlasTests.xcresult"

# Tests starten die App als Host. Eine eigene Bundle-ID trennt deren Einstellungen
# und Daten von der Dev-App.
TEST_BUNDLE_IDENTIFIER="app.fileatlas.FileAtlas.unittests"
remove_test_data() {
  local status=$?
  # `defaults delete` allein lässt die Datei liegen, und macOS schreibt die
  # Einstellungen erst einige Sekunden nach den Tests.
  defaults delete "$TEST_BUNDLE_IDENTIFIER" >/dev/null 2>&1 || true
  sleep 8
  rm -f "$HOME/Library/Preferences/$TEST_BUNDLE_IDENTIFIER.plist"
  rm -rf "$HOME/Library/Application Support/FileAtlas-tests"
  # Die Tests legen eigene Einstellungsbereiche und Ordner an. macOS lässt davon
  # leere Dateien zurück.
  rm -f "$HOME/Library/Preferences/FileAtlasTests."*.plist
  rm -rf "${TMPDIR:-/tmp}"/FileAtlasTests-* "${TMPDIR:-/tmp}/$TEST_BUNDLE_IDENTIFIER.savedState"
  # Das Protokoll bleibt nur nach einem Fehlschlag, zum Nachsehen.
  if [ "$status" -eq 0 ]; then
    rm -rf "$TEST_ROOT"
  else
    rm -rf "$TEST_ROOT/derived" "$PRODUCTS_DIR"
    if [ -e "$RESULT_BUNDLE" ]; then echo "Test result: $RESULT_BUNDLE"; fi
  fi
}
trap remove_test_data EXIT

xcodebuild \
  -project "$PROJECT_DIR/FileAtlas.xcodeproj" \
  -scheme FileAtlas \
  -configuration Debug \
  -derivedDataPath "$TEST_ROOT/derived" \
  CONFIGURATION_BUILD_DIR="$PRODUCTS_DIR" \
  PRODUCT_BUNDLE_IDENTIFIER="$TEST_BUNDLE_IDENTIFIER" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  -resultBundlePath "$RESULT_BUNDLE" \
  test
