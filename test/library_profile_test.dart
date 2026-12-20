import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nabhavani/models/library_profile.dart';
import 'package:nabhavani/models/radio_station.dart';
import 'package:nabhavani/models/station_library.dart';
import 'package:nabhavani/storage/native_profile_store.dart';

import 'radio_controller_test.dart' show station;

void main() {
  test(
    'profile round trip preserves user order, preferences and favourites',
    () {
      final profile = LibraryProfile(
        stations: [station('Second'), station('First')],
      );
      profile.favourites.add('First');
      profile.theme = 'dark';
      profile.sort = 'original';
      profile.diagnostics = true;
      profile.volume = 0;
      profile.volumeBeforeMute = 37;
      final restored = LibraryProfile.decode(profile.encode());
      expect(restored.encode(), profile.encode());
      expect(restored.stations.map((entry) => entry.id), ['Second', 'First']);
      expect(restored.favourites, {'First'});
    },
  );

  test('import and catalogue additions skip existing identifiers', () {
    final personal = station('Personal');
    final profile = LibraryProfile(stations: [personal]);
    profile.favourites.add(personal.id);
    expect(profile.addNew([station('Personal'), station('New')]), 1);
    expect(identical(profile.stations.first, personal), isTrue);
    expect(profile.favourites, {'Personal'});
    expect(profile.addNew([station('New')]), 0);
  });

  test('an empty personal library persists and exports', () {
    final profile = LibraryProfile(stations: []);
    expect(LibraryProfile.decode(profile.encode()).stations, isEmpty);
    expect(
      StationLibrary.decode(StationLibrary.encode([]), allowEmpty: true),
      isEmpty,
    );
  });

  test('invalid preferences are rejected instead of silently reset', () {
    final source = LibraryProfile(stations: [station('First')]).encode();
    expect(
      () => LibraryProfile.decode(source.replaceFirst('"system"', '"unknown"')),
      throwsFormatException,
    );
  });

  test(
    'Discover seed contains all seven RN feeds without changing defaults',
    () {
      final catalogue = StationLibrary.decode(
        File('assets/stations/discover_catalogue.json').readAsStringSync(),
      );
      final defaults = StationLibrary.decode(
        File('assets/stations/default_stations.json').readAsStringSync(),
      );
      expect(defaults, hasLength(7));
      expect(catalogue, hasLength(13));
      expect(
        catalogue.where((entry) => entry.id.startsWith('abc-rn-')),
        hasLength(7),
      );
      expect(
        catalogue
            .firstWhere((entry) => entry.id == 'abc-rn-queensland')
            .toJson(),
        defaults
            .firstWhere((entry) => entry.id == 'abc-rn-queensland')
            .toJson(),
      );
    },
  );

  test(
    'all Radio National editions share a naming and metadata convention',
    () {
      final catalogue = StationLibrary.decode(
        File('assets/stations/discover_catalogue.json').readAsStringSync(),
      );
      final editions = catalogue.where(
        (entry) => entry.id.startsWith('abc-rn-'),
      );
      for (final edition in editions) {
        expect(edition.name, startsWith('ABC Radio National - '));
        expect(edition.country, 'Australia');
        expect(edition.language, 'English');
        expect(edition.description, endsWith(' | Australia | English'));
      }
    },
  );

  test(
    'regional label migration preserves personal edits and runs only once',
    () {
      final legacy = RadioStation(
        id: 'abc-rn-queensland',
        name: 'ABC Radio National',
        description: 'Queensland feed | Australia',
        country: 'Australia',
        language: 'English',
        streams: station('First').streams,
      );
      final customised = RadioStation(
        id: 'abc-rn-victoria',
        name: 'My Melbourne radio',
        description: 'Victoria feed | Australia',
        country: 'Australia',
        language: 'English',
        streams: station('Second').streams,
      );
      final profile = LibraryProfile(stations: [legacy, customised]);
      profile.favourites.add(legacy.id);
      // Reproduce a profile saved before the migration field was introduced.
      final oldSource = profile.encode().replaceFirst(
        ',\n  "regionalLabelsUpdated": false',
        '',
      );
      final restored = LibraryProfile.decode(oldSource);
      restored.updateRegionalLabels();
      expect(restored.stations.first.name, 'ABC Radio National - Queensland');
      expect(
        restored.stations.first.streams.first.url,
        legacy.streams.first.url,
      );
      expect(restored.stations.last.name, customised.name);
      expect(restored.favourites, {legacy.id});
      expect(restored.stations.map((entry) => entry.id), [
        legacy.id,
        customised.id,
      ]);
      final migrated = LibraryProfile.decode(restored.encode());
      expect(migrated.regionalLabelsUpdated, isTrue);
      migrated.stations[0] = legacy;
      migrated.updateRegionalLabels();
      expect(migrated.stations.first.name, legacy.name);
    },
  );

  test(
    'Mumbai frequency migration fills only a missing Vividh Bharati frequency once',
    () {
      final legacy = RadioStation(
        id: 'akashvani-vividh-bharati',
        name: 'Vividh Bharati',
        description: 'Akashvani | India | Hindi',
        country: 'India',
        language: 'Hindi',
        streams: station('First').streams,
      );
      final profile = LibraryProfile(stations: [legacy]);
      profile.favourites.add(legacy.id);
      profile.updateVividhFrequency();
      expect(profile.stations.single.frequency, '1188 kHz AM');
      expect(profile.stations.single.streams, legacy.streams);
      expect(profile.favourites, {legacy.id});
      final restored = LibraryProfile.decode(profile.encode());
      restored.stations[0] = legacy;
      restored.updateVividhFrequency();
      expect(restored.stations.single.frequency, isEmpty);
    },
  );

  test(
    'bundled frequency correction preserves personal edits and runs once',
    () {
      final defaults = StationLibrary.decode(
        File('assets/stations/discover_catalogue.json').readAsStringSync(),
      );
      final rn = defaults.where((entry) => entry.id.startsWith('abc-rn-'));
      expect(
        rn.map((entry) => entry.frequency),
        containsAll([
          '792 kHz AM',
          '576 kHz AM',
          '621 kHz AM',
          '729 kHz AM',
          '103.3 MHz FM',
          '585 kHz AM',
          '657 kHz AM',
        ]),
      );
      final old = RadioStation(
        id: 'abc-rn-queensland',
        name: 'My RN',
        description: 'My description',
        streams: station('First').streams,
      );
      final custom = RadioStation(
        id: 'abc-rn-victoria',
        name: 'My Melbourne',
        description: '',
        frequency: '99.1 MHz FM',
        streams: station('Second').streams,
      );
      final profile = LibraryProfile(stations: [old, custom]);
      profile.favourites.add(old.id);
      profile.updateBroadcastFrequencies();
      expect(profile.stations.first.frequency, '792 kHz AM');
      expect(profile.stations.first.name, 'My RN');
      expect(profile.stations.first.streams.first.url, old.streams.first.url);
      expect(identical(profile.stations.last, custom), isTrue);
      expect(profile.favourites, {old.id});
      final restored = LibraryProfile.decode(profile.encode());
      restored.stations[0] = old;
      restored.updateBroadcastFrequencies();
      expect(restored.stations.first.frequency, isEmpty);
      final legacy = RadioStation(
        id: 'akashvani-vijayawada',
        name: 'Vijayawada',
        description: 'Personal description',
        frequency: '837 kHz MW / 102.2 MHz FM',
        streams: old.streams,
      );
      final corrected = StationLibrary.updateBroadcastFrequencies(legacy);
      expect(corrected.frequency, '837 kHz MW');
      expect(corrected.description, legacy.description);
      expect(corrected.streams.first.url, legacy.streams.first.url);
    },
  );

  test(
    'native store keeps profile and catalogue separate and replaces safely',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'nabhavani-test-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final store = NativeProfileStore(directory);
      expect(await store.readProfile(), isNull);
      await store.writeCatalogue('catalogue');
      await store.writeProfile('first');
      await store.writeProfile('second');
      expect(await store.readProfile(), 'second');
      expect(await store.readCatalogue(), 'catalogue');
      await File(
        '${directory.path}${Platform.pathSeparator}profile.json',
      ).rename(
        '${directory.path}${Platform.pathSeparator}profile.json.previous',
      );
      expect(await store.readProfile(), 'second');
      await store.writeProfile('third');
      expect(await store.readProfile(), 'third');
    },
  );
}
