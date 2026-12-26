#!/bin/zsh
# Builds Football Scores for Apple silicon and Intel, and wraps it in an unsigned installer.
# Also writes latest.json, which tells the app about the version. Attach both files to the release.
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
# Building tells macOS about this copy, which can leave the installed app with a blank icon in notifications.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$out/derived/Build/Products/Release/FootballScores.app" || true
version=$(defaults read "$work/root/Football Scores.app/Contents/Info" CFBundleShortVersionString)
# Always install in Applications, even if another copy of the app is somewhere else.
pkgbuild --analyze --root "$work/root" "$work/components.plist" > /dev/null
plutil -replace 0.BundleIsRelocatable -bool NO "$work/components.plist"
pkgbuild --root "$work/root" --component-plist "$work/components.plist" --scripts Scripts/pkg --identifier local.FootballScores \
  --version "$version" --install-location /Applications "$out/Football-Scores-$version.pkg"

# What's new is the first change listed for this version in WhatsNew.swift.
summary=$(awk -v v="version: \"$version\"" 'index($0, v) { found = 1 } found && /text: "/ { sub(/.*text: "/, ""); sub(/"\).*/, ""); print; exit }' FootballScores/WhatsNew.swift)
[ -n "$summary" ] || { echo "Add version $version to WhatsNew.swift"; exit 1; }
jq -n --arg version "$version" --arg summary "$summary" \
  --arg package "https://github.com/nicknln/footie/releases/download/v$version/Football-Scores-$version.pkg" \
  --arg sha256 "$(shasum -a 256 "$out/Football-Scores-$version.pkg" | cut -d ' ' -f 1)" '$ARGS.named' > "$out/latest.json"
