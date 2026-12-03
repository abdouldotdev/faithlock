import 'package:faithlock/features/paywall/widgets/remote_promo_banner.dart';
import 'package:faithlock/services/subscription/remote_promo_service.dart';
import 'package:faithlock/shared/widgets/cozy/cozy.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Put forward once when the paywall is closed without buying: the exit
/// offering's yearly plan at its discounted first-year price. Pops `true`
/// to buy, `false` (or a swipe down) to leave.
class ExitPromoSheet extends StatelessWidget {
  const ExitPromoSheet({super.key, required this.offer});

  final ActiveRemotePromo offer;

  @override
  Widget build(BuildContext context) {
    final promo = offer.promo;
    return Container(
      padding: EdgeInsets.fromLTRB(
          24, 14, 24, 20 + MediaQuery.of(context).padding.bottom),
      decoration: ShapeDecoration(
        color: CozyColors.background,
        shape: CozyTokens.smoothTop(CozyTokens.radiusLg),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 5,
            decoration: BoxDecoration(
              color: CozyColors.border,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(height: 20),
          RemotePromoBadge(percent: promo.percent, fontSize: 22),
          const SizedBox(height: 14),
          Text(
            'promo_exitTitle'.tr,
            textAlign: TextAlign.center,
            style: CozyText.title,
          ),
          const SizedBox(height: 6),
          Text(
            remotePromoTitle(promo),
            textAlign: TextAlign.center,
            style: CozyText.subtitle.copyWith(fontSize: 15),
          ),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                offer.regularPrice,
                style: CozyText.subtitle.copyWith(
                  fontSize: 17,
                  decoration: TextDecoration.lineThrough,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                offer.promoPrice,
                style: CozyText.display.copyWith(
                  fontSize: 34,
                  color: CozyColors.primaryDark,
                ),
              ),
            ],
          ),
          Text(
            'promo_firstYearThen'.trParams({'price': offer.regularPrice}),
            textAlign: TextAlign.center,
            style: CozyText.subtitle.copyWith(fontSize: 12),
          ),
          const SizedBox(height: 6),
          RemotePromoCountdown(promo: promo),
          const SizedBox(height: 22),
          CozyButton(
            text: 'promo_exitAccept'.tr,
            height: 58,
            borderRadius: CozyTokens.radiusPill,
            onTap: () => Get.back(result: true),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => Get.back(result: false),
            child: Text(
              'promo_exitDecline'.tr,
              style: CozyText.subtitle.copyWith(fontSize: 14),
            ),
          ),
        ],
      ),
    );
  }
}
