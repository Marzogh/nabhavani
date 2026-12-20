import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nabhavani/models/radio_station.dart';
import 'package:nabhavani/playback/playback_engine.dart';
import 'package:nabhavani/screens/playback_probe_screen.dart';

/// Records playback commands without loading a native audio library or making
/// network requests. These tests exercise the interface, not live audio.
class RecordingPlaybackEngine implements PlaybackEngine {
  /// Commands in the order that the screen issued them.
  final List<String> commands = [];

  final _playing = StreamController<bool>.broadcast();
  final _buffering = StreamController<bool>.broadcast();
  final _position = StreamController<Duration>.broadcast();
  final _errors = StreamController<String>.broadcast();

  @override
  Stream<bool> get playingChanges => _playing.stream;

  @override
  Stream<bool> get bufferingChanges => _buffering.stream;

  /// Simulates a real change in the native stream cache state.
  void emitBuffering(bool value) => _buffering.add(value);

  @override
  Stream<Duration> get positionChanges => _position.stream;

  @override
  Stream<String> get errors => _errors.stream;

  @override
  Future<void> open(Uri url) async {
    commands.add('open:$url');
    _playing.add(true);
  }

  @override
  Future<void> stop() async {
    commands.add('stop');
    _playing.add(false);
  }

  @override
  Future<void> setVolume(double volume) async {
    commands.add('volume:$volume');
  }

  @override
  Future<void> dispose() async {
    await _playing.close();
    await _buffering.close();
    await _position.close();
    await _errors.close();
  }
}

List<RadioStation> _testStations() {
  return [
    RadioStation(
      id: 'first',
      name: 'First station',
      description: 'Test only',
      streams: [
        RadioStream(
          label: 'Primary',
          url: Uri.parse('https://example.com/first'),
        ),
        RadioStream(
          label: 'Alternative',
          url: Uri.parse('https://example.com/alternative'),
        ),
      ],
    ),
    RadioStation(
      id: 'second',
      name: 'Second station',
      description: 'Test only',
      streams: [
        RadioStream(
          label: 'Primary',
          url: Uri.parse('https://example.com/second'),
        ),
      ],
    ),
  ];
}

Future<void> _showProbe(
  WidgetTester tester,
  RecordingPlaybackEngine engine,
) async {
  // Give the diagnostic screen enough room for the controls in these tests.
  await tester.binding.setSurfaceSize(const Size(1000, 1100));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: PlaybackProbeScreen(stations: _testStations(), engine: engine),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _pressPlay(WidgetTester tester) async {
  await tester.tap(find.text('Play'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'switching stations stops the old stream before opening the new one',
    (tester) async {
      final engine = RecordingPlaybackEngine();
      await _showProbe(tester, engine);
      await _pressPlay(tester);
      await tester.tap(find.widgetWithText(ListTile, 'Second station'));
      await tester.pumpAndSettle();
      await _pressPlay(tester);
      expect(engine.commands, [
        'stop',
        'open:https://example.com/first',
        'stop',
        'open:https://example.com/second',
      ]);
    },
  );

  testWidgets('selecting an alternative uses its URL', (tester) async {
    final engine = RecordingPlaybackEngine();
    await _showProbe(tester, engine);
    await tester.tap(find.text('Alternative'));
    await tester.pumpAndSettle();
    await _pressPlay(tester);
    expect(engine.commands, ['stop', 'open:https://example.com/alternative']);
  });

  testWidgets('invalid URLs never reach the playback engine', (tester) async {
    final engine = RecordingPlaybackEngine();
    await _showProbe(tester, engine);
    await tester.enterText(find.byType(TextField), 'file:///local/audio.mp3');
    await _pressPlay(tester);
    expect(engine.commands, isEmpty);
    expect(find.text('Engine reported an error'), findsOneWidget);
  });

  testWidgets('stop clears the active stream request', (tester) async {
    final engine = RecordingPlaybackEngine();
    await _showProbe(tester, engine);
    await _pressPlay(tester);
    await tester.tap(find.text('Stop'));
    await tester.pumpAndSettle();
    expect(engine.commands, ['stop', 'open:https://example.com/first', 'stop']);
    expect(find.text('Requested URL: None'), findsOneWidget);
  });
}
