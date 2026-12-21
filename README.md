# Nabhavani

Nabhavani is an internet radio receiver with a personal station library and a separate Discover catalogue. The bundled catalogues are in `assets/stations/`.

## Run on Windows

Use the Flutter and Dart versions specified in `pubspec.yaml`, with Python 3 and the Windows desktop build tools. Run `run-nabhavani.cmd` from this folder to check prerequisites, resolve dependencies, run analysis and tests, build, and launch the player.

## Run on macOS

Set up Flutter, Xcode and CocoaPods. From this folder, run `flutter run -d macos`. To create an app bundle, run `flutter build macos` and open `build/macos/Build/Products/Release/nabhavani.app`.

The first native build downloads and verifies the pinned [macOS audio libraries](third_party/media_kit_libs_macos_video/README.md). HLS playback, stream recovery and the Heritage audio meter are enabled in the normal build.

## Discover stations

Discover checks the published Nabhakosha catalogue in the background at startup when a check is due. Use **Check for updates** in Discover to check immediately. The last verified catalogue is available offline, and adding a station to your personal library is a separate action.

## Source checks

To run the source checks with an existing Flutter SDK:

```sh
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
python -m unittest discover -s tools -v
```

See [playback setup](docs/playback.md), [station sources](docs/station-sources.md), the [manual playback checks](docs/acceptance-test.md) and [desktop builds and notarization](docs/desktop-builds.md).
