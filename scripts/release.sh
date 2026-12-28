#!/bin/bash
# Construit PdfDys (Apple silicon et Intel), le compresse dans dist/ et met à jour le cask Homebrew.
#
#   scripts/release.sh [version] [numéro de build]
#
# Sans argument, la version vient de MARKETING_VERSION dans project.yml.
# Signature « ad hoc » par défaut. SIGN_IDENTITY (la CI met « PdfDys Release ») signe avec un certificat
# présent dans un trousseau déclaré (security list-keychains).
set -euo pipefail

cd "$(dirname "$0")/.."
VERSION="${1:-$(sed -n 's/.*MARKETING_VERSION: *"\(.*\)"/\1/p' project.yml)}"
BUILD="${2:-1}"
[ -n "$VERSION" ] || { echo "Version introuvable dans project.yml" >&2; exit 1; }

echo "→ PdfDys $VERSION ($BUILD)"
xcodegen generate >/dev/null
xcodebuild -project PdfDys.xcodeproj -scheme PdfDys -configuration Release \
  -derivedDataPath build/release -destination "generic/platform=macOS" \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
  MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD" \
  clean build -quiet

APP=build/release/Build/Products/Release/PdfDys.app
if [ -n "${SIGN_IDENTITY:-}" ]; then
  codesign --force --sign "$SIGN_IDENTITY" --preserve-metadata=entitlements,flags --timestamp=none "$APP"
fi
codesign --verify --deep --strict "$APP"
BUILT=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
[ "$BUILT" = "$VERSION" ] || { echo "Version construite : $BUILT, attendue : $VERSION" >&2; exit 1; }
for arch in arm64 x86_64; do
  lipo "$APP/Contents/MacOS/PdfDys" -verify_arch "$arch" || { echo "Il manque $arch" >&2; exit 1; }
done

mkdir -p dist
ZIP="dist/PdfDys-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
SHA=$(shasum -a 256 "$ZIP" | cut -d' ' -f1)

CASK=packaging/homebrew/pdfdys.rb
sed -i '' -e "s/^  version \".*\"/  version \"$VERSION\"/" -e "s/^  sha256 \".*\"/  sha256 \"$SHA\"/" "$CASK"

echo "✓ $ZIP"
echo "  sha256 $SHA"
if [ -n "${GITHUB_OUTPUT:-}" ]; then
  { echo "zip=$ZIP"; echo "sha256=$SHA"; } >> "$GITHUB_OUTPUT"
fi
