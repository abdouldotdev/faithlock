import 'package:flutter/foundation.dart';
import 'package:posthog_flutter/posthog_flutter.dart';

import '../posthog_service.dart';

/// Module for tracking paywall and monetization analytics
///
/// ✅ ÉVÉNEMENTS ACTIFS (Critiques pour business decisions):
/// - paywall_viewed: Source de trafic et volume
/// - paywall_plan_selected: Préférence de plan (optionnel)
/// - paywall_purchase_completed: REVENUE et conversions
/// - paywall_purchase_failed: Identification des blocages
/// - paywall_offerings_loaded / paywall_offerings_failed: paywall sans offre
/// - paywall_cta_tapped: tap sur le bouton d'achat (étape de funnel)
/// - paywall_purchase_cancelled: feuille App Store fermée sans achat
///
/// ❌ ÉVÉNEMENTS DÉSACTIVÉS (Redondants):
/// - paywall_purchase_started: Calculable via completed + failed
/// - paywall_dismissed: Calculable via bounce_rate = 1 - (completed/viewed)
/// - paywall_promo_code_applied: Rarement utilisé
class PaywallAnalyticsModule {
  final PostHogService _postHogService;
  bool _isInitialized = false;

  // Track paywall session
  DateTime? _paywallViewTime;
  String? _currentSource;

  PaywallAnalyticsModule(this._postHogService);

  /// Initialize the paywall analytics module
  Future<void> init() async {
    try {
      _isInitialized = true;
      if (kDebugMode) {
        debugPrint('PaywallAnalyticsModule: Initialized successfully');
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('PaywallAnalyticsModule: Failed to initialize - $e');
      }
      rethrow;
    }
  }

  /// Shutdown the module
  Future<void> shutdown() async {
    try {
      _paywallViewTime = null;
      _currentSource = null;
      _isInitialized = false;
      if (kDebugMode) {
        debugPrint('PaywallAnalyticsModule: Shutdown successfully');
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('PaywallAnalyticsModule: Failed to shutdown - $e');
      }
    }
  }

  /// Track when paywall is viewed
  Future<void> trackPaywallViewed({
    required String source, // 'onboarding', 'profile', 'feature_locked', etc.
    String? placementId,
    Map<String, dynamic>? metadata,
  }) async {
    if (!_isInitialized) {
      if (kDebugMode) {
        debugPrint(
            'PaywallAnalyticsModule: Cannot track view - module not initialized');
      }
      return;
    }

    try {
      _paywallViewTime = DateTime.now();
      _currentSource = source;

      final properties = <String, Object>{
        'source': source,
        'timestamp': _paywallViewTime!.toIso8601String(),
      };

      if (placementId != null) properties['placement_id'] = placementId;
      if (metadata != null) {
        properties.addAll(metadata.map((k, v) => MapEntry(k, v as Object)));
      }

      await Posthog().capture(
        eventName: 'paywall_viewed',
        properties: properties,
      );

      if (kDebugMode) {
        debugPrint('PaywallAnalyticsModule: Paywall viewed from $source');
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('PaywallAnalyticsModule: Failed to track paywall view - $e');
      }
    }
  }

  /// Track when user selects a plan
  Future<void> trackPlanSelected({
    required String planType, // 'weekly', 'monthly', 'yearly'
    required String planId,
    required double price,
    required String currency,
    String? trialPeriod,
    Map<String, dynamic>? metadata,
  }) async {
    if (!_isInitialized) {
      if (kDebugMode) {
        debugPrint(
            'PaywallAnalyticsModule: Cannot track selection - module not initialized');
      }
      return;
    }

    try {
      final properties = <String, Object>{
        'plan_type': planType,
        'plan_id': planId,
        'price': price,
        'currency': currency,
        'timestamp': DateTime.now().toIso8601String(),
      };

      if (trialPeriod != null) properties['trial_period'] = trialPeriod;
      if (_currentSource != null) properties['source'] = _currentSource!;
      if (metadata != null) {
        properties.addAll(metadata.map((k, v) => MapEntry(k, v as Object)));
      }

      await Posthog().capture(
        eventName: 'paywall_plan_selected',
        properties: properties,
      );

      if (kDebugMode) {
        debugPrint(
            'PaywallAnalyticsModule: Plan selected - $planType (\$$price)');
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('PaywallAnalyticsModule: Failed to track plan selection - $e');
      }
    }
  }

  /// ❌ DÉSACTIVÉ - Événement redondant
  ///
  /// Raison: Si purchase_completed OU purchase_failed, c'est qu'il a started
  /// Métrique équivalente: total_attempts = completed + failed
  ///
  /// Pour réactiver: Décommenter le code ci-dessous
  // Future<void> trackPurchaseStarted({
  //   required String planType,
  //   required String planId,
  //   required double price,
  //   required String currency,
  //   bool hasTrial = false,
  //   Map<String, dynamic>? metadata,
  // }) async {
  //   // Code désactivé pour réduire le bruit dans PostHog
  // }

  /// Track successful purchase completion
  Future<void> trackPurchaseCompleted({
    required String planType,
    required String planId,
    required double revenue,
    required String currency,
    String? transactionId,
    bool isTrialStart = false,
    bool isRestore = false,
    Map<String, dynamic>? metadata,
  }) async {
    if (!_isInitialized) {
      if (kDebugMode) {
        debugPrint(
            'PaywallAnalyticsModule: Cannot track purchase - module not initialized');
      }
      return;
    }

    try {
      final properties = <String, Object>{
        'plan_type': planType,
        'plan_id': planId,
        'revenue': revenue,
        'currency': currency,
        'is_trial_start': isTrialStart,
        'is_restore': isRestore,
        'timestamp': DateTime.now().toIso8601String(),
      };

      if (transactionId != null) properties['transaction_id'] = transactionId;
      if (_currentSource != null) properties['source'] = _currentSource!;
      if (metadata != null) {
        properties.addAll(metadata.map((k, v) => MapEntry(k, v as Object)));
      }

      // Track purchase event
      await Posthog().capture(
        eventName: 'paywall_purchase_completed',
        properties: properties,
      );

      // Update user properties
      await _updateSubscriptionStatus(
        status: isTrialStart ? 'trial' : 'premium',
        plan: planType,
        revenue: revenue,
      );

      if (kDebugMode) {
        debugPrint(
            'PaywallAnalyticsModule: Purchase completed - $planType (\$$revenue)');
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint(
            'PaywallAnalyticsModule: Failed to track purchase completion - $e');
      }
    }
  }

  /// Track the result of loading RevenueCat offerings for an open paywall.
  /// Pairs with [trackOfferingsFailed]: every `paywall_viewed` should be
  /// followed by exactly one of the two.
  Future<void> trackOfferingsLoaded({
    required int packageCount,
    required bool defaultPackageHasTrial,
    required int durationMs,
    String? placementId,
  }) async {
    await _capture('paywall_offerings_loaded', {
      'package_count': packageCount,
      'default_package_has_trial': defaultPackageHasTrial,
      'duration_ms': durationMs,
      'placement_id': placementId ?? 'unknown',
    });
  }

  /// Track a paywall that opened with nothing to buy.
  /// [reason] is `no_offering` or the error string.
  Future<void> trackOfferingsFailed({
    required String reason,
    required int durationMs,
    String? placementId,
  }) async {
    await _capture('paywall_offerings_failed', {
      'reason': reason,
      'duration_ms': durationMs,
      'placement_id': placementId ?? 'unknown',
    });
  }

  /// Track a tap on the purchase button, before the App Store sheet opens.
  /// The yearly plan is pre-selected, so `paywall_plan_selected` is not a
  /// funnel step; this event is.
  Future<void> trackCtaTapped({
    required String planType,
    String? planId,
    double? price,
    String? currency,
    required bool hasTrial,
    required bool packagesAvailable,
    String? placementId,
  }) async {
    await _capture('paywall_cta_tapped', {
      'plan_type': planType,
      if (planId != null) 'plan_id': planId,
      if (price != null) 'price': price,
      if (currency != null) 'currency': currency,
      'has_trial': hasTrial,
      'packages_available': packagesAvailable,
      'placement_id': placementId ?? 'unknown',
    });
  }

  /// Track the user closing the App Store purchase sheet without buying.
  /// Kept apart from `paywall_purchase_failed` so real failures stay visible.
  Future<void> trackPurchaseCancelled({
    required String planType,
    required String planId,
    String? errorCode,
    String? placementId,
  }) async {
    await _capture('paywall_purchase_cancelled', {
      'plan_type': planType,
      'plan_id': planId,
      if (errorCode != null) 'error_code': errorCode,
      'placement_id': placementId ?? 'unknown',
    });
  }

  /// Retry button of the paywall's empty state (offerings failed to load).
  /// [previousError] is `no_offering`, `error`, or `no_packages` (offering
  /// loaded but held no subscription package).
  Future<void> trackRetryTapped({
    required int attempt,
    required String previousError,
    String? placementId,
  }) async {
    await _capture('paywall_retry_tapped', {
      'attempt': attempt,
      'previous_error': previousError,
      'placement_id': placementId ?? 'unknown',
    });
  }

  /// Something failed after RevenueCat confirmed a purchase (cleanup,
  /// attribution, reminders). Access is never blocked by it; this event
  /// exists so those failures are not reported as purchase failures.
  Future<void> trackPostPurchaseError({
    required String step,
    required String error,
    String? planId,
    String? placementId,
  }) async {
    await _capture('paywall_post_purchase_error', {
      'step': step,
      'error': error,
      if (planId != null) 'plan_id': planId,
      'placement_id': placementId ?? 'unknown',
    });
  }

  /// Shared capture for the funnel events above: same guard, timestamp and
  /// source enrichment as the older events in this module.
  Future<void> _capture(String eventName, Map<String, Object> props) async {
    if (!_isInitialized) {
      if (kDebugMode) {
        debugPrint(
            'PaywallAnalyticsModule: Cannot track $eventName - module not initialized');
      }
      return;
    }

    try {
      final properties = <String, Object>{
        ...props,
        'timestamp': DateTime.now().toIso8601String(),
      };
      if (_currentSource != null) properties['source'] = _currentSource!;

      await Posthog().capture(eventName: eventName, properties: properties);

      if (kDebugMode) {
        debugPrint('PaywallAnalyticsModule: $eventName $props');
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('PaywallAnalyticsModule: Failed to track $eventName - $e');
      }
    }
  }

  /// Track purchase failure
  Future<void> trackPurchaseFailed({
    required String planType,
    required String planId,
    required String reason,
    String? errorCode,
    String? errorMessage,
    Map<String, dynamic>? metadata,
  }) async {
    if (!_isInitialized) {
      if (kDebugMode) {
        debugPrint(
            'PaywallAnalyticsModule: Cannot track failure - module not initialized');
      }
      return;
    }

    try {
      final properties = <String, Object>{
        'plan_type': planType,
        'plan_id': planId,
        'failure_reason': reason,
        'timestamp': DateTime.now().toIso8601String(),
      };

      if (errorCode != null) properties['error_code'] = errorCode;
      if (errorMessage != null) properties['error_message'] = errorMessage;
      if (_currentSource != null) properties['source'] = _currentSource!;
      if (metadata != null) {
        properties.addAll(metadata.map((k, v) => MapEntry(k, v as Object)));
      }

      await Posthog().capture(
        eventName: 'paywall_purchase_failed',
        properties: properties,
      );

      if (kDebugMode) {
        debugPrint(
            'PaywallAnalyticsModule: Purchase failed - $planType: $reason');
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('PaywallAnalyticsModule: Failed to track purchase failure - $e');
      }
    }
  }

  /// ❌ DÉSACTIVÉ - Événement redondant
  ///
  /// Raison: bounce_rate = 1 - (purchase_completed / paywall_viewed)
  /// Métrique équivalente: dismissed = viewed - completed
  ///
  /// Pour réactiver: Décommenter le code ci-dessous
  // Future<void> trackPaywallDismissed({
  //   String? lastSelectedPlan,
  //   Map<String, dynamic>? metadata,
  // }) async {
  //   // Code désactivé - bounce rate calculable sans cet événement
  // }

  /// ❌ DÉSACTIVÉ - Rarement utilisé
  ///
  /// Raison: Promo codes peu utilisés, ajoute du bruit
  /// Si vous lancez une campagne promo active: Réactiver cet événement
  ///
  /// Pour réactiver: Décommenter le code ci-dessous
  // Future<void> trackPromoCodeApplied({
  //   required String promoCode,
  //   required bool success,
  //   String? discountValue,
  //   Map<String, dynamic>? metadata,
  // }) async {
  //   // Code désactivé - réactiver si campagne promo lancée
  // }

  /// Update subscription status user properties
  Future<void> _updateSubscriptionStatus({
    required String status,
    required String plan, 
    required double revenue,
  }) async {
    try {
      final currentUserId = await Posthog().getDistinctId();

      // Get current lifetime value and add new revenue
      final properties = {
        'subscription_status': status,
        'subscription_plan': plan,
        'subscription_updated_at': DateTime.now().toIso8601String(),
      };

      // Update lifetime value incrementally
      await Posthog().identify(
        userId: currentUserId,
        userProperties: Map<String, Object>.from(properties),
      );

      // Track revenue increment separately
      await Posthog().capture(
        eventName: '\$revenue',
        properties: {
          'revenue': revenue,
          'currency': 'USD',
        },
      );

      if (kDebugMode) {
        debugPrint(
            'PaywallAnalyticsModule: Subscription status updated - $status/$plan');
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint(
            'PaywallAnalyticsModule: Failed to update subscription status - $e');
      }
    }
  }

  /// Reset tracking (for testing or new session)
  Future<void> reset() async {
    _paywallViewTime = null;
    _currentSource = null;

    if (kDebugMode) {
      debugPrint('PaywallAnalyticsModule: Tracking reset');
    }
  }

  /// Get paywall stats
  Map<String, dynamic> getStats() {
    return {
      'initialized': _isInitialized,
      'paywall_active': _paywallViewTime != null,
      'current_source': _currentSource,
      'session_duration_seconds': _paywallViewTime != null
          ? DateTime.now().difference(_paywallViewTime!).inSeconds
          : 0,
    };
  }
}
