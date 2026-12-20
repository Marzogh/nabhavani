import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nabhavani/interface_lab/lab_screen.dart';

void main() {
  testWidgets('Selection, tuning and player remain independent', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const InterfaceLabApp());
    await tester.pumpAndSettle();
    final player = find.byKey(const ValueKey('now-playing-name'));
    expect(tester.widget<Text>(player).data, 'ABC Brisbane');
    await tester.tap(find.byKey(const ValueKey('select-4bh')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(player).data, 'ABC Brisbane');
    await tester.tap(find.byKey(const ValueKey('tune-4bh')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(player).data, '4BH');
    await tester.tap(find.byKey(const ValueKey('player-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('PAUSED'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Narrow window preserves the player while the library scrolls', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const InterfaceLabApp());
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('player-toggle')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
