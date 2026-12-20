/// Standalone entry point for the Stage 3 interface experiments.
///
/// This intentionally does not initialise media_kit or load a native DLL.
/// Run with `flutter run -d windows -t lib/interface_lab.dart` from Nabhavani.
library;

import 'package:material_ui/material_ui.dart';

import 'interface_lab/lab_screen.dart';

void main() => runApp(const InterfaceLabApp());
