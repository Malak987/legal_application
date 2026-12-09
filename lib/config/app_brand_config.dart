import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'brand_identity.dart';

/// Single source of truth for Samaha Legal public identity, support contacts,
/// and the operator-approved legal/web URLs used by both the iOS app and App
/// Store Connect metadata.
class AppBrandConfig {
  const AppBrandConfig._();

  static const String appNameEn = BrandIdentity.appNameEn;
  static const String appNameAr = BrandIdentity.appNameAr;
  static const String legalEntityEn = BrandIdentity.legalEntityEn;
  static const String legalEntityAr = BrandIdentity.legalEntityAr;

  static const String bundleId = BrandIdentity.bundleId;
  static const String iosAuthCallback = BrandIdentity.iosAuthCallback;

  static const String supportEmail = BrandIdentity.supportEmail;
  static const String supportPhoneDisplay = BrandIdentity.supportPhoneDisplay;
  static const String supportPhoneE164 = BrandIdentity.supportPhoneE164;
  static const String mobileWhatsAppDisplay = BrandIdentity.mobileWhatsAppDisplay;

  static const String websiteUrl = BrandIdentity.websiteUrl;
  static const String privacyPolicyUrl = BrandIdentity.privacyPolicyUrl;
  static const String termsOfServiceUrl = BrandIdentity.termsOfServiceUrl;

  static const String effectiveDate = BrandIdentity.effectiveDate;
  static const String effectiveDateAr = BrandIdentity.effectiveDateAr;

  static const String governingLawEn = BrandIdentity.governingLawEn;
  static const String governingLawAr = BrandIdentity.governingLawAr;

  /// Full-bleed brand colors sampled from the approved Samaha scales mark.
  static const Color navy = Color(BrandIdentity.navyHex);
  static const Color gold = Color(BrandIdentity.goldHex);

  static String localizedAppName(BuildContext context) =>
      Localizations.localeOf(context).languageCode == 'ar'
          ? appNameAr
          : appNameEn;

  static Future<bool> openExternal(BuildContext context, Uri uri) async {
    // `launchUrl` returns false (without throwing) when no handler exists —
    // e.g. an iPhone with no Mail account configured — and may also throw a
    // PlatformException. Both paths must surface actionable contact details
    // instead of leaving a support / contact button silently unresponsive.
    var launched = false;
    try {
      launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      launched = false;
    }
    if (!launched && context.mounted) {
      final isArabic = Localizations.localeOf(context).languageCode == 'ar';
      final isPhone = uri.scheme.toLowerCase() == 'tel';
      final String message;
      if (isPhone) {
        message = isArabic
            ? 'تعذّر بدء الاتصال. اتصل بنا على $supportPhoneDisplay أو راسلنا على $supportEmail'
            : 'Could not start the call. Call us at $supportPhoneDisplay or email $supportEmail';
      } else {
        message = isArabic
            ? 'تعذّر فتح الرابط أو تطبيق البريد. راسلنا على $supportEmail أو اتصل بنا على $supportPhoneDisplay'
            : 'Could not open the link or mail app. Email us at $supportEmail or call $supportPhoneDisplay';
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
    return launched;
  }

  static Future<bool> emailSupport(
    BuildContext context, {
    String subject = 'Samaha Legal App Support',
  }) =>
      openExternal(
        context,
        Uri(
          scheme: 'mailto',
          path: supportEmail,
          queryParameters: <String, String>{'subject': subject},
        ),
      );

  static Future<bool> callSupport(BuildContext context) =>
      openExternal(context, Uri(scheme: 'tel', path: supportPhoneE164));
}
