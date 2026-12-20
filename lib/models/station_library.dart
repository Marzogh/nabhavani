import 'dart:convert';

import 'radio_station.dart';

/// Parses the bundled station catalogue without depending on Flutter or audio.
class StationLibrary {
  /// Exports station definitions as portable version 1 JSON.
  static String encode(Iterable<RadioStation> stations) =>
      const JsonEncoder.withIndent('  ').convert({
        'schemaVersion': 1,
        'stations': stations.map((station) => station.toJson()).toList(),
      });

  /// Update the old bundled Radio National labels to the regional convention.
  ///
  /// Only unmodified legacy names and descriptions are eligible. The original
  /// station ID, stream list, frequency and user-defined labels remain intact.
  /// Returning the same object for an unchanged station lets the caller avoid
  /// rewriting a cache unnecessarily.
  static RadioStation updateRadioNationalLabel(RadioStation station) {
    const regions = <String, String>{
      'abc-rn-queensland': 'Queensland',
      'abc-rn-new-south-wales': 'New South Wales',
      'abc-rn-victoria': 'Victoria',
      'abc-rn-south-australia': 'South Australia',
      'abc-rn-western-australia': 'Western Australia',
      'abc-rn-tasmania': 'Tasmania',
      'abc-rn-northern-territory': 'Northern Territory',
    };
    final region = regions[station.id];
    if (region == null ||
        station.country != 'Australia' ||
        station.language != 'English') {
      return station;
    }
    final regionalName = 'ABC Radio National - $region';
    final oldName = region == 'Queensland'
        ? 'ABC Radio National'
        : regionalName;
    if (station.name != oldName ||
        station.description != '$region feed | Australia') {
      return station;
    }
    return RadioStation(
      id: station.id,
      name: regionalName,
      description: '$region feed | Australia | English',
      country: station.country,
      language: station.language,
      frequency: station.frequency,
      streams: station.streams,
    );
  }

  /// Add the Mumbai medium-wave frequency to an existing blank Vividh Bharati entry.
  static RadioStation updateVividhFrequency(RadioStation station) {
    if (station.id != 'akashvani-vividh-bharati' ||
        station.frequency.isNotEmpty) {
      return station;
    }
    return RadioStation(
      id: station.id,
      name: station.name,
      description: station.description,
      country: station.country,
      language: station.language,
      frequency: '1188 kHz AM',
      streams: station.streams,
    );
  }

  /// Fill missing regional RN frequencies and correct the original Vijayawada
  /// preset, which incorrectly included the separate FM Rainbow service.
  /// Preserve custom nonempty frequencies, station identity and stream URLs.
  static RadioStation updateBroadcastFrequencies(RadioStation station) {
    // Capital-city reference frequencies for the seven regional RN feeds.
    const rn = <String, String>{
      'abc-rn-queensland': '792 kHz AM',
      'abc-rn-new-south-wales': '576 kHz AM',
      'abc-rn-victoria': '621 kHz AM',
      'abc-rn-south-australia': '729 kHz AM',
      'abc-rn-western-australia': '103.3 MHz FM',
      'abc-rn-tasmania': '585 kHz AM',
      'abc-rn-northern-territory': '657 kHz AM',
    };
    var frequency = station.frequency;
    var description = station.description;
    final reference = rn[station.id];
    if (reference != null && frequency.isEmpty) {
      frequency = reference;
    }
    if (station.id == 'akashvani-vijayawada' &&
        frequency == '837 kHz MW / 102.2 MHz FM') {
      frequency = '837 kHz MW';
      const oldDescription =
          '837 kHz MW / 102.2 MHz FM | Vijayawada, Andhra Pradesh, India | Telugu';
      if (description == oldDescription) {
        description = '837 kHz MW | Vijayawada, Andhra Pradesh, India | Telugu';
      }
    }
    if (frequency == station.frequency && description == station.description) {
      return station;
    }
    return RadioStation(
      id: station.id,
      name: station.name,
      description: description,
      country: station.country,
      language: station.language,
      frequency: frequency,
      streams: station.streams,
    );
  }

  /// Reads version 1 JSON and rejects unsupported versions and duplicate IDs.
  static List<RadioStation> decode(String source, {bool allowEmpty = false}) {
    final document = jsonDecode(source) as Map<String, dynamic>;
    if (document['schemaVersion'] != 1) {
      throw const FormatException('Unsupported station library version.');
    }

    final stations = <RadioStation>[];
    final stationIds = <String>{};
    for (final definition in document['stations'] as List<dynamic>) {
      final station = RadioStation.fromJson(definition as Map<String, dynamic>);
      if (!stationIds.add(station.id)) {
        throw FormatException('Duplicate station ID: ${station.id}');
      }
      stations.add(station);
    }
    if (stations.isEmpty && !allowEmpty) {
      throw const FormatException('The station library is empty.');
    }
    return List.unmodifiable(stations);
  }
}
