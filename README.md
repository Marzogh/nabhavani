# Nabhavani

Nabhavani is an internet radio receiver with a personal station library and a separate Discover catalogue. The bundled catalogues are in `assets/stations/`.

## Run on Windows

Use the Flutter and Dart versions specified in `pubspec.yaml`, with Python 3 and the Windows desktop build tools. Run `run-nabhavani.cmd` from this folder to check prerequisites, resolve dependencies, run analysis and tests, build, and launch the player.

To run the source checks with an existing Flutter SDK:

```sh
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
python -m unittest discover -s tools -v
```

See [playback setup](docs/playback.md), [station sources](docs/station-sources.md) and the [manual playback checks](docs/acceptance-test.md).
