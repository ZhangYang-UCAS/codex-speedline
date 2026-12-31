#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .cache/tmp build
export TMPDIR="$PWD/.cache/tmp"
stage=$(mktemp -d .cache/package.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
node=node-v24.24.0-darwin-arm64
checksum=b44dda7ea8b483f634fc68905757ce3f75f20a52467d748a12dfc364eb605960
archive=".cache/$node.tar.xz"

if [[ ! -f "$archive" ]]; then
    curl --fail --location --retry 3 "https://nodejs.org/dist/v24.24.0/$node.tar.xz" -o "$stage/node.tar.xz"
    echo "$checksum  $stage/node.tar.xz" | shasum -a 256 -c -
    mv "$stage/node.tar.xz" "$archive"
fi
echo "$checksum  $archive" | shasum -a 256 -c -
tar -xJf "$archive" -C "$stage" "$node/bin/node" "$node/LICENSE"
mkdir "$stage/volume"
app="$stage/volume/Codex Speedline.app"
make build APP="$app" NODE_ROOT="$stage/$node" SWIFTFLAGS="-target arm64-apple-macosx14.0"
ln -s /Applications "$stage/volume/Applications"

dmg="Codex-Speedline-$version-arm64.dmg"
hdiutil create -quiet -srcfolder "$stage/volume" -volname "Codex Speedline" -fs HFS+ -format UDZO "$stage/$dmg"
hdiutil verify -quiet "$stage/$dmg"
mv "$stage/$dmg" build/
(cd build && shasum -a 256 "$dmg" | tee "$dmg.sha256")
