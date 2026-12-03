import 'package:faithlock/features/paywall/models/remote_promo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.utc(2026, 11, 28, 12);

  group('RemotePromo.fromMetadata', () {
    test('reads a full promo, nested maps as the SDK hands them over', () {
      final promo = RemotePromo.fromMetadata({
        'promo': <Object?, Object?>{
          'percent': 80,
          'title': <Object?, Object?>{'fr': 'Black Friday FR', 'en': 'Black Friday'},
          'ends_at': '2026-11-30T23:59:59Z',
          'home_banner': true,
        },
      }, now: now)!;
      expect(promo.percent, 80);
      expect(promo.homeBanner, isTrue);
      expect(promo.title('fr'), 'Black Friday FR');
      expect(promo.title('pt_BR'), 'Black Friday', reason: 'falls back to en');
      expect(promo.remaining(now), const Duration(days: 2, hours: 11, minutes: 59, seconds: 59));
    });

    test('percent alone is enough; no title, no end, no home card', () {
      final promo = RemotePromo.fromMetadata({'promo': {'percent': 30}}, now: now)!;
      expect(promo.title('fr'), isNull);
      expect(promo.endsAt, isNull);
      expect(promo.remaining(now), isNull);
      expect(promo.homeBanner, isFalse);
    });

    test('no promo, bad percent, unreadable or passed end → none', () {
      expect(RemotePromo.fromMetadata({}, now: now), isNull);
      expect(RemotePromo.fromMetadata({'exit_offer': 'promo_30'}, now: now), isNull);
      expect(RemotePromo.fromMetadata({'promo': {'percent': 0}}, now: now), isNull);
      expect(RemotePromo.fromMetadata({'promo': {'percent': 100}}, now: now), isNull);
      expect(RemotePromo.fromMetadata({'promo': {'title': 'x'}}, now: now), isNull);
      expect(RemotePromo.fromMetadata({'promo': {'percent': 50, 'ends_at': 'soon'}}, now: now), isNull);
      expect(RemotePromo.fromMetadata({'promo': {'percent': 50, 'ends_at': '2026-11-28T12:00:00Z'}}, now: now), isNull);
    });

    test('percent given as a string or a whole double', () {
      expect(RemotePromo.fromMetadata({'promo': {'percent': '50'}}, now: now)!.percent, 50);
      expect(RemotePromo.fromMetadata({'promo': {'percent': 50.0}}, now: now)!.percent, 50);
    });
  });

  test('exitOfferId', () {
    expect(RemotePromo.exitOfferId({'exit_offer': 'promo_30'}), 'promo_30');
    expect(RemotePromo.exitOfferId({'exit_offer': '  '}), isNull);
    expect(RemotePromo.exitOfferId({'exit_offer': 3}), isNull);
    expect(RemotePromo.exitOfferId({}), isNull);
  });

  test('countdown', () {
    expect(RemotePromo.countdown(const Duration(hours: 4, minutes: 2, seconds: 9)), '04:02:09');
    expect(RemotePromo.countdown(const Duration(days: 1, hours: 4)), '1d 04:00:00');
  });

  group('PromoDecision', () {
    const promo = RemotePromo(percent: 50);

    test('visible only with a paid intro the store will grant', () {
      expect(PromoDecision.visiblePromo(promo: promo, yearlyHasIntroPrice: true, eligibility: PromoEligibility.eligible), promo);
      expect(PromoDecision.visiblePromo(promo: promo, yearlyHasIntroPrice: true, eligibility: PromoEligibility.unknown), isNull);
      expect(PromoDecision.visiblePromo(promo: promo, yearlyHasIntroPrice: true, eligibility: PromoEligibility.ineligible), isNull);
      expect(PromoDecision.visiblePromo(promo: promo, yearlyHasIntroPrice: false, eligibility: PromoEligibility.eligible), isNull);
      expect(PromoDecision.visiblePromo(promo: null, yearlyHasIntroPrice: true, eligibility: PromoEligibility.eligible), isNull);
    });

    test('the older exit offer stays quiet once the dashboard one showed', () {
      expect(PromoDecision.legacyExitOfferAllowed(remoteExitOfferShown: false), isTrue);
      expect(PromoDecision.legacyExitOfferAllowed(remoteExitOfferShown: true), isFalse);
    });

    test('exit offer once, never after a purchase, only when grantable', () {
      bool show({String? id = 'promo_30', bool shown = false, bool bought = false, bool found = true, bool intro = true, PromoEligibility e = PromoEligibility.eligible}) =>
          PromoDecision.showExitOffer(exitOfferId: id, alreadyShown: shown, purchased: bought, exitOfferingFound: found, exitYearlyHasIntroPrice: intro, exitEligibility: e);
      expect(show(), isTrue);
      expect(show(id: null), isFalse);
      expect(show(shown: true), isFalse);
      expect(show(bought: true), isFalse);
      expect(show(found: false), isFalse);
      expect(show(intro: false), isFalse);
      expect(show(e: PromoEligibility.unknown), isFalse);
    });
  });
}
