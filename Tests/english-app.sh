#!/bin/bash
# The Python suites read English menus. This build ships Indonesian only, and
# the Mac's own menus follow the bundle, so on any Mac the suites need a copy
# that is English throughout. Run after ./build.sh, in the checkout the suites
# run from; ./build.sh again puts the Indonesian app back.
set -euo pipefail
APP="$(cd "$(dirname "$0")/.." && pwd)/build/x.app"
rm -rf "$APP/Contents/Resources/id.lproj"
plutil -replace CFBundleDevelopmentRegion -string en "$APP/Contents/Info.plist"
plutil -replace CFBundleLocalizations -json '["en"]' "$APP/Contents/Info.plist"
codesign -f -s - --preserve-metadata=identifier,entitlements,flags,runtime "$APP"
codesign --verify --strict "$APP"
