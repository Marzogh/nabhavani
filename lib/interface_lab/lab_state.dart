/// Sample station metadata and simulated playback state for the interface lab.
/// No network calls are made, and no live programme metadata is fabricated.
library;

import 'package:flutter/foundation.dart';

/// The three independent visual directions under consideration.
enum RadioConcept {
  /// Editorial broadcast layout.
  broadcast,

  /// Instrument-inspired receiver layout.
  receiver,

  /// Compact listening layout.
  nightwatch,
}

/// Minimal station metadata needed to explore the listening interface.
class LabStation {
  /// Creates a station with a stable identity and display information.
  const LabStation(this.id, this.name, this.region, this.band, this.kind);

  /// Stable identifier, independent of the display name.
  final String id;

  /// Display name of the radio service.
  final String name;

  /// Geographic location or feed description.
  final String region;

  /// Broadcast frequency or service type; never a signal strength reading.
  final String band;

  /// A short description of the station's programming.
  final String kind;
}

/// Shared fixture used in every visual concept.
const labStations = <LabStation>[
  LabStation(
    'brisbane',
    'ABC Brisbane',
    'Brisbane, Australia',
    '612 AM',
    'Local radio',
  ),
  LabStation(
    'rn',
    'Radio National',
    'Queensland, Australia',
    'RN',
    'Ideas & conversation',
  ),
  LabStation(
    'vividh',
    'Vividh Bharati',
    'India',
    'AIR',
    'Music & entertainment',
  ),
  LabStation('4bh', '4BH', 'Brisbane, Australia', '1116 AM', 'Classic hits'),
];

/// Owns the simulated radio state independently of the presentation.
///
/// Selection is a browsing operation. Only [tune] changes the tuned station.
/// The production controller will receive playback events from its audio engine;
/// this lab updates immediately so the interaction can be evaluated in isolation.
class LabState extends ChangeNotifier {
  /// Creates an illustrative state: Brisbane playing, Vividh Bharati selected.
  LabState();

  LabStation _selected = labStations[2];
  LabStation _tuned = labStations[0];
  bool _playing = true;
  double _volume = 0.68;
  String _query = '';

  /// Station highlighted in the library.
  LabStation get selected => _selected;

  /// Station associated with the player, even when paused.
  LabStation get tuned => _tuned;

  /// Whether simulated audio is currently playing.
  bool get playing => _playing;

  /// Relative application volume, from zero to one.
  double get volume => _volume;

  /// Search query for the station library.
  String get query => _query;

  /// Stations whose names or metadata match the current search.
  List<LabStation> get visibleStations {
    final query = _query.trim().toLowerCase();
    return labStations.where((station) {
      final searchable =
          '${station.name} ${station.region} ${station.band} ${station.kind}';
      return searchable.toLowerCase().contains(query);
    }).toList();
  }

  /// Highlights a station without interrupting current playback.
  void select(LabStation station) {
    _selected = station;
    notifyListeners();
  }

  /// Explicitly tunes to a station and starts simulated playback.
  void tune(LabStation station) {
    _selected = station;
    _tuned = station;
    _playing = true;
    notifyListeners();
  }

  /// Changes the playback flag without changing the selected station.
  void togglePlayback() {
    _playing = !_playing;
    notifyListeners();
  }

  /// Sets the simulated volume.
  void setVolume(double value) {
    _volume = value.clamp(0.0, 1.0).toDouble();
    notifyListeners();
  }

  /// Updates the station filter without changing playback or selection.
  void search(String value) {
    _query = value;
    notifyListeners();
  }
}
