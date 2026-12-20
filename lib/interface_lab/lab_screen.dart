/// Responsive Flutter interface experiments sharing a single simulated radio.
library;

import 'package:material_ui/material_ui.dart';

import 'lab_palette.dart';
import 'lab_state.dart';

/// Standalone design lab. It does not replace the working receiver.
class InterfaceLabApp extends StatelessWidget {
  /// Creates the interface exploration application.
  const InterfaceLabApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Nabhavani - Interface Lab',
      home: LabScreen(),
    );
  }
}

/// Hosts the visual concepts, with shared state across layout and theme changes.
class LabScreen extends StatefulWidget {
  /// Creates the design lab screen.
  const LabScreen({super.key});

  @override
  State<LabScreen> createState() => _LabScreenState();
}

class _LabScreenState extends State<LabScreen> {
  final radio = LabState();
  final searchController = TextEditingController();
  RadioConcept concept = RadioConcept.receiver;
  ThemeMode themeMode = ThemeMode.system;
  bool expandedPlayer = false;

  @override
  void dispose() {
    radio.dispose();
    searchController.dispose();
    super.dispose();
  }

  void cycleTheme() {
    setState(() {
      switch (themeMode) {
        case ThemeMode.system:
          themeMode = ThemeMode.light;
          break;
        case ThemeMode.light:
          themeMode = ThemeMode.dark;
          break;
        case ThemeMode.dark:
          themeMode = ThemeMode.system;
          break;
      }
    });
  }

  String conceptName(RadioConcept value) {
    switch (value) {
      case RadioConcept.broadcast:
        return 'Broadcast';
      case RadioConcept.receiver:
        return 'Receiver';
      case RadioConcept.nightwatch:
        return 'Nightwatch';
    }
  }

  @override
  Widget build(BuildContext context) {
    final brightness = switch (themeMode) {
      ThemeMode.system => MediaQuery.platformBrightnessOf(context),
      ThemeMode.light => Brightness.light,
      ThemeMode.dark => Brightness.dark,
    };
    final palette = LabPalette.of(concept, brightness);
    final themeIcon = switch (themeMode) {
      ThemeMode.system => Icons.desktop_windows_outlined,
      ThemeMode.light => Icons.light_mode_outlined,
      ThemeMode.dark => Icons.dark_mode_outlined,
    };
    final themeLabel = switch (themeMode) {
      ThemeMode.system => 'System theme. Switch to light',
      ThemeMode.light => 'Light theme. Switch to dark',
      ThemeMode.dark => 'Dark theme. Switch to system',
    };
    return Theme(
      data: ThemeData(
        brightness: brightness,
        colorScheme: ColorScheme.fromSeed(
          seedColor: palette.accent,
          brightness: brightness,
        ),
        scaffoldBackgroundColor: palette.paper,
        fontFamily: 'Bahnschrift',
        fontFamilyFallback: const ['Noto Sans', 'Arial'],
        iconTheme: IconThemeData(color: palette.ink),
        textSelectionTheme: TextSelectionThemeData(cursorColor: palette.accent),
      ),
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1440),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // Width describes the available window, not the hardware type.
                  // A narrow desktop window therefore uses the same compact layout.
                  final wide = constraints.maxWidth >= 860;
                  final inset = wide ? 36.0 : 16.0;
                  return ListenableBuilder(
                    listenable: radio,
                    builder: (context, child) {
                      final library = StationDirectory(
                        radio: radio,
                        palette: palette,
                        concept: concept,
                        searchController: searchController,
                      );
                      final player = RadioPlayer(
                        radio: radio,
                        palette: palette,
                        concept: concept,
                        compact: !wide || concept == RadioConcept.nightwatch,
                        expanded: expandedPlayer,
                        onExpand: () =>
                            setState(() => expandedPlayer = !expandedPlayer),
                      );
                      final strip = !wide || concept == RadioConcept.nightwatch;
                      return Padding(
                        padding: EdgeInsets.fromLTRB(inset, 12, inset, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.radio_outlined,
                                  color: palette.accent,
                                  size: 24,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'Nabhavani',
                                    style: TextStyle(
                                      color: palette.ink,
                                      fontSize: wide ? 25 : 21,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.6,
                                    ),
                                  ),
                                ),
                                PopupMenuButton<RadioConcept>(
                                  tooltip: 'Choose interface concept',
                                  initialValue: concept,
                                  onSelected: (value) =>
                                      setState(() => concept = value),
                                  itemBuilder: (context) => RadioConcept.values
                                      .map(
                                        (value) => PopupMenuItem(
                                          value: value,
                                          child: Text(conceptName(value)),
                                        ),
                                      )
                                      .toList(),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 12,
                                      horizontal: 8,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (constraints.maxWidth >= 390)
                                          Text(
                                            conceptName(concept),
                                            style: TextStyle(
                                              color: palette.ink,
                                              fontSize: 13,
                                            ),
                                          ),
                                        Icon(
                                          Icons.expand_more,
                                          color: palette.ink,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: themeLabel,
                                  onPressed: cycleTheme,
                                  icon: Icon(themeIcon, color: palette.ink),
                                ),
                              ],
                            ),
                            Text(
                              'INTERFACE LAB  /  SIMULATED PLAYBACK',
                              style: TextStyle(
                                color: palette.muted,
                                fontSize: 10,
                                letterSpacing: 1.4,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Divider(height: 1, color: palette.rule),
                            const SizedBox(height: 18),
                            Expanded(
                              child: strip
                                  ? ListView(children: [library])
                                  : Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        if (concept ==
                                            RadioConcept.broadcast) ...[
                                          Expanded(
                                            flex: 6,
                                            child: ListView(children: [player]),
                                          ),
                                          const SizedBox(width: 32),
                                          Expanded(
                                            flex: 5,
                                            child: ListView(
                                              children: [library],
                                            ),
                                          ),
                                        ] else ...[
                                          Expanded(
                                            flex: 5,
                                            child: ListView(
                                              children: [library],
                                            ),
                                          ),
                                          const SizedBox(width: 32),
                                          Expanded(
                                            flex: 6,
                                            child: ListView(children: [player]),
                                          ),
                                        ],
                                      ],
                                    ),
                            ),
                            if (strip) ...[
                              const SizedBox(height: 12),
                              // Keep the player visible while the station list scrolls.
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxHeight: constraints.maxHeight * 0.46,
                                ),
                                child: SingleChildScrollView(child: player),
                              ),
                            ],
                            const SizedBox(height: 8),
                            Text(
                              'DESIGN PROTOTYPE  /  NO LIVE AUDIO',
                              style: TextStyle(
                                color: palette.muted,
                                fontSize: 10,
                                letterSpacing: 1.0,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Searchable station list. Highlighting a row never changes the player.
class StationDirectory extends StatelessWidget {
  /// Creates a directory bound to the shared radio state.
  const StationDirectory({
    super.key,
    required this.radio,
    required this.palette,
    required this.concept,
    required this.searchController,
  });

  /// Shared simulated radio state.
  final LabState radio;

  /// Active semantic colour palette.
  final LabPalette palette;

  /// Current visual direction.
  final RadioConcept concept;

  /// Retains search text when switching concepts.
  final TextEditingController searchController;

  @override
  Widget build(BuildContext context) {
    final editorial = concept == RadioConcept.broadcast;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          concept == RadioConcept.receiver ? 'Presets' : 'Stations',
          style: TextStyle(
            color: palette.ink,
            fontSize: 30,
            fontWeight: FontWeight.w600,
            fontFamily: editorial ? 'Georgia' : null,
            fontFamilyFallback: editorial
                ? const ['Noto Serif', 'serif']
                : null,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '${labStations.length} saved stations',
          style: TextStyle(color: palette.muted, fontSize: 13),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: searchController,
          onChanged: radio.search,
          style: TextStyle(color: palette.ink),
          decoration: InputDecoration(
            hintText: 'Find a station',
            hintStyle: TextStyle(color: palette.muted),
            prefixIcon: Icon(Icons.search, color: palette.muted),
            isDense: true,
            enabledBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: palette.rule),
            ),
            focusedBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: palette.accent, width: 2),
            ),
            suffixIcon: radio.query.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    icon: Icon(Icons.close, color: palette.ink),
                    onPressed: () {
                      searchController.clear();
                      radio.search('');
                    },
                  ),
          ),
        ),
        const SizedBox(height: 14),
        if (radio.visibleStations.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'No matching stations.',
              style: TextStyle(color: palette.muted),
            ),
          ),
        for (final station in radio.visibleStations) ...[
          StationLine(
            station: station,
            radio: radio,
            palette: palette,
            concept: concept,
          ),
          Divider(height: 1, color: palette.rule),
        ],
        const SizedBox(height: 15),
        Text(
          'Select a station to browse. Use its tune icon to listen.',
          style: TextStyle(color: palette.muted, fontSize: 12, height: 1.4),
        ),
      ],
    );
  }
}

/// One station row with independent select and tune actions.
class StationLine extends StatelessWidget {
  /// Creates an accessible station row.
  const StationLine({
    super.key,
    required this.station,
    required this.radio,
    required this.palette,
    required this.concept,
  });

  /// Station represented by the row.
  final LabStation station;

  /// Shared radio state.
  final LabState radio;

  /// Active colour palette.
  final LabPalette palette;

  /// Active visual concept.
  final RadioConcept concept;

  @override
  Widget build(BuildContext context) {
    final selected = station.id == radio.selected.id;
    final tuned = station.id == radio.tuned.id;
    final playing = tuned && radio.playing;
    final status = [
      if (selected) 'Selected',
      if (tuned) playing ? 'Playing' : 'Tuned - paused',
    ].join(' / ');
    final label =
        '${station.name}, ${station.region}${status.isEmpty ? '' : ', $status'}';
    return Row(
      children: [
        Container(
          width: 3,
          height: 54,
          color: selected ? palette.accent : Colors.transparent,
        ),
        Expanded(
          child: Semantics(
            selected: selected,
            child: InkWell(
              key: ValueKey('select-${station.id}'),
              onTap: () => radio.select(station),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 12,
                  horizontal: 10,
                ),
                child: Row(
                  children: [
                    if (concept == RadioConcept.receiver) ...[
                      SizedBox(
                        width: 35,
                        child: Text(
                          (labStations.indexOf(station) + 1).toString().padLeft(
                            2,
                            '0',
                          ),
                          style: TextStyle(
                            color: palette.muted,
                            fontFamily: 'monospace',
                            fontSize: 14,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            station.name,
                            style: TextStyle(
                              color: palette.ink,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${station.band}  /  ${station.region}',
                            style: TextStyle(
                              color: palette.muted,
                              fontSize: 12,
                            ),
                          ),
                          if (status.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                status,
                                style: TextStyle(
                                  color: palette.accent,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        IconButton(
          key: ValueKey('tune-${station.id}'),
          tooltip: tuned ? '$label is tuned' : 'Tune to $label',
          icon: Icon(
            tuned ? Icons.check : Icons.play_arrow,
            color: tuned ? palette.accent : palette.ink,
          ),
          onPressed: tuned ? null : () => radio.tune(station),
        ),
      ],
    );
  }
}

/// Independent player showing the tuned station, never the browsed selection.
class RadioPlayer extends StatelessWidget {
  /// Creates an expanded or compact player using the same playback state.
  const RadioPlayer({
    super.key,
    required this.radio,
    required this.palette,
    required this.concept,
    required this.compact,
    required this.expanded,
    required this.onExpand,
  });

  /// Shared radio state.
  final LabState radio;

  /// Active colour palette.
  final LabPalette palette;

  /// Active visual direction.
  final RadioConcept concept;

  /// Whether the player sits below the scrolling directory.
  final bool compact;

  /// Whether additional player information is visible.
  final bool expanded;

  /// Toggles additional information in the compact player.
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    final station = radio.tuned;
    final foreground = palette.playerInk;
    final broadcast = concept == RadioConcept.broadcast;
    final showDetails = !compact || expanded;
    final receiver = concept == RadioConcept.receiver;
    return Container(
      color: palette.player,
      padding: EdgeInsets.all(compact ? 14 : 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                radio.playing
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                size: 13,
                color: foreground,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  radio.playing ? 'NOW PLAYING' : 'PAUSED',
                  style: TextStyle(
                    color: foreground,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.5,
                  ),
                ),
              ),
              if (compact)
                IconButton(
                  tooltip: expanded ? 'Collapse player' : 'Expand player',
                  onPressed: onExpand,
                  icon: Icon(
                    expanded ? Icons.expand_more : Icons.expand_less,
                    color: foreground,
                  ),
                ),
            ],
          ),
          if (!compact && receiver) ...[
            const SizedBox(height: 22),
            // Frequency is static station metadata. No fake signal meter or scale.
            Text(
              station.band,
              style: TextStyle(
                color: foreground,
                fontFamily: 'Consolas',
                fontFamilyFallback: const ['DejaVu Sans Mono', 'monospace'],
                fontSize: 43,
                fontWeight: FontWeight.w400,
                letterSpacing: 1,
              ),
            ),
          ],
          SizedBox(height: compact ? 4 : 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  station.name,
                  key: const ValueKey('now-playing-name'),
                  style: TextStyle(
                    color: foreground,
                    fontSize: compact
                        ? 23
                        : broadcast
                        ? 48
                        : 32,
                    height: 1.12,
                    fontWeight: broadcast ? FontWeight.w400 : FontWeight.w600,
                    fontFamily: broadcast ? 'Georgia' : null,
                    fontFamilyFallback: broadcast
                        ? const ['Noto Serif', 'serif']
                        : null,
                  ),
                ),
              ),
              if (compact) ...[
                const SizedBox(width: 12),
                playbackButton(foreground),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${station.band}  /  ${station.region}',
            style: TextStyle(color: foreground, fontSize: 13, height: 1.3),
          ),
          if (showDetails) ...[
            SizedBox(height: compact ? 12 : 26),
            Text(
              station.kind,
              style: TextStyle(color: foreground, fontSize: 14),
            ),
            const SizedBox(height: 5),
            Text(
              'Live internet radio  /  demonstration',
              style: TextStyle(color: foreground, fontSize: 11),
            ),
          ],
          if (!compact) ...[
            const SizedBox(height: 32),
            Align(
              alignment: Alignment.centerLeft,
              child: playbackButton(foreground),
            ),
          ],
          if (showDetails) ...[
            const SizedBox(height: 12),
            if (receiver) ...[
              Text(
                'AF GAIN  /  VOLUME',
                style: TextStyle(
                  color: foreground,
                  fontSize: 10,
                  letterSpacing: 1.4,
                ),
              ),
              const SizedBox(height: 4),
            ],
            Row(
              children: [
                Icon(
                  radio.volume == 0 ? Icons.volume_off : Icons.volume_up,
                  color: foreground,
                  size: 20,
                ),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: foreground,
                      inactiveTrackColor: foreground.withAlpha(75),
                      thumbColor: foreground,
                      trackHeight: 2,
                    ),
                    child: Slider(
                      value: radio.volume,
                      onChanged: radio.setVolume,
                      semanticFormatterCallback: (value) =>
                          '${(value * 100).round()} percent volume',
                    ),
                  ),
                ),
                SizedBox(
                  width: 38,
                  child: Text(
                    '${(radio.volume * 100).round()}%',
                    textAlign: TextAlign.right,
                    style: TextStyle(color: foreground, fontSize: 12),
                  ),
                ),
              ],
            ),
            if (receiver && !compact)
              Padding(
                padding: const EdgeInsets.only(left: 44, right: 62),
                child: ExcludeSemantics(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (final mark in [0, 25, 50, 75, 100])
                        Column(
                          children: [
                            Container(width: 1, height: 5, color: foreground),
                            const SizedBox(height: 4),
                            Text(
                              '$mark',
                              style: TextStyle(
                                color: foreground,
                                fontSize: 10,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  /// Builds the prototype playback control using the current simulated state.
  Widget playbackButton(Color foreground) {
    return Semantics(
      button: true,
      child: IconButton(
        key: const ValueKey('player-toggle'),
        tooltip: radio.playing ? 'Pause' : 'Play',
        iconSize: compact ? 30 : 46,
        constraints: BoxConstraints.tightFor(
          width: compact ? 52 : 76,
          height: compact ? 52 : 76,
        ),
        style: IconButton.styleFrom(
          backgroundColor: foreground,
          foregroundColor: palette.player,
          shape: const CircleBorder(),
        ),
        onPressed: radio.togglePlayback,
        icon: Icon(radio.playing ? Icons.pause : Icons.play_arrow),
      ),
    );
  }
}
