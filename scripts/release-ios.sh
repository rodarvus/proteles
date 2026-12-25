#!/usr/bin/env bash
#
# release-ios.sh — build the iOS app and upload it to App Store Connect, for
# TestFlight (I10 stage B, D-150).
#
#   scripts/release-ios.sh --dry-run    everything but the upload: archive,
#                                       sign for distribution, check the result
#   scripts/release-ios.sh              the same, then upload. The build can
#                                       only go to internal testers (you)
#   scripts/release-ios.sh --external   upload a build that may also go to
#                                       outside testers and the App Store
#
# It never submits anything for review, and never pushes. After an upload it
# makes a local tag, ios-v<version>-b<build>, which is also how the next run
# knows the build number has to go up. Push the tag yourself.
#
# Before a run: raise CFBundleVersion and CURRENT_PROJECT_VERSION in
# apps/ProtelesApp_iOS/project.yml, and commit.
#
# Once per machine:
#   1. The app's record exists in App Store Connect.
#   2. Xcode ▸ Settings ▸ Accounts is signed in to the developer account. That
#      sign-in does the upload: no API key, nothing secret in the repository.
#   3. apps/ProtelesApp_iOS/Signing.local.xcconfig names the team.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$ROOT/apps/ProtelesApp_iOS"
YML="$APP_DIR/project.yml"
OUT="/tmp/proteles-build/ios-release"
ARCHIVE="$OUT/Proteles.xcarchive"

DRY_RUN=0
INTERNAL_ONLY=true
for arg in "$@"; do
    case "$arg" in
        --dry-run) DRY_RUN=1 ;;
        --external) INTERNAL_ONLY=false ;;
        *) echo "unknown option: $arg (see the top of this script)" >&2; exit 2 ;;
    esac
done

die() { printf '\033[31merror:\033[0m %s\n' "$1" >&2; exit 1; }
step() { printf '\033[36m==>\033[0m %s\n' "$1"; }
yml() { awk -F'"' -v key="$1:" '$0 ~ "^ *" key {print $2; exit}' "$YML"; }
plist() { /usr/libexec/PlistBuddy -c "Print :$2" "$1" 2>/dev/null || true; }

# --- the version -------------------------------------------------------------
VERSION="$(yml CFBundleShortVersionString)"
BUILD="$(yml CFBundleVersion)"
[[ -n "$VERSION" && "$BUILD" =~ ^[0-9]+$ ]] || die "could not read the version from $YML"
[[ "$(yml MARKETING_VERSION)" == "$VERSION" ]] || die "MARKETING_VERSION differs from CFBundleShortVersionString"
[[ "$(yml CURRENT_PROJECT_VERSION)" == "$BUILD" ]] || die "CURRENT_PROJECT_VERSION differs from CFBundleVersion"
LAST="$(git -C "$ROOT" tag --list 'ios-v*-b*' | sed 's/.*-b//' | sort -n | tail -1)"
if [[ -n "$LAST" && "$BUILD" -le "$LAST" ]]; then
    die "build $BUILD was already used (the last upload was $LAST).
     Raise CFBundleVersion and CURRENT_PROJECT_VERSION in project.yml, and commit."
fi
TAG="ios-v$VERSION-b$BUILD"
step "Proteles for iOS $VERSION ($BUILD); last upload: ${LAST:-none}"

# --- what is being built -----------------------------------------------------
git -C "$ROOT" diff --quiet HEAD || die "there are uncommitted changes: a build must match a commit"
COMMIT="$(git -C "$ROOT" rev-parse --short HEAD)"
grep -qs '^DEVELOPMENT_TEAM' "$APP_DIR/Signing.local.xcconfig" \
    || die "no signing team: see apps/ProtelesApp_iOS/Signing.xcconfig"
"$ROOT/scripts/make-licences.sh" --check >/dev/null || die "the licences are out of date: run scripts/make-licences.sh"

# --- archive -----------------------------------------------------------------
rm -rf "$OUT"
mkdir -p "$OUT"
step "archive ($COMMIT)"
( cd "$APP_DIR" && xcodegen generate --quiet )
xcodebuild archive -project "$APP_DIR/ProtelesApp_iOS.xcodeproj" -scheme ProtelesApp_iOS \
    -configuration Release -destination 'generic/platform=iOS' \
    -derivedDataPath "$OUT/DerivedData" -archivePath "$ARCHIVE" \
    -allowProvisioningUpdates > "$OUT/archive.log" 2>&1 \
    || { grep -E 'error:' "$OUT/archive.log" | head -10 >&2; die "the archive failed: $OUT/archive.log"; }

# --- sign for distribution ---------------------------------------------------
options() { # <export|upload>
    cat > "$OUT/$1.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>destination</key><string>$1</string>
<key>signingStyle</key><string>automatic</string>
<key>manageAppVersionAndBuildNumber</key><false/>
<key>testFlightInternalTestingOnly</key><$INTERNAL_ONLY/>
</dict></plist>
PLIST
}
export_archive() { # <export|upload>
    options "$1"
    xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$OUT/$1" \
        -exportOptionsPlist "$OUT/$1.plist" -allowProvisioningUpdates > "$OUT/$1.log" 2>&1 \
        || { grep -E 'error:' "$OUT/$1.log" | sort -u | head -10 >&2; die "the $1 failed: $OUT/$1.log"; }
}
step "sign for distribution"
export_archive export

# --- check what would be uploaded --------------------------------------------
step "check the signed app"
IPA="$(ls "$OUT"/export/*.ipa)"
unzip -q "$IPA" -d "$OUT/check"
APP="$OUT/check/Payload/Proteles.app"
INFO="$APP/Info.plist"
[[ "$(plist "$INFO" CFBundleIdentifier)" == "com.proteles.ProtelesApp" ]] || die "wrong bundle ID"
[[ "$(plist "$INFO" CFBundleShortVersionString)" == "$VERSION" ]] || die "wrong version in the app"
[[ "$(plist "$INFO" CFBundleVersion)" == "$BUILD" ]] || die "wrong build number in the app"
[[ "$(plist "$INFO" ProtelesGitCommit)" == "$COMMIT" ]] || die "the app isn't stamped with $COMMIT"
[[ "$(plist "$INFO" ProtelesGitDirty)" == "0" ]] || die "the app is stamped as having uncommitted changes"
[[ "$(plist "$INFO" ITSAppUsesNonExemptEncryption)" == "false" ]] || die "no encryption declaration"
plutil -lint -s "$APP/PrivacyInfo.xcprivacy" || die "no valid privacy manifest"
[[ -n "$(ls "$APP/Licences")" ]] || die "no licences in the app"
codesign --verify --deep --strict "$APP" || die "the signature doesn't verify"
SIGNING="$(codesign -dvv "$APP" 2>&1)" # read whole: a closed pipe would count as a failure
[[ "$SIGNING" == *"Authority=Apple Distribution"* ]] || die "not signed for distribution"
codesign -d --entitlements - --xml "$APP" 2>/dev/null > "$OUT/entitlements.plist"
[[ "$(plist "$OUT/entitlements.plist" get-task-allow)" != "true" ]] || die "signed as a development build"
[[ "$(plist "$OUT/entitlements.plist" beta-reports-active)" == "true" ]] || die "the profile isn't for TestFlight"
step "ready: $(du -h "$IPA" | cut -f1 | tr -d ' '), signed for distribution, commit $COMMIT"

if [[ "$DRY_RUN" -eq 1 ]]; then
    step "dry run: nothing was uploaded"
    exit 0
fi

# --- upload ------------------------------------------------------------------
step "upload to App Store Connect ($([[ "$INTERNAL_ONLY" == true ]] && echo "internal testers only" || echo "may go to outside testers"))"
export_archive upload
git -C "$ROOT" tag -a "$TAG" -m "Proteles for iOS $VERSION ($BUILD), uploaded to App Store Connect"
step "uploaded. Apple emails you once it has been processed."
echo "    Tagged $TAG. To push the tag: git push origin $TAG"
