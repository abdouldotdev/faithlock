import 'package:faithlock/features/onboarding/controllers/scripture_onboarding_controller.dart';
import 'package:faithlock/features/onboarding/screens/onboarding_summary_screen.dart';
import 'package:faithlock/features/paywall/models/remote_promo.dart';
import 'package:faithlock/features/paywall/screens/cozy_promo_offer_screen.dart';
import 'package:faithlock/services/analytics/posthog/export.dart';
import 'package:faithlock/services/live_activity/promo_live_activity_service.dart';
import 'package:faithlock/services/notifications/winback_notification_service.dart';
import 'package:faithlock/services/storage/preferences_service.dart';
import 'package:faithlock/services/subscription/paywall_guard_service.dart';
import 'package:faithlock/services/subscription/remote_promo_service.dart';
import 'package:faithlock/services/subscription/revenuecat_service.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:purchases_flutter/purchases_flutter.dart' hide PurchaseResult;

/// Exit offer for never-subscribed users: the weekly package of the
/// `promo_dollar_week` offering (paid introductory week, then the normal
/// weekly price).
///
/// Rules:
/// - Only after a first refusal: the user left the onboarding paywall unpaid
///   ([markPaywallLeftUnpaid]).
/// - Only for an unpaid user with no subscription or trial, ever.
/// - Shown on a return: cold start, or back from background after
///   [_returnThreshold] or more.
/// - Window: [window] from the first display, persisted; then never again
///   for this install. Inside the window it may show again on a later return.
/// - If the offering, the package or intro eligibility is missing, the screen
///   is skipped silently (tracked as `promo_offer_unavailable`).
class ExitOfferService with WidgetsBindingObserver {
  ExitOfferService._();
  static final ExitOfferService instance = ExitOfferService._();

  /// Analytics `source` of this offer (vs `expired_screen` for the comeback
  /// offer and the Live Activity sources).
  static const String source = 'exit_offer';

  /// Paywall placement used when the offer is dismissed.
  static const String dismissedPlacement = 'exit_offer_dismissed';

  static const Duration window = Duration(hours: 48);
  static const Duration _returnThreshold = Duration(minutes: 30);

  static const String _keyRefusedAt = 'exit_offer_paywall_refused_at';
  static const String _keyFirstShownAt = 'exit_offer_first_shown_at';

  final PreferencesService _prefs = PreferencesService();
  bool _observing = false;
  DateTime? _pausedAt;
  bool _showing = false;

  /// Starts watching app returns from background. Idempotent.
  void start() {
    if (_observing) return;
    _observing = true;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _pausedAt = DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final pausedAt = _pausedAt;
      _pausedAt = null;
      if (pausedAt != null &&
          DateTime.now().difference(pausedAt) >= _returnThreshold) {
        maybeShow(trigger: 'resume');
      }
    }
  }

  /// The paywall placements shown to never-subscribed users after onboarding.
  static bool isOnboardingPaywall(String? placementId) {
    if (placementId == null) return false;
    return placementId == OnboardingSummaryScreen.placementOnboarding ||
        placementId.startsWith(OnboardingSummaryScreen.placementRelaunchUnpaid) ||
        placementId == dismissedPlacement;
  }

  /// The user left the onboarding paywall without buying (app sent to
  /// background or paywall closed). Records the first refusal and schedules
  /// the win-back sequence (idempotent on its side; cancelled on purchase).
  Future<void> markPaywallLeftUnpaid() async {
    try {
      if (await _prefs.readString(_keyRefusedAt) == null) {
        await _prefs.writeString(
            _keyRefusedAt, DateTime.now().toIso8601String());
      }
    } catch (e) {
      debugPrint('⚠️ [ExitOffer] could not record refusal: $e');
    }
    await WinBackNotificationService()
        .scheduleWinBackSequence(source: 'paywall_left_unpaid');
  }

  /// End of the window, or null before the first display.
  Future<DateTime?> deadline() async {
    final raw = await _prefs.readString(_keyFirstShownAt);
    final first = raw == null ? null : DateTime.tryParse(raw);
    return first?.add(window);
  }

  /// Shows the offer if every rule passes. Returns true when it navigated;
  /// the caller then skips its own navigation.
  Future<bool> maybeShow({required String trigger}) async {
    if (_showing) return false;
    // Already on screen (e.g. a resume while it is open): leave it be.
    if (Get.currentRoute.contains('CozyPromoOfferScreen')) return false;
    _showing = true;
    try {
      if (await _prefs.readString(_keyRefusedAt) == null) return false;

      // The dashboard's exit offer (RevenueCat `exit_offer`) already had its
      // turn this session: this one stays quiet.
      if (!PromoDecision.legacyExitOfferAllowed(
          remoteExitOfferShown:
              RemotePromoService.instance.remoteExitOfferShown)) {
        return false;
      }

      final end = await deadline();
      if (end != null && !DateTime.now().isBefore(end)) return false;

      if (!await isEligibleUser()) return false;

      final package = await loadPackage(trigger: trigger);
      if (package == null) return false;

      if (end == null) {
        await _prefs.writeString(
            _keyFirstShownAt, DateTime.now().toIso8601String());
      }
      Get.offAll(() => const CozyPromoOfferScreen(source: source));
      return true;
    } catch (e) {
      debugPrint('⚠️ [ExitOffer] skipped: $e');
      return false;
    } finally {
      _showing = false;
    }
  }

  /// Unpaid now, and never had a subscription or a trial in this account.
  Future<bool> isEligibleUser() async {
    await PaywallGuardService().waitForRevenueCat();
    final revenueCat = RevenueCatService.instance;
    if (!revenueCat.isInitialized || revenueCat.hasAnyActiveSubscription) {
      return false;
    }
    final info = await Purchases.getCustomerInfo();
    return info.entitlements.all.isEmpty &&
        info.allPurchasedProductIdentifiers.isEmpty;
  }

  /// The weekly package of `promo_dollar_week` with an introductory price the
  /// user is eligible for, or null (tracked as unavailable with a reason).
  Future<Package?> loadPackage({required String trigger}) async {
    String? reason;
    Package? found;
    try {
      final offerings = await RevenueCatService.instance.getOfferings().timeout(
            const Duration(seconds: 10),
            onTimeout: () => <Offering>[],
          );
      final offering = offerings
          .firstWhereOrNull((o) => o.identifier == PromoLiveActivityService.offeringId);
      if (offering == null) {
        reason = 'no_offering';
      } else {
        found = offering.availablePackages.firstWhereOrNull((p) =>
            p.packageType == PackageType.weekly ||
            (p.storeProduct.subscriptionPeriod ?? '').contains('W'));
        if (found == null) {
          reason = 'no_weekly_package';
        } else if (found.storeProduct.introductoryPrice == null) {
          reason = 'no_intro_price';
        } else {
          final id = found.storeProduct.identifier;
          final eligibility =
              await Purchases.checkTrialOrIntroductoryPriceEligibility([id]);
          final status = eligibility[id]?.status;
          // Unknown is let through (StoreKit 1 / no receipt yet); only an
          // explicit "ineligible" would charge the full price.
          if (status == IntroEligibilityStatus.introEligibilityStatusIneligible) {
            reason = 'intro_ineligible';
          } else if (status ==
              IntroEligibilityStatus.introEligibilityStatusNoIntroOfferExists) {
            reason = 'no_intro_offer';
          }
        }
      }
    } catch (e) {
      reason = 'error: $e';
    }

    if (reason != null) {
      debugPrint('ℹ️ [ExitOffer] unavailable ($reason)');
      _track('promo_offer_unavailable', {
        'source': source,
        'offer': 'exit_weekly',
        'trigger': trigger,
        'reason': reason,
      });
      return null;
    }
    return found;
  }

  /// Dismissal leads to the normal path: summary, then paywall.
  void continueNormalPath() {
    if (!Get.isRegistered<ScriptureOnboardingController>()) {
      Get.put(ScriptureOnboardingController(), permanent: true);
    }
    Get.offAll(() =>
        const OnboardingSummaryScreen(placement: dismissedPlacement));
  }

  void _track(String event, Map<String, dynamic> properties) {
    final analytics = PostHogService.instance;
    if (!analytics.isReady) return;
    analytics.events.trackCustom(event, properties);
  }
}
