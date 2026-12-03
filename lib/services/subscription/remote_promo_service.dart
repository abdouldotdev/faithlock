import 'package:faithlock/features/paywall/models/remote_promo.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

/// A promo the user can actually get: the offering's announcement plus the
/// yearly package that carries the discounted introductory price.
class ActiveRemotePromo {
  const ActiveRemotePromo({
    required this.offeringId,
    required this.promo,
    required this.yearly,
  });

  final String offeringId;
  final RemotePromo promo;
  final Package yearly;

  /// Normal yearly price, shown struck through.
  String get regularPrice => yearly.storeProduct.priceString;

  /// Discounted first-year price (the introductory offer).
  String get promoPrice =>
      yearly.storeProduct.introductoryPrice?.priceString ?? regularPrice;
}

/// Reads the promo of the current RevenueCat offering (and the exit offer it
/// names) for the paywall and the home card. See [RemotePromo] for the
/// dashboard contract. Every failure means "no promo": the paywall then
/// stays exactly as it is without one.
class RemotePromoService {
  RemotePromoService._();
  static final RemotePromoService instance = RemotePromoService._();

  /// The current offering's promo, when the user is eligible. Drives the
  /// home card.
  final Rxn<ActiveRemotePromo> current = Rxn<ActiveRemotePromo>();

  /// The dashboard's exit offer was put forward during this app session.
  bool remoteExitOfferShown = false;

  /// Refreshes [current] from the current offering. Never throws.
  Future<ActiveRemotePromo?> refresh() async {
    try {
      final offerings = await Purchases.getOfferings();
      final offering = offerings.current;
      final active = offering == null ? null : await _active(offering);
      current.value = active;
      return active;
    } catch (e) {
      debugPrint('ℹ️ [RemotePromo] none: $e');
      current.value = null;
      return null;
    }
  }

  /// The promo of [offering] itself, when the user is eligible.
  Future<ActiveRemotePromo?> promoOf(Offering offering) async {
    try {
      return await _active(offering);
    } catch (e) {
      debugPrint('ℹ️ [RemotePromo] none on ${offering.identifier}: $e');
      return null;
    }
  }

  /// The exit offer named by [offering]'s metadata, when it exists and the
  /// user is eligible to its introductory price. Its percent comes from the
  /// exit offering's own `promo` metadata.
  Future<ActiveRemotePromo?> exitOfferOf(Offering offering) async {
    try {
      final id = RemotePromo.exitOfferId(_metadata(offering));
      if (id == null) return null;
      final offerings = await Purchases.getOfferings();
      final exit = offerings.all[id];
      if (exit == null) return null;
      final yearly = yearlyPackage(exit);
      final eligibility =
          yearly == null ? PromoEligibility.unknown : await _eligibility(yearly);
      final promo = RemotePromo.fromMetadata(_metadata(exit), now: DateTime.now());
      final show = PromoDecision.showExitOffer(
        exitOfferId: id,
        alreadyShown: false,
        purchased: false,
        exitOfferingFound: true,
        exitYearlyHasIntroPrice: _hasPaidIntro(yearly),
        exitEligibility: eligibility,
      );
      if (!show || promo == null || yearly == null) return null;
      return ActiveRemotePromo(offeringId: id, promo: promo, yearly: yearly);
    } catch (e) {
      debugPrint('ℹ️ [RemotePromo] no exit offer: $e');
      return null;
    }
  }

  Future<ActiveRemotePromo?> _active(Offering offering) async {
    final promo =
        RemotePromo.fromMetadata(_metadata(offering), now: DateTime.now());
    if (promo == null) return null;
    final yearly = yearlyPackage(offering);
    if (yearly == null) return null;
    final visible = PromoDecision.visiblePromo(
      promo: promo,
      yearlyHasIntroPrice: _hasPaidIntro(yearly),
      eligibility: await _eligibility(yearly),
    );
    if (visible == null) return null;
    return ActiveRemotePromo(
        offeringId: offering.identifier, promo: visible, yearly: yearly);
  }

  static Package? yearlyPackage(Offering offering) {
    return offering.annual ??
        offering.availablePackages.firstWhereOrNull(
            (p) => (p.storeProduct.subscriptionPeriod ?? '').contains('Y'));
  }

  /// A discounted (not free) introductory price: free trials are not promos.
  static bool _hasPaidIntro(Package? package) {
    final intro = package?.storeProduct.introductoryPrice;
    return intro != null && intro.price > 0;
  }

  static Future<PromoEligibility> _eligibility(Package package) async {
    final id = package.storeProduct.identifier;
    final result = await Purchases.checkTrialOrIntroductoryPriceEligibility([id]);
    switch (result[id]?.status) {
      case IntroEligibilityStatus.introEligibilityStatusEligible:
        return PromoEligibility.eligible;
      case IntroEligibilityStatus.introEligibilityStatusIneligible:
      case IntroEligibilityStatus.introEligibilityStatusNoIntroOfferExists:
        return PromoEligibility.ineligible;
      default:
        return PromoEligibility.unknown;
    }
  }

  static Map<String, Object?> _metadata(Offering offering) =>
      Map<String, Object?>.from(offering.metadata);
}
