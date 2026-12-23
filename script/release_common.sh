#!/usr/bin/env bash
# Shared release helpers sourced by script/release_ios.sh and script/release_macos.sh.

original_keychains=()

restore_keychain_search_list() {
	if ((${#original_keychains[@]} > 0)); then
		security list-keychains -d user -s "${original_keychains[@]}"
	fi
}

parse_release_mode() {
	local script_name="$1"
	local mode="${2:-build}"
	case "$mode" in
	build | upload)
		printf '%s\n' "$mode"
		;;
	*)
		echo "Usage: script/$script_name [build|upload]" >&2
		exit 64
		;;
	esac
}

ensure_clean_tree_for_upload() {
	local mode="$1"
	if [[ "$mode" == "upload" ]] && [[ -n "$(git status --porcelain)" ]]; then
		echo "Refusing to upload from a dirty working tree. Commit the release first." >&2
		exit 1
	fi
}

prepare_release_signing() {
	local release_keychain="$1"
	local release_password_file="$2"
	local release_profile="$3"
	local profile_filename="$4"
	shift 4
	local certificates=("$@")

	local required_file
	for required_file in "$release_password_file" "$release_profile" ${certificates[@]+"${certificates[@]}"}; do
		if [[ ! -f "$required_file" ]]; then
			echo "Missing jellyboy signing file: $required_file" >&2
			exit 1
		fi
	done

	local release_password
	release_password="$(sed -n '1p' "$release_password_file")"

	if [[ -f "$release_keychain" ]]; then
		security delete-keychain "$release_keychain" >/dev/null 2>&1 || rm -f "$release_keychain"
	fi
	security create-keychain -p "$release_password" "$release_keychain"
	security unlock-keychain -p "$release_password" "$release_keychain"

	local certificate
	for certificate in ${certificates[@]+"${certificates[@]}"}; do
		security import "$certificate" \
			-k "$release_keychain" \
			-P "$release_password" \
			-T /usr/bin/codesign \
			-T /usr/bin/productbuild \
			-T /usr/bin/security >/dev/null
	done

	security set-keychain-settings -lut 21600 "$release_keychain"
	security set-key-partition-list \
		-S apple-tool:,apple: \
		-s \
		-k "$release_password" \
		"$release_keychain" >/dev/null

	original_keychains=()
	local keychain
	while IFS= read -r keychain; do
		if [[ -n "$keychain" && "$keychain" != "$release_keychain" ]]; then
			original_keychains+=("$keychain")
		fi
	done < <(security list-keychains -d user | sed -e 's/^[[:space:]]*"//' -e 's/"$//')

	trap restore_keychain_search_list EXIT
	security list-keychains -d user -s "$release_keychain" ${original_keychains[@]+"${original_keychains[@]}"}

	local profile_dir="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
	mkdir -p "$profile_dir"
	cp "$release_profile" "$profile_dir/$profile_filename"
	chmod 600 "$profile_dir/$profile_filename"
}

run_release_pipeline() {
	local mode="$1"
	local root="$2"
	local destination="$3"
	local archive="$4"
	local export_dir="$5"
	local export_options_plist="$6"
	local profile_name="$7"
	local release_keychain="$8"
	local artifact_glob="$9"
	local artifact_label="${10}"
	local altool_type="${11}"
	local started_at="${12}"

	xcodebuild \
		-project "$root/jellyboy.xcodeproj" \
		-scheme jellyboy \
		-configuration Release \
		-destination "$destination" \
		-archivePath "$archive" \
		CODE_SIGN_STYLE=Manual \
		CODE_SIGN_IDENTITY="Apple Distribution" \
		PROVISIONING_PROFILE_SPECIFIER="$profile_name" \
		OTHER_CODE_SIGN_FLAGS="--keychain $release_keychain" \
		archive

	xcodebuild \
		-exportArchive \
		-archivePath "$archive" \
		-exportPath "$export_dir" \
		-exportOptionsPlist "$export_options_plist"

	local artifact
	artifact="$(find "$export_dir" -maxdepth 1 -type f -name "$artifact_glob" -print -quit 2>/dev/null || true)"
	if [[ -z "$artifact" ]] || [[ "$(stat -f %m "$artifact")" -lt "$started_at" ]]; then
		echo "No fresh $artifact_label was exported." >&2
		exit 1
	fi

	echo "Exported $artifact"

	if [[ "$mode" == "upload" ]]; then
		local key_id="${APP_STORE_CONNECT_KEY_ID:-DC6F5JMNM3}"
		local issuer_id="${APP_STORE_CONNECT_ISSUER_ID:-19bebb70-4123-40d3-9379-1476fcc51b60}"
		local key_dir="${API_PRIVATE_KEYS_DIR:-$HOME/.appstoreconnect/private_keys}"

		if [[ ! -f "$key_dir/AuthKey_$key_id.p8" ]]; then
			echo "Missing App Store Connect key: $key_dir/AuthKey_$key_id.p8" >&2
			exit 1
		fi

		xcrun altool --validate-app \
			--file "$artifact" \
			--type "$altool_type" \
			--apiKey "$key_id" \
			--apiIssuer "$issuer_id"

		xcrun altool --upload-app \
			--file "$artifact" \
			--type "$altool_type" \
			--apiKey "$key_id" \
			--apiIssuer "$issuer_id"
	fi
}
