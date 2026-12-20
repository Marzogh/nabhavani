/// Colour and typography specifications for the visual experiments.
library;

import 'package:material_ui/material_ui.dart';
import 'lab_state.dart';

/// Semantic colour roles. A concept can change palette without changing widgets.
class LabPalette {
  /// Defines the colours used by one visual concept.
  const LabPalette(
    this.paper,
    this.ink,
    this.muted,
    this.rule,
    this.accent,
    this.onAccent,
    this.player,
    this.playerInk,
  );

  /// Main canvas colour.
  final Color paper;

  /// Primary reading colour.
  final Color ink;

  /// Secondary reading colour.
  final Color muted;

  /// Dividers and control outlines.
  final Color rule;

  /// Interactive accent and selection marker.
  final Color accent;

  /// Foreground colour for filled accent controls.
  final Color onAccent;

  /// Independent now-playing surface.
  final Color player;

  /// Text on the now-playing surface.
  final Color playerInk;

  /// Selects a concept's light or dark palette.
  static LabPalette of(RadioConcept concept, Brightness brightness) {
    final dark = brightness == Brightness.dark;
    switch (concept) {
      case RadioConcept.broadcast:
        return dark
            ? const LabPalette(
                Color(0xff121e32),
                Color(0xfff6f1e7),
                Color(0xffaab9cb),
                Color(0xff41516b),
                Color(0xffff8065),
                Color(0xff261310),
                Color(0xff20324d),
                Color(0xfff6f1e7),
              )
            : const LabPalette(
                Color(0xfff6f3ec),
                Color(0xff152641),
                Color(0xff53617a),
                Color(0xffc4c7cc),
                Color(0xffb93224),
                Color(0xffffffff),
                Color(0xff142640),
                Color(0xfff6f1e7),
              );
      case RadioConcept.receiver:
        return dark
            ? const LabPalette(
                Color(0xff252622),
                Color(0xfff1ead8),
                Color(0xffc2c0ad),
                Color(0xff55594e),
                Color(0xfff4c443),
                Color(0xff272415),
                Color(0xff111714),
                Color(0xffe7edca),
              )
            : const LabPalette(
                Color(0xffedece3),
                Color(0xff292d28),
                Color(0xff52594d),
                Color(0xffb7b9a9),
                Color(0xff7d5400),
                Color(0xffffffff),
                Color(0xff292e28),
                Color(0xffe8efc8),
              );
      case RadioConcept.nightwatch:
        return dark
            ? const LabPalette(
                Color(0xff221a2a),
                Color(0xfff2e9f5),
                Color(0xffc3afce),
                Color(0xff55425f),
                Color(0xffd7c0ff),
                Color(0xff2d173b),
                Color(0xff382842),
                Color(0xfff2e9f5),
              )
            : const LabPalette(
                Color(0xfff2edf4),
                Color(0xff32213e),
                Color(0xff685371),
                Color(0xffc9b7d0),
                Color(0xff734799),
                Color(0xffffffff),
                Color(0xff382842),
                Color(0xfff2e9f5),
              );
    }
  }
}
