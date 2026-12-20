import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nabhavani/models/library_profile.dart';
import 'package:nabhavani/playback/playback_engine.dart';
import 'package:nabhavani/models/receiver_skin.dart';
import 'package:nabhavani/screens/radio_app.dart';
import 'package:nabhavani/windowing/compact_window.dart';
import 'package:nabhavani/widgets/heritage_faceplate.dart';

import 'playback_probe_screen_test.dart' show RecordingPlaybackEngine;
import 'radio_app_test.dart' show settleRadioFrame;
import 'radio_controller_test.dart' show station;

class _RecordingWindow implements CompactWindow {
  final commands = <Object>[];

  @override
  Future<void> collapse(Size size, {required bool alwaysOnTop}) async {
    commands.add(('collapse', size, alwaysOnTop));
  }

  @override
  Future<void> resize(Size size) async {
    commands.add(('resize', size));
  }

  @override
  Future<void> pin(bool enabled) async {
    commands.add(('pin', enabled));
  }

  @override
  Future<void> restore() async {
    commands.add('restore');
  }
}

class _InstrumentedEngine extends RecordingPlaybackEngine
    implements ReceiverInstrumentation {
  final readings = StreamController<ReceiverMeasurements>.broadcast();

  @override
  Stream<ReceiverMeasurements> get measurements => readings.stream;

  @override
  Future<void> dispose() async {
    await readings.close();
    await super.dispose();
  }
}

void main() {
  test(
    'compact preferences survive storage and legacy profiles default safely',
    () {
      final profile = LibraryProfile(stations: [station('First')]);
      profile.receiverSkin = ReceiverSkin.tuningDial;
      profile.compactAlwaysOnTop = true;
      profile.tuningSounds = false;
      profile.mechanicalSounds = false;
      final restored = LibraryProfile.decode(profile.encode());
      expect(restored.receiverSkin, ReceiverSkin.tuningDial);
      expect(restored.compactAlwaysOnTop, isTrue);
      expect(restored.tuningSounds, isFalse);
      expect(restored.mechanicalSounds, isFalse);
      final legacy = profile
          .encode()
          .replaceFirst(',\n  "receiverSkin": "tuningDial"', '')
          .replaceFirst(',\n  "compactAlwaysOnTop": true', '');
      final old = LibraryProfile.decode(legacy);
      expect(old.receiverSkin, ReceiverSkin.controlHead);
      expect(old.compactAlwaysOnTop, isFalse);
    },
  );

  testWidgets(
    'collapse, change skins, pin and restore share one audio session',
    (tester) async {
      final engine = RecordingPlaybackEngine();
      final window = _RecordingWindow();
      final stations = [station('First'), station('Second')];
      final profile = LibraryProfile(stations: stations);
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final ticks = <double>[];
      final staticEvents = <(bool, double)>[];
      List<String> transportCommands() => engine.commands
          .where((command) => command == 'stop' || command.startsWith('open:'))
          .toList();
      await tester.pumpWidget(
        RadioApp(
          stations: stations,
          profile: profile,
          engine: engine,
          compactWindow: window,
          mechanicalSound: (gain) async {
            ticks.add(gain);
          },
          setTuningStatic: (active, gain) async {
            staticEvents.add((active, gain));
            engine.commands.add(active ? 'static:on' : 'static:off');
          },
        ),
      );
      await settleRadioFrame(tester);
      await tester.tap(find.byKey(const Key('receiver-playback')));
      await settleRadioFrame(tester);
      await tester.tap(find.byKey(const Key('compact-mode')));
      await settleRadioFrame(tester);
      expect(window.commands, [
        ('collapse', ReceiverSkin.controlHead.windowSize, false),
      ]);
      expect(transportCommands(), ['stop', 'open:https://example.com/First']);
      staticEvents.clear();
      await tester.tap(find.byTooltip('Next memory'));
      await settleRadioFrame(tester);
      expect(find.text('Second'), findsOneWidget);
      expect(transportCommands(), ['stop', 'open:https://example.com/First']);
      for (final skin in [
        ReceiverSkin.tuningDial,
        ReceiverSkin.modernInstrument,
        ReceiverSkin.heritageFaceplate,
      ]) {
        await tester.tap(find.byTooltip('Receiver skin'));
        await settleRadioFrame(tester);
        await tester.tap(find.text(skin.label));
        await settleRadioFrame(tester);
        expect(profile.receiverSkin, skin);
        expect(window.commands.last, ('resize', skin.windowSize));
        // Allow for ordinary native window decorations.
        await tester.binding.setSurfaceSize(
          Size(skin.windowSize.width - 16, skin.windowSize.height - 45),
        );
        await settleRadioFrame(tester);
        expect(tester.takeException(), isNull);
        expect(find.byTooltip('Pause live radio'), findsOneWidget);
        // The adjustable dial must announce the same memories as its actions.
        if (skin == ReceiverSkin.tuningDial ||
            skin == ReceiverSkin.heritageFaceplate) {
          final dial = tester.widget<Semantics>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is Semantics &&
                  widget.properties.label == 'Memory tuning dial',
            ),
          );
          expect(
            dial.properties.value,
            skin == ReceiverSkin.heritageFaceplate ? 'First' : 'Second',
          );
          expect(
            dial.properties.increasedValue,
            skin == ReceiverSkin.heritageFaceplate ? 'Second' : 'First',
          );
          expect(
            dial.properties.decreasedValue,
            skin == ReceiverSkin.heritageFaceplate ? 'Second' : 'First',
          );
        }
        if (skin == ReceiverSkin.heritageFaceplate) {
          final gain = tester.widget<Semantics>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is Semantics &&
                  widget.properties.label == 'Receiver volume',
            ),
          );
          expect(gain.properties.value, '100%');
          expect(gain.properties.onIncrease, isNull);
          expect(gain.properties.decreasedValue, '95%');
          expect(gain.properties.onDecrease, isNotNull);
        }
        expect(transportCommands(), ['stop', 'open:https://example.com/First']);
      }
      await tester.tap(find.byTooltip('Keep compact window on top'));
      await settleRadioFrame(tester);
      expect(window.commands.last, ('pin', true));
      expect(profile.compactAlwaysOnTop, isTrue);
      // Heritage tunes automatically when the dial moves.
      // The wheel starts at the active station, despite the earlier browse.
      // A small physical rotation must cross a detent, not half a revolution.
      final wheel = tester.getCenter(find.byKey(const Key('heritage-wheel')));
      final gesture = await tester.startGesture(wheel + const Offset(70, 0));
      await gesture.moveTo(wheel + const Offset(68, -18));
      await tester.pump();
      // At 24 positions per turn, approximately fifteen degrees is one step.
      await tester.pump(const Duration(milliseconds: 500));
      expect(transportCommands().last, 'open:https://example.com/First');
      expect(engine.commands.sublist(engine.commands.length - 2), [
        'volume:0.0',
        'static:on',
      ]);
      expect(staticEvents.last, (true, 100.0));
      await gesture.up();
      await settleRadioFrame(tester);
      expect(transportCommands().last, 'open:https://example.com/Second');
      expect(engine.commands.sublist(engine.commands.length - 2), [
        'static:off',
        'volume:100.0',
      ]);
      expect(ticks, [100]);
      expect(staticEvents, [(true, 100.0), (false, 100.0)]);
      await tester.tap(find.byKey(const Key('compact-mode')));
      await settleRadioFrame(tester);
      expect(window.commands.last, 'restore');
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      await settleRadioFrame(tester);
      expect(find.text('Station library'), findsOneWidget);
      expect(transportCommands(), [
        'stop',
        'open:https://example.com/First',
        'stop',
        'open:https://example.com/Second',
      ]);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await settleRadioFrame(tester);
    },
  );
  testWidgets(
    'expanded Heritage uses the same live receiver and directly tunes',
    (tester) async {
      final engine = _InstrumentedEngine();
      final stations = [station('First'), station('Second')];
      final profile = LibraryProfile(stations: stations);
      profile.favourites.add('First'); // A singleton must not trap the dial.
      profile.receiverSkin = ReceiverSkin.heritageFaceplate;
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final ticks = <double>[];
      final staticEvents = <(bool, double)>[];
      List<String> transportCommands() => engine.commands
          .where((command) => command == 'stop' || command.startsWith('open:'))
          .toList();
      await tester.pumpWidget(
        RadioApp(
          stations: stations,
          profile: profile,
          engine: engine,
          mechanicalSound: (gain) async {
            ticks.add(gain);
          },
          setTuningStatic: (active, gain) async {
            staticEvents.add((active, gain));
            engine.commands.add(active ? 'static:on' : 'static:off');
          },
        ),
      );
      await settleRadioFrame(tester);
      await tester.tap(find.byKey(const Key('receiver-playback')));
      await settleRadioFrame(tester);
      await tester.tap(find.byTooltip('Open Receiver'));
      await settleRadioFrame(tester);
      expect(find.byType(HeritageFaceplate), findsOneWidget);
      staticEvents.clear();
      expect(find.text('STREAM'), findsNothing);
      expect(find.text('BROADCAST AUDIO'), findsNothing);
      expect(find.text('MEMORY'), findsNothing);
      expect(find.text('TUNING'), findsOneWidget);
      expect(find.text('BUFFERING'), findsNothing);
      expect(find.text('kHz'), findsOneWidget);
      expect(find.text('MHz'), findsOneWidget);
      expect(find.text('AM'), findsOneWidget);
      expect(find.text('FM'), findsOneWidget);
      expect(find.text('FAVOURITES'), findsOneWidget);
      expect(find.text('ON AIR'), findsOneWidget);
      String? meter(String label) => tester
          .widget<Semantics>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is Semantics && widget.properties.label == label,
            ),
          )
          .properties
          .value;
      expect(meter('Audio level'), 'Unavailable');
      expect(meter('Cache duration'), 'Unavailable');
      engine.readings.add(
        const ReceiverMeasurements(cacheSeconds: 7.5, rmsDbfs: -18),
      );
      await settleRadioFrame(tester);
      expect(meter('Audio level'), '-18.0 dBFS RMS');
      expect(meter('Cache duration'), '7.5 seconds');
      expect(find.byTooltip('Pause live radio'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('receiver-playback')),
          matching: find.byIcon(Icons.play_arrow),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('receiver-playback')),
          matching: find.byIcon(Icons.pause),
        ),
        findsNothing,
      );
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              widget.properties.label == 'Broadcast frequency',
        ),
        findsOneWidget,
      );
      final dial = tester.widget<Semantics>(
        find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              widget.properties.label == 'Memory tuning dial',
        ),
      );
      dial.properties.onIncrease!();
      await settleRadioFrame(tester);
      expect(transportCommands().last, 'open:https://example.com/Second');
      expect(engine.commands.sublist(engine.commands.length - 2), [
        'static:off',
        'volume:100.0',
      ]);
      expect(ticks, [100]);
      expect(staticEvents, [(true, 100.0), (false, 100.0)]);
      // The effect must remain active during a stall, rather than playing a
      // finite burst. No redundant start/stop events are sent while waiting.
      engine.emitBuffering(true);
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(staticEvents.last, (true, 100.0));
      expect(engine.commands.sublist(engine.commands.length - 2), [
        'volume:0.0',
        'static:on',
      ]);
      engine.emitBuffering(false);
      await settleRadioFrame(tester);
      expect(staticEvents, [
        (true, 100.0),
        (false, 100.0),
        (true, 100.0),
        (false, 100.0),
      ]);
      expect(engine.commands.sublist(engine.commands.length - 2), [
        'static:off',
        'volume:100.0',
      ]);
      expect(meter('Audio level'), 'Unavailable');
      expect(meter('Cache duration'), 'Unavailable');
      await tester.tap(find.byKey(const Key('compact-mode')));
      await settleRadioFrame(tester);
      expect(find.byType(HeritageFaceplate), findsOneWidget);
      expect(transportCommands(), [
        'stop',
        'open:https://example.com/First',
        'stop',
        'open:https://example.com/Second',
      ]);
      expect(tester.takeException(), isNull);
      // Exercise the stacked and horizontal arrangements, as well as the
      // preferred compact client width. All fixed legends must remain present.
      for (final width in [320.0, 690.0, 804.0]) {
        await tester.binding.setSurfaceSize(Size(width, 800));
        await settleRadioFrame(tester);
        expect(
          tester.takeException(),
          isNull,
          reason: 'Heritage at $width logical pixels',
        );
        expect(find.text('FAVOURITES'), findsOneWidget);
        expect(find.byTooltip('Previous memory'), findsNothing);
        expect(find.byTooltip('Next memory'), findsNothing);
        expect(find.text('TUNING'), findsOneWidget);
        expect(find.text('ON AIR'), findsOneWidget);
      }
      expect(transportCommands(), [
        'stop',
        'open:https://example.com/First',
        'stop',
        'open:https://example.com/Second',
      ]);
      await tester.pumpWidget(const SizedBox.shrink());
      await settleRadioFrame(tester);
    },
  );

  testWidgets(
    'Heritage bank switch bounds favourites and preserves all station order',
    (tester) async {
      final engine = RecordingPlaybackEngine();
      final stations = List.generate(
        27,
        (index) => station('Station ${index + 1}'),
      );
      final profile = LibraryProfile(stations: stations);
      profile.favourites.addAll(stations.take(26).map((entry) => entry.id));
      profile.receiverSkin = ReceiverSkin.heritageFaceplate;
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        RadioApp(stations: stations, profile: profile, engine: engine),
      );
      await settleRadioFrame(tester);
      await tester.tap(find.byTooltip('Open Receiver'));
      await settleRadioFrame(tester);
      Semantics dial() => tester.widget<Semantics>(
        find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              widget.properties.label == 'Memory tuning dial',
        ),
      );
      expect(dial().properties.value, 'Station 1');
      expect(dial().properties.onDecrease, isNull);
      for (var i = 1; i < 24; i++) {
        dial().properties.onIncrease!();
        await tester.pump();
      }
      expect(dial().properties.value, 'Station 24');
      expect(dial().properties.onIncrease, isNull);
      expect(profile.favourites.length, 26);
      await settleRadioFrame(tester);
      await tester.tap(find.byTooltip('Station bank'));
      await settleRadioFrame(tester);
      expect(dial().properties.increasedValue, 'Station 25');
      for (var i = 0; i < 4; i++) {
        dial().properties.onIncrease!();
        await tester.pump();
      }
      expect(dial().properties.value, 'Station 1');
      expect(dial().properties.decreasedValue, 'Station 27');
      await settleRadioFrame(tester);
      await tester.tap(find.byKey(const Key('compact-mode')));
      await settleRadioFrame(tester);
      expect(dial().properties.decreasedValue, 'Station 27');
      expect(profile.stations.length, 27);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await settleRadioFrame(tester);
    },
  );
}
