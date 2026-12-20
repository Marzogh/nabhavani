import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

import 'models/station_library.dart';
import 'windowing/compact_window.dart';
import 'models/library_profile.dart';
import 'storage/profile_store.dart';
import 'storage/platform_profile_store.dart';
import 'playback/media_kit_engine.dart';
import 'playback/tuning_sound.dart';
import 'screens/playback_probe_screen.dart';
import 'screens/radio_app.dart';

/// Starts the live receiver using the local catalogue and selected native DLL.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Preserve the Stage 2d library selection and buffering experiment.
  const alternateLibrary = String.fromEnvironment('NABHAVANI_LIBMPV');
  MediaKit.ensureInitialized(
    libmpv: alternateLibrary.isEmpty ? null : alternateLibrary,
  );
  final source = await rootBundle.loadString(
    'assets/stations/default_stations.json',
  );
  final stations = StationLibrary.decode(source);
  final engine = MediaKitEngine();
  // The original diagnostic interface remains available for troubleshooting.
  const showProbe = bool.fromEnvironment('NABHAVANI_PROBE');
  if (showProbe) {
    runApp(
      MaterialApp(
        title: 'Nabhavani - Playback Test',
        home: PlaybackProbeScreen(stations: stations, engine: engine),
      ),
    );
  } else {
    // The bundled stations seed a new personal library only once. Discover
    // remains independent, so updates cannot overwrite personal edits.
    final catalogueSource = await rootBundle.loadString(
      'assets/stations/discover_catalogue.json',
    );
    var catalogue = StationLibrary.decode(catalogueSource);
    var profile = LibraryProfile(stations: stations);
    ProfileStore? store;
    String? storageWarning;
    try {
      store = await openProfileStore();
      final saved = await store?.readProfile();
      if (saved != null) {
        profile = LibraryProfile.decode(saved);
      }
      if (!profile.regionalLabelsUpdated ||
          !profile.vividhFrequencyUpdated ||
          !profile.broadcastFrequenciesUpdated) {
        profile.updateRegionalLabels();
        profile.updateVividhFrequency();
        profile.updateBroadcastFrequencies();
        await store?.writeProfile(profile.encode());
      }
    } catch (_) {
      // Do not overwrite an unreadable or newer profile with defaults.
      storageWarning =
          'Saved library could not be loaded. Changes will not be saved in this session. Existing files have been preserved.';
      store = null;
    }
    if (store != null) {
      try {
        final cached = await store.readCatalogue();
        if (cached == null) {
          await store.writeCatalogue(catalogueSource);
        } else {
          final previous = StationLibrary.decode(cached);
          catalogue = previous
              .map(StationLibrary.updateRadioNationalLabel)
              .map(StationLibrary.updateVividhFrequency)
              .map(StationLibrary.updateBroadcastFrequencies)
              .toList();
          // The existing cache may contain the old labels. Preserve any other
          // entries rather than replacing the whole catalogue with the seed.
          if (StationLibrary.encode(previous) !=
              StationLibrary.encode(catalogue)) {
            await store.writeCatalogue(StationLibrary.encode(catalogue));
          }
        }
      } catch (_) {
        storageWarning =
            'Discover cache could not be loaded. The bundled catalogue is available; the existing cache has been preserved.';
      }
    }
    final compactWindow = await openCompactWindow();
    final tuningSound = TuningSound();
    unawaited(tuningSound.prepare());
    runApp(
      RadioApp(
        tuningSound: tuningSound.preview,
        setTuningStatic: tuningSound.setStatic,
        mechanicalSound: tuningSound.tick,
        disposeSounds: () => unawaited(tuningSound.dispose()),
        updateTuningSoundVolume: (volume) =>
            unawaited(tuningSound.updateGain(volume)),
        compactWindow: compactWindow,
        stations: stations,
        engine: engine,
        profile: profile,
        catalogue: catalogue,
        store: store,
        storageWarning: storageWarning,
      ),
    );
  }
}
