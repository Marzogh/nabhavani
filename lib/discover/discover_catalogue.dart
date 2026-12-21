import 'dart:convert';

import '../models/radio_station.dart';
import '../models/station_library.dart';

/// The Discover feed and its update history, stored in one cache document.
class DiscoverCatalogue {
  /// Creates the bundled feed or a verified copy of a published catalogue.
  DiscoverCatalogue({
    required List<RadioStation> stations,
    this.version,
    this.installedAt,
    this.checkedAt,
  }) : stations = List.unmodifiable(stations);

  /// Reads both the original station-only cache and the versioned cache.
  factory DiscoverCatalogue.decodeCache(String source) {
    final fields = jsonDecode(source) as Map<String, dynamic>;
    final version = fields['catalogueVersion'] as String?;
    if (version != null) parseCatalogueVersion(version);
    return DiscoverCatalogue(
      stations: StationLibrary.decode(source),
      version: version,
      installedAt: _readTime(fields, 'installedAt'),
      checkedAt: _readTime(fields, 'checkedAt'),
    );
  }

  /// Stations available to Discover.
  final List<RadioStation> stations;

  /// The installed Nabhakosha release version, if any.
  final String? version;

  /// The last time a new release was installed.
  final DateTime? installedAt;

  /// The last time the publisher successfully answered an update check.
  final DateTime? checkedAt;

  static DateTime? _readTime(Map<String, dynamic> fields, String key) {
    final value = fields[key] as String?;
    return value == null ? null : DateTime.parse(value).toUtc();
  }

  /// The cache remains a v1 station document for older versions of the app.
  String encodeCache() => const JsonEncoder.withIndent('  ').convert({
    'schemaVersion': 1,
    'stations': stations.map((station) => station.toJson()).toList(),
    if (version != null) 'catalogueVersion': version,
    if (installedAt != null) 'installedAt': installedAt!.toIso8601String(),
    if (checkedAt != null) 'checkedAt': checkedAt!.toIso8601String(),
  });

  /// Checks at most daily on startup after a successful remote response.
  bool shouldCheck(DateTime now) {
    final lastCheck = checkedAt;
    return lastCheck == null ||
        now.isBefore(lastCheck) ||
        now.difference(lastCheck) >= const Duration(days: 1);
  }
}

final _versionFormat = RegExp(r'^\d{4}\.\d{2}\.\d{2}\.[1-9]\d*$');

/// Parses the publisher's calendar version into numerically ordered parts.
List<int> parseCatalogueVersion(String version) {
  if (!_versionFormat.hasMatch(version)) {
    throw const FormatException('Invalid Nabhakosha catalogue version.');
  }
  final parts = version.split('.').map(int.parse).toList();
  final date = DateTime.utc(parts[0], parts[1], parts[2]);
  if (date.year != parts[0] || date.month != parts[1] || date.day != parts[2]) {
    throw const FormatException('Invalid Nabhakosha catalogue date.');
  }
  return parts;
}
