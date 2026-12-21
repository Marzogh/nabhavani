import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

import 'discover/discover_catalogue.dart';
import 'discover/nabhakosha_catalogue.dart';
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
    var catalogue = DiscoverCatalogue.decodeCache(catalogueSource);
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
          catalogue = DiscoverCatalogue.decodeCache(cached);
          if (catalogue.version == null) {
            // Only migrate older local entries. Published records belong to
            // Nabhakosha and must retain their published fields.
            final previous = catalogue.stations;
            final migrated = previous
                .map(StationLibrary.updateRadioNationalLabel)
                .map(StationLibrary.updateVividhFrequency)
                .map(StationLibrary.updateBroadcastFrequencies)
                .toList();
            if (StationLibrary.encode(previous) !=
                StationLibrary.encode(migrated)) {
              catalogue = DiscoverCatalogue(stations: migrated);
              await store.writeCatalogue(catalogue.encodeCache());
            }
          }
        }
      } catch (_) {
        storageWarning =
            'Discover cache could not be loaded. The bundled catalogue is available; the existing cache has been preserved.';
      }
    }
    final catalogueStore = store;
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
        refreshCatalogue: catalogueStore == null
            ? null
            : (current) => refreshNabhakoshaCatalogue(current, catalogueStore),
        store: store,
        storageWarning: storageWarning,
      ),
    );
  }
}
