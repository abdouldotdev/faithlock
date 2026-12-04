import 'dart:math';

import 'package:flutter/foundation.dart';

// The paywall's exit flow: one scratch card with up to three tickets.
//
// Honesty rules (money): every prize is an offer this user can buy right now,
// loaded from the store before the card is built ([ScratchCard.make]). Each
// ticket is drawn with a real random generator over the prizes and a miss,
// with the weights below; the odds printed under the ticket are computed from
// these same weights. A ticket is not rigged: a win shows three of the prize's
// symbol, a miss shows three symbols that never all match. After three misses
// the consolation (the $0.99 week when it is a prize, otherwise the best
// offer) is given anyway, and the card says so up front.

/// What a box can show. [cloud] is never a prize: it fills the misses.
enum ScratchSymbol {
  dove,
  cross,
  cloud;

  String get emoji => switch (this) {
        ScratchSymbol.dove => '🕊️',
        ScratchSymbol.cross => '✝️',
        ScratchSymbol.cloud => '☁️',
      };
}

/// The offers a ticket can win.
enum ScratchPrizeKind {
  /// First year at a discount: the remote exit offer (`exit_offer` metadata).
  promo,

  /// First week at an introductory price (never-subscribed users).
  introWeek,
}

/// One prize of the card: an offer the user can buy now, with its symbol and
/// draw weight.
@immutable
class ScratchPrize {
  const ScratchPrize._(this.kind, {this.percent});

  const ScratchPrize.promo({required int percent})
      : this._(ScratchPrizeKind.promo, percent: percent);

  const ScratchPrize.introWeek() : this._(ScratchPrizeKind.introWeek);

  final ScratchPrizeKind kind;

  /// Discount on the first year; null for the intro week.
  final int? percent;

  ScratchSymbol get symbol => switch (kind) {
        ScratchPrizeKind.promo => ScratchSymbol.cross,
        ScratchPrizeKind.introWeek => ScratchSymbol.dove,
      };

  /// Draw weight out of [ScratchCard.totalWeight]: the bigger the discount,
  /// the rarer. Same weights as Sunup's card.
  int get weight => switch (kind) {
        ScratchPrizeKind.promo => 10,
        ScratchPrizeKind.introWeek => 20,
      };

  /// Analytics name.
  String get name => kind.name;

  @override
  bool operator ==(Object other) =>
      other is ScratchPrize && other.kind == kind && other.percent == percent;

  @override
  int get hashCode => Object.hash(kind, percent);
}

/// One ticket: its three boxes and the prize they show, or null for a miss.
@immutable
class ScratchTicket {
  const ScratchTicket(this.symbols, this.prize);

  final List<ScratchSymbol> symbols;
  final ScratchPrize? prize;
}

enum ScratchOutcomeType { won, nextTicket, consolation }

@immutable
class ScratchOutcome {
  const ScratchOutcome.won(ScratchPrize this.prize)
      : type = ScratchOutcomeType.won;
  const ScratchOutcome.nextTicket()
      : type = ScratchOutcomeType.nextTicket,
        prize = null;
  const ScratchOutcome.consolation(ScratchPrize this.prize)
      : type = ScratchOutcomeType.consolation;

  final ScratchOutcomeType type;
  final ScratchPrize? prize;
}

/// The card of one paywall session: its prizes and the real odds of a ticket.
@immutable
class ScratchCard {
  const ScratchCard._(this.prizes);

  static const int tickets = 3;

  /// Weight of "no match" on each ticket.
  static const int missWeight = 42;

  /// Best first, never empty.
  final List<ScratchPrize> prizes;

  /// The card built from the offers this user can get, or null when none
  /// loaded: the close button then closes at once.
  static ScratchCard? make({int? promoPercent, bool introWeek = false}) {
    final prizes = <ScratchPrize>[
      if (promoPercent != null && promoPercent >= 1 && promoPercent <= 99)
        ScratchPrize.promo(percent: promoPercent),
      if (introWeek) const ScratchPrize.introWeek(),
    ];
    if (prizes.isEmpty) return null;
    return ScratchCard._(List.unmodifiable(prizes));
  }

  int get totalWeight => prizes.fold(missWeight, (sum, p) => sum + p.weight);

  /// Chance that one ticket wins [prize].
  double chanceOf(ScratchPrize prize) => prize.weight / totalWeight;

  /// Chance that one ticket wins nothing.
  double get missChance => missWeight / totalWeight;

  /// Given after three tickets without a match: the intro week when it is a
  /// prize, otherwise the best offer of the card.
  ScratchPrize get consolation => prizes.firstWhere(
      (p) => p.kind == ScratchPrizeKind.introWeek,
      orElse: () => prizes.first);

  /// One ticket: the prize (or a miss) drawn over the weights, then its boxes.
  ScratchTicket drawTicket(Random random) {
    var roll = random.nextInt(totalWeight);
    for (final prize in prizes) {
      if (roll < prize.weight) {
        return ScratchTicket(List.filled(3, prize.symbol), prize);
      }
      roll -= prize.weight;
    }
    // A miss: any symbols of the card, never three of a kind.
    final pool = [...prizes.map((p) => p.symbol), ScratchSymbol.cloud];
    List<ScratchSymbol> symbols;
    do {
      symbols = List.generate(3, (_) => pool[random.nextInt(pool.length)]);
    } while (symbols.toSet().length == 1);
    return ScratchTicket(symbols, null);
  }

  /// What follows ticket [index] (0-based).
  ScratchOutcome outcomeOf(ScratchTicket ticket, int index) {
    final prize = ticket.prize;
    if (prize != null) return ScratchOutcome.won(prize);
    if (index + 1 < tickets) return const ScratchOutcome.nextTicket();
    return ScratchOutcome.consolation(consolation);
  }

  /// "12%" or "6.5%": the chance of one ticket, as printed on the card.
  static String formatChance(double value) {
    final percent = value * 100;
    final rounded = (percent * 10).round() / 10;
    return rounded == rounded.roundToDouble()
        ? '${rounded.round()}%'
        : '${rounded.toStringAsFixed(1)}%';
  }
}
