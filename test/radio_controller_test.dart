import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nabhavani/controllers/radio_controller.dart';
import 'package:nabhavani/models/radio_station.dart';

import 'playback_probe_screen_test.dart' show RecordingPlaybackEngine;

/// Creates a station with a non-networked test engine URL.
RadioStation station(String id) => RadioStation(
  id: id,
  name: id,
  description: 'Unit test station',
  streams: [
    RadioStream(label: 'Primary', url: Uri.parse('https://example.com/$id')),
  ],
);

void main() {
  test('browsing does not change the active receiver', () async {
    final engine = RecordingPlaybackEngine();
    final first = station('First');
    final second = station('Second');
    final radio = RadioController(stations: [first, second], engine: engine);
    addTearDown(radio.dispose);
    await radio.tuneSelected();
    await Future<void>.delayed(Duration.zero);
    expect(radio.isPlaying, isTrue);
    radio.selectStation(second);
    expect(radio.activeStation, first);
    expect(radio.selectedStation, second);
    expect(radio.dialStation, first);
    expect(engine.commands, ['stop', 'open:https://example.com/First']);
    await radio.togglePlayback();
    expect(radio.isPlaying, isFalse);
    await radio.togglePlayback();
    expect(radio.activeStation, first);
    expect(engine.commands.last, 'open:https://example.com/First');
  });

  test('tuning explicitly changes the active station', () async {
    final engine = RecordingPlaybackEngine();
    final first = station('First');
    final second = station('Second');
    final radio = RadioController(stations: [first, second], engine: engine);
    addTearDown(radio.dispose);
    await radio.tuneSelected();
    radio.selectStation(second);
    await radio.tuneSelected();
    expect(radio.activeStation, second);
    expect(engine.commands, [
      'stop',
      'open:https://example.com/First',
      'stop',
      'open:https://example.com/Second',
    ]);
  });

  testWidgets('rapid rotary tuning opens only the final memory', (
    tester,
  ) async {
    final engine = RecordingPlaybackEngine();
    final first = station('First');
    final second = station('Second');
    final third = station('Third');
    final radio = RadioController(
      stations: [first, second, third],
      engine: engine,
    );
    await radio.tuneSelected();
    radio.setDialMoving(true);
    radio.tuneFromDial(second);
    radio.tuneFromDial(third);
    expect(radio.isAcquiring, isTrue);
    await tester.pump(const Duration(milliseconds: 500));
    expect(radio.activeStation, first);
    expect(radio.isAcquiring, isTrue);
    radio.setDialMoving(false);
    expect(radio.selectedStation, third);
    expect(radio.dialStation, third);
    expect(radio.activeStation, first);
    // An inspector click must neither move the rotary scale nor cancel tuning.
    radio.selectStation(second);
    expect(radio.dialStation, third);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump();
    expect(radio.activeStation, third);
    expect(radio.dialStation, third);
    expect(radio.selectedStation, second);
    expect(engine.commands, [
      'stop',
      'open:https://example.com/First',
      'stop',
      'open:https://example.com/Third',
    ]);
    expect(radio.isAcquiring, isFalse);
    radio.dispose();
  });

  test(
    'broadcast stays muted until the asynchronous static stop completes',
    () async {
      final engine = RecordingPlaybackEngine();
      final radio = RadioController(
        stations: [station('First')],
        engine: engine,
      );
      addTearDown(radio.dispose);
      await radio.tuneSelected();
      final stopStatic = Completer<void>();
      final startStatic = Completer<void>();
      Future<void> effect(bool active, double gain) async {
        engine.commands.add(active ? 'static:on' : 'static:off');
        if (active) {
          startStatic.complete();
        } else {
          await stopStatic.future;
        }
      }

      await radio.synchronizeTuningAudio(
        silence: true,
        staticActive: true,
        gain: 100,
        effect: effect,
      );
      await startStatic.future;
      expect(engine.commands.sublist(engine.commands.length - 2), [
        'volume:0.0',
        'static:on',
      ]);
      await radio.setVolume(37);
      expect(radio.volume, 37);
      expect(engine.commands.last, 'static:on');
      final handover = radio.synchronizeTuningAudio(
        silence: false,
        staticActive: false,
        gain: 37,
        effect: effect,
      );
      await Future<void>.delayed(Duration.zero);
      expect(engine.commands.last, 'static:off');
      stopStatic.complete();
      await handover;
      expect(engine.commands.last, 'volume:37.0');
    },
  );

  test('mute restores the previous volume', () async {
    final engine = RecordingPlaybackEngine();
    final radio = RadioController(stations: [station('First')], engine: engine);
    addTearDown(radio.dispose);
    await radio.setVolume(37);
    await radio.toggleMute();
    await radio.toggleMute();
    expect(radio.volume, 37);
    expect(engine.commands, ['volume:37.0', 'volume:0.0', 'volume:37.0']);
  });

  test(
    'editing and deleting the active station does not retune the receiver',
    () async {
      final engine = RecordingPlaybackEngine();
      final first = station('First');
      final radio = RadioController(stations: [first], engine: engine);
      addTearDown(radio.dispose);
      await radio.tuneSelected();
      radio.replaceStations([station('First')]);
      expect(radio.activeStation, same(first));
      radio.replaceStations([]);
      expect(radio.selectedStation, isNull);
      expect(radio.activeStation, same(first));
      expect(engine.commands, ['stop', 'open:https://example.com/First']);
      await radio.pause();
      expect(radio.activeStation, isNull);
      await radio.togglePlayback();
      expect(engine.commands, [
        'stop',
        'open:https://example.com/First',
        'stop',
      ]);
    },
  );

  test('saved mute restores the previous volume', () async {
    final engine = RecordingPlaybackEngine();
    final radio = RadioController(stations: [], engine: engine);
    addTearDown(radio.dispose);
    await radio.restoreVolume(0, 37);
    expect(radio.volume, 0);
    await radio.toggleMute();
    expect(radio.volume, 37);
    expect(engine.commands, ['volume:0.0', 'volume:37.0']);
  });
}
