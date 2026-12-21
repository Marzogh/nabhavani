import 'dart:async';
import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../controllers/radio_controller.dart';
import '../discover/discover_catalogue.dart';
import '../models/radio_station.dart';
import '../models/library_profile.dart';
import '../models/station_library.dart';
import '../storage/profile_store.dart';
import 'station_editor.dart';
import '../playback/playback_engine.dart';
import '../widgets/receiver_strip.dart';
import '../widgets/compact_receiver.dart';
import '../models/receiver_skin.dart';
import '../windowing/compact_window.dart';

/// Nabhavani's application shell. One controller survives all navigation,
/// appearance changes and transitions to the compact receiver.
class RadioApp extends StatefulWidget {
  /// Creates the application with the existing native playback adapter.
  const RadioApp({
    super.key,
    required this.stations,
    required this.engine,
    this.profile,
    this.catalogue,
    this.refreshCatalogue,
    this.store,
    this.storageWarning,
    this.compactWindow,
    this.tuningSound,
    this.updateTuningSoundVolume,
    this.mechanicalSound,
    this.disposeSounds,
    this.setTuningStatic,
  });

  /// Optional preview of the local tuning sound.
  final Future<void> Function(double)? tuningSound;

  /// Starts or stops the continuous static at the requested receiver gain.
  final FutureOr<void> Function(bool active, double volume)? setTuningStatic;

  /// Independent sound of the rotary tuning mechanism.
  final Future<void> Function(double)? mechanicalSound;

  /// Releases the locally owned sound-effects player.
  final VoidCallback? disposeSounds;

  /// Updates the effect volume when the receiver gain changes.
  final ValueChanged<double>? updateTuningSoundVolume;

  /// Optional native window adapter. Tests and unsupported platforms omit it.
  final CompactWindow? compactWindow;

  /// Optional restored personal library and preferences.
  final LibraryProfile? profile;

  /// Independent catalogue of stations available to discover.
  final DiscoverCatalogue? catalogue;

  /// Optional update operation that writes only the Discover cache.
  final Future<DiscoverCatalogue> Function(DiscoverCatalogue)? refreshCatalogue;

  /// Platform storage, injected for tests and native applications.
  final ProfileStore? store;

  /// A startup warning if saved data could not be loaded.
  final String? storageWarning;

  /// Stations loaded from the local catalogue.
  final List<RadioStation> stations;

  /// The real playback implementation, or a test double in automated tests.
  final PlaybackEngine engine;

  @override
  State<RadioApp> createState() => _RadioAppState();
}

class _RadioAppState extends State<RadioApp> {
  late final RadioController _radio;
  late final LibraryProfile _profile;
  late ThemeMode _theme;
  String? _storageWarning;
  Future<void> _pendingSave = Future<void>.value();
  bool _staticRequested = false;
  bool _broadcastSilenced = false;
  double? _staticGain;

  @override
  void initState() {
    super.initState();
    _profile = widget.profile ?? LibraryProfile(stations: widget.stations);
    _theme = ThemeMode.values.byName(_profile.theme);
    _storageWarning = widget.storageWarning;
    _radio = RadioController(
      stations: _profile.stations,
      engine: widget.engine,
    );
    unawaited(_radio.restoreVolume(_profile.volume, _profile.volumeBeforeMute));
    _radio.addListener(_saveVolumeIfChanged);
    _radio.addListener(_syncTuningStatic);
    _syncTuningStatic();
  }

  @override
  void dispose() {
    _radio.removeListener(_saveVolumeIfChanged);
    _radio.removeListener(_syncTuningStatic);
    final stopStatic = widget.setTuningStatic;
    if (stopStatic != null) {
      unawaited(Future<void>.sync(() => stopStatic(false, 0)));
    }
    _radio.dispose();
    widget.disposeSounds?.call();
    super.dispose();
  }

  void _cycleTheme() {
    setState(() {
      _theme = switch (_theme) {
        ThemeMode.system => ThemeMode.light,
        ThemeMode.light => ThemeMode.dark,
        ThemeMode.dark => ThemeMode.system,
      };
    });
    _profile.theme = _theme.name;
    _saveProfile();
  }

  void _saveVolumeIfChanged() {
    if (_profile.volume == _radio.volume &&
        _profile.volumeBeforeMute == _radio.volumeBeforeMute) {
      return;
    }
    widget.updateTuningSoundVolume?.call(_radio.volume);
    _profile.volume = _radio.volume;
    _profile.volumeBeforeMute = _radio.volumeBeforeMute;
    _saveProfile();
  }

  void _syncTuningStatic() {
    final effect = widget.setTuningStatic;
    if (effect == null) return;
    // Silence the old broadcast as soon as the rotary mechanism moves,
    // even with tuning sounds disabled. During a stall, keep the stream
    // connected but gate its output until the static has stopped.
    final silence = _radio.isDialTuning || _radio.isAcquiring;
    final active = _profile.tuningSounds && _radio.isAcquiring;
    final gain = _radio.volume;
    if (active == _staticRequested &&
        silence == _broadcastSilenced &&
        gain == _staticGain) {
      return;
    }
    _staticRequested = active;
    _broadcastSilenced = silence;
    _staticGain = gain;
    unawaited(
      _radio.synchronizeTuningAudio(
        silence: silence,
        staticActive: active,
        gain: gain,
        effect: effect,
      ),
    );
  }

  void _saveProfile() {
    _syncTuningStatic();
    final store = widget.store;
    if (store == null) return;
    final snapshot = _profile.encode();
    // Serialize writes so a quick sequence of edits cannot restore old data.
    _pendingSave = _pendingSave.then((_) async {
      try {
        await store.writeProfile(snapshot);
      } catch (_) {
        if (mounted) {
          setState(
            () => _storageWarning =
                'Could not save your library or preferences. Export your library before closing.',
          );
        }
      }
    });
  }

  ThemeData _buildTheme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final colors =
        ColorScheme.fromSeed(
          seedColor: dark ? const Color(0xffc0d0a0) : const Color(0xff526344),
          brightness: brightness,
        ).copyWith(
          surface: dark ? const Color(0xff20251f) : const Color(0xfff0efe8),
          onSurface: dark ? const Color(0xffe6e8dc) : const Color(0xff242b24),
          inverseSurface: dark
              ? const Color(0xff111911)
              : const Color(0xff303a30),
          onInverseSurface: const Color(0xfff3eedf),
          inversePrimary: const Color(0xffe3bd77),
        );
    return ThemeData(
      colorScheme: colors,
      scaffoldBackgroundColor: colors.surface,
      dividerTheme: DividerThemeData(
        color: colors.outlineVariant,
        thickness: 1,
        space: 1,
      ),
      useMaterial3: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Nabhavani',
      debugShowCheckedModeBanner: false,
      theme: _buildTheme(Brightness.light),
      darkTheme: _buildTheme(Brightness.dark),
      themeMode: _theme,
      home: _AppShell(
        radio: _radio,
        theme: _theme,
        onTheme: _cycleTheme,
        profile: _profile,
        catalogue:
            widget.catalogue ?? DiscoverCatalogue(stations: widget.stations),
        refreshCatalogue: widget.refreshCatalogue,
        onSave: _saveProfile,
        storageWarning: _storageWarning,
        compactWindow: widget.compactWindow,
        tuningSound: widget.tuningSound,
        mechanicalSound: widget.mechanicalSound,
      ),
    );
  }
}

enum _Destination { library, discover, receiver, settings }

enum _StationSort { nameAscending, nameDescending, country, language, original }

const _destinations = <_Destination, (String, IconData)>{
  _Destination.library: ('Library', Icons.library_music_outlined),
  _Destination.discover: ('Discover', Icons.travel_explore),
  _Destination.receiver: ('Receiver', Icons.radio),
  _Destination.settings: ('Settings', Icons.settings_outlined),
};

class _AppShell extends StatefulWidget {
  const _AppShell({
    required this.radio,
    required this.theme,
    required this.onTheme,
    required this.profile,
    required this.catalogue,
    required this.refreshCatalogue,
    required this.onSave,
    required this.storageWarning,
    required this.compactWindow,
    required this.tuningSound,
    required this.mechanicalSound,
  });
  final CompactWindow? compactWindow;
  final Future<void> Function(double)? tuningSound;
  final Future<void> Function(double)? mechanicalSound;
  final LibraryProfile profile;
  final DiscoverCatalogue catalogue;
  final Future<DiscoverCatalogue> Function(DiscoverCatalogue)? refreshCatalogue;
  final VoidCallback onSave;
  final String? storageWarning;
  final RadioController radio;
  final ThemeMode theme;
  final VoidCallback onTheme;

  @override
  State<_AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<_AppShell> {
  _Destination _destination = _Destination.library;
  bool _compact = false;
  bool? _heritageBank;
  bool _windowTransition = false;
  late DiscoverCatalogue _catalogue;
  bool _refreshingCatalogue = false;
  String? _catalogueMessage;

  @override
  void initState() {
    super.initState();
    _catalogue = widget.catalogue;
    if (widget.refreshCatalogue != null &&
        _catalogue.shouldCheck(DateTime.now())) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_refreshDiscover());
      });
    }
  }

  Future<void> _refreshDiscover({bool manual = false}) async {
    final refresh = widget.refreshCatalogue;
    if (refresh == null || _refreshingCatalogue) return;
    setState(() {
      _refreshingCatalogue = true;
      _catalogueMessage = null;
    });
    try {
      final updated = await refresh(_catalogue);
      if (!mounted) return;
      setState(() {
        if (manual && updated.version == _catalogue.version) {
          _catalogueMessage = 'Catalogue is up to date.';
        }
        _catalogue = updated;
        if (_discoverCountry != 'All countries' &&
            !updated.stations.any(
              (station) => station.country == _discoverCountry,
            )) {
          _discoverCountry = 'All countries';
        }
      });
    } catch (error) {
      debugPrint('Discover catalogue update failed: ${error.runtimeType}');
      if (mounted) {
        setState(() => _catalogueMessage = 'Could not update the catalogue.');
      }
    } finally {
      if (mounted) setState(() => _refreshingCatalogue = false);
    }
  }

  // Explicit compact mode is distinct from the responsive short-window fallback.
  Future<void> _toggleCompact() async {
    if (_windowTransition) {
      return;
    }
    _windowTransition = true;
    final window = widget.compactWindow;
    try {
      if (_compact) {
        // Enlarge before restoring the full workspace to avoid a transient overflow.
        await window?.restore();
        if (mounted) {
          setState(() => _compact = false);
        }
      } else {
        setState(() => _compact = true);
        await window?.collapse(
          widget.profile.receiverSkin.windowSize,
          alwaysOnTop: widget.profile.compactAlwaysOnTop,
        );
      }
    } catch (_) {
      if (mounted) {
        _message(
          'Could not resize the native window. Use Restore application to try again.',
        );
      }
    } finally {
      _windowTransition = false;
    }
  }

  Future<void> _changeSkin(ReceiverSkin skin) async {
    if (_windowTransition) {
      return;
    }
    _windowTransition = true;
    setState(() => widget.profile.receiverSkin = skin);
    widget.onSave();
    try {
      if (_compact) {
        await widget.compactWindow?.resize(skin.windowSize);
      }
    } catch (_) {
      if (mounted) {
        _message('Could not resize the native window for this skin.');
      }
    } finally {
      _windowTransition = false;
    }
  }

  Future<void> _setCompactPin(bool value) async {
    if (_windowTransition) {
      return;
    }
    _windowTransition = true;
    try {
      if (_compact) {
        await widget.compactWindow?.pin(value);
      }
      if (mounted) {
        setState(() => widget.profile.compactAlwaysOnTop = value);
        widget.onSave();
      }
    } catch (_) {
      if (mounted) {
        _message('Could not change the native window pin state.');
      }
    } finally {
      _windowTransition = false;
    }
  }

  bool _showDetails = false;
  String _search = '';
  final _searchController = TextEditingController();
  final _discoverSearchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    _discoverSearchController.dispose();
    super.dispose();
  }

  String _collection = 'All stations';
  _StationSort get _sort => _StationSort.values.byName(widget.profile.sort);
  bool get _diagnostics => widget.profile.diagnostics;
  Set<String> get _favourites => widget.profile.favourites;
  String _discoverSearch = '';
  String _discoverCountry = 'All countries';

  RadioController get _radio => widget.radio;

  void _navigate(_Destination destination) {
    setState(() {
      _destination = destination;
      _showDetails = false;
    });
  }

  void _toggleFavourite(RadioStation station) {
    setState(() {
      if (!_favourites.add(station.id)) _favourites.remove(station.id);
    });
    widget.onSave();
  }

  List<String> get _countries =>
      _radio.stations
          .map((station) => station.country)
          .where((country) => country.isNotEmpty)
          .toSet()
          .toList()
        ..sort();

  List<RadioStation> get _visibleStations {
    final query = _search.trim().toLowerCase();
    final stations = _radio.stations.where((station) {
      final matchesCollection =
          _collection == 'All stations' ||
          (_collection == 'Favourites' && _favourites.contains(station.id)) ||
          station.country == _collection;
      final searchable =
          '${station.name} ${station.description} ${station.country} ${station.language}'
              .toLowerCase();
      return matchesCollection && searchable.contains(query);
    }).toList();
    int byName(RadioStation first, RadioStation second) =>
        first.name.toLowerCase().compareTo(second.name.toLowerCase());
    if (_sort != _StationSort.original) {
      stations.sort((first, second) {
        final order = switch (_sort) {
          _StationSort.nameAscending => byName(first, second),
          _StationSort.nameDescending => byName(second, first),
          _StationSort.country => first.country.compareTo(second.country),
          _StationSort.language => first.language.compareTo(second.language),
          _StationSort.original => 0,
        };
        return order == 0 ? byName(first, second) : order;
      });
    }
    return stations;
  }

  Widget _sortButton() => PopupMenuButton<_StationSort>(
    tooltip: 'Sort stations',
    initialValue: _sort,
    icon: const Icon(Icons.sort),
    onSelected: (value) {
      setState(() => widget.profile.sort = value.name);
      widget.onSave();
    },
    itemBuilder: (context) => const [
      PopupMenuItem(value: _StationSort.nameAscending, child: Text('Name A-Z')),
      PopupMenuItem(
        value: _StationSort.nameDescending,
        child: Text('Name Z-A'),
      ),
      PopupMenuItem(value: _StationSort.country, child: Text('Country')),
      PopupMenuItem(value: _StationSort.language, child: Text('Language')),
      PopupMenuItem(
        value: _StationSort.original,
        child: Text('Personal order'),
      ),
    ],
  );

  // The row controls the active station without changing the inspected one.
  Widget _stationTransport(
    RadioStation station, {
    Key? key,
    bool inspector = false,
  }) {
    final active = _radio.activeStation?.id == station.id;
    final sameStream =
        !inspector || _radio.activeStream?.url == _radio.selectedStream?.url;
    final playing = active && sameStream && _radio.isPlaying;
    final waiting =
        active &&
        sameStream &&
        _radio.hasRequest &&
        !playing &&
        _radio.error == null;
    return IconButton(
      key: key,
      tooltip: playing
          ? 'Pause ${station.name}'
          : waiting
          ? 'Stop ${station.name}'
          : 'Tune ${station.name}',
      onPressed: _radio.isBusy
          ? null
          : () {
              if (playing || waiting) {
                _radio.pause();
              } else if (inspector) {
                _radio.tuneSelected();
              } else {
                _radio.tune(
                  station,
                  active && station.streams.contains(_radio.activeStream)
                      ? _radio.activeStream
                      : null,
                );
              }
            },
      icon: Icon(
        playing
            ? Icons.pause
            : waiting
            ? Icons.stop
            : Icons.play_arrow,
        size: 23,
      ),
    );
  }

  Widget _heading(String title, String subtitle) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 22, 24, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 31,
            fontFamily: 'Georgia',
            fontFamilyFallback: ['Noto Serif', 'serif'],
            height: 1.2,
          ),
        ),
        const SizedBox(height: 5),
        Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
      ],
    ),
  );

  Widget _themeButton({Color? color}) {
    final (icon, current, next) = switch (widget.theme) {
      ThemeMode.system => (Icons.monitor_outlined, 'System', 'Light'),
      ThemeMode.light => (Icons.light_mode_outlined, 'Light', 'Dark'),
      ThemeMode.dark => (Icons.dark_mode_outlined, 'Dark', 'System'),
    };
    return IconButton(
      tooltip: 'Theme: $current. Switch to $next',
      onPressed: widget.onTheme,
      color: color,
      icon: Icon(icon),
    );
  }

  Widget _sidebar() {
    final colors = Theme.of(context).colorScheme;
    final sidebarColor = colors.inverseSurface;
    final foreground = colors.onInverseSurface;
    return SizedBox(
      width: 204,
      child: ColoredBox(
        color: sidebarColor,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The entire navigation area can scroll in a short desktop window.
            // The theme control remains anchored beneath it.
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(19, 24, 16, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Nabhavani',
                          style: TextStyle(
                            color: foreground,
                            fontSize: 25,
                            fontFamily: 'Georgia',
                            fontFamilyFallback: const ['Noto Serif', 'serif'],
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          'THE WORLD ON YOUR DIAL',
                          style: TextStyle(
                            fontSize: 9,
                            letterSpacing: 2,
                            color: foreground.withValues(alpha: .75),
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (final destination in _Destination.values)
                    _navItem(
                      _destinations[destination]!.$1,
                      _destinations[destination]!.$2,
                      _destination == destination,
                      () => _navigate(destination),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 25, 12, 9),
                    child: Text(
                      'COLLECTIONS',
                      style: TextStyle(
                        fontSize: 10,
                        letterSpacing: 1.5,
                        color: foreground.withValues(alpha: .75),
                      ),
                    ),
                  ),
                  for (final collection in [
                    'All stations',
                    'Favourites',
                    ..._countries,
                  ])
                    _navItem(
                      collection,
                      collection == 'Favourites'
                          ? Icons.star_border
                          : Icons.list,
                      _destination == _Destination.library &&
                          _collection == collection,
                      () {
                        setState(() {
                          _collection = collection;
                          _destination = _Destination.library;
                          _showDetails = false;
                        });
                      },
                    ),
                ],
              ),
            ),
            Row(
              children: [
                const SizedBox(width: 8),
                _themeButton(color: foreground),
                Text(
                  'Stage 3c',
                  style: TextStyle(
                    color: foreground.withValues(alpha: .75),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _navItem(
    String label,
    IconData icon,
    bool selected,
    VoidCallback action,
  ) {
    final colors = Theme.of(context).colorScheme;
    final foreground = selected
        ? colors.inversePrimary
        : colors.onInverseSurface;
    return InkWell(
      onTap: action,
      child: Container(
        decoration: BoxDecoration(
          color: selected ? Colors.white.withValues(alpha: .07) : null,
          border: Border(
            left: BorderSide(
              color: selected ? colors.inversePrimary : Colors.transparent,
              width: 3,
            ),
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 18, color: foreground),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(color: foreground, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stationDetails({required bool back}) {
    final station = _radio.selectedStation;
    if (station == null) {
      return const Center(child: Text('Select or add a station.'));
    }
    final colors = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Row(
          children: [
            if (back)
              IconButton(
                tooltip: 'Back to stations',
                onPressed: () => setState(() => _showDetails = false),
                icon: const Icon(Icons.arrow_back),
              ),
            const Expanded(
              child: Text(
                'SELECTED STATION',
                style: TextStyle(fontSize: 10, letterSpacing: 1.8),
              ),
            ),
            IconButton(
              tooltip: _favourites.contains(station.id)
                  ? 'Remove favourite'
                  : 'Add favourite',
              onPressed: () => _toggleFavourite(station),
              icon: Icon(
                _favourites.contains(station.id)
                    ? Icons.star
                    : Icons.star_border,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          station.name,
          style: const TextStyle(
            fontSize: 28,
            fontFamily: 'Georgia',
            fontFamilyFallback: ['Noto Serif', 'serif'],
            height: 1.2,
          ),
        ),
        const SizedBox(height: 12),
        if (station.frequency.isNotEmpty)
          Text(
            station.frequency,
            style: TextStyle(
              fontSize: 23,
              color: colors.primary,
              fontWeight: FontWeight.w500,
            ),
          ),
        const SizedBox(height: 8), Text(station.description),
        const SizedBox(height: 20),
        // Keep the two order controls together even in a narrow inspector.
        // Editing and removal belong to a separate line of library actions.
        Row(
          children: [
            _stationTransport(
              station,
              key: const Key('tune-selected'),
              inspector: true,
            ),
            const Spacer(),
            IconButton(
              tooltip: 'Move earlier in personal order',
              onPressed: () => _moveStation(station, -1),
              icon: const Icon(Icons.arrow_upward, size: 18),
            ),
            IconButton(
              tooltip: 'Move later in personal order',
              onPressed: () => _moveStation(station, 1),
              icon: const Icon(Icons.arrow_downward, size: 18),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            TextButton.icon(
              onPressed: () => _editStation(station),
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: const Text('Edit'),
            ),
            TextButton.icon(
              onPressed: () => _removeStation(station),
              icon: const Icon(Icons.delete_outline, size: 18),
              label: const Text('Remove'),
            ),
          ],
        ),
        const SizedBox(height: 24), const Divider(), const SizedBox(height: 16),
        if (_diagnostics || station.streams.length > 1) ...[
          Text(
            _diagnostics ? 'STREAM SOURCE' : 'Listening options',
            style: const TextStyle(fontSize: 10, letterSpacing: 1.6),
          ),
          const SizedBox(height: 12),
          for (var index = 0; index < station.streams.length; index++)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                identical(station.streams[index], _radio.selectedStream)
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: colors.primary,
                size: 18,
              ),
              title: Text(
                _diagnostics
                    ? station.streams[index].label
                    : index == 0
                    ? 'Preferred stream'
                    : 'Alternative stream $index',
              ),
              onTap: () => _radio.selectStream(station.streams[index]),
            ),
        ],
        if (_diagnostics)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: SelectableText(
                  _radio.selectedStream!.url.toString(),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              IconButton(
                tooltip: 'Copy stream URL',
                iconSize: 15,
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.copy_outlined),
                onPressed: () => Clipboard.setData(
                  ClipboardData(text: _radio.selectedStream!.url.toString()),
                ),
              ),
            ],
          ),
      ],
    );
  }

  Widget _library(bool wide) {
    if (!wide && _showDetails) return _stationDetails(back: true);
    final stations = _visibleStations;
    final colors = Theme.of(context).colorScheme;
    final header = <Widget>[
      _heading(
        'Station library',
        '${stations.length} of ${_radio.stations.length} stations',
      ),
      if (widget.storageWarning != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(
            widget.storageWarning!,
            style: TextStyle(color: colors.error),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
        child: TextField(
          key: const Key('station-search'),
          controller: _searchController,
          onChanged: (value) => setState(() => _search = value),
          decoration: const InputDecoration(
            hintText: 'Search stations, countries or languages',
            prefixIcon: Icon(Icons.search),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
        child: Row(
          children: [
            Expanded(
              child: DropdownButton<String>(
                value: _collection,
                isExpanded: true,
                items: ['All stations', 'Favourites', ..._countries]
                    .map(
                      (collection) => DropdownMenuItem(
                        value: collection,
                        child: Text(collection),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) setState(() => _collection = value);
                },
              ),
            ),
            _sortButton(),
            IconButton(
              tooltip: 'Add station',
              onPressed: () => _editStation(),
              icon: const Icon(Icons.add),
            ),
          ],
        ),
      ),
      const Divider(),
    ];
    Widget buildStationRow(BuildContext context, int index) {
      final station = stations[index];
      final selected = _radio.selectedStation?.id == station.id;
      final active = _radio.activeStation?.id == station.id;
      return Material(
        color: selected
            ? colors.primaryContainer.withValues(alpha: .55)
            : Colors.transparent,
        child: InkWell(
          onTap: () {
            _radio.selectStation(station);
            if (!wide) setState(() => _showDetails = true);
          },
          // Only the wide desktop list uses double-click tuning. On
          // narrow screens a single tap opens the inspector immediately.
          onDoubleTap: wide
              ? () {
                  _radio.selectStation(station);
                  _radio.tuneSelected();
                }
              : null,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: selected ? colors.primary : Colors.transparent,
                  width: 3,
                ),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        station.name,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        station.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                // Reserve a separate position so the activity and transport never overlap.
                SizedBox(
                  width: 34,
                  child: active && _radio.hasRequest && _radio.error == null
                      ? Tooltip(
                          message: 'Receiver: ${_radio.status}',
                          child: _ReceiverActivity(
                            playing: _radio.isPlaying,
                            color: colors.primary,
                          ),
                        )
                      : null,
                ),
                const SizedBox(width: 6),
                _stationTransport(station),
              ],
            ),
          ),
        ),
      );
    }

    // Keep the existing fixed search/filter area at normal window heights.
    // In a short window, allow the header and station rows to scroll together.
    final list = LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxHeight < 280 || widget.storageWarning != null) {
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: header,
                ),
              ),
              if (stations.isEmpty)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: Text('No matching stations')),
                  ),
                )
              else
                SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => index.isOdd
                        ? const Divider()
                        : buildStationRow(context, index ~/ 2),
                    childCount: stations.length * 2 - 1,
                  ),
                ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ...header,
            Expanded(
              child: stations.isEmpty
                  ? const Center(child: Text('No matching stations'))
                  : ListView.separated(
                      itemCount: stations.length,
                      separatorBuilder: (_, _) => const Divider(),
                      itemBuilder: buildStationRow,
                    ),
            ),
          ],
        );
      },
    );
    if (!wide) return list;
    return Row(
      children: [
        Expanded(child: list),
        const VerticalDivider(width: 1),
        SizedBox(width: 320, child: _stationDetails(back: false)),
      ],
    );
  }

  void _applyLibrary() {
    _radio.replaceStations(widget.profile.stations);
    final validCollections = ['All stations', 'Favourites', ..._countries];
    if (!validCollections.contains(_collection)) _collection = 'All stations';
    widget.onSave();
  }

  void _message(String message) {
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _editStation([RadioStation? original]) async {
    final result = await showDialog<RadioStation>(
      context: context,
      builder: (_) => StationEditor(station: original),
    );
    if (!mounted || result == null) return;
    setState(() {
      if (original == null) {
        if (widget.profile.addNew([result]) == 0) return;
        _collection = 'All stations';
        _search = '';
        _searchController.clear();
      } else {
        widget.profile.stations = widget.profile.stations
            .map((station) => station.id == original.id ? result : station)
            .toList();
      }
      _applyLibrary();
      _radio.selectStation(result);
    });
  }

  Future<void> _removeStation(RadioStation station) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${station.name}?'),
        content: const Text(
          'This removes the station from your library and favourites. A current listening session can continue.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() {
      widget.profile.stations.removeWhere((entry) => entry.id == station.id);
      _favourites.remove(station.id);
      _showDetails = false;
      _applyLibrary();
    });
  }

  void _moveStation(RadioStation station, int direction) {
    final stations = widget.profile.stations;
    final index = stations.indexWhere((entry) => entry.id == station.id);
    final target = index + direction;
    if (index < 0 || target < 0 || target >= stations.length) return;
    setState(() {
      stations.removeAt(index);
      stations.insert(target, station);
      widget.profile.sort = _StationSort.original.name;
      _applyLibrary();
    });
  }

  Future<void> _importLibrary() async {
    try {
      const jsonFiles = XTypeGroup(
        label: 'JSON station library',
        extensions: ['json'],
      );
      final file = await openFile(acceptedTypeGroups: [jsonFiles]);
      if (file == null || !mounted) return;
      if (await file.length() > 10 * 1024 * 1024) {
        throw const FormatException('The station file exceeds 10 MB.');
      }
      final incoming = StationLibrary.decode(
        await file.readAsString(),
        allowEmpty: true,
      );
      if (!mounted) return;
      final existing = widget.profile.stations
          .map((station) => station.id)
          .toSet();
      final additions = incoming
          .where((station) => !existing.contains(station.id))
          .length;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Import stations'),
          content: Text(
            '$additions new stations; ${incoming.length - additions} existing identifiers will be skipped. Your current stations and favourites remain unchanged.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Import'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      setState(() {
        widget.profile.addNew(incoming);
        _applyLibrary();
      });
      _message('Imported $additions stations.');
    } catch (error) {
      _message('Unable to import station library: $error');
    }
  }

  Future<void> _exportLibrary() async {
    try {
      final location = await getSaveLocation(
        suggestedName: 'nabhavani-stations.json',
        acceptedTypeGroups: const [
          XTypeGroup(label: 'JSON station library', extensions: ['json']),
        ],
      );
      if (location == null || !mounted) return;
      final bytes = utf8.encode(StationLibrary.encode(widget.profile.stations));
      await XFile.fromData(
        bytes,
        mimeType: 'application/json',
        name: 'nabhavani-stations.json',
      ).saveTo(location.path);
      _message('Station library exported.');
    } catch (error) {
      _message('Unable to export station library: $error');
    }
  }

  Widget _discover() {
    final countries =
        _catalogue.stations
            .map((station) => station.country)
            .where((country) => country.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    final query = _discoverSearch.trim().toLowerCase();
    final stations =
        _catalogue.stations
            .where(
              (station) =>
                  (_discoverCountry == 'All countries' ||
                      station.country == _discoverCountry) &&
                  '${station.name} ${station.description} ${station.country} ${station.language}'
                      .toLowerCase()
                      .contains(query),
            )
            .toList()
          ..sort((first, second) => first.name.compareTo(second.name));
    final personalIds = _radio.stations.map((station) => station.id).toSet();
    final header = <Widget>[
      _heading('Discover', '${stations.length} stations'),
      if (widget.refreshCatalogue != null || _catalogue.version != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              if (_catalogue.version case final version?)
                Text('Nabhakosha $version'),
              if (widget.refreshCatalogue != null)
                TextButton.icon(
                  onPressed: _refreshingCatalogue
                      ? null
                      : () => _refreshDiscover(manual: true),
                  icon: const Icon(Icons.refresh),
                  label: Text(
                    _refreshingCatalogue ? 'Checking…' : 'Check for updates',
                  ),
                ),
              if (_catalogueMessage case final message?)
                Semantics(liveRegion: true, child: Text(message)),
            ],
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
        child: TextField(
          key: const Key('discover-search'),
          onChanged: (value) => setState(() => _discoverSearch = value),
          controller: _discoverSearchController,
          decoration: const InputDecoration(
            hintText: 'Search stations, countries or languages',
            prefixIcon: Icon(Icons.search),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
        child: DropdownButton<String>(
          value: _discoverCountry,
          isExpanded: true,
          items: ['All countries', ...countries]
              .map(
                (country) =>
                    DropdownMenuItem(value: country, child: Text(country)),
              )
              .toList(),
          onChanged: (value) {
            if (value != null) setState(() => _discoverCountry = value);
          },
        ),
      ),
      const Divider(),
    ];
    // Build catalogue rows lazily, so large global lists remain usable.
    return CustomScrollView(
      slivers: [
        SliverList(delegate: SliverChildListDelegate(header)),
        SliverList(
          delegate: SliverChildBuilderDelegate((context, index) {
            if (index.isOdd) return const Divider();
            final station = stations[index ~/ 2];
            return ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 24,
                vertical: 5,
              ),
              title: Text(station.name),
              subtitle: Text(station.description),
              trailing: personalIds.contains(station.id)
                  ? const Tooltip(
                      message: 'In your library',
                      child: Icon(Icons.check),
                    )
                  : IconButton(
                      tooltip: 'Add ${station.name} to library',
                      icon: const Icon(Icons.add),
                      onPressed: () {
                        setState(() {
                          widget.profile.addNew([station]);
                          _applyLibrary();
                        });
                      },
                    ),
            );
          }, childCount: stations.isEmpty ? 0 : stations.length * 2 - 1),
        ),
        if (stations.isEmpty)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('No matching stations'),
            ),
          ),
      ],
    );
  }

  Widget _receiver() => ListView(
    padding: const EdgeInsets.only(bottom: 24),
    children: [
      _heading('Receiver', 'Your live listening session'),
      CompactReceiver(
        radio: _radio,
        skin: widget.profile.receiverSkin,
        favourites: _favourites,
        onSkin: _changeSkin,
        onRestore: _toggleCompact,
        heritageBank: _heritageBank,
        onHeritageBank: (value) => setState(() => _heritageBank = value),
        pinned: false,
        onPin: () {},
        canPin: false,
        expanded: true,
        onDialTune: _tuneFromDial,
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_diagnostics) ...[
              const SizedBox(height: 18),
              Text(
                _radio.status,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text('Engine position: ${_radio.position.inSeconds} seconds'),
              Text('Buffering: ${_radio.isBuffering ? "Yes" : "No"}'),
              Text('Output volume: ${_radio.volume.round()}%'),
            ],
            if (_diagnostics && _radio.activeStream != null) ...[
              const SizedBox(height: 20),
              const Text('ACTIVE STREAM'),
              const SizedBox(height: 8),
              SelectableText(_radio.activeStream!.url.toString()),
            ],
            if (_radio.error != null) ...[
              const SizedBox(height: 20),
              SelectableText(
                _diagnostics
                    ? _radio.error!
                    : 'Unable to play this station. Try again or choose another listening option.',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 24),
            const Divider(),
            const SizedBox(height: 16),
          ],
        ),
      ),
    ],
  );

  void _tuneFromDial(RadioStation station) {
    final tick = widget.mechanicalSound;
    if (widget.profile.mechanicalSounds && tick != null && _radio.volume > 0) {
      unawaited(tick(_radio.volume).catchError((Object _) {}));
    }
    _radio.tuneFromDial(station);
  }

  Widget _settings() => ListView(
    children: [
      _heading('Settings', 'Application preferences'),
      ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 24),
        title: const Text('Appearance'),
        subtitle: Text('Current mode: ${widget.theme.name}'),
        trailing: _themeButton(),
      ),
      const Divider(),
      ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 24),
        title: const Text('Compact player'),
        subtitle: const Text('Use the same receiver in a reduced layout'),
        trailing: const Icon(Icons.close_fullscreen),
        onTap: _toggleCompact,
      ),
      ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 24),
        title: const Text('Receiver skin'),
        subtitle: Text(widget.profile.receiverSkin.label),
        trailing: PopupMenuButton<ReceiverSkin>(
          tooltip: 'Choose receiver skin',
          initialValue: widget.profile.receiverSkin,
          onSelected: _changeSkin,
          itemBuilder: (context) => [
            for (final skin in ReceiverSkin.values)
              PopupMenuItem(value: skin, child: Text(skin.label)),
          ],
        ),
      ),
      SwitchListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 24),
        title: const Text('Keep compact window on top'),
        subtitle: const Text('Applies only to the native compact player'),
        value: widget.profile.compactAlwaysOnTop,
        onChanged: widget.compactWindow == null ? null : _setCompactPin,
      ),
      SwitchListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 24),
        title: const Text('Tuning sounds'),
        subtitle: const Text(
          'Continuous static while acquiring or buffering a station',
        ),
        value: widget.profile.tuningSounds,
        onChanged: (value) {
          setState(() => widget.profile.tuningSounds = value);
          widget.onSave();
        },
      ),
      SwitchListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 24),
        title: const Text('Mechanical tuning sounds'),
        subtitle: const Text('Soft tick as the wheel passes a station'),
        value: widget.profile.mechanicalSounds,
        onChanged: (value) {
          setState(() => widget.profile.mechanicalSounds = value);
          widget.onSave();
        },
      ),
      ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 24),
        title: const Text('Test tuning sounds'),
        subtitle: const Text(
          'Listen to both effects without changing the station',
        ),
        trailing: const Icon(Icons.volume_up_outlined),
        enabled: widget.mechanicalSound != null && widget.tuningSound != null,
        onTap: widget.mechanicalSound == null || widget.tuningSound == null
            ? null
            : () async {
                if (_radio.volume <= 0) return;
                await widget.mechanicalSound!(_radio.volume);
                await widget.tuningSound!(_radio.volume);
              },
      ),
      const Divider(),
      SwitchListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 24),
        title: const Text('Technical details'),
        subtitle: const Text(
          'Show stream addresses, formats and playback diagnostics',
        ),
        value: _diagnostics,
        onChanged: (value) {
          setState(() => widget.profile.diagnostics = value);
          widget.onSave();
        },
      ),
      const Divider(),
      ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 24),
        title: const Text('Import station library'),
        subtitle: const Text('Add stations from a JSON file'),
        trailing: const Icon(Icons.file_open_outlined),
        onTap: _importLibrary,
      ),
      const Divider(),
      ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 24),
        title: const Text('Export station library'),
        subtitle: const Text('Save a portable JSON file'),
        trailing: const Icon(Icons.download_outlined),
        onTap: _exportLibrary,
      ),
      if (widget.storageWarning != null)
        Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            widget.storageWarning!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
    ],
  );

  Widget _content(bool wide) => switch (_destination) {
    _Destination.library => _library(wide),
    _Destination.discover => _discover(),
    _Destination.receiver => _receiver(),
    _Destination.settings => _settings(),
  };

  // Navigation changes the workspace, not the persistent receiver below it.
  // Keep the key stable during playback updates so the fade does not restart.
  Widget _workspace(bool wide) => TweenAnimationBuilder<double>(
    key: ValueKey(_destination),
    tween: Tween<double>(begin: 0, end: 1),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180),
    curve: Curves.easeOut,
    builder: (context, opacity, child) =>
        Opacity(opacity: opacity, child: child),
    child: _content(wide),
  );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _radio,
      builder: (context, child) {
        final strip = ReceiverStrip(
          radio: _radio,
          compact: _compact,
          onCompact: _toggleCompact,
          onExpand: () => _navigate(_Destination.receiver),
        );
        return Scaffold(
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                // A compact window is a different presentation of the same controller.
                final desktop = constraints.maxWidth >= 850;
                // The narrow layout needs room for both its header and bottom
                // navigation in addition to the persistent receiver. At very short
                // heights, use the existing compact presentation until resized.
                final minimumFullHeight = desktop ? 250.0 : 360.0;
                if (_compact) {
                  // Fill the native client area, even when the faceplate is shorter
                  // than its preferred window size. Do not expose the library colour.
                  return SizedBox.expand(
                    child: ColoredBox(
                      color:
                          widget.profile.receiverSkin ==
                              ReceiverSkin.heritageFaceplate
                          ? const Color(0xff30382e)
                          : Theme.of(context).colorScheme.inverseSurface,
                      child: SingleChildScrollView(
                        child: CompactReceiver(
                          radio: _radio,
                          skin: widget.profile.receiverSkin,
                          favourites: _favourites,
                          heritageBank: _heritageBank,
                          onHeritageBank: (value) =>
                              setState(() => _heritageBank = value),
                          onSkin: _changeSkin,
                          onRestore: _toggleCompact,
                          pinned: widget.profile.compactAlwaysOnTop,
                          canPin: widget.compactWindow != null,
                          onPin: () => _setCompactPin(
                            !widget.profile.compactAlwaysOnTop,
                          ),
                          onDialTune: _tuneFromDial,
                        ),
                      ),
                    ),
                  );
                }
                if (constraints.maxHeight < minimumFullHeight) {
                  return SingleChildScrollView(
                    child: ReceiverStrip(
                      radio: _radio,
                      compact: true,
                      onCompact: _toggleCompact,
                      onExpand: () => _navigate(_Destination.receiver),
                    ),
                  );
                }
                final inspector = constraints.maxWidth >= 1130;
                if (desktop) {
                  return Row(
                    children: [
                      _sidebar(),
                      Expanded(
                        child: Column(
                          children: [
                            Expanded(child: _workspace(inspector)),
                            if (_destination != _Destination.receiver) strip,
                          ],
                        ),
                      ),
                    ],
                  );
                }
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Nabhavani',
                              style: TextStyle(
                                fontSize: 24,
                                fontFamily: 'Georgia',
                              ),
                            ),
                          ),
                          _themeButton(),
                        ],
                      ),
                    ),
                    const Divider(),
                    Expanded(child: _workspace(false)),
                    if (_destination != _Destination.receiver) strip,
                    NavigationBar(
                      selectedIndex: _destination.index,
                      onDestinationSelected: (index) =>
                          _navigate(_Destination.values[index]),
                      destinations: [
                        for (final destination in _Destination.values)
                          NavigationDestination(
                            icon: Icon(_destinations[destination]!.$2),
                            label: _destinations[destination]!.$1,
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }
}

/// A playback-state animation, not an audio level or RF signal measurement.
/// Only the active row animates. Reduced-motion preferences are respected.
class _ReceiverActivity extends StatefulWidget {
  const _ReceiverActivity({required this.playing, required this.color});

  /// True when the receiver reports that audio is playing.
  final bool playing;

  /// Colour of the activity indicator.
  final Color color;

  @override
  State<_ReceiverActivity> createState() => _ReceiverActivityState();
}

class _ReceiverActivityState extends State<_ReceiverActivity>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _animation.stop();
      _animation.value = 0.5;
    } else if (!_animation.isAnimating) {
      _animation.repeat();
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _animation,
      builder: (context, child) {
        final phase = _animation.value;
        if (!widget.playing) {
          // Animated arcs suggest incoming audio data, not RF propagation.
          return SizedBox(
            width: 28,
            height: 24,
            child: CustomPaint(
              painter: _ReceivingWaves(color: widget.color, phase: phase),
            ),
          );
        }
        // These bars are a conventional activity indicator. Actual audio
        // measurements will replace them only when the adapter exposes samples.
        return SizedBox(
          width: 24,
          height: 24,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var bar = 0; bar < 4; bar++)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1),
                  child: Container(
                    width: 3,
                    height:
                        5 +
                        14 * (1 - (2 * ((phase + bar * 0.23) % 1) - 1).abs()),
                    color: widget.color,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Draws expanding arcs to indicate a receiver waiting for audio.
class _ReceivingWaves extends CustomPainter {
  const _ReceivingWaves({required this.color, required this.phase});

  /// The current indicator colour.
  final Color color;

  /// Animation progress between zero and one.
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    for (var wave = 0; wave < 3; wave++) {
      final progress = (phase + wave / 3) % 1;
      final radius = 4 + 8 * progress;
      stroke.color = color.withValues(alpha: 1 - progress * 0.85);
      final bounds = Rect.fromCircle(center: center, radius: radius);
      canvas.drawArc(bounds, -0.8, 1.6, false, stroke);
      canvas.drawArc(bounds, 2.34, 1.6, false, stroke);
    }
    canvas.drawCircle(center, 2, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _ReceivingWaves oldDelegate) =>
      oldDelegate.phase != phase || oldDelegate.color != color;
}
