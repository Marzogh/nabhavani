# Building Nabhavani

## Windows

Use 64-bit Windows, Flutter 3.50.3, Python 3 and Visual Studio with the **Desktop development with C++** workload. Run `run-nabhavani.cmd` to check prerequisites, test, build and launch the app. To build without launching, run these commands from the project directory.

```powershell
flutter pub get --enforce-lockfile
flutter build windows --release --no-pub
```

CMake downloads and verifies the pinned x64 libmpv archive. The Windows
package includes the native library's build information and licence texts.
The upstream release also supplies the matching source and build recipes.
[Windows libmpv release and source](https://github.com/freeKC/libmpv-builds/releases/tag/20261021-1)

The executable and its supporting files are in `build/windows/x64/runner/Release`. Keep that folder together when you package it.

## Mac

Use Flutter 3.50.3, Xcode and CocoaPods. The first native build downloads and verifies the pinned [macOS audio libraries](../third_party/media_kit_libs_macos_video/README.md).

```sh
flutter pub get --enforce-lockfile
flutter build macos --release --no-pub
```

The app is at `build/macos/Build/Products/Release/nabhavani.app`. Run `flutter run -d macos` for development.

## Check the source

```sh
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-pub
flutter test --no-pub
python -m unittest discover -s tools -v
```

## Build a release candidate on GitHub

Open **Actions → Desktop builds → Run workflow**. The [workflow](../.github/workflows/desktop.yml) runs the checks and builds Windows x64 and a universal macOS app from the same commit. Download the ZIPs from the completed run. No Apple credentials are required.

Try the downloaded builds before uploading them to a GitHub prerelease for the tested commit. Check station playback, the Heritage meter and Discover. See the [manual playback checks](acceptance-test.md) and the [audio library distribution information](../third_party/media_kit_libs_macos_video/README.md) when preparing public downloads.
