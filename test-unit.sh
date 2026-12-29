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
  # macOS schreibt die Einstellungen verzögert, und `defaults delete` allein
  # lässt die Datei liegen.
  sleep 3
  rm -f "$HOME/Library/Preferences/$TEST_BUNDLE_IDENTIFIER.plist"
  defaults delete "$TEST_BUNDLE_IDENTIFIER" >/dev/null 2>&1 || true
  rm -rf "$HOME/Library/Application Support/FileAtlas-tests"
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

echo "Test result: $RESULT_BUNDLE"
