/// Pure-Dart Samaha Legal public identity constants (no Flutter/dart:ui imports).
///
/// Shared by the Flutter UI ([AppBrandConfig]), the in-app legal reader
/// ([LegalContent]), and the standalone `tool/generate_legal_pages.dart`
/// generator so the iOS app, web policies, and App Store metadata never drift.
class BrandIdentity {
  const BrandIdentity._();

  static const String appNameEn = 'Samaha Legal';
  static const String appNameAr = 'سماحة للمحاماة';
  static const String legalEntityEn =
      'Samaha Lawyers & Legal Consultants — Samaha Group';
  static const String legalEntityAr =
      'سماحة للمحاماة والاستشارات القانونية — سماحة جروب';

  /// Temporary release switch for the separate editorial directory only.
  /// Operational lawyer search and bookings do not depend on this switch.
  static bool get editorialDirectoryEnabled => const bool.fromEnvironment(
    'ENABLE_SAMAHA_EDITORIAL_DIRECTORY',
    defaultValue: true,
  );

  static const String bundleId = 'com.samaha.legal';
  static const String iosAuthCallback = 'com.samaha.legal://auth/callback';

  static const String supportEmail = 'info@samaha-legal.com';
  static const String supportPhoneDisplay = '+971 4 578 0666';
  static const String supportPhoneE164 = '+97145780666';
  static const String mobileWhatsAppDisplay = '+971 54 444 7773';

  static const String websiteUrl = 'https://samaha-group.com';
  static const String privacyPolicyUrl =
      'https://samaha-legal-support.fancyflamingo8.chatgpt.site/privacy.html';
  static const String termsOfServiceUrl =
      'https://samaha-legal-support.fancyflamingo8.chatgpt.site/terms.html';

  static const String effectiveDate = 'December 6, 2026';
  static const String effectiveDateAr = '٦ ديسمبر ٢٠٢٦';

  static const String governingLawEn =
      'the laws of the United Arab Emirates and the courts of Dubai, UAE';
  static const String governingLawAr =
      'قوانين دولة الإمارات العربية المتحدة ومحاكم إمارة دبي';

  /// ARGB hex of the approved Samaha scales mark colors.
  static const int navyHex = 0xFF21345B;
  static const int goldHex = 0xFFC9A26B;
}
