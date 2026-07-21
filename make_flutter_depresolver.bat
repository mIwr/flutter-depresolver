@echo off
setlocal enabledelayedexpansion

REM ==============================================================================
REM Configuration Variables
REM ==============================================================================
SET "DART_SDK_OS_NAME=windows"
SET "DART_SDK_OS_ARCH=x64"
SET "FLUTTER_ARCHIVE_RELEASE_VER=3.38.10"
SET "FLUTTER_ARCHIVE_RELEASE_REF=c6f67de"
SET "DART_SDK_LINKED_VER=3.10.9"

SET "FLUTTER_DOWNLOADED_SNAPHSOT_ZIP=%~dp0flutter-snapshot.zip"
SET "FLUTTER_DEPRESOLVER_OUTPUT_DIR=%~dp0flutter-depresolver"
SET "DART_SDK_DOWNLOADED_ZIP=%~dp0dart-sdk.zip"

SET "SEVEN_ZIP_URL=https://www.7-zip.org/a/7za920.zip"
SET "SEVEN_ZIP_DOWNLOAD_ZIP=%~dp07za920.zip"
SET "SEVEN_ZIP_EXE=%~dp07za.exe"

REM ------------------------------------------------------------------
REM SCRIPT ENTRYPOINT - MAIN
REM ------------------------------------------------------------------

REM Handle positional arguments with default fallbacks
if "%~1" neq "" SET "FLUTTER_ARCHIVE_RELEASE_REF=%~1"
if "%~2" neq "" SET "FLUTTER_ARCHIVE_RELEASE_VER=%~2"
if "%~3" neq "" SET "DART_SDK_LINKED_VER=%~3"
if "%~4" neq "" SET "DART_SDK_OS_NAME=%~4"
if "%~5" neq "" SET "DART_SDK_OS_ARCH=%~5"
if "%~6" neq "" SET "FLUTTER_DEPRESOLVER_OUTPUT_DIR=%~6"

REM Validate required arguments
if "%FLUTTER_ARCHIVE_RELEASE_REF%"=="" goto :missing_args
if "%DART_SDK_LINKED_VER%"=="" goto :missing_args

REM Host OS name retrieve and mapping
if "%~4"=="" (
    set "DART_SDK_OS_NAME=windows"
) else (
    set "BUFF_STR=%~4"
    for %%L in (a b c d e f g h i j k l m n o p q r s t u v w x y z) do set "BUFF_STR=!BUFF_STR:%%L=%%L!"
    if "!BUFF_STR!"=="linux" (
        set "DART_SDK_OS_NAME=linux"
    ) else if "!BUFF_STR!"=="macos" (
        set "DART_SDK_OS_NAME=macos"
    ) else if "!BUFF_STR!"=="windows" (
        set "DART_SDK_OS_NAME=windows"
    ) else (
        echo [ERROR] Detected unsupported target OS override: "%~4". Allowed: linux, macos, windows >&2
        exit /b 1
    )
)

REM Double check active target validation
if "%DART_SDK_OS_NAME%" neq "linux" if "%DART_SDK_OS_NAME%" neq "macos" if "%DART_SDK_OS_NAME%" neq "windows" (
    echo [ERROR] Unsupported target OS: "%DART_SDK_OS_NAME%". Allowed values: linux, macos, windows >&2
    exit /b 1
)

REM Host OS architecture retrieve and mapping
if "%~5"=="" (
    set "BUFF_STR=%PROCESSOR_ARCHITECTURE%"
    for %%L in (A B C D E F G H I J K L M N O P Q R S T U V W X Y Z) do set "BUFF_STR=!BUFF_STR:%%L=%%L!"

    if "!BUFF_STR!"=="amd64" (
        set "DART_SDK_OS_ARCH=x64"
    ) else if "!BUFF_STR!"=="ia64" (
        set "DART_SDK_OS_ARCH=x64"
    ) else if "!BUFF_STR!"=="arm64" (
        set "DART_SDK_OS_ARCH=arm64"
    ) else if "!BUFF_STR!"=="x86" (
        echo [INFO] Detected 32-bit host system. Enforcing x64 architecture mapping
        set "DART_SDK_OS_ARCH=x64"
    ) else (
        set "DART_SDK_OS_ARCH=x64"
    )
) else (
    set "DART_SDK_OS_ARCH=%~5"
)

REM OS name and arch matrix validation for Dart SDK
if "%DART_SDK_OS_NAME%"=="macos" goto :validate_matrix
if "%DART_SDK_OS_NAME%"=="windows" goto :validate_matrix
goto :skip_matrix

:validate_matrix
if "%DART_SDK_OS_ARCH%" neq "x64" if "%DART_SDK_OS_ARCH%" neq "arm64" (
    echo [ERROR] Matrix violation: OS "%DART_SDK_OS_NAME%" only supports x64 and arm64 architectures >&2
    exit /b 1
)
:skip_matrix

CALL :download_7zip
SET "OP_STATUS=%ERRORLEVEL%"
if "%OP_STATUS%" NEQ "0" (
    echo [ERROR] Step 0 failed: Could not provision 7-Zip standalone utility. Aborting >&2
    goto :cleanup_and_exit
)

REM Query info lookup logic
if "%FLUTTER_ARCHIVE_RELEASE_REF%" neq "" (
    call :get_flutter_release_info "%DART_SDK_OS_NAME%" "%FLUTTER_ARCHIVE_RELEASE_REF%"
) else if "%FLUTTER_ARCHIVE_RELEASE_VER%" neq "" (
    call :get_flutter_release_info "%DART_SDK_OS_NAME%" "%FLUTTER_ARCHIVE_RELEASE_VER%"
)
SET "OP_STATUS=%ERRORLEVEL%"
if %OP_STATUS% NEQ 0 (
    echo [WARNING] Flutter release meta info lookup failed
    echo [INFO] Checking fallback variables...

    if "%FLUTTER_ARCHIVE_RELEASE_VER%"=="" goto :fallback_err
    if "%FLUTTER_ARCHIVE_RELEASE_REF%"=="" goto :fallback_err
    if "%DART_SDK_LINKED_VER%"=="" goto :fallback_err
    goto :fallback_ok

    :fallback_err
    echo [ERROR] Required variables [flutter release version, flutter ref-commit, dart sdk version] are missing >&2
    goto :cleanup_and_exit

    :fallback_ok
    echo [INFO] Proceeding with user-defined local variables
    echo [INFO] Flutter version - "%FLUTTER_ARCHIVE_RELEASE_VER%"
    echo [INFO] Flutter release commit hash - "%FLUTTER_ARCHIVE_RELEASE_REF%"
    echo [INFO] Dart SDK version - "%DART_SDK_LINKED_VER%"
)

REM Step 1: Download Flutter Source
CALL :download_flutter_source "%FLUTTER_ARCHIVE_RELEASE_REF%" "%FLUTTER_DOWNLOADED_SNAPHSOT_ZIP%"
SET "OP_STATUS=%ERRORLEVEL%"
if %OP_STATUS% NEQ 0 (
    echo [ERROR] Step 1 failed: Download encountered an error. Code: "%OP_STATUS%". Aborting workflow >&2
    goto :cleanup_and_exit
)

REM Step 2: Extract Flutter DepResolver
CALL :extract_flutter_depresolver "%FLUTTER_DOWNLOADED_SNAPHSOT_ZIP%" "%FLUTTER_DEPRESOLVER_OUTPUT_DIR%"
SET "OP_STATUS=%ERRORLEVEL%"
if %OP_STATUS% NEQ 0 (
    echo [ERROR] Step 2 failed: Extraction encountered an error. Code: "%OP_STATUS%". Aborting workflow >&2
    if exist "%FLUTTER_DEPRESOLVER_OUTPUT_DIR%" rmdir /s /q "%FLUTTER_DEPRESOLVER_OUTPUT_DIR%"
    goto :cleanup_and_exit
)

REM Post-Execution Cleanup: Remove the source archive
echo [INFO] Cleaning up temporary download archive...
if exist "%FLUTTER_DOWNLOADED_SNAPHSOT_ZIP%" (
    del /f /q "%FLUTTER_DOWNLOADED_SNAPHSOT_ZIP%"
    echo [INFO] Temporary archive "%FLUTTER_DOWNLOADED_SNAPHSOT_ZIP%" removed successfully
)

REM Flutter ref fallback retrieve from engine.version
echo [INFO] Verifying release reference and engine metadata...
set "dart_sdk_linked_ref=%FLUTTER_ARCHIVE_RELEASE_REF%"
set "local_engine_version_file=%FLUTTER_DEPRESOLVER_OUTPUT_DIR%\bin\internal\engine.version"

if exist "%local_engine_version_file%" (
    set "extracted_engine_hash="
    for /f "usebackq delims=" %%I in ("%local_engine_version_file%") do (
        set "line=%%I"
        set "line=!line: =!"
        set "extracted_engine_hash=!extracted_engine_hash!!line!"
    )
    
    if "!extracted_engine_hash!" neq "" (
        echo [INFO] Found valid local engine.version file. Extracted Hash: !extracted_engine_hash!
        set "dart_sdk_linked_ref=!extracted_engine_hash!"
        echo [INFO] Dart sdk ref has been synchronized with the local engine hash
    )
)

REM Step 3: Patch Flutter Internals
CALL :patch_flutter_internals "%FLUTTER_DEPRESOLVER_OUTPUT_DIR%" "%FLUTTER_ARCHIVE_RELEASE_VER%" "%FLUTTER_ARCHIVE_RELEASE_REF%" "%DART_SDK_LINKED_VER%" "%dart_sdk_linked_ref%"
SET "OP_STATUS=%ERRORLEVEL%"
if %OP_STATUS% NEQ 0 (
    echo [ERROR] Step 3 failed: Patching encountered an error. Code: "%OP_STATUS%" >&2
    if exist "%FLUTTER_DEPRESOLVER_OUTPUT_DIR%" rmdir /s /q "%FLUTTER_DEPRESOLVER_OUTPUT_DIR%"
    goto :cleanup_and_exit
)

REM Step 4: Download Dart SDK
CALL :download_dart_sdk "%DART_SDK_LINKED_VER%" "%DART_SDK_OS_NAME%" "%DART_SDK_OS_ARCH%" "%DART_SDK_DOWNLOADED_ZIP%"
SET "OP_STATUS=%ERRORLEVEL%"
if %OP_STATUS% NEQ 0 (
    echo [ERROR] Step 4 failed: Downloading Dart SDK encountered an error. Code: "%OP_STATUS%" >&2
    if exist "%FLUTTER_DEPRESOLVER_OUTPUT_DIR%" rmdir /s /q "%FLUTTER_DEPRESOLVER_OUTPUT_DIR%"
    goto :cleanup_and_exit
)

REM Step 5: Extract Minimal Dart VM
CALL :extract_minimal_dart "%DART_SDK_DOWNLOADED_ZIP%" "%FLUTTER_DEPRESOLVER_OUTPUT_DIR%\bin\cache"
SET "OP_STATUS=%ERRORLEVEL%"
if %OP_STATUS% NEQ 0 (
    echo [ERROR] Step 5 failed: Dart VM extraction encountered an error. Code: "%OP_STATUS%" >&2
    if exist "%FLUTTER_DEPRESOLVER_OUTPUT_DIR%" rmdir /s /q "%FLUTTER_DEPRESOLVER_OUTPUT_DIR%"
    goto :cleanup_and_exit
)

echo [INFO] Flutter DepResolver Repack completed successfully
echo [INFO] Use dart pub get for resolving
goto :cleanup_and_exit


:missing_args
echo [ERROR] Missing required arguments >&2
echo Usage: %~nx0 ^<flutter_archive_ref^> ^<flutter_archive_ver^> ^<dart_version^> [target_os] [target_arch] [output_dir] >&2
echo Example: %~nx0 c6f67de 3.38.10 3.10.9 windows x64 "%~dp0my-repack" >&2
exit /b 1

:cleanup_and_exit
echo [INFO] Cleaning up temporary tools and archives...
if exist "%SEVEN_ZIP_DOWNLOAD_ZIP%" del /f /q "%SEVEN_ZIP_DOWNLOAD_ZIP%"
if exist "%FLUTTER_DOWNLOADED_SNAPHSOT_ZIP%" del /f /q "%FLUTTER_DOWNLOADED_SNAPHSOT_ZIP%"
if exist "%DART_SDK_DOWNLOADED_ZIP%" del /f /q "%DART_SDK_DOWNLOADED_ZIP%"
exit /b %OP_STATUS%

REM ------------------------------------------------------------------
REM FUNCTIONS
REM ------------------------------------------------------------------

:download_7zip
if exist "%SEVEN_ZIP_EXE%" exit /b 0
echo [INFO] Downloading 7-Zip standalone binary...

powershell -NoProfile -ExecutionPolicy Bypass -Command ^
    "[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12;" ^
    "(New-Object System.Net.WebClient).DownloadFile('%SEVEN_ZIP_URL%', '%SEVEN_ZIP_DOWNLOAD_ZIP%')"

if %ERRORLEVEL% NEQ 0 (
    echo [ERROR] 7z920.zip download failed >&2
    if exist "%SEVEN_ZIP_DOWNLOAD_ZIP%" del /f /q "%SEVEN_ZIP_DOWNLOAD_ZIP%"
    exit /b 1
)

if NOT exist "%SEVEN_ZIP_DOWNLOAD_ZIP%" (
    echo [ERROR] 7z920.zip download failed. File not found >&2
    exit /b 2
)

powershell -NoProfile -ExecutionPolicy Bypass -Command ^
    "Add-Type -A 'System.IO.Compression.FileSystem';" ^
    "[IO.Compression.ZipFile]::ExtractToDirectory('%SEVEN_ZIP_DOWNLOAD_ZIP%', '%~dp0')"

if NOT exist "%SEVEN_ZIP_EXE%" (
    echo [ERROR] 7za.exe extraction failed. File not found >&2
    exit /b 2
)
exit /b 0

REM ==============================================================================
REM Function: get_flutter_release_info
REM Arguments: %1 - OS type, %2 - version or short commit
REM ==============================================================================
:get_flutter_release_info
set "os_type=%~1"
set "query=%~2"

REM 1. Validate arguments
if "%os_type%"=="" goto :arg_error
if "%query%"=="" goto :arg_error
goto :check_downloader

:arg_error
echo [ERROR] Invalid number of arguments >&2
echo Usage: call :get_flutter_release_info ^<os^> ^<version_or_short_commit^> >&2
echo Example: call :get_flutter_release_info windows 3.38.10 >&2
exit /b 1

:check_downloader
REM 2. Check for downloader (PowerShell)
where powershell >nul 2>nul
if %errorlevel% neq 0 (
    echo [ERROR] PowerShell was not found in the system >&2
    exit /b 1
)
set "url=https://storage.googleapis.com/flutter_infra_release/releases/releases_%os_type%.json"
SET "JSON_FILE=%TEMP%\flutter_releases.json"
SET "JS_PARSER=%TEMP%\parse_flutter.js"

REM 3. Download file via PowerShell enforcing TLS 1.2
echo [INFO] Downloading release info...
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
    "[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12;" ^
    "(New-Object System.Net.WebClient).DownloadFile('%url%', '%JSON_FILE%')"

if %errorlevel% neq 0 (
    echo [ERROR] Failed to fetch flutter meta info >&2
    if exist "%JSON_FILE%" del /f /q "%JSON_FILE%"
    exit /b 1
)

REM 4. Create dynamic JScript file to parse JSON (Safe fallback for jq)
(
echo var fs = new ActiveXObject^("Scripting.FileSystemObject"^);
echo var jsonText = fs.OpenTextFile^("%JSON_FILE:\=\\%", 1^).ReadAll^(^);
echo var data = tragicParse^(jsonText^); 
echo var query = "%query%";
echo var found = null;
echo for ^(var i = 0; i ^< data.releases.length; i++^) {
echo     var r = data.releases[i];
echo     if ^(r.channel === "stable" ^&^& ^(r.version === query ^|^| r.hash.indexOf^(query^) === 0^)^) {
echo         found = r; break;
echo     }
echo }
echo if ^(found^) {
echo     WScript.Echo^(found.hash + " " + found.version + " " + found.dart_sdk_version^);
echo } else {
echo     WScript.Quit^(1^);
echo }
echo function tragicParse^(str^) { return eval^(^('^(' + str + '^)'^)^); }
) > "%JS_PARSER%"

REM 5. Run parser and map results to global variables
set "PARSED_OK="
for /f "tokens=1,2,3" %%A in ('cscript //nologo "%JS_PARSER%"') do (
    set "FLUTTER_ARCHIVE_RELEASE_REF=%%A"
    set "FLUTTER_ARCHIVE_RELEASE_VER=%%B"
    set "DART_SDK_LINKED_VER=%%C"
    set "PARSED_OK=1"
)

REM Clean up temporary files immediately from the script directory
if exist "%JS_PARSER%" del /f /q "%JS_PARSER%"
if exist "%JSON_FILE%" del /f /q "%JSON_FILE%"

if not defined PARSED_OK (
    echo [ERROR] Release matching "%query%" for OS "%os_type%" not found >&2
    exit /b 1
)

echo [INFO] Data successfully retrieved and saved to variables
echo [INFO] Flutter version - "%FLUTTER_ARCHIVE_RELEASE_VER%"
echo [INFO] Flutter release commit hash - "%FLUTTER_ARCHIVE_RELEASE_REF%"
echo [INFO] Dart SDK version - "%DART_SDK_LINKED_VER%"
echo [INFO] Target OS version for Dart SDK - "%os_type%"
exit /b 0

REM ==============================================================================
REM Function: download_flutter_source
REM Arguments: %1 - commit_id, %2 - output_path (optional)
REM ==============================================================================
:download_flutter_source
set "commit_id=%~1"
set "output_path=%~2"

REM 1. Validate arguments
if "%commit_id%"=="" (
    echo [ERROR] Commit ID is required. Usage: call :download_flutter_source ^<commit_id^> [output_path] >&2
    exit /b 1
)

REM Fallback if output path is not defined
if "%output_path%"=="" (
    set "output_path=%~dp0flutter-snapshot.zip"
)

echo [INFO] Starting download for commit: "%commit_id%"
echo [INFO] Save file path: "%output_path%"

set "url=https://github.com/flutter/flutter/archive/%commit_id%.zip"
echo [INFO] Flutter snapshot download URL - "%url%"

REM 2. Check for downloader (PowerShell)
where powershell >nul 2>nul
if %ERRORLEVEL% NEQ 0 (
    echo [ERROR] PowerShell was not found in the system. Cannot download >&2
    exit /b 3
)

REM 3. Execute download via PowerShell with TLS 1.2 enforcement
echo [INFO] PowerShell found. Downloading Flutter snapshot via WebClient...
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
    "[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12;" ^
    "(New-Object System.Net.WebClient).DownloadFile('%url%', '%output_path%')"

set "download_success=%ERRORLEVEL%"
REM 4. Check download status code
if %download_success% NEQ 0 (
    echo [ERROR] Download failed. Tool exited with code "%download_success%" The Commit ID might be invalid >&2
    if exist "%output_path%" del /f /q "%output_path%"
    exit /b 2
)

REM 5. Verify that the file exists and is not empty (0-byte validation)
if not exist "%output_path%" (
    echo [ERROR] Downloaded file is missing. Invalid Commit ID or network error >&2
    exit /b 4
)

REM Get file size using standard bat size modifier
for %%I in ("%output_path%") do set "file_size=%%~zI"
if "%file_size%"=="0" (
    echo [ERROR] Downloaded file is empty. Invalid Commit ID or network error >&2
    del /f /q "%output_path%"
    exit /b 4
)

echo [INFO] Download successfully completed: "%output_path%"
exit /b 0

REM ==============================================================================
REM Function: extract_flutter_depresolver
REM Arguments: %1 - archive_path, %2 - output_dir (optional)
REM ==============================================================================
:extract_flutter_depresolver
set "archive_path=%~1"
set "output_dir=%~2"

REM Fallback if output directory is not defined
if "%output_dir%"=="" (
    set "output_dir=%~dp0flutter-depresolver"
)

REM 1. Validate arguments
if "%archive_path%"=="" (
    echo [ERROR] Archive path is required. Usage: call :extract_flutter_depresolver ^<archive_path^> [output_dir] >&2
    exit /b 1
)

if not exist "%archive_path%" (
    echo [ERROR] Archive file not found: "%archive_path%" >&2
    exit /b 2
)

REM Check 0-byte file
for %%I in ("%archive_path%") do set "file_size=%%~zI"
if "%file_size%"=="0" (
    echo [ERROR] Archive file is empty: "%archive_path%" >&2
    exit /b 2
)

echo [INFO] Extracting minimal engine components to "%output_dir%"

REM Clean and recreate output directory
if exist "%output_dir%" rmdir /s /q "%output_dir%"
mkdir "%output_dir%"

REM Step 1: Extract the entire 'bin' directory using wildcard mask
echo [INFO] Extracting 'bin' directory via wildcard mask...
"%SEVEN_ZIP_EXE%" x "%archive_path%" -i^^^!"flutter*/bin/*" -o"%output_dir%" -y
if %ERRORLEVEL% NEQ 0 (
    echo [ERROR] Failed to extract 'bin' directory >&2
    exit /b 4
)

REM Step 2: Extract only 'pubspec.yaml' files from the 'packages' directory using wildcard mask
echo [INFO] Scanning and extracting pubspec.yaml files from 'packages'...
"%SEVEN_ZIP_EXE%" x "%archive_path%" -i^^^!"flutter*/packages/*/pubspec.yaml" -o"%output_dir%" -y
if %ERRORLEVEL% neq 0 (
    echo [ERROR] Failed to extract pubspec.yaml files >&2
    exit /b 5
)

REM Step 3: Extract metadata files from repository root
echo [INFO] Extracting metadata files from the repository root...
"%SEVEN_ZIP_EXE%" x "%archive_path%" -i^^^!"flutter*/*" -x^^^!"flutter*/*/" -x^^^!"flutter*/*/*" -o"%output_dir%" -y

REM Step 4: Detect the extracted directory name inside the filesystem and rename to 'flutter'
echo [INFO] Normalizing directory structure...
set "detected_dir="

REM Case 1: Look for GitHub style directory (e.g., 'flutter-c6f67de')
for /d %%D in ("%output_dir%\flutter-*") do (
    set "detected_dir=%%D"
    goto :found_github_dir
)

:found_github_dir
if "%detected_dir%" neq "" (
    REM Rename detected folder (e.g., 'flutter-c6f67de') strictly to 'flutter'
    ren "%detected_dir%" "flutter"
    if %ERRORLEVEL% neq 0 (
        echo [ERROR] Failed to rename extracted directory to 'flutter' >&2
        exit /b 6
    )
    goto :normalization_ready
)

REM Case 2: Check if directory already named 'flutter' (e.g., official SDK bundle)
if exist "%output_dir%\flutter\" (
    echo [INFO] Detected directory already named 'flutter'. Skipping rename step
    goto :normalization_ready
)

REM If neither case matched, it means something went wrong during extraction
echo [ERROR] Could not find any extracted 'flutter' or 'flutter-*' directory on disk >&2
exit /b 6

:normalization_ready

REM Step 5: Attempt to extract original sky_engine pubspec.yaml into normalized flutter dir
echo [INFO] Extracting original sky_engine/pubspec.yaml if present...
set "sky_eng_dir=%output_dir%/flutter/bin/cache/pkg/sky_engine"
mkdir "%output_dir%\flutter\bin\cache\pkg\sky_engine"
"%SEVEN_ZIP_EXE%" e "%archive_path%" "flutter*/engine/src/flutter/sky/packages/sky_engine/pubspec.yaml" -o"%sky_eng_dir%" -y

REM Step 6: Move everything from 'flutter' subfolder one level up to the root of %output_dir%
set "target_flutter_path=%output_dir%\flutter"
if exist "%target_flutter_path%" (
    xcopy "%target_flutter_path%\*" "%output_dir%\" /e /i /y >nul
    rmdir /s /q "%target_flutter_path%"
) else (
    echo [ERROR] Structure normalization failed. Target 'flutter' folder not found >&2
    exit /b 6
)

echo [INFO] Extraction and filtering completed successfully
exit /b 0


REM ==============================================================================
REM Function: patch_flutter_internals
REM Arguments: %1 - flutter_sdk_dir, %2 - flutter_sdk_ver, %3 - flutter_sdk_ref,
REM            %4 - dart_sdk_ver,    %5 - dart_sdk_ref (optional)
REM ==============================================================================
:patch_flutter_internals
set "flutter_sdk_dir=%~1"
set "flutter_sdk_ver=%~2"
set "flutter_sdk_ref=%~3"
set "dart_sdk_ver=%~4"
set "dart_sdk_ref=%~5"

REM 1. Validate arguments
if "%flutter_sdk_dir%"=="" goto :patch_arg_error
if "%flutter_sdk_ver%"=="" goto :patch_arg_error
if "%flutter_sdk_ref%"=="" goto :patch_arg_error
if "%dart_sdk_ver%"=="" goto :patch_arg_error
goto :patch_args_ok

:patch_arg_error
echo [ERROR] Missing required arguments. Usage: call :patch_flutter_internals ^<flutter_sdk_dir^> ^<flutter_sdk_ver^> ^<flutter_sdk_ref^> ^<dart_sdk_ver^> >&2
exit /b 1

:patch_args_ok
if "%dart_sdk_ref%"=="" (
    REM Hack to trick dart sdk checker
    set "dart_sdk_ref=%flutter_sdk_ref%"
)

set "shared_sh_script=%flutter_sdk_dir%\bin\internal\shared.sh"
set "shared_bat_script=%flutter_sdk_dir%\bin\internal\shared.bat"

echo [INFO] Patching Flutter internals in: "%flutter_sdk_dir%"

REM 2. Create dummy .git directory to bypass git existence check
if not exist "%flutter_sdk_dir%\.git" (
    echo [INFO] Creating dummy .git directory to bypass git existence check...
    mkdir "%flutter_sdk_dir%\.git"
)

REM 3. Create Flutter meta info version JSON
set "version_json_dir=%flutter_sdk_dir%\bin\cache"
if not exist "%version_json_dir%" mkdir "%version_json_dir%"

echo [INFO] Create Flutter meta info at %flutter_sdk_dir%\bin\cache\flutter.version.json
(
echo {
echo   "frameworkVersion": "%flutter_sdk_ver%",
echo   "channel": "stable",
echo   "repositoryUrl": "https://github.com/flutter/flutter.git",
echo   "frameworkRevision": "%flutter_sdk_ref%",
echo   "engineRevision": "%dart_sdk_ref%",
echo   "dartSdkVersion": "%dart_sdk_ver%",
echo   "flutterVersion": "%flutter_sdk_ver%"
echo }
) > "%version_json_dir%\flutter.version.json"

REM 4. Patch shared.sh if exists (Disabling upgrade_flutter execution)
if exist "%shared_sh_script%" (
    echo [INFO] Disabling upgrade_flutter execution in shared.sh...
    set "TEMP_SH=%TEMP%\shared.sh.tmp"
    (
        for /f "usebackq delims=" %%I in ("%shared_sh_script%") do (
            set "line=%%I"
            REM Match lines starting with optional spaces and upgrade_flutter 7<
            set "test_line=!line:upgrade_flutter 7<=!"
            if "!test_line!" neq "!line!" (
                echo # !line!
            ) else (
                echo !line!
            )
        )
    ) > "!TEMP_SH!"
    move /y "!TEMP_SH!" "%shared_sh_script%" >nul
    echo [INFO] Successfully commented out upgrade_flutter call in shared.sh
)

REM 5. Generating stamp files
echo [INFO] Generating metadata stamps
echo %dart_sdk_ref% > "%flutter_sdk_dir%\bin\cache\engine-dart-sdk.stamp"
echo %dart_sdk_ref% > "%flutter_sdk_dir%\bin\cache\engine.stamp"
echo %dart_sdk_ref% > "%flutter_sdk_dir%\bin\cache\flutter_sdk.stamp"
echo ":" > "%flutter_sdk_dir%\bin\cache\flutter_tools.stamp"

REM 6. Patch Windows shared.bat file to force git_exists and bypass integrity checks
if exist "%shared_bat_script%" (
    echo [INFO] Patching Windows shared.bat file
    set "TEMP_BAT=%TEMP%\shared.bat.tmp"
    (
        for /f "usebackq delims=" %%I in ("%shared_bat_script%") do (
            set "line=%%I"
            
            REM Replace git_exists logic
            set "line=!line:SET git_exists=false=SET git_exists=true!"
            
            REM Comment out specific do_snapshot integrity check conditions
            set "line=!line:IF NOT EXIST "%%snapshot_path%%" GOTO do_snapshot=REM IF NOT EXIST "%%snapshot_path%%" GOTO do_snapshot!"
            set "line=!line:IF NOT EXIST "%%stamp_path%%" GOTO do_snapshot=REM IF NOT EXIST "%%stamp_path%%" GOTO do_snapshot!"
            set "line=!line:IF %%stamp_value%% NEQ %%compilekey%% GOTO do_snapshot=REM IF %%stamp_value%% NEQ %%compilekey%% GOTO do_snapshot!"
            set "line=!line:IF "%%newer_file%%" EQU "pubspec.yaml" GOTO do_snapshot=REM IF "%%newer_file%%" EQU "pubspec.yaml" GOTO do_snapshot!"
            set "line=!line:IF %%dart_required_version%% NEQ %%dart_installed_version%% GOTO do_sdk_update_and_snapshot=REM IF %%dart_required_version%% NEQ %%dart_installed_version%% GOTO do_sdk_update_and_snapshot!"

            echo !line!
        )
    ) > "!TEMP_BAT!"
    move /y "!TEMP_BAT!" "%shared_bat_script%" >nul
    echo [INFO] Windows shared.bat successfully patched
) else (
    echo [WARN] shared.bat not found - skipping Windows patching layout
)

REM 7. sky_engine injection or validation logic
set "sky_engine_dir=%flutter_sdk_dir%\bin\cache\pkg\sky_engine"
if exist "%sky_engine_dir%\pubspec.yaml" (
    echo [INFO] Original sky_engine/pubspec.yaml verified on filesystem. No fallback injection needed
    exit /b 0
)

echo [INFO] Original sky_engine/pubspec.yaml missing. Generating fallback...
if not exist "%sky_engine_dir%" mkdir "%sky_engine_dir%"

(
echo name: sky_engine
echo description: Flutter engine Dart libraries stub for DepResolver
echo version: 0.0.1-depresolver
echo environment:
echo   sdk: '^>=3.0.0 ^<4.0.0'
) > "%sky_engine_dir%\pubspec.yaml"

exit /b 0

REM ==============================================================================
REM Function: download_dart_sdk
REM Arguments: %1 - dart_version, %2 - target_os, %3 - target_arch,
REM            %4 - output_path (optional)
REM ==============================================================================
:download_dart_sdk
set "dart_version=%~1"
set "target_os=%~2"
set "target_arch=%~3"
set "output_path=%~4"

REM 1. Validate arguments
if "%dart_version%"=="" goto :dart_arg_error
if "%target_os%"=="" goto :dart_arg_error
if "%target_arch%"=="" goto :dart_arg_error
goto :dart_args_ok

:dart_arg_error
echo [ERROR] Missing required arguments. Usage: call :download_dart_sdk ^<dart_version^> ^<target_os^> ^<target_arch^> [output_path] >&2
echo target_os: linux, windows, macos >&2
echo target_arch: x64, arm64, arm (linux-only), riscv64 (linux-only) >&2
exit /b 1

:dart_args_ok
REM Handle default fallback path using the script running directory
if "%output_path%"=="" (
    set "output_path=%~dp0dart-sdk.zip"
)

echo [INFO] Starting download for Dart SDK version: %dart_version%
echo [INFO] Platform target profile: OS='%target_os%', Arch='%target_arch%'
echo [INFO] Target archive path: "%output_path%"

set "url=https://storage.googleapis.com/dart-archive/channels/stable/release/%dart_version%/sdk/dartsdk-%target_os%-%target_arch%-release.zip"
echo [INFO] Dart SDK download URL - "%url%"

REM 2. Check for downloader (PowerShell)
where powershell >nul 2>nul
if %ERRORLEVEL% neq 0 (
    echo [ERROR] PowerShell was not found in the system. Cannot download Dart SDK >&2
    exit /b 3
)

REM 3. Execute download via PowerShell with TLS 1.2 enforcement
echo [INFO] PowerShell found. Downloading Dart SDK via WebClient...
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
    "[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12;" ^
    "(New-Object System.Net.WebClient).DownloadFile('%url%', '%output_path%')"

REM 4. Check download status code
set "download_success=%ERRORLEVEL%"
if %download_success% NEQ 0 (
    echo [ERROR] Dart SDK download failed. Tool exited with code "%download_success%". Verify version, OS, or architecture >&2
    if exist "%output_path%" del /f /q "%output_path%"
    exit /b 2
)

REM 5. Verify that the file exists and is not empty (0-byte validation)
if not exist "%output_path%" (
    echo [ERROR] Downloaded Dart SDK file is missing >&2
    exit /b 4
)

for %%I in ("%output_path%") do set "file_size=%%~zI"
if "%file_size%"=="0" (
    echo [ERROR] Downloaded Dart SDK file is empty >&2
    del /f /q "%output_path%"
    exit /b 4
)

exit /b 0

REM ==============================================================================
REM Function: extract_minimal_dart
REM Arguments: %1 - dart_zip_path, %2 - output_dir
REM ==============================================================================
:extract_minimal_dart
set "dart_zip_path=%~1"
set "output_dir=%~2"

REM 1. Validate arguments
if "%dart_zip_path%"=="" goto :minimal_arg_error
if "%output_dir%"=="" goto :minimal_arg_error
goto :minimal_args_ok

:minimal_arg_error
echo [ERROR] Missing arguments. Usage: call :extract_minimal_dart ^<dart_zip_path^> ^<output_dir^> >&2
exit /b 1

:minimal_args_ok
if not exist "%dart_zip_path%" (
    echo [ERROR] Source Dart SDK archive missing: "%dart_zip_path%" >&2
    exit /b 2
)

REM Verify that the source archive is not empty
for %%I in ("%dart_zip_path%") do set "file_size=%%~zI"
if "%file_size%"=="0" (
    echo [ERROR] Source Dart SDK archive is empty: "%dart_zip_path%" >&2
    exit /b 2
)

echo [INFO] Extracting minimized Dart VM components to: "%output_dir%"
if not exist "%output_dir%" mkdir "%output_dir%"

REM 2. Inspect the zip archive contents to dynamically detect the executable name
set "LIST_TXT=%TEMP%\dart_list.txt"
"%SEVEN_ZIP_EXE%" l "%dart_zip_path%" > "%LIST_TXT%"

set "dart_binary=dart"
findstr /r "dart-sdk.bin.dart\.exe$" "%LIST_TXT%" >nul 2>&1
if %ERRORLEVEL%==0 (
    echo [INFO] Windows binary profile identified. Selecting dart.exe
    set "dart_binary=dart.exe"
) else (
    set "dart_binary=dart"
)

REM 3. Extract root metadata files and 'include' directory, excluding bin/ and lib/
echo [INFO] Extracting root metadata files directory...
"%SEVEN_ZIP_EXE%" x "%dart_zip_path%" -i^^^!"dart-sdk/*" -x^^^!"dart-sdk/*/" -x^^^!"dart-sdk/*/*" -o"%output_dir%" -y
if %ERRORLEVEL% neq 0 (
    echo [ERROR] Failed to extract base Dart SDK root files directory >&2
    del "%LIST_TXT%" 2>nul
    exit /b 3
)
echo [INFO] Extracting include directory...
"%SEVEN_ZIP_EXE%" x "%dart_zip_path%" -i^^^!"dart-sdk/include/*" -o"%output_dir%" -y
if %ERRORLEVEL% neq 0 (
    echo [ERROR] Failed to extract base Dart SDK include directory >&2
    del "%LIST_TXT%" 2>nul
    exit /b 3
)

REM 4. Extract Dart executable (dart/dart.exe)
echo [INFO] Extracting Dart executable "%dart_binary%"...
"%SEVEN_ZIP_EXE%" x "%dart_zip_path%" "dart-sdk/bin/%dart_binary%" -o"%output_dir%" -y
if %ERRORLEVEL% neq 0 (
    echo [ERROR] Failed to extract the main Dart binary >&2
    del "%LIST_TXT%" 2>nul
    exit /b 4
)

REM 5. Detect priority tool snapshot
set "dartdev_snapshot=dartdev_aot.dart.snapshot"
findstr /r "dart-sdk.bin.snapshots.dartdev_aot\.dart\.snapshot$" "%LIST_TXT%" >nul 2>&1
if %errorlevel%==0 (
    echo [INFO] Priority snapshot found: dartdev_aot.dart.snapshot
    set "dartdev_snapshot=dartdev_aot.dart.snapshot"
) else (
    findstr /r "dart-sdk.bin.snapshots.dartdev\.dart\.snapshot$" "%LIST_TXT%" >nul 2>&1
    if %errorlevel%==0 (
        echo [INFO] Fallback snapshot found: dartdev.dart.snapshot
        set "dartdev_snapshot=dartdev.dart.snapshot"
    ) else (
        echo [ERROR] Could not find any valid dartdev snapshot - neither AOT nor JIT layout inside the archive >&2
        del "%LIST_TXT%" 2>nul
        exit /b 5
    )
)
del "%LIST_TXT%" 2>nul

REM 6. Extract the selected snapshot
echo [INFO] Extracting critical tool snapshots...
"%SEVEN_ZIP_EXE%" x "%dart_zip_path%" "dart-sdk/bin/snapshots/%dartdev_snapshot%" -o"%output_dir%" -y
if %errorlevel% neq 0 (
    echo [ERROR] Failed to extract "%dartdev_snapshot%" >&2
    exit /b 6
)

exit /b 0