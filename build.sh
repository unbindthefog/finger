#!/bin/sh
# Baut Finger.app nach build/. Bauplatz unter $HOME (SwiftPM scheitert in /Users/Shared/dev).
set -e
cd "$(dirname "$0")"
SCRATCH="$HOME/.cache/finger/build"
# Universal: Apple Silicon und Intel.
swift build -c release --arch arm64 --arch x86_64 --scratch-path "$SCRATCH"
APP=build/Finger.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$SCRATCH/apple/Products/Release/Finger" "$APP/Contents/MacOS/Finger"
cp Info.plist "$APP/Contents/Info.plist"
# Ad-hoc-Signatur mit fester Anforderung über die Bundle-ID statt über den Hash:
# So bleibt die Bedienungshilfen-Freigabe über Neubauten hinweg gültig.
codesign --force --sign - -r='designated => identifier "local.finger"' "$APP"
echo "$APP"

# ./build.sh install: legt die App in /Applications (Start über Launchpad/Spotlight).
if [ "$1" = "install" ]; then
    pkill -x Finger || true
    # Erst daneben kopieren, dann tauschen: scheitert das Kopieren, bleibt die alte App.
    rm -rf /Applications/Finger.app.neu
    ditto "$APP" /Applications/Finger.app.neu
    rm -rf /Applications/Finger.app
    mv /Applications/Finger.app.neu /Applications/Finger.app
    open /Applications/Finger.app
    echo "/Applications/Finger.app"
fi

# ./build.sh zip: ZIP für einen GitHub-Release, mit der Version aus Info.plist im Namen.
if [ "$1" = "zip" ]; then
    VER=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Info.plist)
    ZIP="build/Finger-$VER.zip"
    rm -f "$ZIP"
    ditto -c -k --keepParent "$APP" "$ZIP"
    echo "$ZIP"
fi
