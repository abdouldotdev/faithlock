/// A promotion driven from the RevenueCat dashboard, read from an offering's
/// metadata — no app update needed to start, change or stop one.
///
/// On a promo offering (`promo_30`, `promo_50`, `promo_80`…):
/// ```json
/// {"promo": {"percent": 80,
///            "title": {"en": "Black Friday", "fr": "Black Friday"},
///            "ends_at": "2026-11-30T23:59:59Z",
///            "home_banner": true}}
/// ```
/// Only `percent` is required. On any offering, typically the current one:
/// `{"exit_offer": "promo_30"}` names the offering offered when the paywall
/// is closed without buying.
///
/// The discount itself is the store's: the promo offering's yearly product is
/// sold at the normal price with a one-year pay-up-front introductory offer.
/// The struck-through price is the product price, the promo price is the
/// introductory price, and the promo is only shown to a user the store says
/// is eligible for that introductory offer.
class RemotePromo {
  const RemotePromo({
    required this.percent,
    this.titles = const {},
    this.endsAt,
    this.homeBanner = false,
  });

  /// The discount announced on the badge, 1…99.
  final int percent;

  /// Title per short language code (`en`, `fr`, `pt`…).
  final Map<String, String> titles;

  /// When the promo stops showing; null for no end (and no countdown).
  final DateTime? endsAt;

  /// Whether the home screen shows a card leading to the paywall.
  final bool homeBanner;

  static const String metadataKey = 'promo';
  static const String exitOfferKey = 'exit_offer';

  /// The promo of an offering's metadata, or null when there is none, it is
  /// malformed, or it has ended at [now].
  static RemotePromo? fromMetadata(Map<String, Object?> metadata,
      {required DateTime now}) {
    final raw = metadata[metadataKey];
    if (raw is! Map) return null;
    final percent = _int(raw['percent']);
    if (percent == null || percent < 1 || percent > 99) return null;

    final titles = <String, String>{};
    final rawTitle = raw['title'];
    if (rawTitle is Map) {
      rawTitle.forEach((key, value) {
        if (key is String && value is String && value.trim().isNotEmpty) {
          titles[key.toLowerCase()] = value.trim();
        }
      });
    } else if (rawTitle is String && rawTitle.trim().isNotEmpty) {
      titles['en'] = rawTitle.trim();
    }

    DateTime? endsAt;
    final rawEnd = raw['ends_at'];
    if (rawEnd is String && rawEnd.isNotEmpty) {
      endsAt = DateTime.tryParse(rawEnd);
      // A date we cannot read must not keep a promo alive forever.
      if (endsAt == null) return null;
    }
    if (endsAt != null && !now.isBefore(endsAt)) return null;

    return RemotePromo(
      percent: percent,
      titles: titles,
      endsAt: endsAt,
      homeBanner: raw['home_banner'] == true,
    );
  }

  /// The offering identifier to offer on a paywall close, or null.
  static String? exitOfferId(Map<String, Object?> metadata) {
    final raw = metadata[exitOfferKey];
    if (raw is String && raw.trim().isNotEmpty) return raw.trim();
    return null;
  }

  /// The title in [languageCode] (e.g. `fr`, or `pt` for `pt_BR`), then
  /// English, then any; null when the dashboard gave none.
  String? title(String languageCode) {
    if (titles.isEmpty) return null;
    final lang = languageCode.toLowerCase().split(RegExp('[-_]')).first;
    return titles[lang] ?? titles['en'] ?? titles.values.first;
  }

  /// Time left before [endsAt] at [now]; null without an end date.
  Duration? remaining(DateTime now) {
    final end = endsAt;
    if (end == null) return null;
    final left = end.difference(now);
    return left.isNegative ? Duration.zero : left;
  }

  /// "2d 04:12:09" style countdown text, or "04:12:09" under a day.
  static String countdown(Duration left) {
    final days = left.inDays;
    String two(int n) => n.toString().padLeft(2, '0');
    final hms =
        '${two(left.inHours % 24)}:${two(left.inMinutes % 60)}:${two(left.inSeconds % 60)}';
    return days > 0 ? '${days}d $hms' : hms;
  }

  static int? _int(Object? value) {
    if (value is int) return value;
    if (value is double && value == value.roundToDouble()) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }
}

/// Whether the store will actually grant the introductory offer. Unknown
/// counts as no: the promo price is a promise, and one the store may not keep
/// is not made.
enum PromoEligibility { eligible, ineligible, unknown }

/// What the paywall shows, decided from the promo and the store's answer.
class PromoDecision {
  /// The promo to announce on the paywall and the home screen, or null for
  /// the unchanged paywall.
  static RemotePromo? visiblePromo({
    required RemotePromo? promo,
    required bool yearlyHasIntroPrice,
    required PromoEligibility eligibility,
  }) {
    if (promo == null || !yearlyHasIntroPrice) return null;
    return eligibility == PromoEligibility.eligible ? promo : null;
  }

  /// Whether the older exit offer ([ExitOfferService]: weekly intro on a
  /// later return) may still show. Not once the dashboard's exit offer was
  /// put forward this session: one exit offer per user, not two.
  static bool legacyExitOfferAllowed({required bool remoteExitOfferShown}) =>
      !remoteExitOfferShown;

  /// Whether closing the paywall should first offer [exitOfferId]'s discount.
  static bool showExitOffer({
    required String? exitOfferId,
    required bool alreadyShown,
    required bool purchased,
    required bool exitOfferingFound,
    required bool exitYearlyHasIntroPrice,
    required PromoEligibility exitEligibility,
  }) {
    if (exitOfferId == null || alreadyShown || purchased) return false;
    if (!exitOfferingFound || !exitYearlyHasIntroPrice) return false;
    return exitEligibility == PromoEligibility.eligible;
  }
}
