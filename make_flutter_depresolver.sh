#!/usr/bin/env bash

# Flutter DepResolver repack parameters
DART_SDK_OS_NAME="linux"
DART_SDK_OS_ARCH="x64"
FLUTTER_ARCHIVE_RELEASE_VER="3.38.10"
FLUTTER_ARCHIVE_RELEASE_REF="c6f67de"
DART_SDK_LINKED_VER="3.10.9"
FLUTTER_DOWNLOADED_SNAPHSOT_ZIP="/tmp/flutter-snapshot.zip"
FLUTTER_DEPRESOLVER_OUTPUT_DIR="/tmp/flutter-depresolver"
DART_SDK_DOWNLOADED_ZIP="/tmp/dart-sdk.zip"

# General algo:

# 0 - Check for dependencies (wget or curl, unzip)

# 1 - Retrieve Flutter SDK info by os and query (flutter version or ref-commit)
# Used GET https://storage.googleapis.com/flutter_infra_release/releases/releases_${os_type}.json
# The response contains all Flutter releases. Target release will be finded by provided version or ref from archive

# 2 - Download the Flutter SDK source by commit ID
# Go to https://docs.flutter.dev/install/archive, find your target SDK, copy 'ref' value (Commit ID). Example - Flutter 3.38.10, ref - c6f67de
# Download sources from Github - https://github.com/flutter/flutter/archive/<Commit ID>.zip
# No need to pass full commit ID - Github returns the sources' snapshot also for shortened commit ID (ref from Flutter Archive)

# 3 - Downloaded zip archive partial extraction
# For DepResolver we need 2 directories: bin, packages
# The "bin" directory we can unpack without limitations
# For "packages" there are some tricks: we don't need the whole packages sources - only pubspec.yaml's. So: list directories in zip at /packages, then create them at output path and unpack only yaml files
# Also we may extract sky_engine/pubspec.yaml at /engine/src/flutter/sky/packages to bin/cache/pkg, if it exists in zip

# 4 - Flutter bin/internal/shared patching
# Comment upgrade_flutter func call to bypass Flutter SDK integrity restore process
# Create empty .git directory to bypass .git exist check
# Create Flutter meta info json (bin/cache/flutter.version.json) for dart pub get resolve
# Create sky_engine dummy pubspec.yaml, if it wasn't extracted from zip at previous step

# 5 - Dart VM from SDK bundle inject
# Retrieve Dart SDK download link:
# - Retrieve Dart version from Flutter SDK
# - Make link with Dart version and OS name/arch
# Download bundle from storage.googleapis.com (Example - https://storage.googleapis.com/dart-archive/channels/stable/release/3.10.9/sdk/dartsdk-windows-x64-release.zip)

get_flutter_release_info() {
  local os_type="$1"
  local query="$2"
  
  # 1. Validate required arguments
  if [ -z "$os_type" ] || [ -z "$query" ]; then
    echo "[ERROR] Invalid number of arguments." >&2
    echo "Usage: get_flutter_release_info <os> <version_or_short_commit>" >&2
    echo "Example: get_flutter_release_info linux 3.38.10" >&2
    return 1
  fi

  local downloader=""
  if command -v curl >/dev/null 2>&1; then
    downloader="curl -s"
  elif command -v wget >/dev/null 2>&1; then
    downloader="wget -q -O -"
  else
    echo "[ERROR] Neither curl nor wget was found in the system." >&2
    return 1
  fi

  if ! command -v jq >/dev/null 2>&1; then
    echo "[ERROR] jq utility is not installed." >&2
    return 1
  fi

  local url="https://storage.googleapis.com/flutter_infra_release/releases/releases_${os_type}.json"

  local json_data
  json_data=$($downloader "$url")
  if [ -z "$json_data" ]; then
    echo "[ERROR] Failed to fetch flutter meta info." >&2
    return 1
  fi

  # 5. Extract the specific release object as a raw JSON string
  local release_json
  release_json=$(echo "$json_data" | jq --arg q "$query" --arg alt "$alt_query" '
    .releases[] 

    | select(.channel == "stable" and (.version == $q or (.hash | startswith($q))))
    | limit(1; .)
  ')

  if [ -z "$release_json" ] || [ "$release_json" = "null" ]; then
    echo "[ERROR] Release matching '$query' for OS '$os_type' not found." >&2
    return 1
  fi

  # Get Flutter meta from filtered meta
  FLUTTER_ARCHIVE_RELEASE_REF=$(echo "$release_json" | jq -r '.hash')
  FLUTTER_ARCHIVE_RELEASE_VER=$(echo "$release_json" | jq -r '.version')
  DART_SDK_LINKED_VER=$(echo "$release_json" | jq -r '.dart_sdk_version')

  echo "[INFO] Data successfully retrieved and saved to variables"
  echo "[INFO] Flutter version - $FLUTTER_ARCHIVE_RELEASE_VER"
  echo "[INFO] Flutter release commit hash - $FLUTTER_ARCHIVE_RELEASE_REF"
  echo "[INFO] Dart SDK version - $DART_SDK_LINKED_VER"
  echo "[INFO] Target OS version for Dart SDK - $os_type"
}

# Download Flutter SDK sources from Github by its Commit ID
# Usage: download_flutter_source <commit_id> [output_path]
download_flutter_source() {
    local commit_id="$1"
    local output_path="$2"    

    if [ -z "$commit_id" ]; then
        echo "[ERROR] Commit ID is required. Usage: download_flutter_source <commit_id> [output_path]" >&2
        return 1
    fi
	
    if [ -z "$output_path" ]; then
        output_path="/tmp/flutter-snapshot.zip"
    fi

    echo "[INFO] Starting download for commit: $commit_id"
    echo "[INFO] Save file path: $output_path"

    local url="https://github.com/flutter/flutter/archive/${commit_id}.zip"
    echo "[INFO] Flutter snapshot download URL - $url"
    local download_success=1

    # Check for curl or wget and download
    if command -v curl >/dev/null 2>&1; then
        echo "[INFO] curl found. Downloading..."
        curl -L -f -S -o "$output_path" "$url"
        download_success=$?
    else
        if command -v wget >/dev/null 2>&1; then
            echo "[INFO] curl not found. Using wget..."
            wget -O "$output_path" "$url"
            download_success=$?
        else
            echo "[ERROR] Neither curl nor wget was found in the system." >&2
            return 3
        fi
    fi

    # Check download status code
    if [ $download_success -ne 0 ]; then
        echo "[ERROR] Download failed. Tool exited with code $download_success. The Commit ID might be invalid." >&2
        if [ -f "$output_path" ]; then
            rm -f "$output_path"
        fi
        return 2
    fi

    # Verify that the file exists and is not empty (handles 0-byte or corrupted downloads)
    if [ ! -s "$output_path" ]; then
        echo "[ERROR] Downloaded file is empty or missing. Invalid Commit ID or network error." >&2
        if [ -f "$output_path" ]; then
            rm -f "$output_path"
        fi
        return 4
    fi

    echo "[INFO] Download successfully completed: $output_path"
    return 0
}

# Extract only required DepResolver components (bin/, packages/**/pubspec.yaml)
# Usage: extract_flutter_depresolver <archive_path> [output_dir]
extract_flutter_depresolver() {
    local archive_path="$1"
    local output_dir="$2"

    if [ -z "$output_dir" ]; then
        output_dir="/tmp/flutter-depresolver"
    fi

    # Check required parameter
    if [ -z "$archive_path" ]; then
        echo "[ERROR] Archive path is required. Usage: extract_flutter_depresolver <archive_path> [output_dir]" >&2
        return 1
    fi

    if [ ! -s "$archive_path" ]; then
        echo "[ERROR] Archive file not found or empty: $archive_path" >&2
        return 2
    fi

    echo "[INFO] Extracting minimal engine components to: $output_dir"
    
    rm -rf "$output_dir"
    mkdir -p "$output_dir"
    # Detect the root directory name inside GitHub's zip (usually 'flutter-<commit_id>')
    local zip_root
    zip_root=$(unzip -q -l "$archive_path" | awk '{print $4}' | grep -E '^flutter-[^/]+/$' | head -n 1)

    if [ -z "$zip_root" ]; then
        echo "[ERROR] Could not detect Flutter root directory inside the zip archive." >&2
        return 3
    fi

    echo "[INFO] Detected internal zip root: $zip_root"

    # Step 1: Extract the entire 'bin' directory
    echo "[INFO] Extracting 'bin' directory..."
    if ! unzip -q "$archive_path" "${zip_root}bin/*" -d "$output_dir"; then
        echo "[ERROR] Failed to extract 'bin' directory." >&2
        return 4
    fi

    # Step 2: Extract only 'pubspec.yaml' files from the 'packages' directory
    echo "[INFO] Scanning and extracting pubspec.yaml files from 'packages'..."
    if ! unzip -q "$archive_path" "${zip_root}packages/*/pubspec.yaml" -d "$output_dir"; then
        echo "[ERROR] Failed to extract pubspec.yaml files." >&2
        return 5
    fi
	
    # Step 3: Attempt to find and extract original sky_engine pubspec.yaml
    local internal_sky_eng_path
    internal_sky_eng_path=$(unzip -q -l "$archive_path" | awk '{for (i=4; i<=NF; i++) printf "%s%s", $i, (i==NF?ORS:OFS)}' | grep -E 'sky_engine/pubspec.yaml$' | head -n 1)

    if [ -n "$internal_sky_eng_path" ]; then
        echo "[INFO] Original sky_engine found at: $internal_sky_eng_path. Extracting..."
        
        # We target the temporary zip_root folder structure so that normalization moves it together with everything else
        local sky_eng_dir="${output_dir}/${zip_root}bin/cache/pkg/sky_engine"
        mkdir -p "$sky_eng_dir"
        
        if unzip -q -j "$archive_path" "$internal_sky_eng_path" -d "$sky_eng_dir"; then
            echo "[INFO] Original sky_engine/pubspec.yaml successfully extracted"
        else
            echo "[WARN] Failed to extract sky_engine/pubspec.yaml from archive"
        fi
    fi
	
   # Step 4: Extract files from zip_root (Windows adaptation)
   echo "[INFO] Extracting metadata files from the repository root..."
   local files_to_extract=$(unzip -Z1 "$archive_path" "${zip_root}*" | grep -E "^${zip_root}[^/]+$")
   for file_path in $files_to_extract; do
        if ! unzip -o -j -q "$archive_path" "$file_path" -d "$output_dir/${zip_root}"; then
             echo "[WARN] Failed to extract file $file_path"
        fi
   done

   # Step 5: Normalize folder structure (move files up from the 'flutter-<commit_id>' subfolder)
   echo "[INFO] Normalizing directory structure..."
   if [ -d "$output_dir/$zip_root" ]; then
        # Move bin and packages to the target output root
        cp -R "$output_dir/$zip_root"* "$output_dir/"
        # Clean up the nested original folder
        rm -rf "$output_dir/$zip_root"
   else
        echo "[ERROR] Structure normalization failed. Extracted root not found." >&2
        return 6
   fi

   echo "[INFO] Extraction and filtering completed successfully"
   return 0
}

# Patch Flutter internal script (bin/internal/shared) to disable git/upgrade checks + fallback sky_engine inject
# Usage: patch_flutter_internals <flutter_sdk_dir> <flutter_sdk_ver> <flutter_sdk_ref> <dart_sdk_ver>
patch_flutter_internals() {
    local flutter_sdk_dir="$1"
    local flutter_sdk_ver="$2"
    local flutter_sdk_ref="$3"
    local dart_sdk_ver="$4"
    local dart_sdk_ref="$5"
    if [ -z "$flutter_sdk_dir" ] || [ -z "$flutter_sdk_ver" ] || [ -z "$flutter_sdk_ref" ] || [ -z "$dart_sdk_ver" ]; then
    	echo "[ERROR] Missing required arguments. Usage: patch_flutter_internals <flutter_sdk_dir> <flutter_sdk_ver> <flutter_sdk_ref> <dart_sdk_ver>" >&2
        return 1
    fi
    if [ -z "$dart_sdk_ref" ]; then
        # Hack to trick dart sdk checker
    	dart_sdk_ref="$flutter_sdk_ref"
    fi

    local shared_script="$flutter_sdk_dir/bin/internal/shared.sh"

    if [ ! -f "$shared_script" ]; then
        echo "[ERROR] Target internal script not found: $shared_script" >&2
        return 2
    fi

    echo "[INFO] Patching Flutter internals in: $flutter_sdk_dir"
    if [ ! -e "$flutter_sdk_dir/.git" ]; then
        echo "[INFO] Creating dummy .git directory to bypass git existence check..."
        mkdir -p "$flutter_sdk_dir/.git"
    fi
    
    echo "[INFO] Create Flutter meta info at $flutter_sdk_dir/bin/cache.flutter.version"
    local pubspec_content
    pubspec_content=$(cat << EOF
{
  "frameworkVersion": "${flutter_sdk_ver}",
  "channel": "stable",
  "repositoryUrl": "https://github.com/flutter/flutter.git",
  "frameworkRevision": "${flutter_sdk_ref}",
  "engineRevision": "${dart_sdk_ref}",
  "dartSdkVersion": "${dart_sdk_ver}",
  "flutterVersion": "${flutter_sdk_ver}"
}
EOF
)
    echo "$pubspec_content" > "$flutter_sdk_dir/bin/cache/flutter.version.json"

    echo "[INFO] Disabling upgrade_flutter execution..."
    if sed -i -E 's/^([[:space:]]*upgrade_flutter[[:space:]]+7<)/# \1/' "$shared_script"; then
        echo "[INFO] Successfully commented out upgrade_flutter call."
    else
        echo "[ERROR] Failed to patch upgrade_flutter call in shared.sh" >&2
        return 3
    fi
	
    echo "[INFO] Generating metadata stamps"
    echo "$dart_sdk_ref" > "$flutter_sdk_dir/bin/cache/engine-dart-sdk.stamp"
    echo "$dart_sdk_ref" > "$flutter_sdk_dir/bin/cache/engine.stamp"
    echo "$dart_sdk_ref" > "$flutter_sdk_dir/bin/cache/flutter_sdk.stamp"
    echo ":" > "$flutter_sdk_dir/bin/cache/flutter_tools.stamp"
	
    shared_script="$flutter_sdk_dir/bin/internal/shared.bat"
    if [ -f "$shared_script" ]; then
        echo "[INFO] Patching Windows shared.bat file"

        sed -i -E 's/SET git_exists=false/SET git_exists=true/g' "$shared_script"
		# Commenting integrity checks for Dart SDK
        sed -i -E 's/(IF NOT EXIST "%snapshot_path%" GOTO do_snapshot)/REM \1/g' "$shared_script"
        sed -i -E 's/(IF NOT EXIST "%stamp_path%" GOTO do_snapshot)/REM \1/g' "$shared_script"
        sed -i -E 's/(IF %stamp_value% NEQ %compilekey% GOTO do_snapshot)/REM \1/g' "$shared_script"
        sed -i -E 's/(IF "%newer_file%" EQU "pubspec.yaml" GOTO do_snapshot)/REM \1/g' "$shared_script"

        echo "[INFO] Windows shared.bat successfully patched"
    else
        echo "[WARN] shared.bat not found - skipping Windows patching layout"
    fi
    
    local sky_engine_dir="$flutter_sdk_dir/bin/cache/pkg/sky_engine"
    if [ -f "$sky_engine_dir/pubspec.yaml" ]; then
        echo "[INFO] Original sky_engine/pubspec.yaml verified on filesystem. No fallback injection needed"
	return 0
    fi
	
    echo "[INFO] Original sky_engine/pubspec.yaml missing. Generating fallback..."
    
    mkdir -p "$sky_engine_dir"
    local pubspec_content
    pubspec_content=$(cat << 'EOF'
name: sky_engine
description: Flutter engine Dart libraries stub for DepResolver
version: 0.0.1-depresolver
environment:
  sdk: '>=3.0.0 <4.0.0'
EOF
)
    echo "$pubspec_content" > "$sky_engine_dir/pubspec.yaml"
	
    return 0
}

# Download Dart SDK from archive by its version, OS, and architecture
# Usage: download_dart_sdk <dart_version> <target_os> <target_arch> [output_path]
# target_os: linux, windows, macos
# target_arch: x64, arm64, arm (linux-only), riscv64 (linux-only)
download_dart_sdk() {
    local dart_version="$1"
    local target_os="$2"
    local target_arch="$3"
    local output_path="$4"

    # Check required parameters
    if [ -z "$dart_version" ] || [ -z "$target_os" ] || [ -z "$target_arch" ]; then
        echo "[ERROR] Missing required arguments. Usage: download_dart_sdk <dart_version> <target_os> <target_arch> [output_path]" >&2
		echo "target_os: linux, windows, macos"
		echo "target_arch: x64, arm64, arm (linux-only), riscv64 (linux-only)"
        return 1
    fi
	
	# Handle default value for output_path using simple if-then-else
    if [ -z "$output_path" ]; then
        output_path="/tmp/dart-sdk.zip"
    fi

    echo "[INFO] Starting download for Dart SDK version: $dart_version"
    echo "[INFO] Platform target profile: OS='$target_os' | Arch='$target_arch'"
    echo "[INFO] Target archive path: $output_path"

    local url="https://storage.googleapis.com/dart-archive/channels/stable/release/${dart_version}/sdk/dartsdk-${target_os}-${target_arch}-release.zip"
    echo "[INFO] Dart SDK download URL - $url"
    local download_success=1

    # Check for curl or wget and download
    if command -v curl >/dev/null 2>&1; then
        echo "[INFO] curl found. Downloading Dart SDK..."
        curl -L -f -S -o "$output_path" "$url"
        download_success=$?
    else
        if command -v wget >/dev/null 2>&1; then
            echo "[INFO] curl not found. Using wget for Dart SDK..."
            wget -O "$output_path" "$url"
            download_success=$?
        else
            echo "[ERROR] Neither curl nor wget was found in the system." >&2
            return 3
        fi
    fi

    if [ $download_success -ne 0 ]; then
        echo "[ERROR] Dart SDK download failed. Tool exited with code $download_success. Verify version, OS, or architecture." >&2
        if [ -f "$output_path" ]; then
            rm -f "$output_path"
        fi
        return 2
    fi

    if [ ! -s "$output_path" ]; then
        echo "[ERROR] Downloaded Dart SDK file is empty or missing." >&2
        if [ -f "$output_path" ]; then
            rm -f "$output_path"
        fi
        return 4
    fi

    return 0
}

# Extract minimized Dart VM layout for DepResolver analysis
# Usage: extract_minimal_dart <dart_zip_path> <output_dir>
extract_minimal_dart() {
    local dart_zip_path="$1"
    local output_dir="$2"

    # Check required parameters
    if [ -z "$dart_zip_path" ] || [ -z "$output_dir" ]; then
        echo "[ERROR] Missing arguments. Usage: extract_minimal_dart <dart_zip_path> <output_dir>" >&2
        return 1
    fi

    # Verify that the source archive exists and is not empty
    if [ ! -s "$dart_zip_path" ]; then
        echo "[ERROR] Source Dart SDK archive missing or empty: $dart_zip_path" >&2
        return 2
    fi

    echo "[INFO] Extracting minimized Dart VM components to: $output_dir"
    mkdir -p "$output_dir"

    # Inspect the zip archive contents to dynamically detect the executable name
    local dart_binary="dart"
    if unzip -q -l "$dart_zip_path" | grep -E 'dart-sdk/bin/dart\.exe$' >/dev/null 2>&1; then
		# Windows adoption
        dart_binary="dart.exe"
    else
        dart_binary="dart"
    fi

    echo "[INFO] Extracting root metadata files and 'include' directory..."
    if ! unzip -q "$dart_zip_path" "dart-sdk/*" -x "dart-sdk/bin/*" "dart-sdk/lib/*" -d "$output_dir"; then
        echo "[ERROR] Failed to extract base Dart SDK root files or include directory." >&2
        return 3
    fi

    echo "[INFO] Extracting Dart executable ($dart_binary)..."
    if ! unzip -q "$dart_zip_path" "dart-sdk/bin/$dart_binary" -d "$output_dir"; then
        echo "[ERROR] Failed to extract the main Dart binary." >&2
        return 4
    fi
	
    local dartdev_snapshot="dartdev_aot.dart.snapshot"
    echo "[INFO] Extracting critical tool snapshots..."
    if unzip -q -l "$dart_zip_path" | grep -E 'dart-sdk/bin/snapshots/dartdev_aot\.dart\.snapshot$' >/dev/null 2>&1; then
        echo "[INFO] Priority snapshot found: dartdev_aot.dart.snapshot"
        dartdev_snapshot="dartdev_aot.dart.snapshot"
    elif unzip -q -l "$dart_zip_path" | grep -E 'dart-sdk/bin/snapshots/dartdev\.dart\.snapshot$' >/dev/null 2>&1; then
        echo "[INFO] Fallback snapshot found: dartdev.dart.snapshot"
        dartdev_snapshot="dartdev.dart.snapshot"
    else
        echo "[ERROR] Could not find any valid dartdev snapshot (neither AOT nor JIT layout) inside the archive." >&2
        return 5
    fi
	
    if ! unzip -q "$dart_zip_path" "dart-sdk/bin/snapshots/$dartdev_snapshot" -d "$output_dir"; then
        echo "[ERROR] Failed to extract $dartdev_snapshot." >&2
        return 6
    fi

    return 0
}

# ------------------------------------------------------------------
# SCRIPT ENTRYPOINT - MAIN
# ------------------------------------------------------------------

FLUTTER_ARCHIVE_RELEASE_REF="${1:-$FLUTTER_ARCHIVE_RELEASE_REF}"
FLUTTER_ARCHIVE_RELEASE_VER="${2:-$FLUTTER_ARCHIVE_RELEASE_VER}"
DART_SDK_LINKED_VER="${3:-$DART_SDK_LINKED_VER}"
DART_SDK_OS_NAME="${4:-$DART_SDK_OS_NAME}"
DART_SDK_OS_ARCH="${5:-$DART_SDK_OS_ARCH}"
FLUTTER_DEPRESOLVER_OUTPUT_DIR="${6:-$FLUTTER_DEPRESOLVER_OUTPUT_DIR}"

if [ -z "$FLUTTER_ARCHIVE_RELEASE_REF" ] || [ -z "$DART_SDK_LINKED_VER" ]; then
    echo "[ERROR] Missing required arguments!" >&2
    echo "Usage: $0 <flutter_archive_ref> <flutter_archive_ver> <dart_version> [target_os] [target_arch] [output_dir]" >&2
    echo "Example: $0 c6f67de 3.38.10 3.10.9 linux x64 /tmp/my-repack" >&2
    exit 1
fi

if ! command -v unzip >/dev/null 2>&1; then
    echo "[ERROR] Required utility 'unzip' is missing. Please install it to proceed." >&2
    exit 1
fi

# OS name retrieve
BUFF_STR=$(uname -s | tr '[:upper:]' '[:lower:]')
if [ ! -z "$4" ]; then
	BUFF_STR=$($4 -s | tr '[:upper:]' '[:lower:]')
fi
if [ "$BUFF_STR" = "linux" ]; then
    DART_SDK_OS_NAME="linux"
elif [ "$BUFF_STR" = "darwin" ]; then
    DART_SDK_OS_NAME="macos"
elif [[ "$BUFF_STR" == *mingw* ]] || [[ "$BUFF_STR" == *cygwin* ]]; then
    DART_SDK_OS_NAME="windows"
else
    echo "[ERROR] Detected unsupported host OS: '$BUFF_STR'. Allowed: linux, macos, windows." >&2
    exit 1
fi

if [ "$DART_SDK_OS_NAME" != "linux" ] && [ "$DART_SDK_OS_NAME" != "macos" ] && [ "$DART_SDK_OS_NAME" != "windows" ]; then
    echo "[ERROR] Unsupported target OS: '$DART_SDK_OS_NAME'. Allowed values: linux, macos, windows." >&2
    exit 1
fi

# OS arch retrieve
BUFF_STR=$(uname -m | tr '[:upper:]' '[:lower:]')
if [ ! -z "$5" ]; then
	BUFF_STR=$($5 -s | tr '[:upper:]' '[:lower:]')
fi
if [ "$BUFF_STR" = "x86_64" ] || [ "$BUFF_STR" = "amd64" ]; then
    DART_SDK_OS_ARCH="x64"
elif [ "$BUFF_STR" = "aarch64" ] || [ "$BUFF_STR" = "arm64" ]; then
    DART_SDK_OS_ARCH="arm64"
elif [ "$BUFF_STR" = "armv7l" ] || [ "$BUFF_STR" = "arm" ]; then
    DART_SDK_OS_ARCH="arm"
elif [ "$BUFF_STR" = "riscv64" ]; then
    DART_SDK_OS_ARCH="riscv64"
elif [ "$BUFF_STR" = "i386" ] || [ "$BUFF_STR" = "i686" ]; then
    # Force 32-bit architecture mapping to x64 as requested
    echo "[INFO] Detected 32-bit host system. Enforcing x64 architecture mapping."
    DART_SDK_OS_ARCH="x64"
else
    DART_SDK_OS_ARCH="x64"
fi

# OS name and arch matrix validation for Dart SDK
if [ "$DART_SDK_OS_NAME" = "macos" ] || [ "$DART_SDK_OS_NAME" = "windows" ]; then
    if [ "$DART_SDK_OS_ARCH" != "x64" ] && [ "$DART_SDK_OS_ARCH" != "arm64" ]; then
        echo "[ERROR] Matrix violation: OS '$TARGET_OS' only supports x64 and arm64 architectures." >&2
        exit 1
    fi
fi

if [ ! -z "$FLUTTER_ARCHIVE_RELEASE_REF" ]; then
	# query = commit ref
	get_flutter_release_info "$DART_SDK_OS_NAME" "$FLUTTER_ARCHIVE_RELEASE_REF"
elif [ ! -z "$FLUTTER_ARCHIVE_RELEASE_VER" ]; then
	# query = flutter version
	get_flutter_release_info "$DART_SDK_OS_NAME" "$FLUTTER_ARCHIVE_RELEASE_VER"
fi
OP_STATUS=$?
if [ $OP_STATUS -ne 0 ]; then
    echo "[WARNING] Flutter release meta info lookup failed" >&2
    echo "[INFO] Checking fallback variables..." >&2

    if [ -z "$FLUTTER_ARCHIVE_RELEASE_VER" ] || [ -z "$FLUTTER_ARCHIVE_RELEASE_REF" ] || [ -z "$DART_SDK_LINKED_VER" ]; then
      echo "[ERROR] Required variables (flutter release version / flutter ref (commit) / dart sdk version) are missing"
      exit $OP_STATUS
    fi
    echo "[INFO] Proceeding with user-defined local variables"
    echo "[INFO] Flutter version - $FLUTTER_ARCHIVE_RELEASE_VER"
    echo "[INFO] Flutter release commit hash - $FLUTTER_ARCHIVE_RELEASE_REF"
    echo "[INFO] Dart SDK version - $DART_SDK_LINKED_VER"
fi

download_flutter_source "$FLUTTER_ARCHIVE_RELEASE_REF" "$FLUTTER_DOWNLOADED_SNAPHSOT_ZIP"
OP_STATUS=$?
if [ $OP_STATUS -ne 0 ]; then
    echo "[ERROR] Step 1 failed: Download encountered an error (Code: $OP_STATUS). Aborting workflow." >&2
    rm -f "$FLUTTER_DOWNLOADED_SNAPHSOT_ZIP"
    exit $OP_STATUS
fi

extract_flutter_depresolver "$FLUTTER_DOWNLOADED_SNAPHSOT_ZIP" "$FLUTTER_DEPRESOLVER_OUTPUT_DIR"
OP_STATUS=$?
if [ $OP_STATUS -ne 0 ]; then
    echo "[ERROR] Step 2 failed: Extraction encountered an error (Code: $OP_STATUS). Aborting workflow." >&2
    rm -f "$FLUTTER_DOWNLOADED_SNAPHSOT_ZIP"
    rm -rf "$FLUTTER_DEPRESOLVER_OUTPUT_DIR"
    exit $OP_STATUS
fi

# Post-Execution Cleanup: Remove the source archive
echo "[INFO] Cleaning up temporary download archive..."
if [ -f "$FLUTTER_DOWNLOADED_SNAPHSOT_ZIP" ]; then
    rm -f "$FLUTTER_DOWNLOADED_SNAPHSOT_ZIP"
    echo "[INFO] Temporary archive $FLUTTER_DOWNLOADED_SNAPHSOT_ZIP removed successfully."
else
    echo "[WARN] Temporary archive $FLUTTER_DOWNLOADED_SNAPHSOT_ZIP not found for cleanup."
fi

# Flutter ref fallback retrieve from engine.version
echo "[INFO] Verifying release reference and engine metadata..."
dart_sdk_linked_ref="$FLUTTER_ARCHIVE_RELEASE_REF"
local_engine_version_file="$FLUTTER_DEPRESOLVER_OUTPUT_DIR/bin/internal/engine.version"
if [ -s "$local_engine_version_file" ]; then
    extracted_engine_hash=$(cat "$local_engine_version_file" | tr -d '[:space:]')
    
    echo "[INFO] Found valid local engine.version file. Extracted Hash: $extracted_engine_hash"    
    dart_sdk_linked_ref="$extracted_engine_hash"
    echo "[INFO] Dart sdk ref has been synchronized with the local engine hash."
fi

patch_flutter_internals "$FLUTTER_DEPRESOLVER_OUTPUT_DIR" "$FLUTTER_ARCHIVE_RELEASE_VER" "$FLUTTER_ARCHIVE_RELEASE_REF" "$DART_SDK_LINKED_VER" "$dart_sdk_linked_ref"
OP_STATUS=$?
if [ $OP_STATUS -ne 0 ]; then
    echo "[ERROR] Step 3 failed: Patching encountered an error (Code: $OP_STATUS)." >&2
    rm -rf "$FLUTTER_DEPRESOLVER_OUTPUT_DIR"
    exit $OP_STATUS
fi

download_dart_sdk "$DART_SDK_LINKED_VER" "$DART_SDK_OS_NAME" "$DART_SDK_OS_ARCH" "$DART_SDK_DOWNLOADED_ZIP"
OP_STATUS=$?
if [ $OP_STATUS -ne 0 ]; then
    echo "[ERROR] Step 4 failed: Downloading Dart SDK encountered an error (Code: $OP_STATUS)." >&2
	rm -rf "$FLUTTER_DEPRESOLVER_OUTPUT_DIR"
    exit $OP_STATUS
fi

extract_minimal_dart "$DART_SDK_DOWNLOADED_ZIP" "$FLUTTER_DEPRESOLVER_OUTPUT_DIR/bin/cache"
OP_STATUS=$?
if [ $OP_STATUS -ne 0 ]; then
    echo "[ERROR] Step 5 failed: Dart VM extraction encountered an error (Code: $OP_STATUS)." >&2
    rm -rf "$FLUTTER_DEPRESOLVER_OUTPUT_DIR"
    rm -f "$DART_SDK_DOWNLOADED_ZIP"
    exit $OP_STATUS
fi

echo "[INFO] Cleaning up temporary Dart SDK download archive..."
if [ -f "$DART_SDK_DOWNLOADED_ZIP" ]; then
    rm -f "$DART_SDK_DOWNLOADED_ZIP"
    echo "[INFO] Temporary archive $DART_SNAPSHOT_ZIP removed successfully."
else
    echo "[WARN] Temporary archive $DART_SDK_DOWNLOADED_ZIP not found for cleanup."
fi

echo "[INFO] Flutter DepResolver Repack completed successfully!"
echo "[INFO] Use dart pub get for resolving"
