import 'dart:async';

import 'package:faithlock/app_routes.dart';
import 'package:faithlock/features/onboarding/controllers/scripture_onboarding_controller.dart';
import 'package:faithlock/features/onboarding/screens/initial_route_screen.dart';
import 'package:faithlock/features/paywall/screens/subscription_expired_screen.dart';
import 'package:faithlock/services/subscription/paywall_guard_service.dart';
import 'package:faithlock/services/subscription/revenuecat_service.dart';
import 'package:faithlock/services/analytics/posthog/export.dart';
import 'package:faithlock/services/app_group_storage.dart';
import 'package:faithlock/services/app_launch_service.dart';
import 'package:faithlock/services/export.dart';
import 'package:faithlock/services/notifications/daily_verse_notification_service.dart';
import 'package:faithlock/services/notifications/trial_expiry_notification_service.dart';
import 'package:faithlock/services/notifications/winback_notification_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

// This class manages local notifications in the app
class LocalNotificationService {
  // Single instance of LocalNotificationService (Singleton pattern)
  static final LocalNotificationService _instance =
      LocalNotificationService._internal();

  // Factory constructor to return the single instance
  factory LocalNotificationService() => _instance;

  // Private constructor
  LocalNotificationService._internal();

  // Plugin to handle platform-specific notification services
  final FlutterLocalNotificationsPlugin _flutterLocalNotificationsPlugin =
      FlutterLocalNotificationsPlugin();

  // Track initialization status
  bool _isInitialized = false;

  // Set up notifications for Android and iOS
  Future<void> initialize() async {
    // Skip if already initialized
    if (_isInitialized) {
      debugPrint('✅ LocalNotificationService already initialized - skipping');
      return;
    }

    tz.initializeTimeZones();

    // Android settings
    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('@mipmap/ic_launcher');

    // iOS settings
    final DarwinInitializationSettings initializationSettingsIOS =
        DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
      onDidReceiveLocalNotification: _onDidReceiveLocalNotification,
    );

    // Combined settings
    final InitializationSettings initializationSettings =
        InitializationSettings(
      android: initializationSettingsAndroid,
      iOS: initializationSettingsIOS,
    );

    // Initialize the plugin
    await _flutterLocalNotificationsPlugin.initialize(
      initializationSettings,
      onDidReceiveNotificationResponse: _onDidReceiveNotificationResponse,
    );

    _isInitialized = true;
    debugPrint('✅ LocalNotificationService initialized successfully');

    await _handleColdStartLaunch();
  }

  /// flutter_local_notifications (v17) does not call
  /// [_onDidReceiveNotificationResponse] when a tap launches the app from a
  /// killed state; the tap is only exposed through
  /// getNotificationAppLaunchDetails(). The launch tap goes through the same
  /// [_handleTap] as a warm tap, with `coldStart: true`.
  Future<void> _handleColdStartLaunch() async {
    try {
      final details =
          await _flutterLocalNotificationsPlugin.getNotificationAppLaunchDetails();
      if (details == null || !details.didNotificationLaunchApp) return;
      final payload = details.notificationResponse?.payload;
      if (payload == null) return;

      final tap = _NotificationTap.parse(payload);
      if (tap == null) return;
      debugPrint('📲 App launched from ${tap.type.name} notification: $payload');

      // Side effects that must land before main.dart and the first screens
      // read them run inside _handleTap before its first long wait; routing
      // itself is deferred, so do not await the whole handler here.
      _handleTap(tap, coldStart: true);
    } catch (e) {
      debugPrint('⚠️ Notification launch details unavailable: $e');
    }
  }

  // ── Cold-start sequencing ──────────────────────────────────────────────────

  /// Completed by InitialRouteScreen once it has navigated. A cold-start tap
  /// routes only after that, so it never races the launch routing.
  static final Completer<void> _initialRouteResolved = Completer<void>();

  static void markInitialRouteResolved() {
    if (!_initialRouteResolved.isCompleted) _initialRouteResolved.complete();
  }

  Future<void> _waitForInitialRoute() => _initialRouteResolved.future
      .timeout(const Duration(seconds: 20), onTimeout: () {});

  /// True when a cold-start tap wrote its own launch source, so main.dart
  /// must not overwrite it with `natural` (it does so later in the same
  /// startup sequence).
  bool _launchSourceSetByColdStartTap = false;
  bool get launchSourceSetByColdStartTap => _launchSourceSetByColdStartTap;

  // ── Single tap handler (warm and cold start) ───────────────────────────────

  /// One path for relock, win-back and daily-verse taps.
  ///
  /// Warm taps keep their previous destinations. Cold-start taps are tracked
  /// with `cold_start: true`, run their side effects right away, then wait for
  /// InitialRouteScreen and RevenueCat before any navigation, so a subscriber
  /// is never routed to a paywall and an unpaid user never skips one.
  Future<void> _handleTap(_NotificationTap tap,
      {required bool coldStart}) async {
    switch (tap.type) {
      case _NotificationTapType.relock:
        _trackNotificationTapped({
          'type': 'relock',
          'payload': tap.payload,
          'cold_start': coldStart,
        });
        // Flag first (synchronously), so main.dart sees it whatever the
        // storage write timing.
        if (coldStart) _launchSourceSetByColdStartTap = true;
        await AppLaunchService()
            .setLaunchSource(AppLaunchService.sourceRelockNotification);

        // Cold start: InitialRouteScreen routes first, then this tap.
        if (coldStart) await _waitForInitialRoute();

        // Same rule warm or cold: only a subscriber (or active trial) is
        // moved to the relock screen.
        await PaywallGuardService().waitForRevenueCat();
        if (RevenueCatService.instance.hasAnyActiveSubscription) {
          Get.offAllNamed(AppRoutes.relockInProgress);
          debugPrint('✅ Relock tap (cold_start: $coldStart): subscriber → relock screen');
          return;
        }

        if (coldStart) {
          // InitialRouteScreen already ran the guard (summary / paywall /
          // expired screen); running it again would replay that route.
          debugPrint('ℹ️ Cold-start relock tap: no subscription, kept launch route');
          return;
        }

        // Warm tap, unpaid: the normal guard path (expired screen or
        // summary → paywall), never the relock screen.
        debugPrint('ℹ️ Relock tap: no subscription → paywall guard');
        await PaywallGuardService()
            .checkSubscriptionAccess(placementId: 'relock_notification');
        return;

      case _NotificationTapType.winback:
        final index = tap.winbackIndex;
        if (index != null) {
          WinBackNotificationService().trackNotificationTapped(index);
        }
        _trackNotificationTapped({
          'type': 'winback',
          if (index != null) 'notification_index': index,
          'payload': tap.payload,
          'cold_start': coldStart,
        });

        // Offer notification or its +24h reminder: the paywall picks the
        // promo up from this flag when it opens.
        final isOffer = index != null &&
            (index == WinBackNotificationService.offerNotificationIndex ||
                index ==
                    WinBackNotificationService.offerReminderNotificationIndex);
        if (isOffer) {
          await WinBackNotificationService().markPromoEligible();
          debugPrint('🎁 Win-back promo notification tapped — promo flag set');
        }

        if (coldStart) {
          // The warm destination is `main`, whose MainScreen runs the same
          // subscription guard InitialRouteScreen just ran on launch (paid →
          // main, unpaid → summary → paywall, expired → expired screen).
          // The launch route already is that destination; navigating again
          // would only replay the guard.
          debugPrint('ℹ️ Cold-start win-back tap: launch route kept');
          return;
        }
        Get.offAllNamed(AppRoutes.main);
        debugPrint('✅ Navigated to main from win-back notification');
        return;

      case _NotificationTapType.trialExpiry:
        _trackNotificationTapped({
          'type': 'trial_expiry',
          'payload': tap.payload,
          'cold_start': coldStart,
        });
        if (coldStart) await _waitForInitialRoute();
        await PaywallGuardService().waitForRevenueCat();
        if (RevenueCatService.instance.hasAnyActiveSubscription) {
          // Renewed or paid since: the launch route (or current screen) is
          // right; a warm tap goes to the app.
          if (!coldStart) Get.offAllNamed(AppRoutes.main);
          return;
        }
        if (Get.currentRoute.contains('SubscriptionExpiredScreen')) return;
        Get.offAll(() => const SubscriptionExpiredScreen(wasTrialUser: true));
        debugPrint('✅ Trial expiry tap → expired screen');
        return;

      case _NotificationTapType.dailyVerse:
        final onboardingIncomplete =
            !await ScriptureOnboardingController.isOnboardingCompletedInStorage();
        _trackNotificationTapped({
          'type': 'daily_verse',
          'payload': tap.payload,
          'cold_start': coldStart,
          'onboarding_incomplete': onboardingIncomplete,
        });

        // Cold start: InitialRouteScreen routes by state (onboarding not
        // done → onboarding, paid → main, unpaid → summary → paywall), which
        // is the intended destination; navigating here too would race it.
        if (coldStart) return;

        await _routeDailyVerseTap(onboardingIncomplete: onboardingIncomplete);
        return;
    }
  }

  /// Daily verse tap while the app is running.
  /// - Onboarding not completed: resume the normal entry path instead of
  ///   jumping to summary → paywall (see below).
  /// - Paying users (subscription or trial): main screen — there is no
  ///   verse-of-the-day screen to deep-link to.
  /// - Unpaid users: summary → paywall.
  Future<void> _routeDailyVerseTap({required bool onboardingIncomplete}) async {
    if (onboardingIncomplete) {
      // InitialRouteScreen would send this user to the onboarding flow. If
      // the flow is already open (its controller is registered only by the
      // onboarding screens for a user who has not completed it), stay put.
      // Otherwise run the launch routing again: the V3 screen it opens
      // reopens on the saved step (resumeSavedStep), not step 1.
      if (Get.isRegistered<ScriptureOnboardingController>()) {
        debugPrint('ℹ️ Daily verse tap: onboarding in progress, staying');
        return;
      }
      Get.offAll(() => const InitialRouteScreen());
      debugPrint('✅ Daily verse tap: onboarding incomplete → initial route');
      return;
    }

    // Same wait as PaywallGuardService, so a subscriber is not read as unpaid
    // while RevenueCat is still configuring.
    await PaywallGuardService().waitForRevenueCat();
    final isPaying = RevenueCatService.instance.hasAnyActiveSubscription;

    if (isPaying) {
      Get.offAllNamed(AppRoutes.main);
      debugPrint('✅ Daily verse tap: subscriber → main');
      return;
    }

    // The summary screen does Get.find<ScriptureOnboardingController>() and
    // crashes if nothing registered it (e.g. the app was opened straight
    // into MainScreen). Same registration as InitialRouteScreen; it does not
    // send `onboarding_started` (only the onboarding screens do).
    if (!Get.isRegistered<ScriptureOnboardingController>()) {
      Get.put(ScriptureOnboardingController(), permanent: true);
    }
    Get.offAllNamed(AppRoutes.onboardingSummary);
    debugPrint('✅ Daily verse tap: unpaid → summary');
  }

  /// `notification_tapped`, sent once PostHog is ready. Notification taps can
  /// arrive before PostHog finishes starting (it initializes after this
  /// service in main.dart), and the old `if (isReady)` guard dropped them.
  void _trackNotificationTapped(Map<String, dynamic> properties) {
    Future(() async {
      final analytics = PostHogService.instance;
      final deadline = DateTime.now().add(const Duration(seconds: 15));
      while (!analytics.isReady && DateTime.now().isBefore(deadline)) {
        await Future.delayed(const Duration(milliseconds: 200));
      }
      if (!analytics.isReady) {
        debugPrint('⚠️ notification_tapped dropped: PostHog not ready');
        return;
      }
      await analytics.events.trackCustom('notification_tapped', properties);
    });
  }

  // Handle user tapping on a notification
  Future<void> _onDidReceiveNotificationResponse(
      NotificationResponse response) async {
    debugPrint('📲 Notification tapped - checking for prayer navigation request');

    // Check AND immediately clear the prayer flag atomically
    // This prevents AutoNavigationService from also navigating
    // This flag is set by ShieldActionExtension when user taps "Start Prayer"
    final shouldNavigate = await AppGroupStorage.shouldNavigateToPrayer();

    // Clear immediately to prevent double navigation
    if (shouldNavigate) {
      await AppGroupStorage.clearPrayerFlag();
      debugPrint('✅ Prayer navigation requested - cleared flag and navigating to prayer learning');

      // Navigate to prayer learning screen
      // Use Get.offAllNamed to clear navigation stack and start fresh
      Get.offAllNamed(AppRoutes.unlockChooser);

      debugPrint('🙏 Navigated to prayer learning screen');
    } else {
      debugPrint('ℹ️ No prayer navigation requested');

      // Handle other notification types based on payload
      final String? payload = response.payload;
      if (payload != null) {
        debugPrint('Notification payload: $payload');

        final tap = _NotificationTap.parse(payload);
        if (tap != null) {
          await _handleTap(tap, coldStart: false);
        }
      }
    }
  }

  // Handle iOS foreground notifications
  Future<void> _onDidReceiveLocalNotification(
      int id, String? title, String? body, String? payload) async {
    debugPrint('Received local notification: $title, $body, $payload');
    // TODO: Handle iOS foreground notification
  }

  // Show an immediate notification
  Future<void> showNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    const AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
      'faithlock_general',
      'FaithLock Notifications',
      channelDescription: 'General notifications from FaithLock',
      importance: Importance.max,
      priority: Priority.high,
      showWhen: false,
    );

    const DarwinNotificationDetails iOSDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    const NotificationDetails platformDetails = NotificationDetails(
      android: androidDetails,
      iOS: iOSDetails,
    );

    await _flutterLocalNotificationsPlugin.show(
      id,
      title,
      body,
      platformDetails,
      payload: payload,
    );
  }

  // Schedule a notification for a future time
  Future<void> scheduleNotification({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledDate,
    String? payload,
  }) async {
    if (scheduledDate.isBefore(DateTime.now())) {
      throw ArgumentError('Scheduled date must be in the future');
    }

    await _flutterLocalNotificationsPlugin.zonedSchedule(
      id,
      title,
      body,
      tz.TZDateTime.from(scheduledDate, tz.local),
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'faithlock_reminders',
          'FaithLock Reminders',
          channelDescription: 'Reminder notifications to re-lock your apps',
          importance: Importance.max,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
          interruptionLevel: InterruptionLevel.timeSensitive,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      payload: payload,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
    );
  }

  // Cancel a specific notification by ID
  Future<void> cancelNotification(int id) async {
    await _flutterLocalNotificationsPlugin.cancel(id);
  }

  // Cancel all notifications
  Future<void> cancelAllNotifications() async {
    await _flutterLocalNotificationsPlugin.cancelAll();
  }

  // Get pending notifications (for debugging)
  Future<List<dynamic>> getPendingNotifications() async {
    return await _flutterLocalNotificationsPlugin.pendingNotificationRequests();
  }

  // Show repeating notification (every minute)
  // Note: Not currently used - we use scheduled notifications instead for better reliability
  Future<void> showRepeatingNotification({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    await _flutterLocalNotificationsPlugin.periodicallyShow(
      id,
      title,
      body,
      RepeatInterval.everyMinute,
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'faithlock_reminders',
          'FaithLock Reminders',
          channelDescription: 'Reminder notifications to re-lock your apps',
          importance: Importance.max,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
          interruptionLevel: InterruptionLevel.timeSensitive,
        ),
      ),
      payload: payload,
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
    );
  }

  // Request notification permissions on iOS (with explanatory dialog first)
  Future<bool> requestPermissions() async {
    final iosImplementation = _flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>();

    if (iosImplementation != null) {
      final bool? granted = await iosImplementation.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
      debugPrint('📱 iOS notification permissions granted: $granted');
      return granted ?? false;
    }

    // Android doesn't need runtime permission request for notifications
    debugPrint('🤖 Android - notification permissions granted by default');
    return true;
  }

  // Request permissions with explanatory dialog
  Future<bool> requestPermissionsWithDialog(BuildContext context) async {
    // Import needed for dialog
    final iosImplementation = _flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>();

    if (iosImplementation != null) {
      // Show explanatory dialog first (iOS only)
      final shouldProceed = await _showPermissionExplanationDialog(context);

      if (!shouldProceed) {
        debugPrint('⚠️ User declined to see notification permission prompt');
        return false;
      }

      // User agreed, now request permissions
      final bool? granted = await iosImplementation.requestPermissions(
        alert: true,
        badge: true,
        sound: true,
      );
      debugPrint('📱 iOS notification permissions granted: $granted');
      return granted ?? false;
    }

    // Android doesn't need runtime permission request
    debugPrint('🤖 Android - notification permissions granted by default');
    return true;
  }

  // Show dialog explaining why notifications are useful
  Future<bool> _showPermissionExplanationDialog(BuildContext context) async {
    // This will be implemented by importing FastAlertDialog in the caller
    // For now, return true to maintain backward compatibility
    return true;
  }

  // Check if the app has notification permissions
  Future<bool> hasPermissions() async {
    final iosImplementation = _flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>();

    if (iosImplementation != null) {
      // On iOS, check permission status without prompting
      // Note: This uses checkPermissions() which returns current status
      // without triggering the system permission dialog
      try {
        // Unfortunately flutter_local_notifications doesn't have a direct check method
        // We'll have to use a workaround by attempting to check via notification settings
        // For now, return null to indicate unknown status
        debugPrint('⚠️ iOS notification permissions: status check not available without prompting');
        debugPrint('💡 Use requestPermissions() to check and request if needed');
        return false; // Conservative assumption
      } catch (e) {
        debugPrint('❌ Error checking iOS notification permissions: $e');
        return false;
      }
    }

    // Android defaults to true
    debugPrint('🤖 Android notification permissions: true (no runtime permission needed)');
    return true;
  }

  // DEBUG: Test notifications to verify they work
  Future<void> testNotifications() async {
    debugPrint('🧪 Testing notifications...');

    // Test 1: Immediate notification
    await showNotification(
      id: 999,
      title: '✅ Test Immediate',
      body: 'If you see this, immediate notifications work!',
      payload: 'test_immediate',
    );
    debugPrint('📤 Sent immediate test notification');

    // Test 2: Repeating notification (every minute - minimum interval)
    await showRepeatingNotification(
      id: 998,
      title: '🔁 Test Repeat',
      body: 'This notification repeats every minute',
      payload: 'test_repeat',
    );
    debugPrint('🔁 Started repeating notification (every 60 seconds)');

    // Test 3: Check pending notifications
    final pending = await getPendingNotifications();
    debugPrint('📊 Pending notifications: ${pending.length}');
    for (var notif in pending) {
      debugPrint('  - ID: ${notif.id}, Title: ${notif.title}');
    }

    // Test 4: Check permissions
    final hasPerms = await hasPermissions();
    debugPrint('🔐 Has permissions: $hasPerms');
  }
}

class Services {
  LocalDatabaseService service = LocalDatabaseService();
}

enum _NotificationTapType { relock, winback, dailyVerse, trialExpiry }

/// A tapped notification this service routes, parsed from its payload.
class _NotificationTap {
  final _NotificationTapType type;
  final String payload;

  /// Win-back sequence index (`winback_{index}`), null otherwise.
  final int? winbackIndex;

  const _NotificationTap(this.type, this.payload, {this.winbackIndex});

  static _NotificationTap? parse(String payload) {
    if (payload == 'relock_required' || payload == 'relock_reminder') {
      return _NotificationTap(_NotificationTapType.relock, payload);
    }
    if (payload.startsWith(WinBackNotificationService.payloadPrefix)) {
      final parts = payload.split('_');
      final index = parts.length == 2 ? int.tryParse(parts[1]) : null;
      return _NotificationTap(_NotificationTapType.winback, payload,
          winbackIndex: index);
    }
    if (payload.startsWith(DailyVerseNotificationService.payloadPrefix)) {
      return _NotificationTap(_NotificationTapType.dailyVerse, payload);
    }
    if (payload.startsWith(TrialExpiryNotificationService.payloadPrefix)) {
      return _NotificationTap(_NotificationTapType.trialExpiry, payload);
    }
    return null;
  }
}
