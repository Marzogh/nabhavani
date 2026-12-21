import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nabhavani/discover/discover_catalogue.dart';
import 'package:nabhavani/screens/radio_app.dart';
import 'package:nabhavani/models/library_profile.dart';
import 'package:nabhavani/storage/profile_store.dart';

import 'playback_probe_screen_test.dart' show RecordingPlaybackEngine;
import 'radio_controller_test.dart' show station;

/// A live indicator never settles. Advance enough frames for gestures and
/// ordinary Material transitions, rather than waiting for all animation to end.
Future<void> settleRadioFrame(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
}

void main() {
  testWidgets('compact view retains the live receiver', (tester) async {
    final engine = RecordingPlaybackEngine();
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      RadioApp(stations: [station('First'), station('Second')], engine: engine),
    );
    await settleRadioFrame(tester);
    await tester.tap(find.byKey(const Key('receiver-playback')));
    await settleRadioFrame(tester);
    expect(find.byTooltip('Pause live radio'), findsOneWidget);
    expect(find.byTooltip('Pause First'), findsWidgets);
    expect(find.byTooltip('Tune Second'), findsOneWidget);
    expect(find.text('AF GAIN'), findsNothing);
    await tester.tap(find.text('Second'));
    // Let desktop double-click recognition resolve the single click.
    await tester.pump(const Duration(milliseconds: 300));
    await settleRadioFrame(tester);
    expect(find.text('SELECTED STATION'), findsOneWidget);
    expect(engine.commands, ['stop', 'open:https://example.com/First']);
    await tester.tap(find.byKey(const Key('compact-mode')));
    await settleRadioFrame(tester);
    expect(find.text('Station library'), findsNothing);
    expect(find.text('First'), findsOneWidget);
    expect(find.byTooltip('Pause live radio'), findsOneWidget);
    await tester.tap(find.byKey(const Key('compact-mode')));
    await settleRadioFrame(tester);
    expect(find.text('Station library'), findsOneWidget);
    expect(engine.commands, ['stop', 'open:https://example.com/First']);
    await tester.pumpWidget(const SizedBox.shrink());
    await settleRadioFrame(tester);
  });

  for (final width in [320.0, 390.0]) {
    testWidgets('narrow window can browse and tune stations at $width pixels', (
      tester,
    ) async {
      final engine = RecordingPlaybackEngine();
      await tester.binding.setSurfaceSize(Size(width, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        RadioApp(
          stations: [station('First'), station('Second')],
          engine: engine,
        ),
      );
      await settleRadioFrame(tester);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Second'));
      await settleRadioFrame(tester);
      expect(find.text('SELECTED STATION'), findsOneWidget);
      expect(find.text('Second'), findsOneWidget);
      expect(engine.commands, isEmpty);
      final tune = find.byKey(const Key('tune-selected'));
      expect(tune, findsOneWidget);
      await tester.ensureVisible(tune);
      await tester.tap(tune);
      await settleRadioFrame(tester);
      expect(engine.commands.last, 'open:https://example.com/Second');
      expect(find.byTooltip('Pause live radio'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Back to stations'));
      await settleRadioFrame(tester);
      expect(find.text('Station library'), findsOneWidget);
      expect(engine.commands, ['stop', 'open:https://example.com/Second']);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await settleRadioFrame(tester);
    });
  }
  testWidgets(
    'station sorting and row transport are independent of selection',
    (tester) async {
      final engine = RecordingPlaybackEngine();
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        RadioApp(
          stations: [station('First'), station('Second')],
          engine: engine,
        ),
      );
      await settleRadioFrame(tester);
      await tester.tap(find.byTooltip('Sort stations'));
      await settleRadioFrame(tester);
      await tester.tap(find.text('Name Z-A'));
      await settleRadioFrame(tester);
      expect(
        tester.getTopLeft(find.text('Second').first).dy,
        lessThan(tester.getTopLeft(find.text('First').first).dy),
      );
      // The row tunes Second but leaves First open in the inspector.
      await tester.tap(find.byTooltip('Tune Second'));
      await settleRadioFrame(tester);
      expect(engine.commands.last, 'open:https://example.com/Second');
      expect(find.byKey(const Key('tune-selected')), findsOneWidget);
      expect(find.text('First'), findsNWidgets(2));
      await tester.tap(find.byTooltip('Pause Second'));
      await settleRadioFrame(tester);
      expect(engine.commands.last, 'stop');
      expect(find.byTooltip('Play live radio'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await settleRadioFrame(tester);
    },
  );

  testWidgets('short and resized windows retain playback without layout errors', (
    tester,
  ) async {
    final engine = RecordingPlaybackEngine();
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      RadioApp(stations: [station('First'), station('Second')], engine: engine),
    );
    await settleRadioFrame(tester);
    await tester.tap(find.byKey(const Key('receiver-playback')));
    await settleRadioFrame(tester);

    // Cross both width breakpoints and the short-window presentation boundary.
    for (final size in const [
      Size(1280, 250),
      Size(1130, 320),
      Size(1024, 280),
      Size(850, 250),
      Size(849, 360),
      Size(660, 360),
      Size(390, 360),
      Size(390, 250),
      Size(320, 200),
      Size(1280, 800),
    ]) {
      await tester.binding.setSurfaceSize(size);
      await settleRadioFrame(tester);
      expect(tester.takeException(), isNull, reason: 'Layout at $size');
      expect(find.byTooltip('Pause live radio'), findsOneWidget);
      expect(engine.commands, ['stop', 'open:https://example.com/First']);
    }

    // Discover has its own scrollable heading and must also fit a short window.
    await tester.tap(find.text('Discover'));
    await settleRadioFrame(tester);
    await tester.binding.setSurfaceSize(const Size(900, 250));
    await settleRadioFrame(tester);
    expect(tester.takeException(), isNull);
    expect(find.byTooltip('Pause live radio'), findsOneWidget);
    expect(engine.commands, ['stop', 'open:https://example.com/First']);
    await tester.pumpWidget(const SizedBox.shrink());
    await settleRadioFrame(tester);
  });

  testWidgets(
    'Discover additions are saved without interrupting the receiver',
    (tester) async {
      final engine = RecordingPlaybackEngine();
      final first = station('First');
      final second = station('Second');
      final store = _MemoryProfileStore();
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        RadioApp(
          stations: [first],
          catalogue: DiscoverCatalogue(stations: [first, second]),
          store: store,
          engine: engine,
        ),
      );
      await settleRadioFrame(tester);
      await tester.tap(find.byKey(const Key('receiver-playback')));
      await settleRadioFrame(tester);
      await tester.tap(find.text('Discover'));
      await settleRadioFrame(tester);
      await tester.tap(find.byTooltip('Add Second to library'));
      await settleRadioFrame(tester);
      expect(find.byTooltip('In your library'), findsNWidgets(2));
      expect(engine.commands, ['stop', 'open:https://example.com/First']);
      expect(
        LibraryProfile.decode(store.saved!).stations.map((entry) => entry.id),
        ['First', 'Second'],
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await settleRadioFrame(tester);
    },
  );

  testWidgets(
    'a Discover update finishes during compact playback without saving the library',
    (tester) async {
      final engine = RecordingPlaybackEngine();
      final first = station('First');
      final newStation = station('New from Nabhakosha');
      final profile = LibraryProfile(stations: [first])
        ..favourites.add(first.id);
      final saved = profile.encode();
      final store = _MemoryProfileStore()..saved = saved;
      final pending = Completer<DiscoverCatalogue>();
      var downloads = 0;
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        RadioApp(
          stations: [first],
          profile: profile,
          catalogue: DiscoverCatalogue(
            stations: [first],
            checkedAt: DateTime.now(),
          ),
          refreshCatalogue: (_) async {
            downloads++;
            final updated = await pending.future;
            await store.writeCatalogue(updated.encodeCache());
            return updated;
          },
          store: store,
          engine: engine,
        ),
      );
      await settleRadioFrame(tester);
      expect(downloads, 0);
      await tester.tap(find.byKey(const Key('receiver-playback')));
      await settleRadioFrame(tester);
      await tester.tap(find.text('Discover'));
      await settleRadioFrame(tester);
      await tester.tap(find.text('Check for updates'));
      await settleRadioFrame(tester);
      expect(downloads, 1);
      expect(find.text('Checking…'), findsOneWidget);

      await tester.tap(find.byKey(const Key('compact-mode')));
      await settleRadioFrame(tester);
      pending.complete(
        DiscoverCatalogue(stations: [newStation], version: '2026.12.21.1'),
      );
      await settleRadioFrame(tester);
      expect(find.byTooltip('Restore application'), findsOneWidget);
      expect(find.byTooltip('Pause live radio'), findsOneWidget);
      expect(engine.commands, ['stop', 'open:https://example.com/First']);
      expect(profile.encode(), saved);
      expect(store.saved, saved);

      await tester.tap(find.byKey(const Key('compact-mode')));
      await settleRadioFrame(tester);
      expect(find.text(newStation.name), findsOneWidget);
      expect(find.text('Nabhakosha 2026.12.21.1'), findsOneWidget);
      expect(
        find.byTooltip('Add ${newStation.name} to library'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await settleRadioFrame(tester);
    },
  );

  testWidgets(
    'an offline startup check leaves the bundled Discover feed usable',
    (tester) async {
      final engine = RecordingPlaybackEngine();
      final first = station('First');
      var checks = 0;
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        RadioApp(
          stations: [first],
          catalogue: DiscoverCatalogue(stations: [station('Bundled')]),
          refreshCatalogue: (_) async {
            checks++;
            throw StateError('offline fixture');
          },
          engine: engine,
        ),
      );
      await settleRadioFrame(tester);
      expect(checks, 1);
      await tester.tap(find.text('Discover'));
      await settleRadioFrame(tester);
      expect(find.text('Bundled'), findsOneWidget);
      expect(find.text('Could not update the catalogue.'), findsOneWidget);
      expect(engine.commands, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await settleRadioFrame(tester);
    },
  );

  testWidgets(
    'inspector order buttons stay together and Receiver navigation preserves audio',
    (tester) async {
      final engine = RecordingPlaybackEngine();
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        RadioApp(
          stations: [station('First'), station('Second')],
          engine: engine,
        ),
      );
      await settleRadioFrame(tester);
      await tester.tap(find.byKey(const Key('receiver-playback')));
      await settleRadioFrame(tester);
      final earlier = find.byTooltip('Move earlier in personal order');
      final later = find.byTooltip('Move later in personal order');
      expect(tester.getCenter(earlier).dy, tester.getCenter(later).dy);
      expect(
        tester.getCenter(earlier).dx,
        lessThan(tester.getCenter(later).dx),
      );
      await tester.tap(find.byTooltip('Open Receiver'));
      await settleRadioFrame(tester);
      expect(find.text('Your live listening session'), findsOneWidget);
      expect(find.byTooltip('Pause live radio'), findsOneWidget);
      expect(engine.commands, ['stop', 'open:https://example.com/First']);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await settleRadioFrame(tester);
    },
  );

  testWidgets('an empty library retains a usable add-station control', (
    tester,
  ) async {
    final engine = RecordingPlaybackEngine();
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(RadioApp(stations: [], engine: engine));
    await settleRadioFrame(tester);
    expect(find.byTooltip('Add station'), findsOneWidget);
    expect(find.text('No matching stations'), findsOneWidget);
    final playback = tester.widget<IconButton>(
      find.byKey(const Key('receiver-playback')),
    );
    expect(playback.onPressed, isNull);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await settleRadioFrame(tester);
  });
}

class _MemoryProfileStore implements ProfileStore {
  String? saved;
  @override
  Future<String?> readProfile() async => saved;
  @override
  Future<void> writeProfile(String source) async {
    saved = source;
  }

  @override
  Future<String?> readCatalogue() async => null;
  @override
  Future<void> writeCatalogue(String source) async {}
}
