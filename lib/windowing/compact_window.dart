import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:window_manager/window_manager.dart';

/// Controls the existing application window, independently of the audio engine.
/// A null adapter means that only the in-app compact presentation is available.
abstract interface class CompactWindow {
  /// Save the normal geometry and collapse to the chosen skin size.
  Future<void> collapse(Size size, {required bool alwaysOnTop});

  /// Change the size of an already compact window without replacing its snapshot.
  Future<void> resize(Size size);

  /// Set whether the compact window remains above ordinary windows.
  Future<void> pin(bool enabled);

  /// Restore the previous normal geometry, pin state and maximized state.
  Future<void> restore();
}

/// Initialise desktop window management only on supported native platforms.
/// Failure leaves the ordinary application usable in its in-app compact mode.
Future<CompactWindow?> openCompactWindow() async {
  if (kIsWeb ||
      ![
        TargetPlatform.windows,
        TargetPlatform.macOS,
        TargetPlatform.linux,
      ].contains(defaultTargetPlatform)) {
    return null;
  }
  try {
    await windowManager.ensureInitialized();
    return _DesktopCompactWindow();
  } catch (_) {
    return null;
  }
}

class _DesktopCompactWindow implements CompactWindow {
  Rect? _normalBounds;
  bool _wasMaximized = false;
  bool _wasPinned = false;

  @override
  Future<void> collapse(Size size, {required bool alwaysOnTop}) async {
    if (_normalBounds != null) {
      await resize(size);
      await pin(alwaysOnTop);
      return;
    }
    _wasMaximized = await windowManager.isMaximized();
    _wasPinned = await windowManager.isAlwaysOnTop();
    // The bounds of a maximized window are not its normal restore geometry.
    try {
      if (_wasMaximized) {
        await windowManager.unmaximize();
      }
      _normalBounds = await windowManager.getBounds();
      await resize(size);
      await pin(alwaysOnTop);
    } catch (_) {
      // Retain the saved geometry if rollback itself fails, so Restore can retry.
      if (_normalBounds != null) {
        await restore();
      } else if (_wasMaximized) {
        await windowManager.maximize();
      }
      rethrow;
    }
  }

  @override
  Future<void> resize(Size size) async {
    await windowManager.setSize(size);
  }

  @override
  Future<void> pin(bool enabled) => windowManager.setAlwaysOnTop(enabled);

  @override
  Future<void> restore() async {
    final bounds = _normalBounds;
    if (bounds == null) {
      return;
    }
    await windowManager.setBounds(bounds);
    await windowManager.setAlwaysOnTop(_wasPinned);
    if (_wasMaximized) {
      await windowManager.maximize();
    }
    _normalBounds = null;
  }
}
