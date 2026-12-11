#!/bin/zsh
# ./release.sh 1.0.1            universal build, Developer ID signed, notarized → build/Lunchr-1.0.1.dmg
# ./release.sh 1.0.1 publish    same, then a GitHub release v1.0.1 with the .dmg
#
# Once per Mac:
#   Developer ID Application certificate in the login keychain (with its private key)
#   xcrun notarytool store-credentials lunchr --apple-id <Apple ID> --team-id QC3X3TX5S4
set -euo pipefail
cd "${0:a:h}"

version="${1:?usage: ./release.sh <version> [publish]}"
[[ "$version" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || { echo "Version looks like 1.0 or 1.0.1, not $version"; exit 1; }
profile=lunchr
app=build/Lunchr.app
dmg="build/Lunchr-$version.dmg"

identity="$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/ {print $2; exit}')"
[[ -n "$identity" ]] || { echo "No Developer ID Application identity in the keychain"; exit 1; }
xcrun notarytool history --keychain-profile "$profile" >/dev/null 2>&1 \
  || { echo "No notarytool profile \"$profile\": run xcrun notarytool store-credentials $profile"; exit 1; }
[[ -z "$(git status --porcelain)" ]] || echo "Note: uncommitted changes are in this build"

# notarytool exits 0 even when Apple rejects the upload, so check the status.
notarize() {
  local out id
  out="$(xcrun notarytool submit "$1" --keychain-profile "$profile" --wait --output-format json)"
  id="$(plutil -extract id raw - <<<"$out")"
  if [[ "$(plutil -extract status raw - <<<"$out")" != Accepted ]]; then
    xcrun notarytool log "$id" --keychain-profile "$profile"
    echo "Notarization of $1 failed"
    exit 1
  fi
  echo "Notarized $1 ($id)"
}

LUNCHR_UNIVERSAL=1 LUNCHR_IDENTITY="$identity" LUNCHR_VERSION="$version" ./build.sh
codesign --verify --strict --deep "$app"

# Notarize the app and staple it, so it opens without a network check once copied out of the .dmg.
zip=build/Lunchr-notarize.zip
ditto -c -k --keepParent "$app" "$zip"
notarize "$zip"
rm "$zip"
xcrun stapler staple "$app"

# Disk image: the app and a link to /Applications. Signed, notarized and stapled too.
stage=build/dmg
rm -rf "$stage" "$dmg"
mkdir -p "$stage"
ditto "$app" "$stage/Lunchr.app"
ln -s /Applications "$stage/Applications"
hdiutil create -volname "Lunchr $version" -srcfolder "$stage" -fs HFS+ -format UDZO "$dmg" >/dev/null
rm -rf "$stage"
codesign --sign "$identity" --timestamp "$dmg"
notarize "$dmg"
xcrun stapler staple "$dmg"

spctl --assess --type open --context context:primary-signature -v "$dmg"
spctl --assess --type execute -v "$app"
echo "Released $dmg"

if [[ "${2:-}" == publish ]]; then
  git tag "v$version"
  git push origin "v$version"
  gh release create "v$version" "$dmg" --title "Lunchr $version" --generate-notes
fi
