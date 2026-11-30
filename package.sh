#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
zsh build.sh
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Morrow.app/Contents/Info.plist)
pkgbuild --component Morrow.app \
  --install-location /Applications \
  --identifier nl.codex.morrow \
  --version "$version" \
  Morrow.pkg
echo "Built: $PWD/Morrow.pkg"
