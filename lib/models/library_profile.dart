import 'dart:convert';

import 'radio_station.dart';
import 'receiver_skin.dart';
import 'station_library.dart';

/// Personal preferences and station definitions, separate from Discover.
/// A profile belongs to the user; a catalogue update must never replace it.
class LibraryProfile {
  /// Creates a new profile with the supplied initial station collection.
  LibraryProfile({required List<RadioStation> stations})
    : stations = List.of(stations);

  /// Personal stations in user-defined order.
  List<RadioStation> stations;

  /// Stable station identifiers marked as favourites.
  final Set<String> favourites = {};

  /// Saved theme preference, independent of platform brightness.
  String theme = 'system';

  /// Saved library sorting mode.
  String sort = 'nameAscending';

  /// Whether raw stream and engine details are shown.
  bool diagnostics = false;

  /// Chosen receiver composition, independent of the light/dark theme.
  ReceiverSkin receiverSkin = ReceiverSkin.controlHead;

  /// Whether the compact native window should stay above other windows.
  bool compactAlwaysOnTop = false;

  /// Play a short local tuning sound between stations when turning a dial.
  bool tuningSounds = true;

  /// Play a mechanical tick as the tuning wheel passes a station.
  bool mechanicalSounds = true;

  /// Whether the Mumbai frequency update has already been applied.
  bool vividhFrequencyUpdated = false;

  /// Fill the missing bundled frequency once, preserving user edits afterwards.
  void updateVividhFrequency() {
    if (vividhFrequencyUpdated) {
      return;
    }
    stations = stations.map(StationLibrary.updateVividhFrequency).toList();
    vividhFrequencyUpdated = true;
  }

  /// Whether the bundled broadcast-frequency correction has run.
  bool broadcastFrequenciesUpdated = false;

  /// Apply the frequency correction once, preserving subsequent user edits.
  void updateBroadcastFrequencies() {
    if (broadcastFrequenciesUpdated) {
      return;
    }
    stations = stations.map(StationLibrary.updateBroadcastFrequencies).toList();
    broadcastFrequenciesUpdated = true;
  }

  /// Current gain, including zero when muted.
  double volume = 100;

  /// Previous nonzero gain used when unmuting.
  double volumeBeforeMute = 100;

  /// Whether the Stage 3b regional label migration has already run.
  /// Prevents future startup from undoing an intentional personal rename.
  bool regionalLabelsUpdated = false;

  /// Apply the one-time label update without changing order or favourites.
  void updateRegionalLabels() {
    if (regionalLabelsUpdated) {
      return;
    }
    stations = stations.map(StationLibrary.updateRadioNationalLabel).toList();
    regionalLabelsUpdated = true;
  }

  /// Encode a snapshot for storage before queuing a disk write.
  String encode() => const JsonEncoder.withIndent('  ').convert({
    'schemaVersion': 1,
    'stations': stations.map((station) => station.toJson()).toList(),
    'favourites': favourites.toList(),
    'theme': theme,
    'sort': sort,
    'diagnostics': diagnostics,
    'volume': volume,
    'volumeBeforeMute': volumeBeforeMute,
    'regionalLabelsUpdated': regionalLabelsUpdated,
    'receiverSkin': receiverSkin.name,
    'compactAlwaysOnTop': compactAlwaysOnTop,
    'tuningSounds': tuningSounds,
    'mechanicalSounds': mechanicalSounds,
    'vividhFrequencyUpdated': vividhFrequencyUpdated,
    'broadcastFrequenciesUpdated': broadcastFrequenciesUpdated,
  });

  /// Restore a validated profile. Invalid files are reported by the caller.
  factory LibraryProfile.decode(String source) {
    final json = jsonDecode(source) as Map<String, dynamic>;
    final profile = LibraryProfile(
      stations: StationLibrary.decode(source, allowEmpty: true),
    );
    final ids = profile.stations.map((station) => station.id).toSet();
    profile.favourites.addAll(
      (json['favourites'] as List<dynamic>).cast<String>().where(ids.contains),
    );
    profile.regionalLabelsUpdated =
        json['regionalLabelsUpdated'] as bool? ?? false;
    // Profiles saved before Stage 3c have neither of these preferences.
    final savedSkin = json['receiverSkin'];
    for (final skin in ReceiverSkin.values) {
      if (skin.name == savedSkin) {
        profile.receiverSkin = skin;
      }
    }
    profile.compactAlwaysOnTop = json['compactAlwaysOnTop'] == true;
    profile.tuningSounds = json['tuningSounds'] as bool? ?? true;
    profile.mechanicalSounds = json['mechanicalSounds'] as bool? ?? true;
    profile.vividhFrequencyUpdated =
        json['vividhFrequencyUpdated'] as bool? ?? false;
    profile.broadcastFrequenciesUpdated =
        json['broadcastFrequenciesUpdated'] as bool? ?? false;
    profile.theme = json['theme'] as String;
    profile.sort = json['sort'] as String;
    profile.diagnostics = json['diagnostics'] as bool;
    profile.volume = (json['volume'] as num).toDouble();
    profile.volumeBeforeMute = (json['volumeBeforeMute'] as num).toDouble();
    if (!['system', 'light', 'dark'].contains(profile.theme) ||
        ![
          'nameAscending',
          'nameDescending',
          'country',
          'language',
          'original',
        ].contains(profile.sort) ||
        !profile.volume.isFinite ||
        profile.volume < 0 ||
        profile.volume > 100 ||
        !profile.volumeBeforeMute.isFinite ||
        profile.volumeBeforeMute <= 0 ||
        profile.volumeBeforeMute > 100) {
      throw const FormatException('Invalid saved preferences.');
    }
    return profile;
  }

  /// Add only new identifiers, preserving every existing personal definition.
  int addNew(Iterable<RadioStation> incoming) {
    final ids = stations.map((station) => station.id).toSet();
    final additions = incoming.where((station) => ids.add(station.id)).toList();
    stations = [...stations, ...additions];
    return additions.length;
  }
}
