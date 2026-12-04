import 'dart:async';
import 'dart:math';

import 'package:faithlock/features/paywall/models/scratch_card.dart';
import 'package:faithlock/shared/widgets/cozy/cozy.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

/// "One scratch before you go": the paywall's exit flow ([ScratchCard]). One
/// silver layer covers the three boxes, so a single stroke runs from box to
/// box; a box opens once more than half of it is cleared. A miss slides the
/// ticket out and a fresh one in after a short pause; after the third miss the
/// consolation is revealed. The real odds sit under the ticket. No countdown.
///
/// Reduce Motion or a screen reader: no scratching, a tap on a box (or the
/// Reveal button) opens it.
///
/// Pops the claimed [ScratchPrize], or null when the user leaves.
class ScratchCardSheet extends StatefulWidget {
  const ScratchCardSheet({
    super.key,
    required this.card,
    required this.titleOf,
    required this.termsOf,
    this.onEvent,
  });

  final ScratchCard card;

  /// "-80% on your first year", "Your first week for $0.99".
  final String Function(ScratchPrize prize) titleOf;

  /// The billed terms in full (guideline 3.1.2), from store prices.
  final String Function(ScratchPrize prize) termsOf;

  /// Analytics hook: event name and properties.
  final void Function(String event, Map<String, Object> properties)? onEvent;

  @override
  State<ScratchCardSheet> createState() => _ScratchCardSheetState();
}

class _ScratchCardSheetState extends State<ScratchCardSheet> {
  final Random _random = Random.secure();
  int _index = 0;
  late ScratchTicket _ticket = widget.card.drawTicket(_random);
  final Set<int> _revealed = {};
  ScratchOutcome? _outcome;
  int _surfaceId = 0;

  /// -1 sliding out to the left, 1 waiting on the right, 0 in place.
  double _slide = 0;
  bool _slideAnimated = true;

  ScratchCard get _card => widget.card;

  bool get _tapToReveal {
    final media = MediaQuery.of(context);
    return media.disableAnimations || media.accessibleNavigation;
  }

  @override
  void initState() {
    super.initState();
    widget.onEvent?.call('scratch_card_viewed', {
      'prizes': _card.prizes.map((p) => p.name).join(','),
      'miss_chance': _card.missChance,
    });
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    return Container(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.92),
      decoration: ShapeDecoration(
        color: CozyColors.background,
        shape: CozyTokens.smoothTop(CozyTokens.radiusLg),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 14, 24, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(
                    color: CozyColors.border,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              _header(),
              const SizedBox(height: 18),
              AnimatedSlide(
                offset: Offset(reduceMotion ? 0 : _slide * 1.3, 0),
                duration: _slideAnimated
                    ? const Duration(milliseconds: 350)
                    : Duration.zero,
                curve: _slide == 0 ? Curves.easeOutBack : Curves.easeIn,
                child: AnimatedOpacity(
                  opacity: _slide == 0 ? 1 : 0,
                  duration: _slideAnimated
                      ? const Duration(milliseconds: 300)
                      : Duration.zero,
                  child: _ticketView(),
                ),
              ),
              const SizedBox(height: 14),
              _tries(),
              const SizedBox(height: 14),
              _result(),
              const SizedBox(height: 18),
              _odds(),
            ],
          ),
        ),
      ),
    );
  }

  // MARK: Parts

  Widget _header() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text('scratch_title'.tr, style: CozyText.title),
              ),
            ),
            const SizedBox(width: 12),
            Semantics(
              button: true,
              label: 'scratch_closeLabel'.tr,
              child: GestureDetector(
                onTap: _close,
                behavior: HitTestBehavior.opaque,
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: const BoxDecoration(
                    color: CozyColors.surfaceMuted,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.close_rounded,
                      size: 20, color: CozyColors.ink),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text('scratch_subtitle'.tr,
            style: CozyText.subtitle.copyWith(fontSize: 15)),
      ],
    );
  }

  Widget _ticketView() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: ShapeDecoration(
        color: CozyColors.surface,
        shape: CozyTokens.smooth(
          CozyTokens.radiusMd,
          side: const BorderSide(
              color: CozyColors.ink, width: CozyTokens.borderWidth),
        ),
        shadows: CozyTokens.shadowHard,
      ),
      child: Column(
        children: [
          Row(
            children: [
              Text('scratch_ticketBrand'.tr,
                  style: CozyText.label.copyWith(
                      fontSize: 12, color: CozyColors.primaryDark)),
              const Spacer(),
              Text(
                'scratch_ticketCount'.trParams({
                  'n': '${_index + 1}',
                  'total': '${ScratchCard.tickets}',
                }),
                style: CozyText.label
                    .copyWith(fontSize: 12, color: CozyColors.primaryDark),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _ScratchSurface(
            key: ValueKey(_surfaceId),
            symbols: _ticket.symbols,
            revealed: _revealed,
            isWin: _ticket.prize != null,
            scratchable: !_tapToReveal,
            onReveal: _reveal,
          ),
          if (_tapToReveal && _revealed.length < 3) ...[
            const SizedBox(height: 12),
            CozyButton(
              text: 'scratch_reveal'.tr,
              height: 48,
              borderRadius: CozyTokens.radiusPill,
              onTap: () {
                for (var box = 0; box < 3; box++) {
                  _reveal(box);
                }
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _tries() {
    return Semantics(
      label: 'scratch_ticketCount'.trParams({
        'n': '${_index + 1}',
        'total': '${ScratchCard.tickets}',
      }),
      child: ExcludeSemantics(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var n = 0; n < ScratchCard.tickets; n++)
              Container(
                width: 9,
                height: 9,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: n <= _index ? CozyColors.primary : CozyColors.border,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _result() {
    final outcome = _outcome;
    final children = <Widget>[];
    if (outcome == null) {
      children.add(_small(_tapToReveal
          ? 'scratch_hintTap'.tr
          : 'scratch_hintScratch'.tr));
    } else {
      switch (outcome.type) {
        case ScratchOutcomeType.nextTicket:
          children
            ..add(_big('scratch_missTitle'.tr))
            ..add(_small('scratch_missNext'.tr));
        case ScratchOutcomeType.won:
          final prize = outcome.prize!;
          children
            ..add(_big(widget.titleOf(prize)))
            ..add(_small(widget.termsOf(prize)))
            ..add(_actions(prize));
        case ScratchOutcomeType.consolation:
          final prize = outcome.prize!;
          children
            ..add(_big(widget.titleOf(prize)))
            ..add(_small('scratch_consolation'.tr))
            ..add(_small(widget.termsOf(prize)))
            ..add(_actions(prize));
      }
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 76),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final child in children)
            Padding(padding: const EdgeInsets.only(top: 4), child: child),
        ],
      ),
    );
  }

  Widget _big(String text) => Text(text,
      textAlign: TextAlign.center, style: CozyText.title.copyWith(fontSize: 22));

  Widget _small(String text) => Text(text,
      textAlign: TextAlign.center,
      style: CozyText.subtitle.copyWith(fontSize: 14));

  Widget _actions(ScratchPrize prize) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        children: [
          CozyButton(
            text: 'scratch_claim'.tr,
            height: 58,
            borderRadius: CozyTokens.radiusPill,
            onTap: () {
              widget.onEvent?.call('scratch_card_claimed', {
                'prize': prize.name,
                'ticket': _index + 1,
              });
              Get.back(result: prize);
            },
          ),
          TextButton(
            onPressed: _close,
            child: Text('scratch_noThanks'.tr,
                style: CozyText.subtitle.copyWith(fontSize: 14)),
          ),
        ],
      ),
    );
  }

  /// The odds the draw really uses ([ScratchCard]), and the consolation rule.
  Widget _odds() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('scratch_oddsTitle'.tr,
            style: CozyText.label
                .copyWith(fontSize: 12, color: CozyColors.inkMuted)),
        const SizedBox(height: 6),
        for (final prize in _card.prizes)
          _oddsRow(prize.symbol, widget.titleOf(prize), _card.chanceOf(prize)),
        _oddsRow(ScratchSymbol.cloud, 'scratch_noMatch'.tr, _card.missChance),
        const SizedBox(height: 4),
        Text(
          'scratch_consolationRule'
              .trParams({'prize': widget.titleOf(_card.consolation)}),
          style: CozyText.subtitle.copyWith(fontSize: 12),
        ),
      ],
    );
  }

  Widget _oddsRow(ScratchSymbol symbol, String title, double chance) {
    final style = CozyText.body.copyWith(fontSize: 13, color: CozyColors.ink);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            ExcludeSemantics(
              child: SizedBox(
                  width: 22,
                  child: Text(symbol.emoji, style: const TextStyle(fontSize: 13))),
            ),
            Expanded(child: Text(title, style: style)),
            Text(ScratchCard.formatChance(chance),
                style: style.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()])),
          ],
        ),
      ),
    );
  }

  // MARK: Play

  void _reveal(int box) {
    if (_outcome != null || _revealed.contains(box)) return;
    setState(() => _revealed.add(box));
    HapticFeedback.selectionClick();
    if (_revealed.length == 3) _settle();
  }

  void _settle() {
    final next = _card.outcomeOf(_ticket, _index);
    setState(() => _outcome = next);
    switch (next.type) {
      case ScratchOutcomeType.won:
        HapticFeedback.heavyImpact();
        widget.onEvent?.call('scratch_card_result', {
          'result': 'won',
          'prize': next.prize!.name,
          'ticket': _index + 1,
        });
      case ScratchOutcomeType.consolation:
        HapticFeedback.mediumImpact();
        widget.onEvent?.call('scratch_card_result', {
          'result': 'consolation',
          'prize': next.prize!.name,
          'ticket': _index + 1,
        });
      case ScratchOutcomeType.nextTicket:
        unawaited(_nextTicket());
    }
  }

  /// After a miss: a pause, the ticket slides out, a fresh one slides in.
  Future<void> _nextTicket() async {
    await Future<void>.delayed(const Duration(milliseconds: 1300));
    if (!mounted) return;
    setState(() {
      _slideAnimated = true;
      _slide = -1;
    });
    await Future<void>.delayed(const Duration(milliseconds: 360));
    if (!mounted) return;
    setState(() {
      _index += 1;
      _ticket = _card.drawTicket(_random);
      _revealed.clear();
      _outcome = null;
      _surfaceId += 1;
      _slideAnimated = false;
      _slide = 1;
    });
    await Future<void>.delayed(const Duration(milliseconds: 30));
    if (!mounted) return;
    setState(() {
      _slideAnimated = true;
      _slide = 0;
    });
  }

  void _close() {
    widget.onEvent?.call('scratch_card_closed', {
      'ticket': _index + 1,
      'revealed': _outcome?.prize != null,
    });
    Get.back(result: null);
  }
}

/// The three boxes of a ticket under one silver layer.
class _ScratchSurface extends StatefulWidget {
  const _ScratchSurface({
    super.key,
    required this.symbols,
    required this.revealed,
    required this.isWin,
    required this.scratchable,
    required this.onReveal,
  });

  final List<ScratchSymbol> symbols;
  final Set<int> revealed;
  final bool isWin;

  /// False with Reduce Motion or a screen reader: a tap opens a box.
  final bool scratchable;
  final void Function(int box) onReveal;

  static const double gap = 10;
  static const double brush = 34;
  static const int grid = 12;
  static const double threshold = 0.5;

  /// Three square boxes side by side, centred.
  static List<Rect> boxes(Size size) {
    final side = min((size.width - 2 * gap) / 3, size.height);
    final originX = (size.width - (3 * side + 2 * gap)) / 2;
    final originY = (size.height - side) / 2;
    return List.generate(3,
        (i) => Rect.fromLTWH(originX + i * (side + gap), originY, side, side));
  }

  @override
  State<_ScratchSurface> createState() => _ScratchSurfaceState();
}

class _ScratchSurfaceState extends State<_ScratchSurface> {
  final List<List<Offset>> _strokes = [];

  /// Sample points of each box already scratched, out of `grid × grid`.
  final List<Set<int>> _cleared = [{}, {}, {}];

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 3.2,
      child: LayoutBuilder(builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final rects = _ScratchSurface.boxes(size);
        return Stack(
          children: [
            for (var box = 0; box < 3; box++)
              Positioned.fromRect(rect: rects[box], child: _symbolBox(box)),
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !widget.scratchable,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (d) => _start(d.localPosition, rects),
                  onPanUpdate: (d) => _extend(d.localPosition, rects),
                  child: ExcludeSemantics(
                    child: CustomPaint(
                      size: size,
                      painter: _SilverPainter(
                        rects: rects,
                        revealed: widget.revealed,
                        strokes: _strokes,
                        label: widget.scratchable ? 'scratch_box'.tr : null,
                        brush: _ScratchSurface.brush,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      }),
    );
  }

  Widget _symbolBox(int box) {
    final symbol = widget.symbols[box];
    final isOpen = widget.revealed.contains(box);
    return Semantics(
      button: !isOpen,
      label: isOpen
          ? 'scratch_boxOpen'.trParams({'n': '${box + 1}', 'symbol': symbol.emoji})
          : 'scratch_boxHidden'.trParams({'n': '${box + 1}'}),
      onTap: isOpen ? null : () => widget.onReveal(box),
      child: GestureDetector(
        onTap: widget.scratchable ? null : () => widget.onReveal(box),
        child: Container(
          decoration: ShapeDecoration(
            color: Colors.white,
            shape: CozyTokens.smooth(
              CozyTokens.radiusSm,
              side: const BorderSide(color: CozyColors.border, width: 2),
            ),
          ),
          alignment: Alignment.center,
          child: AnimatedScale(
            scale: isOpen ? (widget.isWin ? 1.1 : 1) : 0.7,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutBack,
            child: Opacity(
              opacity: isOpen || widget.scratchable ? 1 : 0,
              child: FittedBox(
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Text(symbol.emoji, style: const TextStyle(fontSize: 40)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _start(Offset point, List<Rect> rects) {
    setState(() => _strokes.add([point]));
    _clear(point, point, rects);
  }

  void _extend(Offset point, List<Rect> rects) {
    if (_strokes.isEmpty) return _start(point, rects);
    final previous = _strokes.last.last;
    setState(() => _strokes.last.add(point));
    _clear(previous, point, rects);
  }

  /// Marks the samples the brush went over; a box past the threshold opens.
  void _clear(Offset a, Offset b, List<Rect> rects) {
    const grid = _ScratchSurface.grid;
    const samples = grid * grid;
    const radius = _ScratchSurface.brush / 2;
    final segment = Rect.fromPoints(a, b).inflate(_ScratchSurface.brush);
    for (var box = 0; box < 3; box++) {
      if (widget.revealed.contains(box)) continue;
      final rect = rects[box];
      if (!rect.overlaps(segment)) continue;
      for (var s = 0; s < samples; s++) {
        if (_cleared[box].contains(s)) continue;
        final point = Offset(
          rect.left + (s % grid + 0.5) * rect.width / grid,
          rect.top + (s ~/ grid + 0.5) * rect.height / grid,
        );
        if (_distanceToSegment(point, a, b) <= radius) _cleared[box].add(s);
      }
      if (_cleared[box].length / samples > _ScratchSurface.threshold) {
        widget.onReveal(box);
      }
    }
  }

  static double _distanceToSegment(Offset p, Offset a, Offset b) {
    final d = b - a;
    final lengthSquared = d.distanceSquared;
    if (lengthSquared == 0) return (p - a).distance;
    final t = (((p.dx - a.dx) * d.dx + (p.dy - a.dy) * d.dy) / lengthSquared)
        .clamp(0.0, 1.0);
    return (p - (a + d * t)).distance;
  }
}

class _SilverPainter extends CustomPainter {
  _SilverPainter({
    required this.rects,
    required this.revealed,
    required this.strokes,
    required this.label,
    required this.brush,
  });

  final List<Rect> rects;
  final Set<int> revealed;
  final List<List<Offset>> strokes;
  final String? label;
  final double brush;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.saveLayer(Offset.zero & size, Paint());
    for (var box = 0; box < rects.length; box++) {
      if (revealed.contains(box)) continue;
      final rect = rects[box];
      final rrect = RRect.fromRectAndRadius(
          rect, const Radius.circular(CozyTokens.radiusSm));
      canvas.drawRRect(
        rrect,
        Paint()
          ..shader = const LinearGradient(
            colors: [Color(0xFFD9CDB4), Color(0xFFF3EBDA), Color(0xFFCDBF9F)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ).createShader(rect),
      );
      if (label != null) {
        final painter = TextPainter(
          text: TextSpan(
            text: label,
            style: CozyText.label
                .copyWith(fontSize: 13, color: const Color(0xFF9C8773)),
          ),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: rect.width);
        painter.paint(
            canvas,
            rect.center -
                Offset(painter.width / 2, painter.height / 2));
      }
    }
    final eraser = Paint()
      ..blendMode = BlendMode.clear
      ..strokeWidth = brush
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    for (final stroke in strokes) {
      if (stroke.length == 1) {
        canvas.drawCircle(
            stroke.first, brush / 2, Paint()..blendMode = BlendMode.clear);
      } else {
        canvas.drawPath(Path()..addPolygon(stroke, false), eraser);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SilverPainter old) => true;
}
