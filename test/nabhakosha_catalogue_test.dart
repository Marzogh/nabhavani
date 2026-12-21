import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nabhavani/discover/discover_catalogue.dart';
import 'package:nabhavani/discover/nabhakosha_catalogue.dart';
import 'package:nabhavani/models/station_library.dart';
import 'package:nabhavani/storage/native_profile_store.dart';

import 'radio_controller_test.dart' show station;

const _repository = 'https://github.com/Marzogh/nabhakosha/releases';
const _latest = '$_repository/latest/download/manifest-v1.json';
const _version = '2026.12.21.10';
const _asset = '$_repository/download/catalogue-$_version/catalogue-v1.json';
const _cdn = 'https://release-assets.githubusercontent.com/example';

Map<String, Object?> manifest(
  String payload, {
  String version = _version,
  String? assetUrl,
  String? checksum,
  int schemaVersion = 1,
  int stationCount = 1,
}) => {
  'publisher': 'Nabhakosha',
  'schemaVersion': schemaVersion,
  'catalogueVersion': version,
  'releaseTag': 'catalogue-$version',
  'stationCount': stationCount,
  'catalogues': {'all': 'catalogue-v1.json'},
  'assets': {
    'catalogue-v1.json': {
      'url':
          assetUrl ??
          '$_repository/download/catalogue-$version/catalogue-v1.json',
      'bytes': utf8.encode(payload).length,
      'sha256': checksum ?? sha256.convert(utf8.encode(payload)).toString(),
    },
  },
};

void main() {
  late Directory directory;
  late NativeProfileStore store;
  late DiscoverCatalogue current;
  late String payload;
  const profile = 'personal library stays exactly as it was';

  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'nabhavani-discover-test',
    );
    store = NativeProfileStore(directory);
    await store.writeProfile(profile);
    await store.writeCatalogue(StationLibrary.encode([station('Old')]));
    current = DiscoverCatalogue.decodeCache((await store.readCatalogue())!);
    payload = StationLibrary.encode([station('New')]);
  });

  tearDown(() => directory.delete(recursive: true));

  test(
    'verifies a version-pinned download and stores metadata with Discover',
    () async {
      final requests = <String>[];
      final client = MockClient((request) async {
        final url = request.url.toString();
        requests.add(url);
        return switch (url) {
          _latest => http.Response(jsonEncode(manifest(payload)), 200),
          _asset => http.Response('', 302, headers: {'location': _cdn}),
          _cdn => http.Response(payload, 200),
          _ => throw StateError('Unexpected download: $url'),
        };
      });
      final updated = await refreshNabhakoshaCatalogue(
        current,
        store,
        client: client,
      );

      expect(requests, [_latest, _asset, _cdn]);
      expect(current.version, isNull);
      expect(updated.version, _version);
      expect(updated.stations.single.id, 'New');
      expect(updated.checkedAt, updated.installedAt);
      final cached = DiscoverCatalogue.decodeCache(
        (await store.readCatalogue())!,
      );
      expect(cached.version, _version);
      expect(cached.stations.single.id, 'New');
      expect(cached.shouldCheck(cached.checkedAt!), isFalse);
      expect(
        cached.shouldCheck(cached.checkedAt!.add(const Duration(days: 1))),
        isTrue,
      );
      expect(await store.readProfile(), profile);
    },
  );

  test(
    'an unchanged version updates check time without downloading stations',
    () async {
      final installed = DateTime.utc(2026, 12, 21);
      final existing = DiscoverCatalogue(
        stations: current.stations,
        version: _version,
        installedAt: installed,
      );
      final client = MockClient((request) async {
        expect(request.url.toString(), _latest);
        return http.Response(jsonEncode(manifest(payload)), 200);
      });
      final checked = await refreshNabhakoshaCatalogue(
        existing,
        store,
        client: client,
      );
      expect(checked.installedAt, installed);
      expect(checked.checkedAt, isNotNull);
      expect(checked.stations, existing.stations);
      expect(await store.readProfile(), profile);
    },
  );

  test(
    'compares version revisions numerically and rejects downgrades',
    () async {
      final existing = DiscoverCatalogue(
        stations: current.stations,
        version: _version,
      );
      await store.writeCatalogue(existing.encodeCache());
      final oldCache = await store.readCatalogue();
      final client = MockClient((request) async {
        expect(request.url.toString(), _latest);
        return http.Response(
          jsonEncode(manifest(payload, version: '2026.12.21.9')),
          200,
        );
      });
      await expectLater(
        refreshNabhakoshaCatalogue(existing, store, client: client),
        throwsFormatException,
      );
      expect(await store.readCatalogue(), oldCache);
      expect(await store.readProfile(), profile);
    },
  );

  for (final scenario in [
    'an incompatible manifest',
    'an unpinned asset',
    'an unsafe redirect',
    'a checksum mismatch',
    'a truncated file',
    'an incorrect station count',
    'a duplicate station',
    'a network failure',
  ]) {
    test('$scenario preserves the old catalogue and profile', () async {
      final oldCache = await store.readCatalogue();
      final definitions = scenario == 'a duplicate station'
          ? StationLibrary.encode([station('New'), station('New')])
          : payload;
      final document = manifest(
        definitions,
        assetUrl: scenario == 'an unpinned asset'
            ? '$_repository/latest/download/catalogue-v1.json'
            : null,
        checksum: scenario == 'a checksum mismatch' ? '0' * 64 : null,
        schemaVersion: scenario == 'an incompatible manifest' ? 2 : 1,
        stationCount:
            scenario == 'an incorrect station count' ||
                scenario == 'a duplicate station'
            ? 2
            : 1,
      );
      final client = MockClient((request) async {
        final url = request.url.toString();
        if (url == _latest) return http.Response(jsonEncode(document), 200);
        expect(url, _asset);
        if (scenario == 'an unsafe redirect') {
          return http.Response(
            '',
            302,
            headers: {
              'location': 'http://release-assets.githubusercontent.com/example',
            },
          );
        }
        if (scenario == 'a network failure') {
          throw http.ClientException('offline');
        }
        return http.Response(
          scenario == 'a truncated file'
              ? definitions.substring(0, definitions.length - 1)
              : definitions,
          200,
        );
      });
      await expectLater(
        refreshNabhakoshaCatalogue(current, store, client: client),
        throwsA(
          scenario == 'a network failure'
              ? isA<http.ClientException>()
              : isA<FormatException>(),
        ),
      );
      expect(await store.readCatalogue(), oldCache);
      expect(await store.readProfile(), profile);
    });
  }
}
