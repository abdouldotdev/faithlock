import 'dart:convert';

import 'package:faithlock/features/faithlock/services/screen_time_service.dart';
import 'package:faithlock/services/analytics/posthog/export.dart';
import 'package:faithlock/services/storage/preferences_service.dart';
import 'package:faithlock/services/storage/secure_storage_service.dart';
import 'package:faithlock/services/subscription/paywall_guard_service.dart';
import 'package:faithlock/services/subscription/revenuecat_service.dart';
import 'package:flutter/foundation.dart';
import 'package:purchases_flutter/purchases_flutter.dart' hide PurchaseResult;

/// Lifts the Screen Time shields when access has ended, and re-arms the
/// user's own schedules when access comes back.
///
/// Shields live in a ManagedSettingsStore that persists until the app clears
/// it, and the expired screen offers no unlock: without this, a lapsed user
/// keeps apps blocked with no way out but paying, deleting the app or
/// revoking Screen Time access.
///
/// Lifting happens only on a fresh RevenueCat answer saying "no active
/// entitlement" for a customer who had one. A timeout, an error, a stale
/// cached answer or a never-subscribed customer never lifts anything, so a
/// paying user is never left unprotected by mistake. Billing grace keeps the
/// entitlement active, so it does not lift either.
class ShieldExpiryService {
  ShieldExpiryService._();
  static final ShieldExpiryService instance = ShieldExpiryService._();

  /// Saved schedules (the app's own copy, untouched by lifting).
  static const String _keySchedules = 'onboarding_schedules';

  /// A customer-info answer older than this is treated as unknown.
  static const Duration _maxAnswerAge = Duration(minutes: 5);

  final PreferencesService _prefs = PreferencesService();
  bool _started = false;
  bool _busy = false;

  Future<bool> isSuspended() async =>
      await _prefs.readBool(ScreenTimeService.keyShieldsSuspendedForExpiry) ??
      false;

  /// Starts watching for access coming back (restores schedules).
  Future<void> start() async {
    if (_started) return;
    _started = true;
    Purchases.addCustomerInfoUpdateListener(_restoreIfActive);
    try {
      await _restoreIfActive(await Purchases.getCustomerInfo());
    } catch (e) {
      debugPrint('⚠️ [ShieldExpiry] initial check failed: $e');
    }
  }

  /// Called where the app establishes that access has ended: the guard
  /// routing to the expired screen, and the expired screen itself (which is
  /// also where the shield's "Start prayer" entry lands for a lapsed user).
  Future<void> liftIfAccessEnded({required String reason}) async {
    if (_busy) return;
    _busy = true;
    try {
      if (await isSuspended()) return;

      await PaywallGuardService().waitForRevenueCat();
      if (!RevenueCatService.instance.isInitialized) return; // unknown

      // Ask the server, not the cache.
      await Purchases.invalidateCustomerInfoCache();
      final CustomerInfo info;
      try {
        info = await Purchases.getCustomerInfo();
      } catch (e) {
        debugPrint('ℹ️ [ShieldExpiry] no answer, shields kept: $e');
        return;
      }

      final answeredAt = DateTime.tryParse(info.requestDate);
      if (answeredAt == null ||
          DateTime.now().toUtc().difference(answeredAt.toUtc()).abs() >
              _maxAnswerAge) {
        debugPrint('ℹ️ [ShieldExpiry] stale answer, shields kept');
        return;
      }
      if (info.entitlements.active.isNotEmpty) return; // paying / grace
      if (info.entitlements.all.isEmpty) return; // never had access

      // Flag first, so nothing re-applies shields while we clear them.
      await _prefs.writeBool(
          ScreenTimeService.keyShieldsSuspendedForExpiry, true);
      final screenTime = ScreenTimeService();
      var method = 'remove_all_schedules';
      try {
        // Stops DeviceActivity monitoring and clears the shields. The app's
        // own schedule list (`onboarding_schedules`) is not touched.
        await screenTime.removeAllSchedules();
      } catch (e) {
        method = 'remove_shields';
        await screenTime.removeShields();
      }

      debugPrint('🔓 [ShieldExpiry] shields lifted ($reason)');
      _track('shields_lifted_on_expiry', {'reason': reason, 'method': method});
    } catch (e) {
      debugPrint('⚠️ [ShieldExpiry] lift failed: $e');
      _track('shields_lift_failed', {'reason': reason, 'error': e.toString()});
    } finally {
      _busy = false;
    }
  }

  /// Access is active again: clear the suspension and re-arm the saved
  /// schedules as they were. Shields then come back through the usual
  /// schedule checks (ScheduleController's minute timer and app resume).
  Future<void> _restoreIfActive(CustomerInfo info) async {
    try {
      if (info.entitlements.active.isEmpty) return;
      if (!await isSuspended()) return;

      await _prefs.writeBool(
          ScreenTimeService.keyShieldsSuspendedForExpiry, false);

      var restored = 0;
      final raw = await StorageService().readString(_keySchedules);
      if (raw != null && raw.isNotEmpty) {
        final enabled = (jsonDecode(raw) as List)
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .where((m) => m['enabled'] == true)
            .toList();
        if (enabled.isNotEmpty) {
          await ScreenTimeService().setupSchedules(enabled);
          restored = enabled.length;
        }
      }
      _track('shields_restored_after_resubscribe', {'schedules': restored});
    } catch (e) {
      debugPrint('⚠️ [ShieldExpiry] restore failed: $e');
    }
  }

  void _track(String event, Map<String, dynamic> properties) {
    final analytics = PostHogService.instance;
    if (!analytics.isReady) return;
    analytics.events.trackCustom(event, properties);
  }
}
