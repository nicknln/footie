#!/bin/zsh
# Builds Football Scores for Apple silicon and Intel, and wraps it in an unsigned installer.
# Run from the project folder: Scripts/make-pkg.sh
set -euo pipefail
cd "${0:A:h}/.."
out="$PWD/build/pkg"
mkdir -p "$out"
work=$(mktemp -d "$out/work.XXXXXX")
xcodebuild -project FootballScores.xcodeproj -scheme FootballScores -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$out/derived" build > "$out/build.log" 2>&1 \
  || { grep 'error: ' "$out/build.log"; exit 1; }
mkdir "$work/root"
ditto "$out/derived/Build/Products/Release/FootballScores.app" "$work/root/Football Scores.app"
version=$(defaults read "$work/root/Football Scores.app/Contents/Info" CFBundleShortVersionString)
# Always install in Applications, even if another copy of the app is somewhere else.
pkgbuild --analyze --root "$work/root" "$work/components.plist" > /dev/null
plutil -replace 0.BundleIsRelocatable -bool NO "$work/components.plist"
pkgbuild --root "$work/root" --component-plist "$work/components.plist" --scripts Scripts/pkg --identifier local.FootballScores \
  --version "$version" --install-location /Applications "$out/Football-Scores-$version.pkg"
