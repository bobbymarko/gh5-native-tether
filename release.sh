#!/bin/sh
# Builds a universal (Apple silicon and Intel), ad hoc signed GH5 Tether and zips it for a GitHub release.
# Usage: ./release.sh 0.1.0
set -e
cd "$(dirname "$0")"
VERSION="${1:?Usage: ./release.sh <version>}"
ARCHS="arm64 x86_64" SIGN_IDENTITY=- RELEASE=1 VERSION="$VERSION" ./build.sh
mkdir -p build/release
ZIP="build/release/GH5-Tether-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "build/GH5 Tether.app" "$ZIP"
echo "Zipped $ZIP"
