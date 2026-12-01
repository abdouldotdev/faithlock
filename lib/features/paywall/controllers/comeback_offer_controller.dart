import 'package:faithlock/features/paywall/services/post_purchase_flow.dart';
import 'package:faithlock/services/analytics/posthog/export.dart';
import 'package:faithlock/services/subscription/paywall_guard_service.dart';
import 'package:faithlock/services/subscription/revenuecat_service.dart';
import 'package:faithlock/shared/widgets/notifications/fast_toast.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:purchases_flutter/purchases_flutter.dart' hide PurchaseResult;

/// Comeback offer on the expired screen: Apple promotional offer
/// `comeback_50_first_year` on the annual product (one year paid up front,
/// then the normal annual price).
///
/// The offer is shown only once it is fetched AND signed for this user
/// ([isAvailable]); any failure (not configured, not eligible, signing
/// refused) leaves the screen as it was, with its full-price button. It never
/// falls back to a full-price purchase behind the user's back, unlike
/// RevenueCatService.purchaseWithPromotionalOffer.
class ComebackOfferController extends GetxController {
  /// Offer identifier in App Store Connect (StoreKit's offer id).
  static const String offerIdentifier = 'comeback_50_first_year';

  /// Analytics `source` / `offer` of this offer.
  static const String source = 'expired_screen';
  static const String offer = 'comeback_annual';

  final RxBool isAvailable = false.obs;
  final RxBool isPurchasing = false.obs;

  Package? _package;
  StoreProductDiscount? _discount;
  PromotionalOffer? _signedOffer;
  bool _purchased = false;

  /// Store-formatted offer price, e.g. "$19.99".
  String get offerPrice => _discount?.priceString ?? '';

  /// Store-formatted renewal price of the annual plan, e.g. "$39.99".
  String get renewalPrice => _package?.storeProduct.priceString ?? '';

  /// Discount computed from the two store prices, not written by hand.
  int get percentOff {
    final full = _package?.storeProduct.price ?? 0;
    final discounted = _discount?.price ?? 0;
    if (full <= 0) return 0;
    return ((1 - discounted / full) * 100).round();
  }

  @override
  void onInit() {
    super.onInit();
    _load();
  }

  @override
  void onClose() {
    if (isAvailable.value && !_purchased) {
      _track('promo_offer_dismissed', const {});
    }
    super.onClose();
  }

  Future<void> _load() async {
    try {
      await PaywallGuardService().waitForRevenueCat();
      if (!RevenueCatService.instance.isInitialized) {
        return _unavailable('revenuecat_not_ready');
      }

      final offering = await RevenueCatService.instance
          .getCurrentOffering()
          .timeout(const Duration(seconds: 10), onTimeout: () => null);
      if (offering == null) return _unavailable('no_offering');

      final package = offering.availablePackages.firstWhereOrNull((p) =>
          p.packageType == PackageType.annual ||
          (p.storeProduct.subscriptionPeriod ?? '').contains('Y'));
      if (package == null) return _unavailable('no_annual_package');

      final discount = package.storeProduct.discounts
          ?.firstWhereOrNull((d) => d.identifier == offerIdentifier);
      if (discount == null) return _unavailable('no_promotional_offer');

      // Signing fails for a user Apple does not consider eligible (never
      // subscribed in the group) or when the in-app purchase key is missing.
      final signed =
          await Purchases.getPromotionalOffer(package.storeProduct, discount);

      _package = package;
      _discount = discount;
      _signedOffer = signed;
      isAvailable.value = true;
      _track('promo_offer_viewed', {
        'product_id': package.storeProduct.identifier,
        'offer_price': discount.price,
        'renewal_price': package.storeProduct.price,
        'currency': package.storeProduct.currencyCode,
      });
    } on PlatformException catch (e) {
      final code = PurchasesErrorHelper.getErrorCode(e);
      _unavailable(code == PurchasesErrorCode.ineligibleError
          ? 'not_eligible'
          : 'signing_failed: ${code.name}');
    } catch (e) {
      _unavailable('error: $e');
    }
  }

  void _unavailable(String reason) {
    debugPrint('ℹ️ [ComebackOffer] unavailable ($reason)');
    isAvailable.value = false;
    _track('promo_offer_unavailable', {'reason': reason});
  }

  Future<void> purchase() async {
    final package = _package;
    final signed = _signedOffer;
    if (package == null || signed == null || isPurchasing.value) return;

    isPurchasing.value = true;
    _track('promo_offer_cta_tapped', {
      'product_id': package.storeProduct.identifier,
    });

    try {
      final result = await Purchases.purchaseDiscountedPackage(package, signed);
      _purchased = true;
      _track('promo_offer_purchased', {
        'product_id': package.storeProduct.identifier,
        'price': _discount?.price ?? 0,
        'currency': package.storeProduct.currencyCode,
      });
      // Same success path as the paywall: access first, follow-ups never
      // block. It navigates into the app.
      await PostPurchaseFlow.run(
        package: package,
        planType: 'yearly',
        placementId: 'comeback_offer',
        customerInfo: result.customerInfo,
      );
    } on PlatformException catch (e) {
      final code = PurchasesErrorHelper.getErrorCode(e);
      final cancelled = code == PurchasesErrorCode.purchaseCancelledError;
      _track('promo_offer_purchase_failed', {
        'error_code': code.name,
        'error': e.message ?? '',
        'cancelled': cancelled,
      });
      if (!cancelled) {
        FastToast.error(e.message ?? '', title: 'paywall_purchaseFailed'.tr);
      }
    } catch (e) {
      _track('promo_offer_purchase_failed', {
        'error_code': 'unexpected',
        'error': e.toString(),
        'cancelled': false,
      });
      FastToast.error(e.toString(), title: 'paywall_purchaseFailed'.tr);
    } finally {
      isPurchasing.value = false;
    }
  }

  void _track(String event, Map<String, dynamic> properties) {
    final analytics = PostHogService.instance;
    if (!analytics.isReady) return;
    analytics.events.trackCustom(event, {
      'source': source,
      'offer': offer,
      ...properties,
    });
  }
}
