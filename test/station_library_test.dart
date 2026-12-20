import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nabhavani/models/radio_station.dart';
import 'package:nabhavani/models/station_library.dart';

void main() {
  test('the initial library contains all seven requested stations', () {
    final source = File(
      'assets/stations/default_stations.json',
    ).readAsStringSync();
    final stations = StationLibrary.decode(source);
    expect(
      stations.map((station) => station.id),
      containsAll([
        'abc-brisbane',
        'abc-rn-queensland',
        'akashvani-vividh-bharati',
        '4bh-brisbane',
        'akashvani-tirupati',
        'akashvani-vijayawada',
        'akashvani-kozhikode',
      ]),
    );
    expect(
      stations
          .firstWhere((station) => station.id == 'abc-brisbane')
          .streams
          .length,
      3,
    );
  });

  test('unsupported schema versions are rejected', () {
    expect(
      () => StationLibrary.decode('{"schemaVersion":2,"stations":[]}'),
      throwsFormatException,
    );
  });

  test('empty library is rejected', () {
    expect(
      () => StationLibrary.decode('{"schemaVersion":1,"stations":[]}'),
      throwsFormatException,
    );
  });

  test('non-network URLs are rejected', () {
    expect(
      () => RadioStream(
        label: 'Invalid',
        url: Uri.parse('file:///tmp/audio.mp3'),
      ),
      throwsFormatException,
    );
  });

  test('duplicate station identifiers are rejected', () {
    const station =
        '{"id":"same","name":"Station","description":"","streams":[{"label":"HLS","url":"https://example.com/live.m3u8"}]}';
    expect(
      () => StationLibrary.decode(
        '{"schemaVersion":1,"stations":[$station,$station]}',
      ),
      throwsFormatException,
    );
  });
}
