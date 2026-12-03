import 'dart:async';

import 'package:faithlock/features/paywall/models/remote_promo.dart';
import 'package:faithlock/shared/widgets/cozy/cozy.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// The localized title of [promo], or the app's own « Special offer ».
String remotePromoTitle(RemotePromo promo) {
  final lang = Get.locale?.languageCode ?? 'en';
  return promo.title(lang) ?? 'promo_specialOffer'.tr;
}

/// « -80 % » badge.
class RemotePromoBadge extends StatelessWidget {
  const RemotePromoBadge({super.key, required this.percent, this.fontSize = 15});

  final int percent;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: ShapeDecoration(
        color: CozyColors.primary,
        shape: CozyTokens.smooth(
          CozyTokens.radiusPill,
          side: const BorderSide(
              color: CozyColors.outline, width: CozyTokens.borderWidthThin),
        ),
      ),
      child: Text(
        'promo_badge'.trParams({'percent': '$percent'}),
        style: CozyText.heading.copyWith(
          fontSize: fontSize,
          color: CozyColors.onPrimary,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// Live « Ends in 1d 04:12:09 » line; nothing without an end date.
class RemotePromoCountdown extends StatefulWidget {
  const RemotePromoCountdown({super.key, required this.promo, this.style});

  final RemotePromo promo;
  final TextStyle? style;

  @override
  State<RemotePromoCountdown> createState() => _RemotePromoCountdownState();
}

class _RemotePromoCountdownState extends State<RemotePromoCountdown> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.promo.endsAt != null) {
      _timer = Timer.periodic(
          const Duration(seconds: 1), (_) => mounted ? setState(() {}) : null);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.promo.remaining(DateTime.now());
    if (left == null) return const SizedBox.shrink();
    return Text(
      'promo_endsIn'.trParams({'time': RemotePromo.countdown(left)}),
      style: widget.style ??
          CozyText.subtitle.copyWith(
            fontSize: 13,
            color: CozyColors.primaryDark,
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
    );
  }
}

/// Paywall banner announcing the promo: badge, title, countdown.
class RemotePromoBanner extends StatelessWidget {
  const RemotePromoBanner({super.key, required this.promo});

  final RemotePromo promo;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: ShapeDecoration(
        color: CozyColors.peach,
        shape: CozyTokens.smooth(
          CozyTokens.radiusMd,
          side: const BorderSide(
              color: CozyColors.outline, width: CozyTokens.borderWidth),
        ),
        shadows: CozyTokens.shadowHard,
      ),
      child: Row(
        children: [
          RemotePromoBadge(percent: promo.percent, fontSize: 17),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  remotePromoTitle(promo),
                  style: CozyText.heading.copyWith(fontSize: 17),
                ),
                Text(
                  'promo_firstYearOnly'.tr,
                  style: CozyText.subtitle.copyWith(fontSize: 12),
                ),
                RemotePromoCountdown(promo: promo),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
