import 'dart:math';

import 'package:faithlock/features/paywall/models/scratch_card.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ScratchCard.make', () {
    test('no offer loaded: no card, the close button just closes', () {
      expect(ScratchCard.make(), isNull);
      expect(ScratchCard.make(promoPercent: 0), isNull);
      expect(ScratchCard.make(promoPercent: 100), isNull);
    });

    test('prizes are the offers that loaded, best first', () {
      final card = ScratchCard.make(promoPercent: 50, introWeek: true)!;
      expect(card.prizes.map((p) => p.kind),
          [ScratchPrizeKind.promo, ScratchPrizeKind.introWeek]);
      expect(card.prizes.first.percent, 50);
    });

    test('consolation is the intro week when it is a prize', () {
      expect(ScratchCard.make(promoPercent: 50, introWeek: true)!.consolation,
          const ScratchPrize.introWeek());
      expect(ScratchCard.make(promoPercent: 30)!.consolation,
          const ScratchPrize.promo(percent: 30));
    });
  });

  group('odds', () {
    test('printed odds are the draw weights and add up to 1', () {
      final card = ScratchCard.make(promoPercent: 50, introWeek: true)!;
      expect(card.totalWeight, 42 + 10 + 20);
      final sum = card.prizes.fold<double>(0, (s, p) => s + card.chanceOf(p)) +
          card.missChance;
      expect(sum, closeTo(1, 1e-9));
    });

    test('the draw follows the printed odds', () {
      final card = ScratchCard.make(promoPercent: 50, introWeek: true)!;
      final random = Random(42);
      const n = 60000;
      final counts = <ScratchPrizeKind?, int>{};
      for (var i = 0; i < n; i++) {
        final kind = card.drawTicket(random).prize?.kind;
        counts[kind] = (counts[kind] ?? 0) + 1;
      }
      for (final prize in card.prizes) {
        expect(counts[prize.kind]! / n, closeTo(card.chanceOf(prize), 0.01));
      }
      expect(counts[null]! / n, closeTo(card.missChance, 0.01));
    });

    test('formats chances as printed', () {
      expect(ScratchCard.formatChance(10 / 72), '13.9%');
      expect(ScratchCard.formatChance(0.5), '50%');
    });
  });

  group('tickets', () {
    test('a win shows three of its symbol, a miss never three of a kind', () {
      final card = ScratchCard.make(promoPercent: 80, introWeek: true)!;
      final random = Random(7);
      for (var i = 0; i < 5000; i++) {
        final ticket = card.drawTicket(random);
        final prize = ticket.prize;
        if (prize != null) {
          expect(ticket.symbols, List.filled(3, prize.symbol));
        } else {
          expect(ticket.symbols.toSet().length, greaterThan(1));
        }
      }
    });

    test('a miss leads to the next ticket, the third miss to consolation', () {
      final card = ScratchCard.make(promoPercent: 50, introWeek: true)!;
      const miss = ScratchTicket(
          [ScratchSymbol.cloud, ScratchSymbol.dove, ScratchSymbol.cross], null);
      expect(card.outcomeOf(miss, 0).type, ScratchOutcomeType.nextTicket);
      expect(card.outcomeOf(miss, 1).type, ScratchOutcomeType.nextTicket);
      final last = card.outcomeOf(miss, 2);
      expect(last.type, ScratchOutcomeType.consolation);
      expect(last.prize, const ScratchPrize.introWeek());
    });

    test('a win settles at once', () {
      final card = ScratchCard.make(promoPercent: 50)!;
      final win = ScratchTicket(List.filled(3, ScratchSymbol.cross),
          const ScratchPrize.promo(percent: 50));
      final outcome = card.outcomeOf(win, 0);
      expect(outcome.type, ScratchOutcomeType.won);
      expect(outcome.prize, const ScratchPrize.promo(percent: 50));
    });
  });
}
