# Flutter DepResolve Repacker

Reduced Flutter SDK pack script. Generated Flutter SDK is Lightweight slim repack for dependency resolution in AppSec & SCA pipelines.

Dependency resolution can be achieved only through **dart pub get**

## Problem

Stock SDK takes up too much space, but all features aren't used by SBOM generator - only dependencies resolve.

For example, Flutter SDK 3.38.10 (Linux x64) is needed 2.5 Gb to install SDK. The DepResolver repack for SBOM generator will take up 30 Mb. Such compression gives advantage for faster SDK download and setup. Also it is more effective for docker ops (build, pull, storage)

## Getting started

For faster setup there are some [flutter-depresolver repacks](https://github.com/mIwr/flutter-depresolver/releases)

Download your target (version, platform, arch) and use it as dependency resolver

**Important** For better compression *flutter pub get* isn't available - **use dart pub get**. Resolve result (pubspec.lock) is similar for both (flutter pub get from stock Flutter SDK and dart pub get from flutter-depresolver)

## Manual build

To build another Flutter SDK version you may use [repack script](./make_flutter_depresolver.sh) with your own parameters via terminal args

```
./make_flutter_depresolver.sh <flutter_archive_ref> <flutter_archive_ver> <dart_version> [target_os] [target_arch] [output_dir]
```

Where:

- flutter_archive_ref - Flutter SDK shortened commit from [archive](https://docs.flutter.dev/install/archive). **Required**
- flutter_archive_ver - Flutter SDK version from [archive](https://docs.flutter.dev/install/archive). **Required**
- dart_version - Linked with Flutter Dart SDK version from [archive](https://docs.flutter.dev/install/archive). **Required**
- target_os - Target OS for Flutter repack (linux, macos, windows). Each platform can repack Flutter SDK for others. Optional. Default value - host OS
- target_arch - Target arch for Flutter repack (x64, arm64, arm, riscv64). Optional. Default value - host CPU arch
- output_dir - Flutter repack output directory. Optional. Default value - /tmp/flutter-depresolver

**Notice**: Required parameters can be set through script global variables, so you can launch repack script via terminal without args at all

Script will download Flutter sources snapshot from github and Dart SDK binaries from archive and produce the flutter-depresolver repack

## Repacking details

Repack script has the next steps:

0. Check for dependencies (wget or curl, unzip). These depencies are required for repacker work
1. Retrieve Flutter SDK info by os and query (flutter version or ref-commit from archive. Example - Flutter 3.38.10, ref - c6f67de). Used GET https://storage.googleapis.com/flutter_infra_release/releases/releases_${os_type}.json. The response contains all Flutter releases. Target release will be finded by provided version or ref from archive
2. Download the Flutter SDK source by commit ID from Github - https://github.com/flutter/flutter/archive/<commit_id>.zip. No need to pass full commit ID - Github returns the sources' snapshot also for shortened commit ID (ref from Flutter Archive)
3. Downloaded zip archive partial extraction. For DepResolver we need 2 directories: bin, packages. The "bin" directory we can unpack without limitations. For "packages" there are some tricks: we don't need the whole packages sources - only pubspec.yaml's. So: list directories in zip at /packages, then create them at output path and unpack only yaml files. Also we may extract sky_engine/pubspec.yaml at /engine/src/flutter/sky/packages to bin/cache/pkg, if it exists in zip
4. Flutter bin/internal/shared patching. Comment upgrade_flutter func call to bypass Flutter SDK integrity restore process, create empty .git directory to bypass .git exist check, create Flutter meta info json (bin/cache/flutter.version.json) for dart pub get resolve, create sky_engine dummy pubspec.yaml, if it wasn't extracted from zip at previous step
5. Dart VM from SDK bundle inject, retrieving Dart SDK download link:
- Retrieve Dart version from Flutter SDK
- Make link with Dart version and OS name/arch
Download bundle from storage.googleapis.com (Example - https://storage.googleapis.com/dart-archive/channels/stable/release/3.10.9/sdk/dartsdk-windows-x64-release.zip)
