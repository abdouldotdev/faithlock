import 'package:faithlock/services/analytics/posthog/export.dart';
import 'package:faithlock/services/notifications/local_notification_service.dart';
import 'package:faithlock/services/storage/preferences_service.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

/// Local reminders around the end of a trial the user has turned off.
///
/// Scheduled only when the app observes an active trial whose auto-renew is
/// off: a few hours after the expiry time, then +1 day and +3 days. Cancelled
/// as soon as auto-renew is back on or the user pays. Tapping one lands on
/// the expired screen (LocalNotificationService handles the payload).
///
/// Copy is built at schedule time with `.tr`, so it follows the current
/// language, and stays neutral about whether apps are still blocked.
class TrialExpiryNotificationService {
  TrialExpiryNotificationService._();
  static final TrialExpiryNotificationService instance =
      TrialExpiryNotificationService._();

  /// Payload `trial_expiry_{index}`.
  static const String payloadPrefix = 'trial_expiry';

  static const int _baseNotificationId = 300;
  static const List<Duration> _offsets = [
    Duration(hours: 3),
    Duration(days: 1),
    Duration(days: 3),
  ];

  /// Expiry date (ISO) the current reminders were scheduled for.
  static const String _keyScheduledFor = 'trial_expiry_scheduled_for';

  final PreferencesService _prefs = PreferencesService();
  bool _started = false;

  /// Call once RevenueCat is configured. Evaluates now and on every customer
  /// info update.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    Purchases.addCustomerInfoUpdateListener(_evaluate);
    try {
      await _evaluate(await Purchases.getCustomerInfo());
    } catch (e) {
      debugPrint('⚠️ [TrialExpiry] initial evaluation failed: $e');
    }
  }

  Future<void> _evaluate(CustomerInfo info) async {
    try {
      final active = info.entitlements.active.values.toList();
      // Nothing active: the trial has ended (pending reminders fire) or
      // there never was one. Nothing to change either way.
      if (active.isEmpty) return;

      final endingTrial = active.firstWhereOrNull((e) =>
          e.periodType == PeriodType.trial &&
          !e.willRenew &&
          e.expirationDate != null);

      if (endingTrial != null) {
        await _schedule(DateTime.parse(endingTrial.expirationDate!).toLocal());
      } else {
        await _cancel(
          reason: active.any((e) => e.periodType == PeriodType.trial)
              ? 'auto_renew_on'
              : 'paid',
        );
      }
    } catch (e) {
      debugPrint('⚠️ [TrialExpiry] evaluation failed: $e');
    }
  }

  Future<void> _schedule(DateTime expiresAt) async {
    final key = expiresAt.toUtc().toIso8601String();
    if (await _prefs.readString(_keyScheduledFor) == key) return;

    final notifications = LocalNotificationService();
    var scheduled = 0;
    for (var i = 0; i < _offsets.length; i++) {
      final when = expiresAt.add(_offsets[i]);
      if (!when.isAfter(DateTime.now())) continue;
      try {
        await notifications.scheduleNotification(
          id: _baseNotificationId + i,
          title: 'trialExpiry_${i + 1}_title'.tr,
          body: 'trialExpiry_${i + 1}_body'.tr,
          scheduledDate: when,
          payload: '${payloadPrefix}_$i',
        );
        scheduled++;
      } catch (e) {
        debugPrint('⚠️ [TrialExpiry] could not schedule #$i: $e');
      }
    }
    await _prefs.writeString(_keyScheduledFor, key);
    _track('trial_expiry_notifications_scheduled', {
      'count': scheduled,
      'expires_at': key,
    });
  }

  Future<void> _cancel({required String reason}) async {
    if (await _prefs.readString(_keyScheduledFor) == null) return;
    final notifications = LocalNotificationService();
    for (var i = 0; i < _offsets.length; i++) {
      await notifications.cancelNotification(_baseNotificationId + i);
    }
    await _prefs.deleteData(_keyScheduledFor);
    _track('trial_expiry_notifications_cancelled', {'reason': reason});
  }

  void _track(String event, Map<String, dynamic> properties) {
    final analytics = PostHogService.instance;
    if (!analytics.isReady) return;
    analytics.events.trackCustom(event, properties);
  }
}
