import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/radio_controller.dart';
import '../models/radio_station.dart';
import '../models/receiver_skin.dart';
import 'heritage_faceplate.dart';

/// A compact presentation of the existing live receiver. It owns no audio
/// resources and never starts a stream merely because the skin changes.
class CompactReceiver extends StatelessWidget {
  /// Supplies the shared controller, preferences and native window actions.
  const CompactReceiver({
    super.key,
    required this.radio,
    required this.skin,
    required this.favourites,
    required this.onSkin,
    required this.onRestore,
    required this.pinned,
    required this.onPin,
    required this.canPin,
    this.expanded = false,
    required this.onDialTune,
    this.heritageBank,
    this.onHeritageBank,
  });

  /// Single receiver shared with the full application.
  final RadioController radio;

  /// Selected compact composition.
  final ReceiverSkin skin;

  /// Favourite station identifiers used as the initial memory bank.
  final Set<String> favourites;

  /// Changes the presentation and its preferred native dimensions.
  final ValueChanged<ReceiverSkin> onSkin;

  /// Returns to the full application.
  final VoidCallback onRestore;

  /// Current compact always-on-top preference.
  final bool pinned;

  /// Changes the compact window pin preference.
  final VoidCallback onPin;

  /// Whether a desktop window adapter is available.
  final bool canPin;

  /// True for the full Receiver workspace rather than the native mini-player.
  final bool expanded;

  /// Direct tuning action shared by the two rotary receiver designs.
  final ValueChanged<RadioStation> onDialTune;

  /// Session preference for the Heritage mechanical bank selector.
  final bool? heritageBank;

  /// Shares the selector position across the two Heritage presentations.
  final ValueChanged<bool>? onHeritageBank;

  List<RadioStation> get _memories {
    final preferred = radio.stations
        .where((station) => favourites.contains(station.id))
        .toList();
    return preferred.isEmpty ? radio.stations : preferred;
  }

  @override
  Widget build(BuildContext context) {
    if (skin == ReceiverSkin.heritageFaceplate) {
      return HeritageFaceplate(
        radio: radio,
        memories: _memories,
        favouritesOnly: _memories.any(
          (station) => favourites.contains(station.id),
        ),
        bankPreference: heritageBank,
        onBankPreference: onHeritageBank,
        onSkin: onSkin,
        onRestore: onRestore,
        pinned: pinned,
        onPin: onPin,
        canPin: canPin,
        expanded: expanded,
        onDialTune: onDialTune,
      );
    }
    final colors = Theme.of(context).colorScheme;
    return ColoredBox(
      color: colors.inverseSurface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'NABHAVANI',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      letterSpacing: 2.4,
                      color: colors.onInverseSurface,
                    ),
                  ),
                ),
                PopupMenuButton<ReceiverSkin>(
                  tooltip: 'Receiver skin',
                  initialValue: skin,
                  onSelected: onSkin,
                  icon: Icon(Icons.tune, color: colors.onInverseSurface),
                  itemBuilder: (context) => [
                    for (final style in ReceiverSkin.values)
                      PopupMenuItem(value: style, child: Text(style.label)),
                  ],
                ),
                if (canPin)
                  IconButton(
                    tooltip: pinned
                        ? 'Unpin compact window'
                        : 'Keep compact window on top',
                    onPressed: onPin,
                    color: pinned
                        ? colors.inversePrimary
                        : colors.onInverseSurface,
                    icon: Icon(
                      pinned ? Icons.push_pin : Icons.push_pin_outlined,
                    ),
                  ),
                IconButton(
                  key: const Key('compact-mode'),
                  tooltip: expanded ? 'Compact player' : 'Restore application',
                  onPressed: onRestore,
                  color: colors.onInverseSurface,
                  icon: Icon(
                    expanded ? Icons.close_fullscreen : Icons.open_in_full,
                  ),
                ),
              ],
            ),
            Divider(color: colors.onInverseSurface.withValues(alpha: .22)),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, constraints) {
                final narrow = constraints.maxWidth < 440;
                final identity = _Identity(
                  radio: radio,
                  large: skin == ReceiverSkin.modernInstrument,
                );
                final controls = _CompactControls(radio: radio);
                final memory = _MemorySelector(
                  radio: radio,
                  stations: _memories,
                  onDialTune: skin == ReceiverSkin.tuningDial
                      ? onDialTune
                      : null,
                );
                // Each skin arranges the same operational parts differently.
                switch (skin) {
                  case ReceiverSkin.controlHead:
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (narrow) ...[
                          identity,
                          controls,
                        ] else
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(child: identity),
                              const SizedBox(width: 16),
                              SizedBox(width: 220, child: controls),
                            ],
                          ),
                        const SizedBox(height: 8),
                        Divider(
                          color: colors.onInverseSurface.withValues(alpha: .22),
                        ),
                        memory,
                      ],
                    );
                  case ReceiverSkin.tuningDial:
                    final dial = _MemoryDial(
                      radio: radio,
                      stations: _memories,
                      onDialTune: onDialTune,
                    );
                    final readout = Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        identity,
                        const SizedBox(height: 8),
                        memory,
                        controls,
                      ],
                    );
                    if (narrow) {
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [dial, readout],
                      );
                    }
                    return Row(
                      children: [
                        SizedBox(width: 204, child: dial),
                        const SizedBox(width: 18),
                        Expanded(child: readout),
                      ],
                    );
                  case ReceiverSkin.heritageFaceplate:
                    // Handled before the shared compact layout above.
                    return const SizedBox.shrink();
                  case ReceiverSkin.modernInstrument:
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        identity,
                        const SizedBox(height: 10),
                        controls,
                        Divider(
                          color: colors.onInverseSurface.withValues(alpha: .22),
                        ),
                        memory,
                      ],
                    );
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _Identity extends StatelessWidget {
  const _Identity({required this.radio, required this.large});
  final RadioController radio;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final station = radio.activeStation;
    final frequency = station?.frequency ?? '';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'NOW PLAYING  /  ${radio.status.toUpperCase()}',
          maxLines: 2,
          style: TextStyle(
            color: colors.inversePrimary,
            fontSize: 10,
            letterSpacing: 1.4,
          ),
        ),
        const SizedBox(height: 5),
        if (large && frequency.isNotEmpty)
          Text(
            frequency,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.inversePrimary,
              fontSize: 34,
              fontWeight: FontWeight.w400,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        Text(
          station?.name ?? 'Choose a station',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: colors.onInverseSurface,
            fontSize: large ? 24 : 20,
            fontWeight: FontWeight.w500,
          ),
        ),
        if (!large || frequency.isEmpty)
          Text(
            frequency.isNotEmpty
                ? frequency
                : station?.description ?? 'No station tuned',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.onInverseSurface.withValues(alpha: .8),
              fontFeatures: const [FontFeature.tabularFigures()],
              fontSize: 13,
            ),
          ),
      ],
    );
  }
}

class _CompactControls extends StatelessWidget {
  const _CompactControls({required this.radio});
  final RadioController radio;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final waiting = radio.hasRequest && !radio.isPlaying && radio.error == null;
    return Row(
      children: [
        IconButton.filled(
          key: const Key('receiver-playback'),
          style: IconButton.styleFrom(
            backgroundColor: colors.inversePrimary,
            foregroundColor: colors.inverseSurface,
          ),
          tooltip: radio.isPlaying
              ? 'Pause live radio'
              : waiting
              ? 'Stop waiting for audio'
              : 'Play live radio',
          onPressed:
              radio.isBusy ||
                  (radio.activeStation == null && radio.selectedStation == null)
              ? null
              : waiting
              ? radio.pause
              : radio.togglePlayback,
          icon: Icon(
            radio.isPlaying
                ? Icons.pause
                : waiting
                ? Icons.stop
                : Icons.play_arrow,
            size: 27,
          ),
        ),
        IconButton(
          tooltip: radio.volume == 0 ? 'Unmute' : 'Mute',
          color: colors.onInverseSurface,
          icon: Icon(radio.volume == 0 ? Icons.volume_off : Icons.volume_up),
          onPressed: radio.toggleMute,
        ),
        Expanded(
          child: Listener(
            onPointerSignal: (event) {
              if (event is PointerScrollEvent) {
                GestureBinding.instance.pointerSignalResolver.register(event, (
                  _,
                ) {
                  radio.setVolume(
                    radio.volume + (event.scrollDelta.dy < 0 ? 5 : -5),
                  );
                });
              }
            },
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: colors.inversePrimary,
                inactiveTrackColor: colors.onInverseSurface.withValues(
                  alpha: .25,
                ),
                thumbColor: colors.inversePrimary,
                trackHeight: 3,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
              ),
              child: Semantics(
                label: 'Receiver volume',
                child: Slider(
                  value: radio.volume,
                  max: 100,
                  divisions: 100,
                  label: '${radio.volume.round()}%',
                  onChanged: radio.setVolume,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

void _stepMemory(
  RadioController radio,
  List<RadioStation> stations,
  int direction, [
  ValueChanged<RadioStation>? tune,
]) {
  if (stations.isEmpty) {
    return;
  }
  final current = stations.indexWhere(
    (station) => station.id == radio.selectedStation?.id,
  );
  final next = current < 0
      ? (direction > 0 ? 0 : stations.length - 1)
      : (current + direction) % stations.length;
  if (tune == null) {
    radio.selectStation(stations[next]);
  } else {
    tune(stations[next]);
  }
}

class _MemorySelector extends StatelessWidget {
  const _MemorySelector({
    required this.radio,
    required this.stations,
    this.onDialTune,
  });
  final ValueChanged<RadioStation>? onDialTune;
  final RadioController radio;
  final List<RadioStation> stations;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final selected = radio.selectedStation;
    return Row(
      children: [
        IconButton(
          tooltip: 'Previous memory',
          color: colors.onInverseSurface,
          onPressed: stations.isEmpty
              ? null
              : () => _stepMemory(radio, stations, -1, onDialTune),
          icon: const Icon(Icons.chevron_left),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'SELECTED MEMORY',
                style: TextStyle(
                  color: colors.inversePrimary,
                  fontSize: 9,
                  letterSpacing: 1.1,
                ),
              ),
              Text(
                selected?.name ?? 'No stations',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: colors.onInverseSurface, fontSize: 13),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Next memory',
          color: colors.onInverseSurface,
          onPressed: stations.isEmpty
              ? null
              : () => _stepMemory(radio, stations, 1, onDialTune),
          icon: const Icon(Icons.chevron_right),
        ),
        if (onDialTune == null)
          IconButton(
            tooltip: 'Tune selected memory',
            color: colors.inversePrimary,
            onPressed: selected == null || radio.isBusy
                ? null
                : radio.tuneSelected,
            icon: const Icon(Icons.play_arrow),
          ),
      ],
    );
  }
}

class _MemoryDial extends StatefulWidget {
  const _MemoryDial({
    required this.radio,
    required this.stations,
    required this.onDialTune,
  });
  final ValueChanged<RadioStation> onDialTune;
  final RadioController radio;
  final List<RadioStation> stations;

  @override
  State<_MemoryDial> createState() => _MemoryDialState();
}

class _MemoryDialState extends State<_MemoryDial> {
  double _partialRotation = 0;
  double _rotation = 0;
  double? _previousAngle;
  static const _detent = math.pi / 12;

  double? _pointerAngle(Offset position) {
    final delta = position - const Offset(95, 95);
    // Ignore the centre, where a tiny movement can create a large angle jump.
    if (delta.distance < 18) {
      return null;
    }
    return math.atan2(delta.dy, delta.dx);
  }

  void _endDrag() {
    setState(() {
      _previousAngle = null;
      _partialRotation = 0;
    });
  }

  void _step(int direction) {
    if (widget.stations.isEmpty) {
      return;
    }
    setState(() => _rotation += direction * _detent);
    _stepMemory(widget.radio, widget.stations, direction, widget.onDialTune);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final index = widget.stations.indexWhere(
      (station) => station.id == widget.radio.selectedStation?.id,
    );
    // Announce the same destination that a physical turn of the dial selects.
    String? memoryAfterStep(int direction) {
      final count = widget.stations.length;
      if (count == 0) {
        return null;
      }
      final next = index < 0
          ? (direction > 0 ? 0 : count - 1)
          : (index + direction) % count;
      return widget.stations[next].name;
    }

    return Center(
      child: SizedBox(
        width: 190,
        height: 190,
        child: Semantics(
          label: 'Memory tuning dial',
          value: widget.radio.selectedStation?.name ?? 'No stations',
          increasedValue: memoryAfterStep(1),
          decreasedValue: memoryAfterStep(-1),
          onIncrease: widget.stations.isEmpty ? null : () => _step(1),
          onDecrease: widget.stations.isEmpty ? null : () => _step(-1),
          child: Focus(
            onKeyEvent: (node, event) {
              if (event is KeyDownEvent &&
                  (event.logicalKey == LogicalKeyboardKey.arrowRight ||
                      event.logicalKey == LogicalKeyboardKey.arrowUp)) {
                _step(1);
                return KeyEventResult.handled;
              }
              if (event is KeyDownEvent &&
                  (event.logicalKey == LogicalKeyboardKey.arrowLeft ||
                      event.logicalKey == LogicalKeyboardKey.arrowDown)) {
                _step(-1);
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: Listener(
              onPointerSignal: (event) {
                if (event is PointerScrollEvent && event.scrollDelta.dy != 0) {
                  GestureBinding.instance.pointerSignalResolver.register(
                    event,
                    (_) {
                      _step(event.scrollDelta.dy < 0 ? 1 : -1);
                    },
                  );
                }
              },
              child: GestureDetector(
                onPanStart: (details) {
                  _previousAngle = _pointerAngle(details.localPosition);
                  _partialRotation = 0;
                },
                onPanUpdate: (details) {
                  final angle = _pointerAngle(details.localPosition);
                  final previous = _previousAngle;
                  _previousAngle = angle;
                  if (angle == null || previous == null) {
                    return;
                  }
                  // Normalize the angular change across the -pi/+pi boundary.
                  final change =
                      (angle - previous + math.pi) % (2 * math.pi) - math.pi;
                  _partialRotation += change;
                  while (_partialRotation.abs() >= _detent) {
                    final direction = _partialRotation > 0 ? 1 : -1;
                    _partialRotation -= direction * _detent;
                    _step(direction);
                  }
                  setState(() {});
                },
                onPanEnd: (_) => _endDrag(),
                onPanCancel: _endDrag,
                child: SizedBox(
                  width: 190,
                  height: 190,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: _rotation + _partialRotation),
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 90),
                    builder: (context, angle, child) => CustomPaint(
                      painter: _DialPainter(
                        angle: angle,
                        foreground: colors.onInverseSurface,
                        accent: colors.inversePrimary,
                      ),
                      child: child,
                    ),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'MEMORY',
                            style: TextStyle(
                              color: colors.onInverseSurface,
                              fontSize: 10,
                              letterSpacing: 2,
                            ),
                          ),
                          Text(
                            index < 0 ? '·' : '${index + 1}'.padLeft(2, '0'),
                            style: TextStyle(
                              color: colors.inversePrimary,
                              fontSize: 38,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          Text(
                            '${widget.stations.length} presets',
                            style: TextStyle(
                              color: colors.onInverseSurface,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DialPainter extends CustomPainter {
  const _DialPainter({
    required this.angle,
    required this.foreground,
    required this.accent,
  });
  final double angle;
  final Color foreground;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = math.min(size.width, size.height) / 2 - 13;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawCircle(
      center,
      radius,
      paint..color = foreground.withValues(alpha: .25),
    );
    // Tick positions rotate with the dial. The index pointer remains fixed.
    for (var tick = 0; tick < 48; tick++) {
      final theta = tick * math.pi / 24 + angle;
      final vector = Offset(math.cos(theta), math.sin(theta));
      final major = tick % 4 == 0;
      canvas.drawLine(
        center + vector * radius,
        center + vector * (radius - (major ? 12 : 6)),
        paint
          ..color = foreground.withValues(alpha: major ? .85 : .45)
          ..strokeWidth = major ? 1.5 : 1,
      );
    }
    canvas.drawLine(
      center - Offset(0, radius + 10),
      center - Offset(0, radius - 3),
      paint
        ..color = accent
        ..strokeWidth = 3,
    );
  }

  @override
  bool shouldRepaint(covariant _DialPainter oldDelegate) =>
      oldDelegate.angle != angle ||
      oldDelegate.foreground != foreground ||
      oldDelegate.accent != accent;
}
