import 'package:faithlock/app_routes.dart';
import 'package:faithlock/features/paywall/services/post_purchase_flow.dart';
import 'package:faithlock/features/paywall/models/scratch_card.dart';
import 'package:faithlock/features/paywall/widgets/scratch_card_sheet.dart';
import 'package:faithlock/services/analytics/posthog/export.dart';
import 'package:faithlock/services/notifications/winback_notification_service.dart';
import 'package:faithlock/services/subscription/exit_offer_service.dart';
import 'package:faithlock/services/subscription/remote_promo_service.dart';
import 'package:faithlock/services/subscription/revenuecat_service.dart';
import 'package:faithlock/shared/widgets/notifications/fast_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:purchases_flutter/purchases_flutter.dart' hide PurchaseResult;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

/// Paywall controller managing subscription flow and business logic
class PaywallController extends GetxController
    with GetTickerProviderStateMixin, WidgetsBindingObserver {
  static const String _keyTrialReminderEnabled = 'trial_reminder_enabled';
  static const String _keyPromoCodeApplied = 'promo_code_applied';

  // Services
  RevenueCatService get _revenueCat => RevenueCatService.instance;
  final PostHogService _analytics = PostHogService.instance;

  // Observable state
  final RxBool isLoading = true.obs;
  final RxBool trialReminderEnabled = true.obs;
  // 🚫 DISABLED: Apple App Review rejection - Free trial toggle
  // Will be re-enabled once Apple approves this feature
  // final RxBool freeTrialEnabled = true.obs;
  final RxBool showPromoCodeField = false.obs;
  final RxString promoCode = ''.obs;
  final RxInt selectedPlanIndex = 0.obs;
  final RxString lastError = ''.obs;
  final RxBool isPurchasing = false.obs;

  // Win-back promo state
  final RxBool isWinBackPromo = false.obs;

  // Offerings load state, kept apart from [isLoading] / [lastError], which
  // restore and purchase flows also write. [offeringsError] is '' while
  // loading or after success, `no_offering`, or `error` (exception).
  final RxBool isLoadingOfferings = true.obs;
  final RxString offeringsError = ''.obs;
  int _offeringsRetryCount = 0;

  /// True when loading finished with nothing to buy: show the empty state.
  bool get hasNoOfferings => !isLoadingOfferings.value && packages.isEmpty;

  // RevenueCat data
  final RxList<Package> packages = <Package>[].obs;
  Offering? currentOffering;

  /// The dashboard promo of the current offering, when the user can get it
  /// (see [RemotePromoService]). Null: the paywall is unchanged.
  final Rxn<ActiveRemotePromo> activePromo = Rxn<ActiveRemotePromo>();

  /// The exit offer was already put forward on this paywall.
  bool _exitOfferShown = false;
  bool _closing = false;

  // Form controllers
  final TextEditingController promoCodeController = TextEditingController();

  // Animation controllers
  late AnimationController switchAnimationController;
  late AnimationController cardAnimationController;
  late Animation<double> switchAnimation;
  late Animation<double> cardScaleAnimation;

  // Configuration
  final bool redirectToHomeOnClose;
  final String? placementId;

  PaywallController({
    this.redirectToHomeOnClose = false,
    this.placementId,
  });

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    _initializeAnimations();
    _loadSettings();
    _bindPromoCodeController();
    _checkWinBackPromo();
    _trackPaywallViewedOnce();
    _loadOfferings();
  }

  // `paywall_viewed` fires when the paywall opens, whatever the offerings
  // result, so a paywall with nothing to buy still shows up in the funnel.
  // Guarded because the legacy screen's Retry button calls onInit() again.
  bool _didTrackView = false;

  void _trackPaywallViewedOnce() {
    if (_didTrackView || !_analytics.isReady) return;
    _didTrackView = true;
    _analytics.paywall.trackPaywallViewed(
      source: placementId ?? 'unknown',
      placementId: placementId,
    );
  }

  /// Check if user is eligible for win-back promo (48h window)
  Future<void> _checkWinBackPromo() async {
    try {
      final eligible = await WinBackNotificationService().isPromoEligible();
      isWinBackPromo.value = eligible;

      if (eligible) {
        debugPrint('🎁 [Paywall] Win-back promo detected — will pre-select monthly');

        // Track promo paywall viewed
        if (_analytics.isReady) {
          _analytics.events.trackCustom('winback_promo_paywall_viewed', {
            'placement_id': placementId ?? 'unknown',
            'timestamp': DateTime.now().toIso8601String(),
          });
        }
      }
    } catch (e) {
      debugPrint('⚠️ [Paywall] Error checking win-back promo: $e');
    }
  }

  void _initializeAnimations() {
    switchAnimationController = AnimationController(
      duration: const Duration(milliseconds: 400),
      vsync: this,
    );

    cardAnimationController = AnimationController(
      duration: const Duration(milliseconds: 200),
      vsync: this,
    );

    switchAnimation = CurvedAnimation(
      parent: switchAnimationController,
      curve: Curves.easeInOut,
    );

    cardScaleAnimation = Tween<double>(
      begin: 1.0,
      end: 0.995,
    ).animate(CurvedAnimation(
      parent: cardAnimationController,
      curve: Curves.easeInOut,
    ));
  }

  Future<void> _loadOfferings() async {
    final loadTimer = Stopwatch()..start();
    try {
      isLoading.value = true;
      isLoadingOfferings.value = true;
      offeringsError.value = '';
      lastError.value = '';

      final offering = await _revenueCat.getCurrentOffering();

      if (offering == null) {
        offeringsError.value = 'no_offering';
        lastError.value = 'paywall_noOptions'.tr;
        if (_analytics.isReady) {
          _analytics.paywall.trackOfferingsFailed(
            reason: 'no_offering',
            durationMs: loadTimer.elapsedMilliseconds,
            placementId: placementId,
          );
        }
        return;
      }

      currentOffering = offering;

      // Filter and sort packages
      final availablePackages = offering.availablePackages
          .where((pkg) => pkg.storeProduct.subscriptionPeriod != null)
          .toList();

      // Sort: yearly first, then by price descending
      availablePackages.sort((a, b) {
        final aIsYearly = isYearlyPackage(a);
        final bIsYearly = isYearlyPackage(b);

        if (aIsYearly && !bIsYearly) return -1;
        if (!aIsYearly && bIsYearly) return 1;

        return b.storeProduct.price.compareTo(a.storeProduct.price);
      });

      packages.value = availablePackages;

      // Dashboard promo: its yearly package is the one in [packages].
      final promo = await RemotePromoService.instance.promoOf(offering);
      activePromo.value = promo;
      if (promo != null && _analytics.isReady) {
        _analytics.events.trackCustom('remote_promo_paywall_viewed', {
          'offering': promo.offeringId,
          'percent': promo.promo.percent,
          'placement_id': placementId ?? 'unknown',
        });
      }

      // If win-back promo is active, pre-select weekly plan (lower commitment)
      if (promo != null) {
        final yearlyIndex = availablePackages.indexWhere(isYearlyPackage);
        selectedPlanIndex.value = yearlyIndex == -1 ? 0 : yearlyIndex;
      } else if (isWinBackPromo.value) {
        final weeklyIndex =
            availablePackages.indexWhere((pkg) => !isYearlyPackage(pkg));
        if (weeklyIndex != -1) {
          selectedPlanIndex.value = weeklyIndex;
          debugPrint('🎁 [Paywall] Pre-selected weekly plan for win-back promo');
        } else {
          selectedPlanIndex.value = 0;
        }
      } else {
        // Select yearly plan by default if available
        selectedPlanIndex.value =
            availablePackages.indexWhere(isYearlyPackage);
        if (selectedPlanIndex.value == -1) {
          selectedPlanIndex.value = 0;
        }
      }

      // 🚫 DISABLED: Apple App Review rejection - Free trial toggle
      // Will be re-enabled once Apple approves this feature
      // Check if selected plan is yearly
      // if (selectedPlanIndex.value < availablePackages.length) {
      //   freeTrialEnabled.value =
      //       isYearlyPackage(availablePackages[selectedPlanIndex.value]);
      // }

      // `paywall_viewed` now fires on open (see _trackPaywallViewedOnce).
      if (_analytics.isReady) {
        final defaultIndex = selectedPlanIndex.value;
        final defaultHasTrial = defaultIndex >= 0 &&
            defaultIndex < availablePackages.length &&
            availablePackages[defaultIndex].storeProduct.introductoryPrice !=
                null;
        _analytics.paywall.trackOfferingsLoaded(
          packageCount: availablePackages.length,
          defaultPackageHasTrial: defaultHasTrial,
          durationMs: loadTimer.elapsedMilliseconds,
          placementId: placementId,
        );
      }
    } catch (e) {
      offeringsError.value = 'error';
      lastError.value = '${'paywall_failedLoad'.tr}: $e';
      debugPrint('❌ Error loading offerings: $e');
      if (_analytics.isReady) {
        _analytics.paywall.trackOfferingsFailed(
          reason: e.toString(),
          durationMs: loadTimer.elapsedMilliseconds,
          placementId: placementId,
        );
      }
    } finally {
      isLoading.value = false;
      isLoadingOfferings.value = false;
    }
  }

  /// Retry button of the empty state: re-runs the offerings load only (not
  /// onInit, which would rebuild animation controllers and re-track the view).
  Future<void> retryLoadOfferings() async {
    if (isLoadingOfferings.value) return;
    _offeringsRetryCount++;
    if (_analytics.isReady) {
      _analytics.paywall.trackRetryTapped(
        attempt: _offeringsRetryCount,
        previousError: offeringsError.value.isEmpty
            ? 'no_packages'
            : offeringsError.value,
        placementId: placementId,
      );
    }
    await _loadOfferings();
  }

  bool isYearlyPackage(Package package) {
    final period = package.storeProduct.subscriptionPeriod;
    if (period == null) return false;
    final periodLower = period.toLowerCase();
    return periodLower.contains('year') || periodLower.contains('y');
  }

  /// Check if selected package has a free trial
  bool get hasFreeTrial {
    if (selectedPlanIndex.value >= packages.length) return false;
    final selectedPackage = packages[selectedPlanIndex.value];
    // A paid introductory price (a dashboard promo) is not a free trial.
    final intro = selectedPackage.storeProduct.introductoryPrice;
    return intro != null && intro.price == 0;
  }

  /// The promo applies to [package] (the yearly plan of a promo offering).
  bool isPromoPackage(Package package) {
    final promo = activePromo.value;
    return promo != null &&
        promo.yearly.storeProduct.identifier ==
            package.storeProduct.identifier;
  }

  /// Get CTA button text based on selected plan
  String get ctaButtonText {
    return hasFreeTrial ? 'paywall_startFreeTrial'.tr : 'paywall_startJourney'.tr;
  }

  void selectPlan(int index) async {
    if (index < 0 || index >= packages.length) return;

    // Haptic feedback on plan selection
    HapticFeedback.selectionClick();

    cardAnimationController.forward().then((_) {
      cardAnimationController.reverse();
    });

    selectedPlanIndex.value = index;

    // 🚫 DISABLED: Apple App Review rejection - Free trial toggle
    // Will be re-enabled once Apple approves this feature
    // final isYearly = isYearlyPackage(packages[index]);
    // freeTrialEnabled.value = isYearly;

    // if (isYearly) {
    //   switchAnimationController.forward();
    // } else {
    //   switchAnimationController.reverse();
    // }

    // Track plan selection
    if (_analytics.isReady) {
      final selectedPackage = packages[index];
      final product = selectedPackage.storeProduct;
      await _analytics.paywall.trackPlanSelected(
        planType: getPlanTitle(selectedPackage).toLowerCase(),
        planId: selectedPackage.identifier,
        price: product.price,
        currency: product.currencyCode,
        trialPeriod: product.introductoryPrice?.period,
      );
    }
  }

  // 🚫 DISABLED: Apple App Review rejection - Free trial toggle
  // Will be re-enabled once Apple approves this feature
  // Reason: Apple rejected the ability for users to disable free trial
  // This functionality allows users to opt-out of free trial periods
  // void toggleFreeTrial(bool value) {
  //   freeTrialEnabled.value = value;

  //   // If enabling trial, switch to yearly plan
  //   if (value) {
  //     final yearlyIndex = packages.indexWhere(isYearlyPackage);
  //     if (yearlyIndex != -1) {
  //       selectedPlanIndex.value = yearlyIndex;
  //     }
  //   }

  //   // If disabling trial and current plan is yearly, switch to non-yearly
  //   if (!value && selectedPlanIndex.value < packages.length) {
  //     if (isYearlyPackage(packages[selectedPlanIndex.value])) {
  //       final nonYearlyIndex =
  //           packages.indexWhere((pkg) => !isYearlyPackage(pkg));
  //       if (nonYearlyIndex != -1) {
  //         selectedPlanIndex.value = nonYearlyIndex;
  //       }
  //     }
  //   }

  //   if (value) {
  //     switchAnimationController.forward();
  //   } else {
  //     switchAnimationController.reverse();
  //   }
  // }

  String getPlanTitle(Package package) {
    if (isYearlyPackage(package)) {
      return 'Yearly';
    }

    final period = package.storeProduct.subscriptionPeriod;
    if (period != null) {
      final unitStr = period.toLowerCase();
      if (unitStr.contains('month') || unitStr.contains('m')) {
        return 'Monthly';
      }
      if (unitStr.contains('week') || unitStr.contains('w')) {
        return 'Weekly';
      }
    }

    return package.identifier;
  }

  String getPriceText(Package package) {
    final product = package.storeProduct;
    final price = product.priceString;

    if (isYearlyPackage(package)) {
      return '$price/year';
    }

    final period = product.subscriptionPeriod;
    if (period != null) {
      final unitStr = period.toLowerCase();

      if (unitStr.contains('month') || unitStr.contains('m')) {
        return '$price/month';
      }
      if (unitStr.contains('week') || unitStr.contains('w')) {
        return '$price/week';
      }
    }

    return price;
  }

  /// Per-day price of the yearly plan, formatted with the store's own currency
  /// symbol and decimal style — e.g. "$0.07" or "0,07 €". Empty if no yearly
  /// plan is loaded.
  String getYearlyPerDayPrice() {
    final yearly = packages.firstWhereOrNull(isYearlyPackage);
    if (yearly == null) return '';

    final product = yearly.storeProduct;
    final perDay = product.price / 365.0;

    // Reuse the decimal separator the store already used (e.g. comma in fr_FR).
    final usesComma = RegExp(r'\d,\d\d').hasMatch(product.priceString);
    var amount = perDay.toStringAsFixed(2);
    if (usesComma) amount = amount.replaceAll('.', ',');

    // Pull the currency symbol out of the formatted price and keep its position.
    final symbol =
        product.priceString.replaceAll(RegExp(r'[0-9.,\s ]'), '').trim();
    if (symbol.isEmpty) return amount;

    final symbolIsPrefix = product.priceString.trimLeft().startsWith(symbol);
    return symbolIsPrefix ? '$symbol$amount' : '$amount $symbol';
  }

  String getSavingsText(Package package) {
    debugPrint('📊 getSavingsText called for package: ${package.identifier}');
    debugPrint('📊 Package period: ${package.storeProduct.subscriptionPeriod}');
    debugPrint('📊 Is yearly? ${isYearlyPackage(package)}');

    if (isYearlyPackage(package)) {
      final weeklyPackage = packages.firstWhereOrNull((pkg) {
        final period = pkg.storeProduct.subscriptionPeriod;
        if (period == null) return false;
        final periodLower = period.toLowerCase();
        // Check for ISO 8601 format: P1W or text format containing 'week'
        return periodLower.contains('p1w') ||
            periodLower.contains('week') ||
            (periodLower.contains('w') && !periodLower.contains('y'));
      });

      debugPrint('📊 Weekly package found: ${weeklyPackage?.identifier}');

      if (weeklyPackage == null) {
        debugPrint('📊 No weekly package found - returning empty');
        return '';
      }

      final yearlyPrice = package.storeProduct.price;
      final weeklyPrice = weeklyPackage.storeProduct.price;
      final yearlyEquivalent = weeklyPrice * 52; // 52 weeks in a year
      final savingsAmount = yearlyEquivalent - yearlyPrice;
      final savingsPercentage = (savingsAmount / yearlyEquivalent) * 100;

      debugPrint(
          '📊 Savings calculation: yearly=$yearlyPrice, weekly=$weeklyPrice, equivalent=$yearlyEquivalent, savings=$savingsAmount, percentage=${savingsPercentage.toStringAsFixed(0)}%');

      if (savingsAmount > 0) {
        final result = 'Save ${savingsPercentage.toStringAsFixed(0)}%';
        debugPrint('📊 Returning: $result');
        return result;
      }

      debugPrint('📊 Savings <= 0 - returning empty');
      return '';
    }

    // No badge for non-yearly plans
    debugPrint('📊 Not yearly plan - returning empty');
    return '';
  }

  /// Close button. When this user can get an exit offer (the dashboard's
  /// `exit_offer` discount, the intro week of `promo_dollar_week`), a scratch
  /// card puts them forward once, as Sunup's paywall does; claiming a prize
  /// buys it like any plan, leaving the card closes the paywall.
  Future<void> closePaywall() async {
    if (_closing) return;
    if (!_exitOfferShown && !_didPurchase && currentOffering != null) {
      _closing = true;
      try {
        final (exit, introWeek) = await _loadScratchPrizes(currentOffering!);
        final card = ScratchCard.make(
          promoPercent: exit?.promo.percent,
          introWeek: introWeek != null,
        );
        if (card != null) {
          _exitOfferShown = true;
          // One exit offer per session: the return offer of ExitOfferService
          // stays quiet after this one.
          RemotePromoService.instance.remoteExitOfferShown = true;
          final prize = await Get.bottomSheet<ScratchPrize>(
            ScratchCardSheet(
              card: card,
              titleOf: (p) => _scratchTitle(p, exit, introWeek),
              termsOf: (p) => _scratchTerms(p, exit, introWeek),
              onEvent: _trackScratch,
            ),
            isScrollControlled: true,
            isDismissible: false,
            enableDrag: false,
            backgroundColor: Colors.transparent,
          );
          final package = switch (prize?.kind) {
            ScratchPrizeKind.promo => exit?.yearly,
            ScratchPrizeKind.introWeek => introWeek,
            null => null,
          };
          if (package != null) {
            await purchasePackage(package, useWinBackOffer: false);
            // Bought: navigation already happened. Cancelled: stay here.
            return;
          }
        }
      } finally {
        _closing = false;
      }
    }
    _dismiss();
  }

  /// The prizes this user can buy right now, loaded together and bounded in
  /// time so the close button never hangs: the dashboard's exit offer, and
  /// the intro week for a never-subscribed user inside its window.
  Future<(ActiveRemotePromo?, Package?)> _loadScratchPrizes(
      Offering offering) async {
    Future<Package?> introWeek() async {
      final service = ExitOfferService.instance;
      final end = await service.deadline();
      if (end != null && !DateTime.now().isBefore(end)) return null;
      if (!await service.isEligibleUser()) return null;
      final package = await service.loadPackage(trigger: 'scratch_card');
      // The card promises "your first week for X": only a one-week, one-cycle
      // paid intro keeps that promise.
      final intro = package?.storeProduct.introductoryPrice;
      final oneWeek = intro != null &&
          intro.price > 0 &&
          intro.cycles == 1 &&
          ((intro.periodUnit == PeriodUnit.week &&
                  intro.periodNumberOfUnits == 1) ||
              (intro.periodUnit == PeriodUnit.day &&
                  intro.periodNumberOfUnits == 7));
      return oneWeek ? package : null;
    }

    const limit = Duration(seconds: 6);
    final results = await Future.wait<Object?>([
      RemotePromoService.instance
          .exitOfferOf(offering)
          .timeout(limit, onTimeout: () => null),
      introWeek()
          .timeout(limit, onTimeout: () => null)
          .catchError((Object _) => null),
    ]);
    return (results[0] as ActiveRemotePromo?, results[1] as Package?);
  }

  String _scratchTitle(
      ScratchPrize prize, ActiveRemotePromo? exit, Package? introWeek) {
    return switch (prize.kind) {
      ScratchPrizeKind.promo =>
        'scratch_prizePromo'.trParams({'percent': '${prize.percent}'}),
      ScratchPrizeKind.introWeek => 'scratch_prizeWeek'.trParams({
          'price': introWeek?.storeProduct.introductoryPrice?.priceString ??
              '',
        }),
    };
  }

  String _scratchTerms(
      ScratchPrize prize, ActiveRemotePromo? exit, Package? introWeek) {
    switch (prize.kind) {
      case ScratchPrizeKind.promo:
        if (exit == null) return '';
        return 'scratch_termsPromo'.trParams({
          'promo': exit.promoPrice,
          'price': exit.regularPrice,
        });
      case ScratchPrizeKind.introWeek:
        final product = introWeek?.storeProduct;
        if (product == null) return '';
        return 'scratch_termsWeek'.trParams({
          'intro': product.introductoryPrice?.priceString ?? '',
          'price': product.priceString,
        });
    }
  }

  void _trackScratch(String event, Map<String, Object> properties) {
    if (!_analytics.isReady) return;
    _analytics.events.trackCustom(event, {
      ...properties,
      'placement_id': placementId ?? 'unknown',
    });
  }

  void _dismiss() {
    // Track paywall dismissed
    if (_analytics.isReady) {
      final selectedPlan = selectedPlanIndex.value < packages.length
          ? getPlanTitle(packages[selectedPlanIndex.value]).toLowerCase()
          : 'none';
      _analytics.events.trackCustom('paywall_dismissed', {
        'placement_id': placementId ?? 'unknown',
        'selected_plan': selectedPlan,
        'is_winback_promo': isWinBackPromo.value,
        'timestamp': DateTime.now().toIso8601String(),
      });
    }

    // Trigger win-back sequence when user closes without subscribing
    _didTriggerWinBack = true;
    WinBackNotificationService()
        .scheduleWinBackSequence(source: 'paywall_closed');

    if (redirectToHomeOnClose) {
      Get.until((route) => route.isFirst);
    } else {
      Get.back(result: false);
    }
  }

  /// Debug-only: skip the paywall straight into the app without a purchase.
  /// Marks [_didPurchase] so the win-back sequence isn't scheduled on dispose.
  void debugBypassPaywall() {
    _didPurchase = true;
    HapticFeedback.mediumImpact();
    Get.offAllNamed(AppRoutes.main);
  }

  // Track whether the user purchased successfully (to avoid winback on success)
  bool _didPurchase = false;
  // Track whether closePaywall() was already called (to avoid double trigger)
  bool _didTriggerWinBack = false;

  /// The onboarding paywall has no close button: leaving it means sending
  /// the app to background (or the paywall being closed some other way).
  /// That first refusal is what makes the exit offer possible on a later
  /// return, and it schedules the win-back sequence (`paywall_left_unpaid`).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _markLeftUnpaid();
  }

  void _markLeftUnpaid() {
    if (_didPurchase || !ExitOfferService.isOnboardingPaywall(placementId)) {
      return;
    }
    ExitOfferService.instance.markPaywallLeftUnpaid();
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    _markLeftUnpaid();
    // If the controller is disposed without a purchase and closePaywall() was
    // never called (e.g. swipe back, system pop), trigger win-back here.
    if (!_didPurchase && !_didTriggerWinBack) {
      WinBackNotificationService()
          .scheduleWinBackSequence(source: 'paywall_closed');
    }
    promoCodeController.dispose();
    switchAnimationController.dispose();
    cardAnimationController.dispose();
    super.onClose();
  }

  /// Start subscription with selected plan
  Future<void> startSubscription() async {
    _trackCtaTapped();

    if (selectedPlanIndex.value >= packages.length) {
      lastError.value = 'paywall_selectPlan'.tr;
      return;
    }
    await purchasePackage(packages[selectedPlanIndex.value],
        useWinBackOffer: isWinBackPromo.value);
  }

  /// Buys [selectedPackage]: a plan of this paywall, or the exit offer's.
  Future<void> purchasePackage(Package selectedPackage,
      {required bool useWinBackOffer}) async {
    if (isPurchasing.value) return;

    // Kept outside the try so the catch can report the store's error code
    // and raw message, not only the rethrown Exception text.
    PurchaseResult? failedResult;

    try {
      isPurchasing.value = true;
      lastError.value = '';

      // ❌ trackPurchaseStarted désactivé - événement redondant
      // Métrique équivalente: total_attempts = completed + failed

      // Attempt purchase — use promotional offer if win-back promo
      final PurchaseResult result;
      if (useWinBackOffer) {
        debugPrint('🎁 [Paywall] Attempting purchase with promotional offer');
        result =
            await _revenueCat.purchaseWithPromotionalOffer(selectedPackage);
      } else {
        result = await _revenueCat.purchaseSubscription(selectedPackage);
      }

      if (result.success) {
        // Everything from here on runs after RevenueCat confirmed the
        // purchase and never throws: a failure must not end up in the catch
        // below (purchase_failed + error toast + no navigation).
        await _onPurchaseSucceeded(selectedPackage, result);
      } else {
        // Purchase cancelled or failed
        if (result.userCancelled ||
            (result.error?.contains('cancelled') ?? false)) {
          debugPrint('Purchase cancelled by user');
          if (_analytics.isReady) {
            await _analytics.paywall.trackPurchaseCancelled(
              planType: getPlanTitle(selectedPackage).toLowerCase(),
              planId: selectedPackage.identifier,
              errorCode: result.errorCode,
              placementId: placementId,
            );
          }
        } else {
          failedResult = result;
          throw Exception(result.error ?? 'Purchase failed');
        }
      }
    } catch (e) {
      lastError.value = e.toString();

      // Track purchase failed
      if (_analytics.isReady) {
        await _analytics.paywall.trackPurchaseFailed(
          planType: getPlanTitle(selectedPackage).toLowerCase(),
          planId: selectedPackage.identifier,
          reason: e.toString(),
          errorCode: failedResult?.errorCode ??
              (e is PlatformException ? e.code : 'exception'),
          errorMessage: failedResult?.errorMessage ?? e.toString(),
          metadata: {'placement_id': placementId ?? 'unknown'},
        );
      }

      // Show error feedback
      HapticFeedback.lightImpact();
      FastToast.error(
        e.toString(),
        title: 'paywall_purchaseFailed'.tr,
      );
    } finally {
      isPurchasing.value = false;
    }
  }

  /// Post-purchase path, shared with the exit and comeback offers through
  /// [PostPurchaseFlow]: `paywall_purchase_completed` first, follow-up work
  /// without awaiting it, then navigation. No step can throw out of here,
  /// block access, or be reported as a purchase failure.
  Future<void> _onPurchaseSucceeded(
      Package selectedPackage, PurchaseResult result) async {
    _didPurchase = true;
    debugPrint('✅ [Paywall] Purchase successful!');
    debugPrint(
        '📦 [Paywall] Customer Info: ${result.customerInfo?.entitlements.active}');

    final product = selectedPackage.storeProduct;
    final planType = getPlanTitle(selectedPackage).toLowerCase();
    final wasWinBackPromo = isWinBackPromo.value;

    await PostPurchaseFlow.run(
      package: selectedPackage,
      planType: planType,
      placementId: placementId ?? 'unknown',
      customerInfo: result.customerInfo,
      extraFollowUps: [
        // Clear win-back promo eligibility after successful purchase
        if (wasWinBackPromo) ...[
          PostPurchaseStep('winback_cleanup', () async {
            await WinBackNotificationService().clearPromoEligible();
          }),
          PostPurchaseStep('winback_tracking', () async {
            if (_analytics.isReady) {
              await _analytics.events.trackCustom('winback_promo_converted', {
                'plan_type': planType,
                'plan_id': selectedPackage.identifier,
                'revenue': product.price,
                'currency': product.currencyCode,
                'timestamp': DateTime.now().toIso8601String(),
              });
            }
          }),
        ],
        // Schedule trial reminder if enabled
        if (trialReminderEnabled.value)
          PostPurchaseStep('trial_reminder', _scheduleTrialReminder),
      ],
      // Note: Don't show toast before navigation as it causes overlay errors
      navigate: _handleSuccessfulSubscription,
    );
  }

  /// `paywall_cta_tapped` — fired on every purchase-button press, including
  /// when no package is loaded (the tap then does nothing for the user).
  void _trackCtaTapped() {
    if (!_analytics.isReady) return;
    final index = selectedPlanIndex.value;
    final hasPackage = index >= 0 && index < packages.length;
    if (!hasPackage) {
      _analytics.paywall.trackCtaTapped(
        planType: 'none',
        hasTrial: false,
        packagesAvailable: false,
        placementId: placementId,
      );
      return;
    }
    final package = packages[index];
    final product = package.storeProduct;
    _analytics.paywall.trackCtaTapped(
      planType: getPlanTitle(package).toLowerCase(),
      planId: package.identifier,
      price: product.price,
      currency: product.currencyCode,
      hasTrial: product.introductoryPrice != null,
      packagesAvailable: true,
      placementId: placementId,
    );
  }

  /// Restore previous purchases
  Future<void> restorePurchases() async {
    try {
      isLoading.value = true;
      lastError.value = '';

      if (_analytics.isReady) {
        _analytics.events.trackCustom('subscription_restore_started', const {});
      }

      final result = await _revenueCat.restorePurchases();

      if (result.success && result.hasActiveSubscriptions) {
        _didPurchase = true;
        // Track restore as completed purchase
        if (_analytics.isReady && packages.isNotEmpty) {
          final currentPackage = packages[selectedPlanIndex.value];
          final product = currentPackage.storeProduct;
          await _analytics.paywall.trackPurchaseCompleted(
            planType: getPlanTitle(currentPackage).toLowerCase(),
            planId: currentPackage.identifier,
            revenue: product.price,
            currency: product.currencyCode,
            isTrialStart: false,
            isRestore: true,
          );
        }

        HapticFeedback.mediumImpact();

        await _handleSuccessfulSubscription();
      } else if (result.success && !result.hasActiveSubscriptions) {
        if (_analytics.isReady) {
          _analytics.events
              .trackCustom('subscription_restore_no_purchases', const {});
        }
        FastToast.warning(
          'paywall_noPurchasesMessage'.tr,
          title: 'paywall_noPurchasesFound'.tr,
        );
      } else {
        throw Exception(result.error ?? 'Restore failed');
      }
    } catch (e) {
      lastError.value = e.toString();

      if (_analytics.isReady) {
        _analytics.events.trackCustom('subscription_restore_failed', {
          'error': e.toString(),
        });
      }

      FastToast.error(
        'paywall_restoreFailedMessage'.tr,
        title: 'paywall_restoreFailed'.tr,
      );
    } finally {
      isPurchasing.value = false;
      // Was never reset here: after a restore, isLoading stayed true.
      isLoading.value = false;
    }
  }

  /// Apply promo code
  Future<void> applyPromoCode() async {
    if (promoCode.value.trim().isEmpty) {
      FastToast.warning(
        'paywall_enterValidPromo'.tr,
        title: 'paywall_invalidCode'.tr,
      );
      return;
    }

    try {
      isPurchasing.value = true;

      final result = await _revenueCat.applyPromoCode(promoCode.value.trim());

      if (result.success) {
        HapticFeedback.mediumImpact();
        FastToast.success(
          'paywall_promoAppliedMessage'.tr,
          title: 'paywall_promoApplied'.tr,
        );

        // Save promo code applied state
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(_keyPromoCodeApplied, true);

        showPromoCodeField.value = false;
        promoCodeController.clear();
      } else {
        throw Exception(result.error ?? 'Invalid promo code');
      }
    } catch (e) {
      FastToast.error(
        'paywall_invalidPromoMessage'.tr,
        title: 'paywall_invalidPromo'.tr,
      );
    } finally {
      isPurchasing.value = false;
    }
  }

  Future<void> toggleTrialReminder(bool enabled) async {
    trialReminderEnabled.value = enabled;
  }

  /// Toggle promo code field visibility
  void togglePromoCodeField() {
    showPromoCodeField.value = !showPromoCodeField.value;
    if (!showPromoCodeField.value) {
      promoCodeController.clear();
      promoCode.value = '';
    }
  }

  /// Open terms/privacy links
  void openPrivacyPolicy() {
    launchUrl(Uri.parse('https://www.getfaithlock.com/privacy'));
  }

  void openTermsOfService() {
    launchUrl(Uri.parse('https://www.getfaithlock.com/terms'));
  }

  void openSubscriptionTerms() {
    // Implement URL launcher or webview
    print('Opening Subscription Terms');
  }

  /// Private methods

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    trialReminderEnabled.value =
        prefs.getBool(_keyTrialReminderEnabled) ?? true;
  }

  void _bindPromoCodeController() {
    promoCodeController.addListener(() {
      promoCode.value = promoCodeController.text;
    });
  }

  Future<void> _scheduleTrialReminder() async {
    try {
      await _revenueCat.scheduleTrialReminder(daysBefore: 2);
    } catch (e) {
      print('Failed to schedule trial reminder: $e');
    }
  }

  Future<void> _handleSuccessfulSubscription() async {
    // Wait a bit for RevenueCat to propagate subscription state
    // This prevents the initial route screen from checking too early
    await Future.delayed(const Duration(milliseconds: 1500));

    debugPrint(
        '✅ [Paywall] Subscription successful - navigating to MainScreen');
    Get.offAllNamed(AppRoutes.main);
  }
}

/// Plan option model
class PlanOption {
  final String id;
  final String title;
  final String price;
  final String period;
  final String? savings;
  final int trialDays;
  final bool isPopular;

  PlanOption({
    required this.id,
    required this.title,
    required this.price,
    required this.period,
    this.savings,
    required this.trialDays,
    this.isPopular = false,
  });
}

/// Timeline step model
class TimelineStep {
  final String day;
  final String title;
  final String description;
  final IconData icon;
  final Color iconColor;
  final bool isCompleted;

  TimelineStep({
    required this.day,
    required this.title,
    required this.description,
    required this.icon,
    required this.iconColor,
    required this.isCompleted,
  });
}
