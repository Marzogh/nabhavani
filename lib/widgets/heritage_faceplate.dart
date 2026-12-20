import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/radio_controller.dart';
import '../models/radio_station.dart';
import '../models/receiver_skin.dart';

// The faceplate has its own appearance, independently of the application
// theme. All controls continue to use the application's existing receiver.
const _ink = Color(0xff222421);
const _ivory = Color(0xffe6e7e0);
const _muted = Color(0xffd2d4cb);
const _accent = Color(0xfff2b56e);
// Period instrument legends use solid, condensed industrial lettering. The
// paper scale is separately typeset in a traditional book face.
const _instrumentFont = 'Franklin Gothic Medium';
const _instrumentFallback = ['Arial Narrow', 'Liberation Sans Narrow', 'Arial'];
const _paperFont = 'Georgia';
// Only the Heritage favourites bank has a 24-position physical scale.
const _heritageSlots = 24;

/// An illuminated receiver faceplate inspired by classic amateur radio equipment.
/// Moving its dial opens the chosen station after a short settling interval.
/// The memory scale is not an RF frequency scale; gain is actual output volume.
class HeritageFaceplate extends StatefulWidget {
  /// Connects the artwork and its controls to the shared live receiver.
  const HeritageFaceplate({
    super.key,
    required this.radio,
    required this.memories,
    required this.onSkin,
    required this.onRestore,
    required this.pinned,
    required this.onPin,
    required this.canPin,
    required this.onDialTune,
    this.expanded = false,
    this.favouritesOnly = false,
    this.bankPreference,
    this.onBankPreference,
  });

  /// The receiver used by the full application and every compact skin.
  final RadioController radio;

  /// The available memory bank, ordered by the personal library.
  final List<RadioStation> memories;

  /// Selects a different compact receiver skin.
  final ValueChanged<ReceiverSkin> onSkin;

  /// Restores the full application window.
  final VoidCallback onRestore;

  /// Whether the compact window is pinned above other windows.
  final bool pinned;

  /// Toggles the compact window pin.
  final VoidCallback onPin;

  /// Whether native pinning is supported.
  final bool canPin;

  /// Full-sized presentation inside the Receiver workspace.
  final bool expanded;

  /// Whether the dial is browsing favourites rather than the whole library.
  final bool favouritesOnly;

  /// Bank selection shared by the full and compact Heritage presentations.
  final bool? bankPreference;

  /// Remembers a deliberate change of the mechanical bank switch.
  final ValueChanged<bool>? onBankPreference;

  /// Tunes the station directly after a movement of the memory dial.
  final ValueChanged<RadioStation> onDialTune;

  @override
  State<HeritageFaceplate> createState() => _HeritageFaceplateState();
}

class _HeritageFaceplateState extends State<HeritageFaceplate> {
  double _fraction = 0;
  bool? _useFavourites;

  @override
  Widget build(BuildContext context) {
    final radio = widget.radio;
    final favourites = widget.favouritesOnly
        ? widget.memories.take(_heritageSlots).toList()
        : <RadioStation>[];
    final hasFavourites = favourites.isNotEmpty;
    final current = radio.dialStation;
    final containsCurrent =
        current == null || favourites.any((entry) => entry.id == current.id);
    // Opening a receiver never silently retunes a station outside its bank.
    // Explicitly switching to favourites may select its first station.
    final favouritesOnly =
        hasFavourites &&
        containsCurrent &&
        (widget.bankPreference ?? _useFavourites ?? (favourites.length > 1));
    final memories = favouritesOnly ? favourites : radio.stations;
    final expanded = widget.expanded;
    final readout = _StationReadout(
      radio: radio,
      memories: memories,
      expanded: expanded,
      fraction: _fraction,
      favouritesOnly: favouritesOnly,
    );
    final bank = _BankToggle(
      favourites: favouritesOnly,
      enabled: hasFavourites,
      onToggle: () {
        final next = !favouritesOnly;
        setState(() {
          _useFavourites = next;
          _fraction = 0;
        });
        widget.onBankPreference?.call(next);
        if (next && !containsCurrent) {
          widget.onDialTune(favourites.first);
        }
      },
    );
    final controls = _OperatingControls(radio: radio, bank: bank);
    final instruments = _ReceptionInstruments(radio: radio, expanded: expanded);
    return CustomPaint(
      painter: const _ChassisPainter(),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 12, 22, 17),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The manufacturer's plate and push keys are mounted directly
            // on the enamel panel, without a separate toolbar or rule.
            Row(
              children: [
                const Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _Nameplate(),
                  ),
                ),
                const SizedBox(width: 8),
                PopupMenuButton<ReceiverSkin>(
                  tooltip: 'Receiver skin',
                  initialValue: ReceiverSkin.heritageFaceplate,
                  onSelected: widget.onSkin,
                  padding: EdgeInsets.zero,
                  child: const _KeyCap(
                    compact: true,
                    latched: false,
                    child: Icon(Icons.tune, color: _ink, size: 19),
                  ),
                  itemBuilder: (context) => [
                    for (final skin in ReceiverSkin.values)
                      PopupMenuItem(value: skin, child: Text(skin.label)),
                  ],
                ),
                if (widget.canPin) ...[
                  const SizedBox(width: 5),
                  _MechanicalKey(
                    compact: true,
                    tooltip: widget.pinned
                        ? 'Unpin compact window'
                        : 'Keep compact window on top',
                    onPressed: widget.onPin,
                    latched: widget.pinned,
                    icon: Icons.push_pin,
                  ),
                ],
                const SizedBox(width: 5),
                _MechanicalKey(
                  key: const Key('compact-mode'),
                  compact: true,
                  tooltip: expanded ? 'Compact player' : 'Restore application',
                  onPressed: widget.onRestore,
                  latched: false,
                  icon: expanded ? Icons.close_fullscreen : Icons.open_in_full,
                ),
              ],
            ),
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, constraints) {
                // The horizontal composition follows the approved study:
                // meters left, optical roll and wheel centre, controls right.
                final wide = constraints.maxWidth >= 650;
                final dialSize = wide && expanded && constraints.maxWidth >= 850
                    ? 264.0
                    : 212.0;
                final dial = _TuningWheel(
                  radio: radio,
                  memories: memories,
                  onDialTune: widget.onDialTune,
                  size: dialSize,
                  favouritesOnly: favouritesOnly,
                  onFraction: (value) => setState(() => _fraction = value),
                );
                final tuning = Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [readout, const SizedBox(height: 7), dial],
                );
                if (!wide) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      tuning,
                      const SizedBox(height: 14),
                      instruments,
                      const SizedBox(height: 14),
                      controls,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: instruments),
                    const SizedBox(width: 14),
                    Expanded(flex: 5, child: tuning),
                    const SizedBox(width: 14),
                    SizedBox(width: 150, child: controls),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

// A folded enamelled steel face: a raised top lip, narrow side walls,
// low-contrast finish, a lower return and real recessed screw heads.
class _ChassisPainter extends CustomPainter {
  const _ChassisPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas.drawRect(bounds, Paint()..color = const Color(0xff11140f));
    final rim = RRect.fromRectAndRadius(
      bounds.deflate(1),
      const Radius.circular(7),
    );
    canvas.drawRRect(
      rim,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xffe4e4da),
            Color(0xff9b9e92),
            Color(0xff4a4e46),
            Color(0xffb4b6ac),
          ],
          stops: [0, .28, .75, 1],
        ).createShader(bounds),
    );
    final face = bounds.deflate(5);
    final panel = RRect.fromRectAndRadius(face, const Radius.circular(4));
    canvas.drawRRect(
      panel,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xff575a51),
            Color(0xff51544b),
            Color(0xff4e5148),
            Color(0xff494c44),
          ],
          stops: [0, .25, .75, 1],
        ).createShader(face),
    );
    final rng = math.Random(520);
    final grain = Paint();
    // Fine stippled satin enamel, with tiny upper-left highlights and
    // lower-right shadows. No directional scratches or green illumination.
    final grains = (face.width * face.height / 15).round().clamp(0, 32000);
    canvas.save();
    canvas.clipRRect(panel);
    for (var i = 0; i < grains; i++) {
      final x = face.left + rng.nextDouble() * face.width;
      final y = face.top + rng.nextDouble() * face.height;
      final radius = .25 + rng.nextDouble() * .38;
      canvas.drawCircle(
        Offset(x + .22, y + .25),
        radius,
        grain..color = const Color(0x17000000),
      );
      canvas.drawCircle(
        Offset(x - .18, y - .2),
        radius * .78,
        grain..color = const Color(0x12ffffff),
      );
    }
    canvas.restore();
    final edge = Paint()..strokeWidth = 1.2;
    canvas.drawLine(
      const Offset(6, 6),
      Offset(size.width - 6, 6),
      edge..color = const Color(0xffd0d1c6),
    );
    canvas.drawLine(
      const Offset(6, 6),
      Offset(6, size.height - 6),
      edge..color = const Color(0xff93988a),
    );
    canvas.drawLine(
      Offset(6, size.height - 6),
      Offset(size.width - 6, size.height - 6),
      edge..color = const Color(0xff161b15),
    );
    canvas.drawLine(
      Offset(size.width - 6, 6),
      Offset(size.width - 6, size.height - 6),
      edge..color = const Color(0xff171c16),
    );
    final screws = [
      const Offset(12, 12),
      Offset(size.width - 12, 12),
      Offset(12, size.height - 12),
      Offset(size.width - 12, size.height - 12),
    ];
    for (var i = 0; i < screws.length; i++) {
      _paintBrassScrew(canvas, screws[i], 5.4, [.7, -.43, -1.1, .25][i]);
    }
  }

  @override
  bool shouldRepaint(covariant _ChassisPainter oldDelegate) => false;
}

// Worn slotted brass hardware: dark recess, polished rim and a real slot.
void _paintBrassScrew(Canvas canvas, Offset at, double radius, double angle) {
  final bounds = Rect.fromCircle(center: at, radius: radius);
  canvas.drawCircle(
    at + const Offset(1, 1.5),
    radius + .8,
    Paint()
      ..color = const Color(0xd9000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, .9),
  );
  canvas.drawCircle(at, radius + .45, Paint()..color = const Color(0xff2b2418));
  canvas.drawCircle(
    at,
    radius,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xffe4c995),
          Color(0xffb69a61),
          Color(0xff72542d),
          Color(0xffa88a51),
        ],
        stops: [0, .35, .78, 1],
      ).createShader(bounds),
  );
  canvas.drawArc(
    bounds.deflate(.5),
    math.pi,
    math.pi * .84,
    false,
    Paint()
      ..color = const Color(0xffead4a4)
      ..strokeWidth = .65
      ..style = PaintingStyle.stroke,
  );
  final direction = Offset(math.cos(angle), math.sin(angle));
  canvas.drawLine(
    at - direction * (radius - .8),
    at + direction * (radius - .8),
    Paint()
      ..color = const Color(0xff35291a)
      ..strokeWidth = 1.7,
  );
  canvas.drawLine(
    at - direction * (radius - 1) + const Offset(0, .9),
    at + direction * (radius - 1) + const Offset(0, .9),
    Paint()
      ..color = const Color(0xffdbc08a)
      ..strokeWidth = .55,
  );
}

class _Nameplate extends StatelessWidget {
  const _Nameplate();

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 190),
    child: CustomPaint(
      painter: const _NameplatePainter(),
      child: const SizedBox(
        height: 34,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                'NABHAVANI',
                style: TextStyle(
                  color: Color(0xff262b26),
                  fontFamily: _instrumentFont,
                  fontFamilyFallback: _instrumentFallback,
                  fontWeight: FontWeight.w700,
                  fontSize: 17,
                  letterSpacing: 3.2,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _NameplatePainter extends CustomPainter {
  const _NameplatePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(1);
    final shape = RRect.fromRectAndRadius(rect, const Radius.circular(3));
    canvas.drawRRect(
      shape.shift(const Offset(1, 2)),
      Paint()
        ..color = const Color(0xaa000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5),
    );
    canvas.drawRRect(
      shape,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xfff1f0e7),
            Color(0xffbfc1b7),
            Color(0xffd8dad1),
            Color(0xff8f9389),
          ],
          stops: [0, .19, .76, 1],
        ).createShader(rect),
    );
    canvas.save();
    canvas.clipRRect(shape);
    final random = math.Random(54);
    for (var i = 0; i < 150; i++) {
      final y = random.nextDouble() * size.height;
      canvas.drawLine(
        Offset(3, y),
        Offset(size.width - 3, y),
        Paint()
          ..color = i.isEven ? const Color(0x10ffffff) : const Color(0x14000000)
          ..strokeWidth = .45,
      );
    }
    canvas.restore();
    canvas.drawRRect(
      shape,
      Paint()
        ..color = const Color(0xfff0efe7)
        ..strokeWidth = .7
        ..style = PaintingStyle.stroke,
    );
    _paintBrassScrew(canvas, Offset(8, size.height / 2), 3.4, .8);
    _paintBrassScrew(
      canvas,
      Offset(size.width - 8, size.height / 2),
      3.4,
      -.45,
    );
  }

  @override
  bool shouldRepaint(covariant _NameplatePainter oldDelegate) => false;
}

// The paper roll represents the memory bank, not a fabricated RF frequency.
// The separate pilot lamp always reports the real playback state.
class _StationReadout extends StatelessWidget {
  const _StationReadout({
    required this.radio,
    required this.memories,
    required this.expanded,
    required this.fraction,
    required this.favouritesOnly,
  });
  final bool expanded;
  final RadioController radio;
  final List<RadioStation> memories;
  final double fraction;
  final bool favouritesOnly;

  @override
  Widget build(BuildContext context) {
    final station = radio.dialStation;
    final index = memories.indexWhere((entry) => entry.id == station?.id);
    final position = math.max(index, 0).toDouble() + fraction;
    // A deep silver bevel frames the back-lit paper and protective glass.
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(5),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xffd3d4ca), Color(0xff171c16), Color(0xff8f9387)],
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0xb0000000),
            blurRadius: 5,
            offset: Offset(2, 5),
          ),
          BoxShadow(
            color: Color(0x334f5142),
            blurRadius: 0,
            offset: Offset(-1, -1),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: SizedBox(
          height: expanded ? 125 : 90,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const CustomPaint(painter: _VellumPainter()),
              Positioned.fill(
                top: 21,
                bottom: 9,
                left: 15,
                right: 15,
                child: index < 0 || memories.length == 1
                    ? Center(child: _PrintedStation(station: station))
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          final pitch = constraints.maxHeight * .96;
                          final first = position.floor() - 1;
                          // The wheel and paper share the same fractional displacement.
                          // The aperture stays fixed; no independent animation runs.
                          return ClipRect(
                            child: Stack(
                              children: [
                                for (
                                  var row = first;
                                  row <= position.ceil() + 1;
                                  row++
                                )
                                  if (!favouritesOnly ||
                                      (row >= 0 && row < memories.length))
                                    Positioned(
                                      left: 0,
                                      right: 0,
                                      height: pitch,
                                      top:
                                          constraints.maxHeight / 2 -
                                          pitch / 2 +
                                          (row - position) * pitch,
                                      child: ExcludeSemantics(
                                        excluding: row != position.round(),
                                        child: _PrintedStation(
                                          station:
                                              memories[row % memories.length],
                                        ),
                                      ),
                                    ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
              const IgnorePointer(child: CustomPaint(painter: _GlassPainter())),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReceptionInstruments extends StatelessWidget {
  const _ReceptionInstruments({required this.radio, required this.expanded});
  final RadioController radio;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final acquiring = radio.isAcquiring;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _NeedleMeter(
          value: radio.isPlaying && !acquiring
              ? radio.measurements.rmsDbfs
              : null,
          audio: true,
          expanded: expanded,
        ),
        const SizedBox(height: 9),
        _NeedleMeter(
          value: radio.hasRequest && !radio.isDialTuning
              ? radio.measurements.cacheSeconds
              : null,
          audio: false,
          expanded: expanded,
        ),
        const SizedBox(height: 14),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _PilotLamp(
                label: 'TUNING',
                lit: acquiring,
                tint: const Color(0xffe6a544),
              ),
              const SizedBox(width: 6),
              _PilotLamp(
                label: 'ON AIR',
                lit: radio.isPlaying && !acquiring,
                tint: const Color(0xffe46a3a),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// The permanently engraved legend sits beside a separate glass jewel.
class _PilotLamp extends StatelessWidget {
  const _PilotLamp({
    required this.label,
    required this.lit,
    required this.tint,
  });
  final String label;
  final bool lit;
  final Color tint;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    value: lit ? 'Illuminated' : 'Unlit',
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TweenAnimationBuilder<double>(
          tween: Tween(end: lit ? 1.0 : 0.0),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 100),
          builder: (context, power, child) => CustomPaint(
            size: const Size(23, 23),
            painter: _JewelPainter(power: power, tint: tint),
          ),
        ),
        const SizedBox(width: 5),
        _MetalLegend(label, size: 10),
      ],
    ),
  );
}

class _JewelPainter extends CustomPainter {
  const _JewelPainter({required this.power, required this.tint});
  final double power;
  final Color tint;

  @override
  void paint(Canvas canvas, Size size) {
    final at = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 1;
    final bounds = Rect.fromCircle(center: at, radius: radius);
    canvas.drawCircle(
      at + const Offset(1, 2),
      radius,
      Paint()
        ..color = const Color(0xc9000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.3),
    );
    canvas.drawCircle(
      at,
      radius,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xffe7cda0),
            Color(0xffa88d58),
            Color(0xff584526),
            Color(0xffbba574),
          ],
          stops: [0, .3, .78, 1],
        ).createShader(bounds),
    );
    canvas.drawCircle(
      at,
      radius - 2.2,
      Paint()..color = const Color(0xff191a14),
    );
    canvas.drawCircle(
      at,
      radius - 3.4,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-.3, -.26),
          radius: .85,
          colors: [
            Color.lerp(
              const Color(0xff655344),
              const Color(0xfffff1c3),
              power,
            )!,
            Color.lerp(const Color(0xff382b22), tint, power)!,
            const Color(0xff251a13),
          ],
          stops: const [0, .5, 1],
        ).createShader(bounds),
    );
    canvas.drawArc(
      Rect.fromCircle(center: at, radius: radius - 4.2),
      math.pi * 1.12,
      math.pi * .52,
      false,
      Paint()
        ..color = const Color(0x99fff8e5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _JewelPainter oldDelegate) =>
      oldDelegate.power != power || oldDelegate.tint != tint;
}

// The two permanently mounted meter movements use real engine readings.
// The illumination is switched off when their measurement is unavailable.
class _NeedleMeter extends StatelessWidget {
  const _NeedleMeter({
    required this.value,
    required this.audio,
    required this.expanded,
  });
  final double? value;
  final bool audio;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    // The VU scale uses a nominal alignment of 0 VU = -18 dBFS.
    // This is an RMS-based display, not a calibrated hardware VU instrument.
    final position = value == null
        ? 0.0
        : audio
        ? ((value! + 38) / 23).clamp(0.0, 1.0).toDouble()
        : (value! / 30).clamp(0.0, 1.0).toDouble();
    return Semantics(
      label: audio ? 'Audio level' : 'Cache duration',
      value: value == null
          ? 'Unavailable'
          : audio
          ? '${value!.toStringAsFixed(1)} dBFS RMS'
          : '${value!.toStringAsFixed(1)} seconds',
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: expanded ? 160 : 135),
        child: Center(
          child: AspectRatio(
            aspectRatio: 160 / 103,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(end: position),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              builder: (context, needle, child) => CustomPaint(
                painter: _NeedleMeterPainter(
                  needle: needle,
                  lit: value != null,
                  audio: audio,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NeedleMeterPainter extends CustomPainter {
  const _NeedleMeterPainter({
    required this.needle,
    required this.lit,
    required this.audio,
  });
  final double needle;
  final bool lit;
  final bool audio;

  void _print(
    Canvas canvas,
    String text,
    Offset at,
    double size,
    Color colour,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: colour,
          fontSize: size,
          fontFamily: _paperFont,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, at - Offset(painter.width / 2, painter.height / 2));
    painter.dispose();
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 160, size.height / 103);
    const body = Rect.fromLTWH(1, 1, 158, 101);
    const glass = Rect.fromLTWH(7, 7, 146, 89);
    final bezel = RRect.fromRectAndRadius(body, const Radius.circular(4));
    final aperture = RRect.fromRectAndRadius(glass, const Radius.circular(2));
    canvas.drawRRect(
      bezel.shift(const Offset(1, 1)),
      Paint()..color = const Color(0xff11150f),
    );
    canvas.drawRRect(
      bezel,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xffd0d2c8), Color(0xff171c16), Color(0xff8b9085)],
        ).createShader(body),
    );
    canvas.drawRRect(
      aperture,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, .45),
          radius: 1.0,
          colors: lit
              ? const [Color(0xffffefd0), Color(0xffe9dab6), Color(0xffb29b72)]
              : const [Color(0xffb6b5a4), Color(0xffa5a594), Color(0xff74776b)],
          stops: const [0, .58, 1],
        ).createShader(glass),
    );
    canvas.clipRRect(aperture);
    canvas.drawRect(
      glass,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0x770c0905),
            Color(0x000c0905),
            Color(0x000c0905),
            Color(0x440c0905),
          ],
          stops: [0, .12, .86, 1],
        ).createShader(glass),
    );
    const pivot = Offset(80, 87);
    const radius = 66.0;
    const start = math.pi * 1.16;
    const sweep = math.pi * .68;
    final scale = Rect.fromCircle(center: pivot, radius: radius);
    final ink = Paint()
      ..color = const Color(0xff493722)
      ..strokeWidth = .75
      ..style = PaintingStyle.stroke;
    canvas.drawArc(scale, start, sweep, false, ink);
    final labels = audio
        ? const [-20, -10, -5, 0, 3]
        : const [0, 5, 10, 20, 30];
    final red = Paint()
      ..color = const Color(0xffa43c26)
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke;
    if (audio) {
      canvas.drawArc(
        scale,
        start + sweep * 20 / 23,
        sweep * 3 / 23,
        false,
        red,
      );
    }
    for (var i = 0; i <= 30; i++) {
      final angle = start + sweep * i / 30;
      final direction = Offset(math.cos(angle), math.sin(angle));
      canvas.drawLine(
        pivot + direction * radius,
        pivot + direction * (radius - (i % 5 == 0 ? 6 : 3)),
        ink,
      );
    }
    for (final mark in labels) {
      final fraction = audio ? (mark + 20) / 23 : mark / 30;
      final angle = start + sweep * fraction;
      final direction = Offset(math.cos(angle), math.sin(angle));
      _print(
        canvas,
        !audio && mark == 30 ? '30+' : '$mark',
        pivot + direction * 52,
        8,
        const Color(0xff493722),
      );
    }
    _print(
      canvas,
      audio ? 'VU' : 'CACHE',
      const Offset(80, 60),
      12,
      const Color(0xff493722),
    );
    _print(
      canvas,
      audio ? '0 = -18 dBFS' : 'SECONDS',
      const Offset(80, 72),
      6.5,
      const Color(0xff493722),
    );
    final angle = start + sweep * needle;
    final tip = pivot + Offset(math.cos(angle), math.sin(angle)) * (radius - 2);
    canvas.drawLine(
      pivot + const Offset(1.2, 1.2),
      tip + const Offset(1.2, 1.2),
      Paint()
        ..color = const Color(0x553c2a19)
        ..strokeWidth = 1.8,
    );
    canvas.drawLine(
      pivot,
      tip,
      Paint()
        ..color = const Color(0xff8d2d20)
        ..strokeWidth = 1.2,
    );
    canvas.drawCircle(pivot, 6, Paint()..color = const Color(0xff75654c));
    canvas.drawCircle(pivot, 3, Paint()..color = const Color(0xffbba679));
    canvas.drawRect(
      glass,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x40ffffff), Color(0x00ffffff), Color(0x20000000)],
          stops: [0, .28, 1],
        ).createShader(glass),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _NeedleMeterPainter oldDelegate) =>
      oldDelegate.needle != needle ||
      oldDelegate.lit != lit ||
      oldDelegate.audio != audio;
}

// All entries share the same ink, size and spacing. The stationary glass
// and its aperture mask the edges of this moving paper strip.
class _PrintedStation extends StatelessWidget {
  const _PrintedStation({required this.station});
  final RadioStation? station;

  @override
  Widget build(BuildContext context) {
    final metadata = [
      station?.country ?? '',
      station?.language ?? '',
    ].where((value) => value.isNotEmpty).join(' · ');
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Flexible(
          child: SizedBox(
            width: double.infinity,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                station?.name ?? 'No station tuned',
                style: const TextStyle(
                  color: Color(0xff382817),
                  fontSize: 27,
                  fontFamily: _paperFont,
                  fontFamilyFallback: [
                    'Times New Roman',
                    'Liberation Serif',
                    'serif',
                  ],
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
        if (metadata.isNotEmpty)
          Text(
            metadata,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xff644a2a),
              fontSize: 11,
              fontFamily: _paperFont,
              fontFamilyFallback: ['Times New Roman', 'Liberation Serif'],
              letterSpacing: .6,
            ),
          ),
      ],
    );
  }
}

// Permanently installed legends behind textured, individually lit lenses.
class _Annunciator extends StatelessWidget {
  const _Annunciator({
    required this.label,
    required this.lit,
    required this.tint,
    required this.width,
    required this.height,
  });
  final String label;
  final bool lit;
  final Color tint;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    value: lit ? 'Illuminated' : 'Unlit',
    child: SizedBox(
      width: width,
      height: height,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: lit ? 1.0 : 0.0),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 95),
        builder: (context, power, child) => CustomPaint(
          painter: _LensPainter(power: power, tint: tint),
          child: child,
        ),
        child: Center(
          child: Text(
            label,
            style: const TextStyle(
              color: Color(0xff221b12),
              fontSize: 10,
              fontWeight: FontWeight.w600,
              fontFamily: _instrumentFont,
              fontFamilyFallback: _instrumentFallback,
              letterSpacing: .6,
              shadows: [
                Shadow(color: Color(0x778e7958), offset: Offset(0, .7)),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _LensPainter extends CustomPainter {
  const _LensPainter({required this.power, required this.tint});
  final double power;
  final Color tint;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    if (size.shortestSide <= 12) {
      final centre = size.center(Offset.zero);
      canvas.drawCircle(
        centre,
        size.shortestSide / 2,
        Paint()..color = const Color(0xff11130e),
      );
      canvas.drawCircle(
        centre,
        size.shortestSide / 2 - 1.5,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-.28, -.32),
            colors: [
              Color.lerp(
                const Color(0xff6f6550),
                const Color(0xffffe7b0),
                power,
              )!,
              Color.lerp(const Color(0xff322a1d), tint, power)!,
              const Color(0xff21190e),
            ],
            stops: const [0, .5, 1],
          ).createShader(r),
      );
      return;
    }
    final bezel = RRect.fromRectAndRadius(
      r.deflate(1),
      const Radius.circular(3),
    );
    final lens = RRect.fromRectAndRadius(
      r.deflate(4),
      const Radius.circular(1.5),
    );
    canvas.drawRRect(
      bezel.shift(const Offset(1, 2)),
      Paint()..color = const Color(0xff10110d),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(r.deflate(2), const Radius.circular(2)),
      Paint()..color = const Color(0xff070905),
    );
    canvas.drawRRect(
      bezel,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff817b68), Color(0xff1a1a15), Color(0xff777060)],
          stops: [0, .5, 1],
        ).createShader(r),
    );
    canvas.drawRRect(
      lens,
      Paint()..color = Color.lerp(const Color(0xff75654d), tint, power)!,
    );
    canvas.save();
    canvas.clipRRect(lens);
    // Uneven illumination from a small incandescent bulb, behind a ribbed diffuser.
    canvas.drawRect(
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-.18, .22),
          radius: .78,
          colors: [
            Color.lerp(
              const Color(0xffa18c69),
              const Color(0xffffe7b0),
              power,
            )!,
            Color.lerp(const Color(0xff554837), tint, power)!,
            const Color(0xff392a1b),
          ],
          stops: const [0, .55, 1],
        ).createShader(r),
    );
    for (double x = 5; x < size.width - 4; x += 3) {
      canvas.drawLine(
        Offset(x, 4),
        Offset(x, size.height - 4),
        Paint()
          ..strokeWidth = .6
          ..color = const Color(0x25442b15),
      );
      canvas.drawLine(
        Offset(x + .8, 4),
        Offset(x + .8, size.height - 4),
        Paint()
          ..strokeWidth = .45
          ..color = const Color(0x35ffffff),
      );
    }
    canvas.drawRect(
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x55ffffff), Color(0x00ffffff), Color(0x44000000)],
          stops: [0, .23, 1],
        ).createShader(r),
    );
    canvas.restore();
    canvas.drawRRect(
      lens,
      Paint()
        ..color = const Color(0xff17150f)
        ..style = PaintingStyle.stroke
        ..strokeWidth = .7,
    );
    canvas.drawLine(
      Offset(5, 5),
      Offset(size.width - 5, 5),
      Paint()
        ..color = const Color(0x88fff3d4)
        ..strokeWidth = .65,
    );
    canvas.drawLine(
      Offset(5, size.height - 5),
      Offset(size.width - 5, size.height - 5),
      Paint()
        ..color = const Color(0xaa1c150b)
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(covariant _LensPainter oldDelegate) =>
      oldDelegate.power != power || oldDelegate.tint != tint;
}

/// Paints the warm diffuser, printed graduations and two subtle lamp hotspots.
class _VellumPainter extends CustomPainter {
  const _VellumPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xffa58a60),
            Color(0xffe8d5ad),
            Color(0xfff4e8cd),
            Color(0xffb7a17b),
          ],
          stops: [0, .2, .58, 1],
        ).createShader(bounds),
    );
    for (final x in [.22, .78]) {
      canvas.drawRect(
        bounds,
        Paint()
          ..shader = RadialGradient(
            center: Alignment(x * 2 - 1, .55),
            radius: .68,
            colors: const [Color(0x99fff0c5), Color(0x00fff0c5)],
          ).createShader(bounds),
      );
    }
    final ink = Paint()
      ..color = const Color(0xff765127)
      ..strokeWidth = .65;
    for (var tick = 0; tick <= 64; tick++) {
      final x = 8 + (size.width - 16) * tick / 64;
      canvas.drawLine(Offset(x, 6), Offset(x, tick % 4 == 0 ? 16 : 11), ink);
    }
    // A fine grain, deterministic on every repaint rather than flickering.
    final random = math.Random(31);
    final grain = Paint()..color = const Color(0x13664626);
    for (var point = 0; point < 500; point++) {
      canvas.drawCircle(
        Offset(
          random.nextDouble() * size.width,
          random.nextDouble() * size.height,
        ),
        .45,
        grain,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _VellumPainter oldDelegate) => false;
}

class _GlassPainter extends CustomPainter {
  const _GlassPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x38ffffff), Color(0x00ffffff), Color(0x17000000)],
          stops: [0, .35, 1],
        ).createShader(bounds),
    );
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0x990e0b06),
            Color(0x000e0b06),
            Color(0x000e0b06),
            Color(0x550e0b06),
          ],
          stops: [0, .07, .91, 1],
        ).createShader(bounds),
    );
    canvas.drawLine(
      const Offset(2, 2),
      Offset(size.width - 2, 2),
      Paint()
        ..color = const Color(0x88fff4ce)
        ..strokeWidth = .8,
    );
    final index = Paint()
      ..color = const Color(0xffb13c24)
      ..strokeWidth = 1.6;
    final y = size.height / 2 + 6;
    canvas.drawPath(
      Path()
        ..moveTo(3, y - 5)
        ..lineTo(13, y)
        ..lineTo(3, y + 5)
        ..close(),
      index,
    );
    canvas.drawPath(
      Path()
        ..moveTo(size.width - 3, y - 5)
        ..lineTo(size.width - 13, y)
        ..lineTo(size.width - 3, y + 5)
        ..close(),
      index,
    );
  }

  @override
  bool shouldRepaint(covariant _GlassPainter oldDelegate) => false;
}

class _OperatingControls extends StatelessWidget {
  const _OperatingControls({required this.radio, required this.bank});
  final RadioController radio;
  final Widget bank;

  @override
  Widget build(BuildContext context) {
    final waiting = radio.hasRequest && !radio.isPlaying && radio.error == null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const _MetalLegend('GAIN', size: 12, spacing: 2),
        _GainDial(radio: radio),
        const SizedBox(height: 11),
        bank,
        const SizedBox(height: 14),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _MechanicalKey(
              tooltip: radio.volume == 0 ? 'Unmute' : 'Mute',
              icon: Icons.volume_off,
              latched: radio.volume == 0,
              onPressed: radio.toggleMute,
            ),
            const SizedBox(width: 8),
            _MechanicalKey(
              key: const Key('receiver-playback'),
              tooltip: radio.isPlaying
                  ? 'Pause live radio'
                  : waiting
                  ? 'Stop waiting for audio'
                  : 'Play live radio',
              icon: Icons.play_arrow,
              latched: radio.isPlaying || waiting,
              onPressed:
                  radio.isBusy ||
                      (radio.activeStation == null &&
                          radio.selectedStation == null)
                  ? null
                  : waiting
                  ? radio.pause
                  : radio.togglePlayback,
            ),
          ],
        ),
      ],
    );
  }
}

// A recessed enamel key moves under the pointer. Standard IconButton retains
// keyboard focus, accessible naming and disabled-state semantics.
class _MechanicalKey extends StatelessWidget {
  const _MechanicalKey({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    required this.latched,
    this.compact = false,
  });
  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool latched;
  final bool compact;

  @override
  Widget build(BuildContext context) => _KeyCap(
    compact: compact,
    latched: latched,
    child: IconButton(
      padding: EdgeInsets.zero,
      tooltip: tooltip,
      onPressed: onPressed,
      color: _ink,
      icon: Icon(icon, size: compact ? 19 : 22),
    ),
  );
}

class _KeyCap extends StatefulWidget {
  const _KeyCap({
    required this.child,
    required this.latched,
    required this.compact,
  });
  final Widget child;
  final bool latched;
  final bool compact;

  @override
  State<_KeyCap> createState() => _KeyCapState();
}

class _KeyCapState extends State<_KeyCap> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final down = _pressed || widget.latched;
    return Listener(
      onPointerDown: (_) => setState(() => _pressed = true),
      onPointerUp: (_) => setState(() => _pressed = false),
      onPointerCancel: (_) => setState(() => _pressed = false),
      child: Container(
        width: widget.compact ? 43 : 55,
        height: widget.compact ? 37 : 48,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: const Color(0xff101510),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: const Color(0xff858b7d)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x85000000),
              offset: Offset(1, 2),
              blurRadius: 2,
            ),
          ],
        ),
        child: AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 65),
          margin: EdgeInsets.only(top: down ? 2 : 0, bottom: down ? 0 : 2),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: down
                  ? const [Color(0xff8f9589), Color(0xffc0c4ba)]
                  : const [
                      Color(0xfff1f1e9),
                      Color(0xffb9bdb3),
                      Color(0xff9b9f94),
                    ],
            ),
            border: Border(
              top: BorderSide(
                color: down ? const Color(0xff7d8377) : const Color(0xfff8f8f0),
                width: 1.2,
              ),
              left: BorderSide(
                color: down ? const Color(0xff7f857a) : const Color(0xffd5d8ce),
              ),
              bottom: const BorderSide(color: Color(0xff535a50), width: 1.5),
              right: const BorderSide(color: Color(0xff71776c)),
            ),
            boxShadow: down
                ? []
                : const [
                    BoxShadow(
                      color: Color(0xc0000000),
                      offset: Offset(1, 3),
                      blurRadius: 1.5,
                    ),
                  ],
          ),
          child: Center(child: widget.child),
        ),
      ),
    );
  }
}

// Solid contrasting metal inlay with a narrow incised edge, lit from above.
class _MetalLegend extends StatelessWidget {
  const _MetalLegend(this.text, {this.size = 11, this.spacing = .9});
  final String text;
  final double size;
  final double spacing;

  @override
  Widget build(BuildContext context) => Text(
    text,
    maxLines: 1,
    softWrap: false,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      color: const Color(0xffe2e4da),
      fontFamily: _instrumentFont,
      fontFamilyFallback: _instrumentFallback,
      fontSize: size,
      letterSpacing: spacing,
      fontWeight: FontWeight.w600,
      shadows: const [Shadow(color: Color(0xff20271e), offset: Offset(.3, .8))],
    ),
  );
}

// A horizontal slide switch in a milled slot, with two permanent legends.
class _BankToggle extends StatefulWidget {
  const _BankToggle({
    required this.favourites,
    required this.enabled,
    required this.onToggle,
  });
  final bool favourites;
  final bool enabled;
  final VoidCallback onToggle;

  @override
  State<_BankToggle> createState() => _BankToggleState();
}

class _BankToggleState extends State<_BankToggle> {
  double? _dragPosition;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Station bank',
    child: Semantics(
      button: true,
      toggled: widget.favourites,
      label: 'Station bank',
      value: widget.favourites ? 'Favourites' : 'All stations',
      enabled: widget.enabled,
      child: GestureDetector(
        onHorizontalDragStart: widget.enabled
            ? (_) => setState(() {
                _dragPosition = widget.favourites ? 1.0 : -1.0;
              })
            : null,
        onHorizontalDragUpdate: widget.enabled
            ? (details) => setState(() {
                _dragPosition =
                    ((_dragPosition ?? (widget.favourites ? 1.0 : -1.0)) +
                            (details.primaryDelta ?? 0) / 45)
                        .clamp(-1.0, 1.0)
                        .toDouble();
              })
            : null,
        onHorizontalDragEnd: widget.enabled
            ? (_) {
                final next =
                    (_dragPosition ?? (widget.favourites ? 1.0 : -1.0)) >= 0;
                setState(() => _dragPosition = null);
                if (next != widget.favourites) {
                  widget.onToggle();
                }
              }
            : null,
        onHorizontalDragCancel: () => setState(() => _dragPosition = null),
        child: InkWell(
          onTap: widget.enabled ? widget.onToggle : null,
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          child: SizedBox(
            width: 150,
            height: 58,
            child: Column(
              children: [
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 2),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _MetalLegend('ALL', size: 10),
                      _MetalLegend('FAVOURITES', size: 10),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                TweenAnimationBuilder<double>(
                  tween: Tween(
                    end: _dragPosition ?? (widget.favourites ? 1.0 : -1.0),
                  ),
                  duration:
                      _dragPosition != null ||
                          MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 100),
                  builder: (context, position, child) => CustomPaint(
                    size: const Size(146, 33),
                    painter: _SlideSwitchPainter(position),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _SlideSwitchPainter extends CustomPainter {
  const _SlideSwitchPainter(this.position);
  final double position;

  @override
  void paint(Canvas canvas, Size size) {
    final slot = Rect.fromLTWH(3, 7, size.width - 6, size.height - 13);
    final rim = RRect.fromRectAndRadius(
      slot.inflate(2),
      const Radius.circular(5),
    );
    canvas.drawRRect(
      rim,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xff151a14), Color(0xffa1a69a)],
        ).createShader(slot),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(slot, const Radius.circular(4)),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xff080c08), Color(0xff242c23)],
        ).createShader(slot),
    );
    final centre = Offset(
      size.width / 2 + position * (size.width / 2 - 28),
      size.height / 2,
    );
    final cap = Rect.fromCenter(center: centre, width: 39, height: 27);
    final grip = RRect.fromRectAndRadius(cap, const Radius.circular(3));
    canvas.drawRRect(
      grip.shift(const Offset(1, 3)),
      Paint()
        ..color = const Color(0xdb000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.8),
    );
    canvas.drawRRect(
      grip,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xff81877d),
            Color(0xff454c42),
            Color(0xff20261e),
            Color(0xff10160f),
          ],
          stops: [0, .14, .78, 1],
        ).createShader(cap),
    );
    for (var x = cap.left + 5; x <= cap.right - 4; x += 4) {
      canvas.drawLine(
        Offset(x + 1, cap.top + 5),
        Offset(x + 1, cap.bottom - 4),
        Paint()
          ..color = const Color(0xff080c08)
          ..strokeWidth = 2,
      );
      canvas.drawLine(
        Offset(x, cap.top + 4),
        Offset(x, cap.bottom - 5),
        Paint()
          ..color = const Color(0xffa4aaa0)
          ..strokeWidth = .8,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SlideSwitchPainter oldDelegate) =>
      oldDelegate.position != position;
}

class _TuningWheel extends StatefulWidget {
  const _TuningWheel({
    required this.radio,
    required this.memories,
    required this.onDialTune,
    required this.size,
    required this.favouritesOnly,
    required this.onFraction,
  });
  final ValueChanged<RadioStation> onDialTune;
  final double size;
  final ValueChanged<double> onFraction;
  final bool favouritesOnly;
  final RadioController radio;
  final List<RadioStation> memories;

  @override
  State<_TuningWheel> createState() => _TuningWheelState();
}

class _TuningWheelState extends State<_TuningWheel> {
  double get _size => widget.size;
  double? _previousAngle;
  double _remainder = 0;
  double _freeAngle = 0;
  int? _pointer;
  final _focus = FocusNode();

  @override
  void didUpdateWidget(covariant _TuningWheel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.favouritesOnly != widget.favouritesOnly) {
      _freeAngle = 0;
      _remainder = 0;
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    if (_pointer != null) {
      final radio = widget.radio;
      scheduleMicrotask(() => radio.setDialMoving(false));
    }
    super.dispose();
  }

  int get _index => widget.memories.indexWhere(
    (station) => station.id == widget.radio.dialStation?.id,
  );
  double get _spacing => 2 * math.pi / _heritageSlots;

  int? _nextIndex(int direction) {
    final count = widget.memories.length;
    if (count == 0) {
      return null;
    }
    if (_index < 0) {
      return direction > 0 ? 0 : count - 1;
    }
    if (count < 2) {
      return null;
    }
    final target = _index + direction;
    // Occupied positions on the fixed favourites scale are bounded. ALL
    // is a continuous, unnumbered wheel and wraps in personal library order.
    if (widget.favouritesOnly) {
      return target >= 0 && target < count ? target : null;
    }
    return target % count;
  }

  bool _step(int direction) {
    final next = _nextIndex(direction);
    if (next == null) {
      return false;
    }
    if (!widget.favouritesOnly) {
      setState(() => _freeAngle -= direction * _spacing);
    }
    widget.onDialTune(widget.memories[next]);
    return true;
  }

  double? _angle(Offset point) {
    final delta = point - Offset(_size / 2, _size / 2);
    if (delta.distance < 12) {
      return null;
    }
    return math.atan2(delta.dy, delta.dx);
  }

  void _finishDrag() {
    if (_remainder.abs() > _spacing / 2) {
      _step(_remainder > 0 ? -1 : 1);
    }
    setState(() {
      _pointer = null;
      _previousAngle = null;
      _remainder = 0;
    });
    widget.onFraction(0);
    widget.radio.setDialMoving(false);
  }

  @override
  Widget build(BuildContext context) {
    final station = widget.radio.dialStation;
    final count = widget.memories.length;
    // Screen readers announce the real neighbouring station names. The
    // bounded favourites scale has no adjustment at its occupied ends.
    String? memoryAfterStep(int direction) {
      final next = _nextIndex(direction);
      return next == null ? null : widget.memories[next].name;
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: _size,
          child: _FrequencyWindow(frequency: station?.frequency ?? ''),
        ),
        const SizedBox(height: 3),
        SizedBox(
          width: _size,
          height: _size,
          child: Semantics(
            label: 'Memory tuning dial',
            value: station?.name ?? 'No stations',
            increasedValue: memoryAfterStep(1),
            decreasedValue: memoryAfterStep(-1),
            onIncrease: _nextIndex(1) == null
                ? null
                : () {
                    _step(1);
                  },
            onDecrease: _nextIndex(-1) == null
                ? null
                : () {
                    _step(-1);
                  },
            child: Focus(
              focusNode: _focus,
              onKeyEvent: (node, event) {
                if (event is KeyDownEvent || event is KeyRepeatEvent) {
                  if ([
                    LogicalKeyboardKey.arrowRight,
                    LogicalKeyboardKey.arrowUp,
                  ].contains(event.logicalKey)) {
                    _step(1);
                    return KeyEventResult.handled;
                  }
                  if ([
                    LogicalKeyboardKey.arrowLeft,
                    LogicalKeyboardKey.arrowDown,
                  ].contains(event.logicalKey)) {
                    _step(-1);
                    return KeyEventResult.handled;
                  }
                }
                return KeyEventResult.ignored;
              },
              child: RawGestureDetector(
                // A wheel drag belongs to the wheel, not the enclosing page's
                // vertical scrolling recognizer. Raw movement includes the first
                // few pixels, so the scale tracks the pointer without gesture slop.
                gestures: <Type, GestureRecognizerFactory>{
                  EagerGestureRecognizer:
                      GestureRecognizerFactoryWithHandlers<
                        EagerGestureRecognizer
                      >(EagerGestureRecognizer.new, (_) {}),
                },
                behavior: HitTestBehavior.opaque,
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerSignal: (event) {
                    if (event is PointerScrollEvent &&
                        event.scrollDelta.dy != 0) {
                      GestureBinding.instance.pointerSignalResolver.register(
                        event,
                        (_) {
                          _focus.requestFocus();
                          _step(event.scrollDelta.dy < 0 ? 1 : -1);
                        },
                      );
                    }
                  },
                  onPointerDown: (event) {
                    if (_pointer != null ||
                        (event.buttons & kPrimaryButton) == 0) {
                      return;
                    }
                    _focus.requestFocus();
                    _pointer = event.pointer;
                    _previousAngle = _angle(event.localPosition);
                  },
                  onPointerMove: (event) {
                    if (_pointer != event.pointer || count < 2) {
                      return;
                    }
                    final previous = _previousAngle;
                    final angle = _angle(event.localPosition);
                    _previousAngle = angle;
                    if (previous != null && angle != null) {
                      _remainder +=
                          (angle - previous + math.pi) % (2 * math.pi) -
                          math.pi;
                    } else if (previous == null && angle == null) {
                      // A drag near the hub can also operate the knob, where a
                      // polar angle is unstable. Right/up advances the station.
                      _remainder -=
                          (event.localDelta.dx - event.localDelta.dy) /
                          (_size / 3);
                    }
                    widget.radio.setDialMoving(true);
                    if (widget.favouritesOnly &&
                        ((_remainder > 0 && _nextIndex(-1) == null) ||
                            (_remainder < 0 && _nextIndex(1) == null))) {
                      _remainder = 0;
                    }
                    while (_remainder >= _spacing / 2) {
                      if (!_step(-1)) {
                        _remainder = 0;
                        break;
                      }
                      _remainder -= _spacing;
                    }
                    while (_remainder < -_spacing / 2) {
                      if (!_step(1)) {
                        _remainder = 0;
                        break;
                      }
                      _remainder += _spacing;
                    }
                    if (widget.favouritesOnly &&
                        ((_remainder > 0 && _nextIndex(-1) == null) ||
                            (_remainder < 0 && _nextIndex(1) == null))) {
                      _remainder = 0;
                    }
                    widget.onFraction(-_remainder / _spacing);
                    setState(() {});
                  },
                  onPointerUp: (event) {
                    if (_pointer == event.pointer) {
                      _finishDrag();
                    }
                  },
                  onPointerCancel: (event) {
                    if (_pointer == event.pointer) {
                      _finishDrag();
                    }
                  },
                  child: CustomPaint(
                    key: const Key('heritage-wheel'),
                    painter: _MemoryWheelPainter(
                      numbered: widget.favouritesOnly,
                      angle:
                          (widget.favouritesOnly
                              ? -math.max(_index, 0) * _spacing
                              : _freeAngle) +
                          _remainder,
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _MemoryWheelPainter extends CustomPainter {
  const _MemoryWheelPainter({required this.numbered, required this.angle});
  final bool numbered;
  final double angle;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    // The machined ring rotates with the tuning wheel.
    final outer = radius - 8;
    // The stationary collar sits on the chassis; the ring and hub project
    // above it. Each has its own contact shadow and bevel.
    canvas.drawCircle(
      centre + const Offset(2, 3),
      outer + 4,
      Paint()
        ..color = const Color(0xd0000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    );
    canvas.drawCircle(
      centre,
      outer + 4,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff8a8976), Color(0xff151912), Color(0xff4c5043)],
        ).createShader(Rect.fromCircle(center: centre, radius: outer + 4)),
    );
    canvas.drawCircle(
      centre + const Offset(1, 2),
      outer + 1,
      Paint()..color = const Color(0xff0d100b),
    );
    canvas.drawCircle(
      centre,
      outer,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xffd9dbd4), Color(0xfff0f1eb), Color(0xff777e75)],
        ).createShader(Rect.fromCircle(center: centre, radius: outer)),
    );
    canvas.drawCircle(
      centre,
      outer - 4,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-.35, -.45),
          radius: 1.15,
          colors: [Color(0xff343a32), Color(0xff242a22), Color(0xff171d17)],
        ).createShader(Rect.fromCircle(center: centre, radius: outer)),
    );
    final tick = Paint()
      ..strokeCap = StrokeCap.round
      ..color = _ivory;
    for (var index = 0; index < 120; index++) {
      final theta = index * 2 * math.pi / 120 + angle;
      final unit = Offset(math.cos(theta), math.sin(theta));
      final major = index % 5 == 0;
      canvas.drawLine(
        centre + unit * (outer - 8),
        centre + unit * (outer - (major ? 10 : 9)),
        tick..strokeWidth = major ? 1.3 : .6,
      );
    }
    // Numbers are physically printed on the rotating ring. The fixed
    // red pointer at twelve o'clock indexes the corresponding paper entry.
    if (numbered) {
      for (var index = 0; index < _heritageSlots; index++) {
        final theta =
            -math.pi / 2 + index * 2 * math.pi / _heritageSlots + angle;
        final unit = Offset(math.cos(theta), math.sin(theta));
        canvas.drawLine(
          centre + unit * (outer - 3),
          centre + unit * (outer - 10),
          Paint()
            ..color = const Color(0xffe0e3db)
            ..strokeWidth = 1.5,
        );
        final label = TextPainter(
          text: TextSpan(
            text: '${index + 1}',
            style: const TextStyle(
              color: Color(0xffe2e4da),
              fontSize: 9,
              fontFamily: _instrumentFont,
              fontFamilyFallback: _instrumentFallback,
              fontWeight: FontWeight.w600,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final at = centre + unit * (outer - 20);
        label.paint(canvas, at - Offset(label.width / 2, label.height / 2));
        label.dispose();
      }
    }
    // A substantial machined grip sits above the printed scale. The
    // fluted rim rotates, while highlights stay fixed in space.
    final centreRadius = outer * .72;
    final knobBounds = Rect.fromCircle(center: centre, radius: centreRadius);
    canvas.drawCircle(
      centre + const Offset(3, 6),
      centreRadius + 2,
      Paint()
        ..color = const Color(0xd5000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawCircle(
      centre + const Offset(0, 4),
      centreRadius,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [Color(0xff4f5144), Color(0xff0d100b), Color(0xff252a20)],
        ).createShader(knobBounds),
    );
    canvas.drawCircle(
      centre,
      centreRadius,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff9b9a86), Color(0xff494d43), Color(0xff10120e)],
          stops: [0, .35, 1],
        ).createShader(knobBounds),
    );
    for (var flute = 0; flute < 96; flute++) {
      final theta = flute * 2 * math.pi / 96 + angle;
      final direction = Offset(math.cos(theta), math.sin(theta));
      final light = (.5 + .5 * math.cos(theta + 2.3));
      canvas.drawLine(
        centre + direction * (centreRadius - 1),
        centre + direction * (centreRadius - 10),
        Paint()
          ..color = Color.lerp(
            const Color(0xff161912),
            const Color(0xffc5cbc2),
            light,
          )!
          ..strokeWidth = 1.4,
      );
    }
    final faceRadius = centreRadius - 11;
    _paintAluminiumDisc(canvas, centre, faceRadius);
    canvas.drawArc(
      Rect.fromCircle(center: centre, radius: faceRadius - 1),
      math.pi,
      math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = const Color(0xffaaa998),
    );
    canvas.drawArc(
      Rect.fromCircle(center: centre, radius: faceRadius - 1),
      0,
      math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = const Color(0xff11170e),
    );
    final pointer = Path()
      ..moveTo(centre.dx - 5, 1)
      ..lineTo(centre.dx + 5, 1)
      ..lineTo(centre.dx, 13)
      ..close();
    canvas.drawPath(
      pointer.shift(const Offset(0, 1)),
      Paint()..color = const Color(0xff141611),
    );
    canvas.drawPath(pointer, Paint()..color = const Color(0xffe6e8df));
  }

  @override
  bool shouldRepaint(covariant _MemoryWheelPainter oldDelegate) =>
      oldDelegate.numbered != numbered || oldDelegate.angle != angle;
}

// Numeric readout above the wheel. Catalogue frequencies are metadata, not
// the frequency of the internet transport. Never manufacture a missing value.
class _FrequencyWindow extends StatelessWidget {
  const _FrequencyWindow({required this.frequency});
  final String frequency;

  @override
  Widget build(BuildContext context) {
    final entries = frequency.split('/').map((part) => part.trim()).toList();
    final first = entries.first;
    final digits = RegExp(r'^[0-9.]+').stringMatch(first) ?? '';
    final firstUnits = first.replaceFirst(RegExp(r'^[0-9.]+'), '').trim();
    final suffix = entries.last.replaceFirst(RegExp(r'^[0-9.]+'), '').trim();
    final units = (firstUnits.isEmpty ? suffix : firstUnits).toLowerCase();
    final known = digits.isNotEmpty;
    // A fixed six-position display and four permanent lamp apertures.
    final value = known && digits.replaceAll('.', '').length <= 6
        ? digits
        : '----';
    const tint = Color(0xffd9ac62);
    return Tooltip(
      message: frequency.isEmpty
          ? 'Broadcast frequency not available'
          : frequency,
      child: Semantics(
        label: 'Broadcast frequency',
        value: frequency.isEmpty ? 'Not available' : frequency,
        child: Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: const Color(0xff15140f),
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: const Color(0xff74634a)),
            boxShadow: const [
              BoxShadow(
                color: Color(0xb0000000),
                blurRadius: 3,
                offset: Offset(2, 3),
              ),
            ],
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CustomPaint(
                  size: const Size(90, 24),
                  painter: _SegmentPainter(value),
                ),
                const SizedBox(width: 5),
                Column(
                  children: [
                    Row(
                      children: [
                        _Annunciator(
                          label: 'kHz',
                          lit: known && units.contains('khz'),
                          tint: tint,
                          width: 32,
                          height: 19,
                        ),
                        _Annunciator(
                          label: 'MHz',
                          lit: known && units.contains('mhz'),
                          tint: tint,
                          width: 32,
                          height: 19,
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        _Annunciator(
                          label: 'AM',
                          lit:
                              known &&
                              (units.contains('am') || units.contains('mw')),
                          tint: tint,
                          width: 32,
                          height: 19,
                        ),
                        _Annunciator(
                          label: 'FM',
                          lit: known && units.contains('fm'),
                          tint: tint,
                          width: 32,
                          height: 19,
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// Seven individually drawn luminous bars per digit, including the unlit
// elements. This remains sharp at every device pixel ratio.
class _SegmentPainter extends CustomPainter {
  const _SegmentPainter(this.digits);
  final String digits;
  static const _patterns = <String, String>{
    '0': 'abcdef',
    '1': 'bc',
    '2': 'abdeg',
    '3': 'abcdg',
    '4': 'bcfg',
    '5': 'acdfg',
    '6': 'acdefg',
    '7': 'abc',
    '8': 'abcdefg',
    '9': 'abcdfg',
    '-': 'g',
  };

  @override
  void paint(Canvas canvas, Size size) {
    const segments = <String, List<Offset>>{
      'a': [Offset(3, 2), Offset(11, 2)],
      'b': [Offset(12, 4), Offset(12, 10)],
      'c': [Offset(12, 14), Offset(12, 20)],
      'd': [Offset(3, 22), Offset(11, 22)],
      'e': [Offset(2, 14), Offset(2, 20)],
      'f': [Offset(2, 4), Offset(2, 10)],
      'g': [Offset(3, 12), Offset(11, 12)],
    };
    final cells = digits.replaceAll('.', '').padLeft(6);
    final point = digits.indexOf('.');
    final pointCell = point < 0
        ? -1
        : 6 - digits.replaceAll('.', '').length + point - 1;
    for (var index = 0; index < 6; index++) {
      final origin = Offset(index * 15.0, 0);
      final character = cells[index];
      canvas.drawCircle(
        origin + const Offset(14, 22),
        1.0,
        Paint()..color = index == pointCell ? _accent : const Color(0xff35291c),
      );
      final lit = _patterns[character] ?? '';
      for (final segment in segments.entries) {
        final start = origin + segment.value[0];
        final end = origin + segment.value[1];
        if (lit.contains(segment.key)) {
          canvas.drawLine(
            start,
            end,
            Paint()
              ..color = const Color(0x99fca750)
              ..strokeWidth = 4
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
          );
        }
        canvas.drawLine(
          start,
          end,
          Paint()
            ..color = (lit.contains(segment.key)
                ? const Color(0xffffcc87)
                : const Color(0xff35291c))
            ..strokeWidth = 2.3
            ..strokeCap = StrokeCap.round,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SegmentPainter oldDelegate) =>
      oldDelegate.digits != digits;
}

class _GainDial extends StatelessWidget {
  const _GainDial({required this.radio});
  final RadioController radio;
  static const _size = 126.0;

  void _setFromPointer(Offset point) {
    final delta = point - const Offset(_size / 2, _size / 2);
    if (delta.distance < 12) {
      return;
    }
    // The calibrated 270-degree arc runs clockwise from minimum to maximum.
    final angle =
        (math.atan2(delta.dy, delta.dx) - 3 * math.pi / 4 + 2 * math.pi) %
        (2 * math.pi);
    final maximum = 3 * math.pi / 2;
    final value = angle <= maximum
        ? angle / maximum
        : (angle - maximum < 2 * math.pi - angle ? 1.0 : 0.0);
    radio.setVolume(value * 100);
  }

  @override
  Widget build(BuildContext context) {
    // Match the controller's volume limits and five-point adjustment steps.
    final volume = radio.volume;
    final increasedVolume = (volume + 5).clamp(0.0, 100.0).toDouble();
    final decreasedVolume = (volume - 5).clamp(0.0, 100.0).toDouble();
    return SizedBox(
      width: _size,
      height: _size,
      child: Semantics(
        label: 'Receiver volume',
        value: '${volume.round()}%',
        increasedValue: volume < 100 ? '${increasedVolume.round()}%' : null,
        decreasedValue: volume > 0 ? '${decreasedVolume.round()}%' : null,
        onIncrease: volume < 100
            ? () => radio.setVolume(increasedVolume)
            : null,
        onDecrease: volume > 0 ? () => radio.setVolume(decreasedVolume) : null,
        child: Focus(
          onKeyEvent: (node, event) {
            if (event is KeyDownEvent) {
              if ([
                LogicalKeyboardKey.arrowUp,
                LogicalKeyboardKey.arrowRight,
              ].contains(event.logicalKey)) {
                radio.setVolume(radio.volume + 5);
                return KeyEventResult.handled;
              }
              if ([
                LogicalKeyboardKey.arrowDown,
                LogicalKeyboardKey.arrowLeft,
              ].contains(event.logicalKey)) {
                radio.setVolume(radio.volume - 5);
                return KeyEventResult.handled;
              }
            }
            return KeyEventResult.ignored;
          },
          child: Listener(
            onPointerSignal: (event) {
              if (event is PointerScrollEvent && event.scrollDelta.dy != 0) {
                GestureBinding.instance.pointerSignalResolver.register(event, (
                  _,
                ) {
                  radio.setVolume(
                    radio.volume + (event.scrollDelta.dy < 0 ? 5 : -5),
                  );
                });
              }
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (details) => _setFromPointer(details.localPosition),
              onPanUpdate: (details) => _setFromPointer(details.localPosition),
              child: CustomPaint(painter: _GainPainter(volume: radio.volume)),
            ),
          ),
        ),
      ),
    );
  }
}

class _GainPainter extends CustomPainter {
  const _GainPainter({required this.volume});
  final double volume;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 5;
    final paint = Paint()..strokeCap = StrokeCap.round;
    for (var index = 0; index <= 20; index++) {
      final theta = 3 * math.pi / 4 + index / 20 * 3 * math.pi / 2;
      final vector = Offset(math.cos(theta), math.sin(theta));
      final major = index % 5 == 0;
      canvas.drawLine(
        centre + vector * radius,
        centre + vector * (radius - (major ? 10 : 5)),
        paint
          ..strokeWidth = (major ? 1.6 : .8)
          ..color = _muted,
      );
    }
    final knobRadius = radius - 16;
    canvas.drawCircle(
      centre + const Offset(2, 5),
      knobRadius + 1,
      Paint()
        ..color = const Color(0xd3000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    );
    canvas.drawCircle(
      centre + const Offset(0, 3),
      knobRadius,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [Color(0xff535749), Color(0xff12160f), Color(0xff2c3127)],
        ).createShader(Rect.fromCircle(center: centre, radius: knobRadius)),
    );
    canvas.drawCircle(
      centre,
      knobRadius,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff8e8b7b), Color(0xff383c35), Color(0xff121411)],
        ).createShader(Rect.fromCircle(center: centre, radius: knobRadius)),
    );
    // Fine radial machining on the rim makes rotation legible at a glance.
    for (var tick = 0; tick < 64; tick++) {
      final theta = tick * 2 * math.pi / 64 + volume / 100 * 3 * math.pi / 2;
      final vector = Offset(math.cos(theta), math.sin(theta));
      canvas.drawLine(
        centre + vector * (knobRadius - 1),
        centre + vector * (knobRadius - 5),
        Paint()
          ..color = const Color(0xff171b15)
          ..strokeWidth = .8,
      );
    }
    _paintAluminiumDisc(canvas, centre, knobRadius - 5);
    final theta = 3 * math.pi / 4 + volume / 100 * 3 * math.pi / 2;
    final vector = Offset(math.cos(theta), math.sin(theta));
    canvas.drawLine(
      centre + vector * (knobRadius - 16),
      centre + vector * (knobRadius - 3),
      Paint()
        ..color = _ink
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _GainPainter oldDelegate) =>
      oldDelegate.volume != volume;
}

// Turned aluminium has directional radial reflections and concentric tool
// marks. Keep reflections fixed to the room, not the rotating control.
void _paintAluminiumDisc(Canvas canvas, Offset centre, double radius) {
  final bounds = Rect.fromCircle(center: centre, radius: radius);
  canvas.drawCircle(
    centre,
    radius,
    Paint()
      ..shader = const SweepGradient(
        transform: GradientRotation(-.9),
        colors: [
          Color(0xffeceee7),
          Color(0xffc9cec6),
          Color(0xff7b8379),
          Color(0xffd7dbd3),
          Color(0xfff0f1eb),
          Color(0xffa4aba1),
          Color(0xff747d72),
          Color(0xffeceee7),
        ],
        stops: [0, .12, .28, .41, .53, .66, .8, 1],
      ).createShader(bounds),
  );
  final random = math.Random(52);
  for (var r = 1.0; r < radius - 1; r += .65) {
    final alpha = 8 + random.nextInt(21);
    canvas.drawCircle(
      centre,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .35
        ..color = Color.fromARGB(
          alpha,
          r.round().isEven ? 255 : 25,
          r.round().isEven ? 255 : 30,
          r.round().isEven ? 255 : 25,
        ),
    );
  }
  canvas.drawCircle(
    centre,
    radius - .5,
    Paint()
      ..color = const Color(0xffe0e4dc)
      ..style = PaintingStyle.stroke
      ..strokeWidth = .6,
  );
}
