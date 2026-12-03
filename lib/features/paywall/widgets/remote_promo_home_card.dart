import 'package:faithlock/features/paywall/screens/paywall_screen_v2.dart';
import 'package:faithlock/features/paywall/widgets/remote_promo_banner.dart';
import 'package:faithlock/services/subscription/remote_promo_service.dart';
import 'package:faithlock/services/subscription/revenuecat_service.dart';
import 'package:faithlock/shared/widgets/cozy/cozy.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hugeicons/hugeicons.dart';

/// Home card of a dashboard promo whose metadata asks for one
/// (`home_banner: true`): badge, title, countdown, tap → paywall. Shows
/// [fallback] instead (the welcome-offer card) when there is no such promo,
/// and nothing for subscribers.
class RemotePromoHomeCard extends StatefulWidget {
  const RemotePromoHomeCard({super.key, required this.fallback});

  final Widget fallback;

  @override
  State<RemotePromoHomeCard> createState() => _RemotePromoHomeCardState();
}

class _RemotePromoHomeCardState extends State<RemotePromoHomeCard> {
  final RemotePromoService _service = RemotePromoService.instance;

  @override
  void initState() {
    super.initState();
    _service.refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final offer = _service.current.value;
      final subscribed = RevenueCatService.instance.hasAnyActiveSubscription;
      if (offer == null || !offer.promo.homeBanner || subscribed) {
        return widget.fallback;
      }
      final promo = offer.promo;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: CozyTokens.space8),
        child: CozyCard(
          padding: const EdgeInsets.all(16),
          onTap: () => Get.to(
              () => const PaywallScreenV2(placementId: 'remote_promo_home')),
          child: Row(
            children: [
              RemotePromoBadge(percent: promo.percent, fontSize: 18),
              const SizedBox(width: CozyTokens.space12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(remotePromoTitle(promo),
                        style: CozyText.heading, maxLines: 1),
                    const SizedBox(height: 2),
                    Text(
                      'promo_homeSubtitle'
                          .trParams({'price': offer.promoPrice}),
                      style: CozyText.subtitle,
                      maxLines: 1,
                    ),
                    RemotePromoCountdown(promo: promo),
                  ],
                ),
              ),
              const HugeIcon(
                icon: HugeIcons.strokeRoundedArrowRight01,
                color: CozyColors.primary,
                size: 22,
              ),
            ],
          ),
        ),
      );
    });
  }
}
