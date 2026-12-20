import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart';

import '../controllers/radio_controller.dart';

/// Persistent control head shared by the full and compact application layouts.
/// It reads the same controller as the library, so no second player is created.
class ReceiverStrip extends StatelessWidget {
  /// Creates the control head and its view-switching actions.
  const ReceiverStrip({
    super.key,
    required this.radio,
    required this.onCompact,
    required this.onExpand,
    this.compact = false,
  });

  /// The existing live receiver session.
  final RadioController radio;

  /// Switch between the full application and the compact view.
  final VoidCallback onCompact;

  /// Open the expanded Receiver workspace.
  final VoidCallback onExpand;

  /// Whether the control head is currently the entire application view.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final station = radio.activeStation;
    final colors = Theme.of(context).colorScheme;
    final foreground = colors.onInverseSurface;
    final accent = colors.inversePrimary;
    return ColoredBox(
      color: colors.inverseSurface,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final identity = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'NOW PLAYING  /  ${radio.status.toUpperCase()}',
                  style: TextStyle(
                    color: accent,
                    fontSize: 10,
                    letterSpacing: 1.6,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  station?.name ?? 'Choose a station',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: foreground,
                    fontSize: 20,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  station?.frequency.isNotEmpty == true
                      ? station!.frequency
                      : (station?.description ?? 'No station tuned'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: foreground.withValues(alpha: .82),
                    fontSize: 12,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            );
            // A requested stream may still be waiting for its first audio.
            final waitingForAudio =
                radio.hasRequest && !radio.isPlaying && radio.error == null;
            final play = IconButton.filled(
              key: const Key('receiver-playback'),
              style: IconButton.styleFrom(
                backgroundColor: accent,
                foregroundColor: colors.inverseSurface,
                minimumSize: const Size(48, 48),
              ),
              tooltip: radio.isPlaying
                  ? 'Pause live radio'
                  : waitingForAudio
                  ? 'Stop waiting for audio'
                  : 'Play live radio',
              onPressed:
                  radio.isBusy ||
                      (station == null && radio.selectedStation == null)
                  ? null
                  : waitingForAudio
                  ? radio.pause
                  : radio.togglePlayback,
              icon: Icon(
                radio.isPlaying
                    ? Icons.pause
                    : waitingForAudio
                    ? Icons.stop
                    : Icons.play_arrow,
                size: 29,
              ),
            );
            final mute = IconButton(
              tooltip: radio.volume == 0 ? 'Unmute' : 'Mute',
              color: foreground,
              icon: Icon(
                radio.volume == 0 ? Icons.volume_off : Icons.volume_up,
              ),
              onPressed: radio.toggleMute,
            );
            final volumeScale = _VolumeScale(
              radio: radio,
              foreground: foreground,
              accent: accent,
            );
            // The wide receiver has room for a dedicated volume scale.
            final volume = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                mute,
                SizedBox(width: 142, child: volumeScale),
              ],
            );
            final views = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!compact)
                  IconButton(
                    tooltip: 'Open Receiver',
                    color: foreground,
                    onPressed: onExpand,
                    icon: const Icon(Icons.radio),
                  ),
                IconButton(
                  key: const Key('compact-mode'),
                  tooltip: compact ? 'Restore application' : 'Compact player',
                  color: foreground,
                  onPressed: onCompact,
                  icon: Icon(
                    compact ? Icons.open_in_full : Icons.close_fullscreen,
                  ),
                ),
              ],
            );
            if (constraints.maxWidth < 660) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(child: identity),
                      views,
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      play,
                      const SizedBox(width: 12),
                      mute,
                      // Use the remaining width instead of reserving a fixed scale.
                      Expanded(child: volumeScale),
                    ],
                  ),
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: identity),
                play,
                const SizedBox(width: 24),
                volume,
                const SizedBox(width: 12),
                views,
              ],
            );
          },
        ),
      ),
    );
  }
}

/// A real volume slider with discrete ticks and mouse-wheel adjustment.
class _VolumeScale extends StatelessWidget {
  const _VolumeScale({
    required this.radio,
    required this.foreground,
    required this.accent,
  });
  final RadioController radio;
  final Color foreground;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerSignal: (event) {
        if (event is PointerScrollEvent) {
          radio.setVolume(radio.volume + (event.scrollDelta.dy < 0 ? 5 : -5));
        }
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: accent,
              inactiveTrackColor: foreground.withValues(alpha: .25),
              thumbColor: accent,
              activeTickMarkColor: foreground,
              inactiveTickMarkColor: foreground.withValues(alpha: .65),
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            ),
            child: Semantics(
              label: 'Receiver volume',
              child: Slider(
                value: radio.volume,
                min: 0,
                max: 100,
                divisions: 100,
                label: '${radio.volume.round()}%',
                onChanged: radio.setVolume,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
