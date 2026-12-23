#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$script_dir/.." && pwd)"
# shellcheck source=script/release_common.sh
source "$script_dir/release_common.sh"

mode="$(parse_release_mode "release_ios.sh" "${1:-build}")"
archive="$root/dist/ios/jellyboy.xcarchive"
export_dir="$root/dist/ios/export"
started_at="$(date +%s)"
signing_dir="${JELLYBOY_SIGNING_DIR:-$HOME/.appstoreconnect/signing/jellyboy}"
release_keychain="$signing_dir/jellyboy.keychain-db"
release_password_file="$signing_dir/keychain-password"
release_certificate="$signing_dir/distribution.p12"
release_profile="$signing_dir/jellyboy_App_Store.mobileprovision"
profile_uuid="deb40493-2aaf-425d-ba27-1320058d3e55"
profile_name="jellyboy App Store"

cd "$root"
ensure_clean_tree_for_upload "$mode"

"$root/script/verify.sh"
prepare_release_signing \
	"$release_keychain" \
	"$release_password_file" \
	"$release_profile" \
	"$profile_uuid.mobileprovision" \
	"$release_certificate"

run_release_pipeline \
	"$mode" \
	"$root" \
	"generic/platform=iOS" \
	"$archive" \
	"$export_dir" \
	"$root/distribution/AppStoreExportOptions.plist" \
	"$profile_name" \
	"$release_keychain" \
	"*.ipa" \
	"App Store IPA" \
	"ios" \
	"$started_at"
