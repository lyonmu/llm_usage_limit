#!/bin/sh
set -eu

cd "$(dirname "$0")/.."
build_dir="$PWD/build"
derived_dir="$build_dir/DerivedData"

xcodebuild -quiet \
    -project OpenCodeUsage.xcodeproj \
    -scheme OpenCodeUsage \
    -configuration Release \
    -destination 'generic/platform=macOS' \
    -derivedDataPath "$derived_dir" \
    ARCHS=arm64 ONLY_ACTIVE_ARCH=NO MACOSX_DEPLOYMENT_TARGET=12.0 CODE_SIGNING_ALLOWED=NO build

app="$derived_dir/Build/Products/Release/OpenCodeUsage.app"
plist="$app/Contents/Info.plist"
version="$(plutil -extract CFBundleShortVersionString raw -o - "$plist")"
executable="$(plutil -extract CFBundleExecutable raw -o - "$plist")"
binary="$app/Contents/MacOS/$executable"

if [ "$(xcrun lipo -archs "$binary")" != arm64 ] ||
   [ "$(plutil -extract LSMinimumSystemVersion raw -o - "$plist")" != 12.0 ] ||
   ! xcrun vtool -show-build "$binary" | awk '$1 == "minos" && $2 == "12.0" {found=1} END {exit !found}'; then
    printf '%s\n' '应用必须只包含 arm64，并以 macOS 12.0 为最低版本。' >&2
    exit 1
fi

codesign --force --sign - "$app"
codesign --verify --deep --strict --verbose=2 "$app"

temp_dir="$(mktemp -d "$build_dir/.package.XXXXXXXX")"
trap 'rm -rf -- "$temp_dir"' EXIT
trap 'exit 1' HUP INT TERM
stage_dir="$temp_dir/staging"
mkdir "$stage_dir"
ditto "$app" "$stage_dir/OpenCodeUsage.app"
ln -s /Applications "$stage_dir/Applications"

filename="OpenCodeUsage-$version-arm64.dmg"
pending_dmg="$temp_dir/$filename"
if diskutil image create from --help >/dev/null 2>&1; then
    diskutil image create from --volumeName "OpenCode Usage" --format UDZO "$stage_dir" "$pending_dmg"
else
    hdiutil create -volname "OpenCode Usage" -srcfolder "$stage_dir" -format UDZO "$pending_dmg"
fi
hdiutil verify "$pending_dmg"
(cd "$temp_dir" && shasum -a 256 "$filename" > "$filename.sha256" && shasum -a 256 -c "$filename.sha256")

mv -f "$pending_dmg" "$build_dir/$filename"
mv -f "$temp_dir/$filename.sha256" "$build_dir/$filename.sha256"
printf '\n安装镜像 %s\n校验文件 %s\n' "$build_dir/$filename" "$build_dir/$filename.sha256"
