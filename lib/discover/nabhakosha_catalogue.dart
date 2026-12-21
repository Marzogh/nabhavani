import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../models/station_library.dart';
import '../storage/profile_store.dart';
import 'discover_catalogue.dart';

const _releasePath = '/Marzogh/nabhakosha/releases/';
const _catalogueName = 'catalogue-v1.json';
final _latestManifest = Uri.https(
  'github.com',
  '${_releasePath}latest/download/manifest-v1.json',
);
final _checksumFormat = RegExp(r'^[0-9a-f]{64}$');
const _maxManifestBytes = 64 * 1024;
const _maxCatalogueBytes = 4 * 1024 * 1024;
const _downloadTimeout = Duration(seconds: 15);

/// Installs a verified release into the Discover cache, independently of playback.
Future<DiscoverCatalogue> refreshNabhakoshaCatalogue(
  DiscoverCatalogue current,
  ProfileStore store, {
  http.Client? client,
}) async {
  final transport = client ?? http.Client();
  try {
    final manifestBytes = await _download(
      transport,
      _latestManifest,
      _maxManifestBytes,
    ).timeout(_downloadTimeout);
    final manifest =
        jsonDecode(utf8.decode(manifestBytes)) as Map<String, dynamic>;
    final version = manifest['catalogueVersion'] as String;
    final versionParts = parseCatalogueVersion(version);
    final tag = 'catalogue-$version';
    final catalogueUrl = Uri.https(
      'github.com',
      '${_releasePath}download/$tag/$_catalogueName',
    );
    final catalogues = manifest['catalogues'] as Map<String, dynamic>;
    final assets = manifest['assets'] as Map<String, dynamic>;
    final asset = assets[_catalogueName] as Map<String, dynamic>;
    final bytes = asset['bytes'];
    final checksum = asset['sha256'];
    final count = manifest['stationCount'];
    if (manifest['publisher'] != 'Nabhakosha' ||
        manifest['schemaVersion'] is! int ||
        manifest['schemaVersion'] != 1 ||
        manifest['releaseTag'] != tag ||
        catalogues['all'] != _catalogueName ||
        asset['url'] != catalogueUrl.toString() ||
        bytes is! int ||
        bytes <= 0 ||
        bytes > _maxCatalogueBytes ||
        checksum is! String ||
        !_checksumFormat.hasMatch(checksum) ||
        count is! int ||
        count <= 0) {
      throw const FormatException('Invalid Nabhakosha release manifest.');
    }

    final installedVersion = current.version;
    if (installedVersion != null) {
      final comparison = _compareVersions(
        versionParts,
        parseCatalogueVersion(installedVersion),
      );
      if (comparison < 0) {
        throw const FormatException('Nabhakosha offered an older catalogue.');
      }
      if (comparison == 0) {
        final checked = DiscoverCatalogue(
          stations: current.stations,
          version: installedVersion,
          installedAt: current.installedAt,
          checkedAt: DateTime.now().toUtc(),
        );
        await store.writeCatalogue(checked.encodeCache());
        return checked;
      }
    }

    // A version-pinned URL keeps the manifest and catalogue on the same release.
    final payload = await _download(
      transport,
      catalogueUrl,
      bytes,
    ).timeout(_downloadTimeout);
    if (payload.length != bytes ||
        sha256.convert(payload).toString() != checksum) {
      throw const FormatException(
        'Nabhakosha catalogue integrity check failed.',
      );
    }
    final stations = StationLibrary.decode(utf8.decode(payload));
    if (stations.length != count) {
      throw const FormatException(
        'Nabhakosha catalogue station count differs.',
      );
    }
    final now = DateTime.now().toUtc();
    final updated = DiscoverCatalogue(
      stations: stations,
      version: version,
      installedAt: now,
      checkedAt: now,
    );
    await store.writeCatalogue(updated.encodeCache());
    return updated;
  } finally {
    transport.close();
  }
}

int _compareVersions(List<int> offered, List<int> installed) {
  for (var part = 0; part < offered.length; part++) {
    final comparison = offered[part].compareTo(installed[part]);
    if (comparison != 0) return comparison;
  }
  return 0;
}

Future<Uint8List> _download(http.Client client, Uri url, int limit) async {
  var target = url;
  for (var redirects = 0; redirects <= 5; redirects++) {
    final request = http.Request('GET', target)..followRedirects = false;
    request.headers['Accept'] = 'application/json';
    final response = await client.send(request);
    if (const {301, 302, 303, 307, 308}.contains(response.statusCode)) {
      final location = response.headers['location'];
      await response.stream.listen(null).cancel();
      if (location == null) {
        throw const FormatException('Missing GitHub release redirect.');
      }
      final next = target.resolve(location);
      // Allow the publisher's release paths and GitHub's release asset CDN.
      if (next.scheme != 'https' ||
          next.port != 443 ||
          next.userInfo.isNotEmpty ||
          !(next.host == 'release-assets.githubusercontent.com' ||
              (next.host == 'github.com' &&
                  next.path.startsWith(_releasePath)))) {
        throw const FormatException('Unexpected GitHub release redirect.');
      }
      target = next;
      continue;
    }
    if (response.statusCode != 200) {
      throw http.ClientException('HTTP ${response.statusCode}', target);
    }
    final payload = BytesBuilder(copy: false);
    await for (final chunk in response.stream) {
      if (chunk.length > limit - payload.length) {
        throw const FormatException(
          'Nabhakosha download exceeds its size limit.',
        );
      }
      payload.add(chunk);
    }
    return payload.takeBytes();
  }
  throw const FormatException('Too many GitHub release redirects.');
}
