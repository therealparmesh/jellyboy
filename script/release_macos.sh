#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$script_dir/.." && pwd)"
# shellcheck source=script/release_common.sh
source "$script_dir/release_common.sh"

mode="$(parse_release_mode "release_macos.sh" "${1:-build}")"
archive="$root/dist/macos/jellyboy.xcarchive"
export_dir="$root/dist/macos/export"
started_at="$(date +%s)"
signing_dir="${JELLYBOY_SIGNING_DIR:-$HOME/.appstoreconnect/signing/jellyboy}"
release_keychain="$signing_dir/jellyboy.keychain-db"
release_password_file="$signing_dir/keychain-password"
release_certificate="$signing_dir/distribution.p12"
installer_certificate="$signing_dir/mac-installer.p12"
release_profile="$signing_dir/jellyboy_Mac_App_Store.provisionprofile"
profile_uuid="c46d0f1c-3fe4-422b-8503-d78f1097f67a"
profile_name="jellyboy Mac App Store"

cd "$root"
ensure_clean_tree_for_upload "$mode"

"$root/script/verify.sh"
prepare_release_signing \
	"$release_keychain" \
	"$release_password_file" \
	"$release_profile" \
	"$profile_uuid.provisionprofile" \
	"$release_certificate" \
	"$installer_certificate"

run_release_pipeline \
	"$mode" \
	"$root" \
	"generic/platform=macOS" \
	"$archive" \
	"$export_dir" \
	"$root/distribution/MacAppStoreExportOptions.plist" \
	"$profile_name" \
	"$release_keychain" \
	"*.pkg" \
	"Mac App Store package" \
	"macos" \
	"$started_at"
