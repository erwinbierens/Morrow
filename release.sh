#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"

: "${MORROW_APP_IDENTITY:?Set MORROW_APP_IDENTITY to your Developer ID Application certificate name}"
: "${MORROW_INSTALLER_IDENTITY:?Set MORROW_INSTALLER_IDENTITY to your Developer ID Installer certificate name}"
: "${MORROW_NOTARY_PROFILE:?Set MORROW_NOTARY_PROFILE to a notarytool keychain profile name}"

if ! security find-identity -v -p codesigning | grep -Fq "$MORROW_APP_IDENTITY"; then
  echo "Developer ID Application certificate not found in the keychain." >&2
  exit 1
fi

if ! security find-identity -v -p basic | grep -Fq "$MORROW_INSTALLER_IDENTITY"; then
  echo "Developer ID Installer certificate not found in the keychain." >&2
  exit 1
fi

zsh build.sh

stage=$(mktemp -d /private/tmp/morrow-release.XXXXXX)
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/Morrow.app/Contents/MacOS" "$stage/Morrow.app/Contents/Resources"
cp -X Morrow.app/Contents/MacOS/Morrow "$stage/Morrow.app/Contents/MacOS/Morrow"
cp -X Morrow.app/Contents/Resources/Morrow.icns "$stage/Morrow.app/Contents/Resources/Morrow.icns"
cp -X Morrow.app/Contents/Info.plist "$stage/Morrow.app/Contents/Info.plist"

# The workspace can add file-provider metadata that codesign rejects. Sign a
# clean staging copy, then package it before returning to the workspace.
codesign --force --sign "$MORROW_APP_IDENTITY" --options runtime --timestamp "$stage/Morrow.app"
codesign --verify --deep --strict --verbose=2 "$stage/Morrow.app"

version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$stage/Morrow.app/Contents/Info.plist")
pkgbuild --component "$stage/Morrow.app" \
  --install-location /Applications \
  --identifier nl.codex.morrow \
  --version "$version" \
  --sign "$MORROW_INSTALLER_IDENTITY" \
  "$stage/Morrow.pkg"

pkgutil --check-signature "$stage/Morrow.pkg"
xcrun notarytool submit "$stage/Morrow.pkg" --keychain-profile "$MORROW_NOTARY_PROFILE" --wait
xcrun stapler staple "$stage/Morrow.pkg"
xcrun stapler validate "$stage/Morrow.pkg"
spctl --assess --type install --verbose=2 "$stage/Morrow.pkg"
cp "$stage/Morrow.pkg" Morrow.pkg
shasum -a 256 Morrow.pkg
echo "Ready to upload: $PWD/Morrow.pkg"
