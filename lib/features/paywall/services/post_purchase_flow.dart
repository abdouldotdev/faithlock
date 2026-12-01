import 'package:faithlock/app_routes.dart';
import 'package:faithlock/services/analytics/meta/export.dart';
import 'package:faithlock/services/analytics/posthog/export.dart';
import 'package:faithlock/services/analytics/tiktok/export.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

/// One named piece of follow-up work after a confirmed purchase.
class PostPurchaseStep {
  final String name;
  final Future<void> Function() run;
  const PostPurchaseStep(this.name, this.run);
}

/// The single success path after RevenueCat confirms a purchase, shared by
/// the paywall, the exit offer and the comeback offer.
///
/// Order: `paywall_purchase_completed` → follow-up work started without
/// awaiting it (attribution, cleanup) → navigation into the app. Every step
/// is isolated: a failure is reported as `paywall_post_purchase_error` with
/// its step name and never blocks access or surfaces as a purchase failure.
class PostPurchaseFlow {
  PostPurchaseFlow._();

  static Future<void> run({
    required Package package,
    required String planType,
    required String placementId,
    CustomerInfo? customerInfo,
    List<PostPurchaseStep> extraFollowUps = const [],
    Future<void> Function()? navigate,
  }) async {
    final product = package.storeProduct;
    final isTrial = product.introductoryPrice != null;
    final analytics = PostHogService.instance;

    // 1. Revenue event of record, first.
    await runStep('track_purchase_completed', package, placementId, () async {
      if (analytics.isReady) {
        await analytics.paywall.trackPurchaseCompleted(
          planType: planType,
          planId: package.identifier,
          revenue: product.price,
          currency: product.currencyCode,
          isTrialStart: isTrial,
          isRestore: false,
          metadata: {'placement_id': placementId},
        );
      }
    });

    // 2. Follow-up work, not awaited: it can never hold the user back.
    Future(() async {
      for (final step in extraFollowUps) {
        await runStep(step.name, package, placementId, step.run);
      }

      await runStep('tiktok', package, placementId, () async {
        if (isTrial) TikTokService.instance.trackStartTrial();
        TikTokService.instance.trackPurchase(
          value: product.price,
          currency: product.currencyCode,
        );
      });

      // The RevenueCat purchase date (or a stable fallback) is the eventId,
      // so the same event dedupes against the server-side Conversions API.
      await runStep('meta', package, placementId, () async {
        final String orderId = customerInfo?.originalPurchaseDate.toString() ??
            '${package.identifier}_${DateTime.now().millisecondsSinceEpoch}';
        if (isTrial) {
          await MetaService.instance.trackStartTrial(
            orderId: orderId,
            price: product.price,
            currency: product.currencyCode,
          );
        }
        await MetaService.instance.trackPurchase(
          amount: product.price,
          currency: product.currencyCode,
          eventId: orderId,
          parameters: {
            'plan_id': package.identifier,
            'is_trial': isTrial,
          },
        );
      });
    });

    // 3. Into the app.
    await runStep('haptic', package, placementId, () async {
      HapticFeedback.mediumImpact();
    });
    await runStep('navigation', package, placementId,
        navigate ?? defaultNavigation);
  }

  /// Waits for RevenueCat to propagate the entitlement, so the first screen
  /// does not read "not subscribed" and bounce the user to a paywall.
  static Future<void> defaultNavigation() async {
    await Future.delayed(const Duration(milliseconds: 1500));
    debugPrint('✅ [PostPurchase] navigating to MainScreen');
    Get.offAllNamed(AppRoutes.main);
  }

  /// Runs one step; a failure is logged as `paywall_post_purchase_error`
  /// and swallowed.
  static Future<void> runStep(
    String step,
    Package package,
    String placementId,
    Future<void> Function() body,
  ) async {
    try {
      await body();
    } catch (e) {
      debugPrint('⚠️ [PostPurchase] step "$step" failed: $e');
      try {
        final analytics = PostHogService.instance;
        if (analytics.isReady) {
          await analytics.paywall.trackPostPurchaseError(
            step: step,
            error: e.toString(),
            planId: package.identifier,
            placementId: placementId,
          );
        }
      } catch (_) {
        // Analytics must never break the post-purchase path.
      }
    }
  }
}
