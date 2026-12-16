#!/bin/bash
# Usage: scripts/build-dmg.sh [0.2.0-beta.2]
# A pre-release suffix belongs to the DMG name. The app keeps Xcode's numeric version.
set -euo pipefail

CDPATH= cd "$(dirname "${BASH_SOURCE[0]}")/.."
derived="$PWD/.build/ReleaseDerivedData"
output="$PWD/.build/releases"
version="${1-}"
pattern='^[0-9]+[.][0-9]+[.][0-9]+(-[a-zA-Z0-9-]+([.][a-zA-Z0-9-]+)*)?$'
if (( $# > 1 )) || { (( $# == 1 )) && [[ ! $version =~ $pattern ]]; }; then
    echo "Usage: scripts/build-dmg.sh [0.2.0-beta.2]" >&2
    exit 2
fi

# Keep the dSYM locally. Let Xcode strip the debug map before signing both slices.
xcodebuild -quiet -project PointerPing.xcodeproj -scheme PointerPing \
    -configuration Release -destination 'generic/platform=macOS' \
    -derivedDataPath "$derived" ONLY_ACTIVE_ARCH=NO 'ARCHS=arm64 x86_64' \
    DEPLOYMENT_POSTPROCESSING=YES STRIP_INSTALLED_PRODUCT=YES STRIP_STYLE=debugging \
    CODE_SIGN_IDENTITY=- SWIFT_TREAT_WARNINGS_AS_ERRORS=YES clean build

app="$derived/Build/Products/Release/PointerPing.app"
marketing=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
version=${version:-$marketing}
if [[ ! $version =~ $pattern || ${version%%-*} != "$marketing" ]]; then
    echo "Release $version does not match the built app version $marketing." >&2
    exit 1
fi

image="PointerPing-$version.dmg"
mkdir -p "$output"
for file in "$output/$image" "$output/$image.sha256"; do
    if [[ -e $file || -L $file ]]; then
        echo "Refusing to replace $file. Move it before rebuilding this release." >&2
        exit 1
    fi
done

work=$(mktemp -d "$output/.staging.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
staged="$work/volume/PointerPing.app"
mkdir "$work/volume"
ditto --norsrc --noextattr --noacl "$app" "$staged"
ditto --norsrc --noextattr --noacl LICENSE "$work/volume/LICENSE.txt"
ln -s /Applications "$work/volume/Applications"
architectures=$(lipo -archs "$staged/Contents/MacOS/PointerPing")
for arch in arm64 x86_64; do
    if [[ " $architectures " != *" $arch "* ]]; then
        echo "Missing $arch slice (found $architectures)." >&2
        exit 1
    fi
done
codesign --verify --deep --strict --all-architectures "$staged"
if ! codesign -dv "$staged" 2>&1 | grep -q '^Signature=adhoc$'; then
    echo "Expected an ad hoc signature for this local build." >&2
    exit 1
fi

/usr/bin/python3 scripts/check-dmg-privacy.py "$work/volume"
hdiutil create -volname PointerPing -nospotlight \
    -srcfolder "$work/volume" -format UDZO "$work/$image"
hdiutil verify "$work/$image"
# Scan both the DMG container and its uncompressed filesystem, without mounting it.
hdiutil convert "$work/$image" -quiet -format UDRO -o "$work/expanded.dmg"
/usr/bin/python3 scripts/check-dmg-privacy.py "$work/$image" "$work/expanded.dmg"
(cd "$work" && shasum -a 256 "$image" > "$image.sha256")
# Publish only verified files. Hard links on the same volume never replace an existing file.
ln "$work/$image" "$output/$image"
ln "$work/$image.sha256" "$output/$image.sha256"
printf '%s\n' "$output/$image" "$output/$image.sha256"
