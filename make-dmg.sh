#!/bin/zsh
set -e
cd "$(dirname "$0")"

VERSION=$(sed -nE 's/^[[:space:]]*CFBundleShortVersionString: "([^"]+)".*/\1/p' project.yml | head -1)
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Versão inválida em project.yml: $VERSION (use X.Y.Z via bump-version.sh)" >&2
    exit 1
fi

BUILD=$(sed -nE 's/^[[:space:]]*CFBundleVersion: "([^"]+)".*/\1/p' project.yml | head -1)
NEW_BUILD=$(( ${BUILD:-0} + 1 ))
NEW_BUILD="$NEW_BUILD" perl -pi -e 's/^([ \t]*CFBundleVersion:[ \t]*")[^"]*(")/${1}$ENV{NEW_BUILD}${2}/; s/^([ \t]*CURRENT_PROJECT_VERSION:[ \t]*")[^"]*(")/${1}$ENV{NEW_BUILD}${2}/' project.yml

xcodegen generate >/dev/null
if ! xcodebuild -project Gabiru.xcodeproj -scheme Gabiru -configuration Release -derivedDataPath build -destination 'platform=macOS' build > /tmp/gabiru_release_build.log 2>&1; then
    grep -E "error:" /tmp/gabiru_release_build.log | head -20
    exit 1
fi

APP="build/Build/Products/Release/Gabiru.app"

# Requisito designado estável, para o macOS reconhecer o app entre versões.
codesign --force --sign - --requirements '=designated => identifier "com.gustavo.gabiru"' "$APP" >/dev/null
codesign --verify --deep --strict "$APP"

STAGING="build/dmg-staging"
rm -rf "$STAGING"
mkdir -p "$STAGING" dist
cp -R "$APP" "$STAGING/"
ln -s /Applications "$STAGING/Applications"

DMG="dist/Gabiru-$VERSION.dmg"
rm -f "$DMG"
hdiutil create -volname "Gabiru" -srcfolder "$STAGING" -ov -format UDZO "$DMG" >/dev/null

echo "$DMG"
