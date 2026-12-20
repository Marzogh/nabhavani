import 'package:flutter/widgets.dart';

/// The supported compact receiver compositions, independent of colour theme.
enum ReceiverSkin {
  /// Wide control head with fixed transport controls and a memory selector.
  controlHead('Control Head', Size(610, 280)),

  /// An analogue-style memory wheel with discrete station detents.
  tuningDial('Tuning Dial', Size(690, 370)),

  /// A compact digital readout with a graduated gain scale.
  modernInstrument('Modern Instrument', Size(490, 330)),

  /// A hand-drawn hybrid analogue and digital receiver faceplate.
  heritageFaceplate('Heritage Faceplate', Size(820, 505));

  const ReceiverSkin(this.label, this.windowSize);

  /// Human-readable name used in menus and settings.
  final String label;

  /// Preferred native window size in logical pixels, including decorations.
  final Size windowSize;
}
